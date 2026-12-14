import Foundation
import SwiftUI
import Combine
import AppKit
import Speech
import AVFoundation

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var settings: AppSettings {
        didSet {
            SettingsStore.shared.save(settings)
            settingsDidChange(from: oldValue)
        }
    }

    @Published private(set) var rows: [SubtitleRow] = []
    @Published private(set) var isRunning = false
    @Published private(set) var statusText = "就绪"
    @Published var errorMessage: String?
    @Published var audioLevel: Float = 0
    @Published var isOverlayVisible = false
    @Published var permissionsVersion = 0
    @Published var sourceOptions: [LanguageOption] = LanguageCatalog.fallbackSources

    private let capture = AudioCaptureManager()
    private let recognizer = SpeechAnalyzerEngine()
    private let translator = TranslationManager()
    private var overlay: OverlayWindowController?
    private var currentRowID: UUID?
    private var translationTasks: [UUID: Task<Void, Never>] = [:]
    private var polishTasks: [UUID: Task<Void, Never>] = [:]
    private var lastFinalText = ""
    private var isStarting = false
    private var startTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    private init() {
        self.settings = SettingsStore.shared.load()
        setupCallbacks()
        $rows
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.overlay?.contentDidChange()
            }
            .store(in: &cancellables)

        FinalPolishService.shared.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self, state.isReady,
                      self.settings.use7BFinalPolish,
                      self.settings.provider == .local else { return }
                guard let last = self.rows.last(where: {
                    $0.isFinal && !$0.isPolished && !$0.translation.isEmpty
                }) else { return }
                self.scheduleFinalPolish(
                    rowID: last.id,
                    revision: last.sourceRevision,
                    source: last.source,
                    draft: last.translation,
                    targetLocale: self.settings.targetLocale,
                    context: []
                )
            }
            .store(in: &cancellables)
        Task { await refreshSpeechLanguages() }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.permissionsVersion += 1
            }
        }
    }

    // MARK: - Public state

    var microphoneAuthorized: Bool {
        Permissions.microphoneStatus == .authorized
    }

    var screenAuthorized: Bool {
        Permissions.screenGranted
    }

    var targetOptions: [LanguageOption] {
        LanguageOption.targets
    }

    var currentSourceName: String {
        LanguageCatalog.displayName(settings.sourceLocale)
    }

    var currentTargetName: String {
        LanguageOption.name(for: settings.targetLocale)
    }

    // MARK: - Lifecycle

    func start() {
        guard !isRunning, !isStarting else { return }
        isStarting = true
        errorMessage = nil

        startTask = Task {
            defer { isStarting = false }

            if Task.isCancelled { return }

            if settings.audioSource == .microphone && Permissions.microphoneStatus != .authorized {
                let granted = await Permissions.requestMicrophone()
                permissionsVersion += 1
                guard granted else {
                    fail("需要麦克风权限才能采集麦克风。")
                    return
                }
            }

            if settings.audioSource == .system && !Permissions.screenGranted {
                // Trigger the TCC prompt off the main actor so the settings UI
                // cannot freeze while the system dialog is up.
                let granted = await Task.detached { Permissions.requestScreen() }.value
                permissionsVersion += 1
                if Task.isCancelled { return }
                if !granted || !Permissions.screenGranted {
                    fail("需要屏幕录制权限才能捕获系统音频。请在系统设置中允许本应用，然后重新打开应用。")
                    return
                }
            }

            if settings.provider == .local {
                Task {
                    // Load the low-latency 1.8B model first; starting both
                    // models concurrently makes the first subtitles wait for
                    // the much larger 7B load.
                    try? await LocalTranslationService.shared.prepare()
                    if settings.use7BFinalPolish {
                        try? await FinalPolishService.shared.prepare()
                    }
                }
            }

            do {
                guard !Task.isCancelled else { return }
                resetRows()
                try await recognizer.start(locale: Locale(identifier: settings.sourceLocale))
                guard !Task.isCancelled else {
                    recognizer.stop()
                    return
                }
                try await capture.start(source: settings.audioSource)
                guard !Task.isCancelled else {
                    capture.stop()
                    recognizer.stop()
                    return
                }
                isRunning = true
                statusText = "正在聆听…"
                showOverlay()
            } catch {
                recognizer.stop()
                capture.stop()
                fail(error.localizedDescription)
            }
        }
    }

    func stop() {
        startTask?.cancel()
        startTask = nil
        capture.stop()
        recognizer.stop()
        isRunning = false
        audioLevel = 0
        statusText = "已停止"
        currentRowID = nil
        for task in translationTasks.values { task.cancel() }
        translationTasks.removeAll()
        for task in polishTasks.values { task.cancel() }
        polishTasks.removeAll()
    }

    private func restart() {
        guard isRunning else { return }
        stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.start()
        }
    }

    // MARK: - Speech -> rows

    private func setupCallbacks() {
        recognizer.onText = { [weak self] text, isFinal in
            Task { @MainActor in
                self?.handleSpeech(text: text, isFinal: isFinal)
            }
        }

        recognizer.onError = { [weak self] message in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.statusText = "识别异常"
                self.errorMessage = message
            }
        }

        recognizer.onStatus = { [weak self] message in
            Task { @MainActor in
                guard let self, self.isRunning || self.isStarting else { return }
                self.statusText = message
            }
        }

        capture.onSamples = { [weak self] samples in
            self?.recognizer.append(samples)
        }

        capture.onLevel = { [weak self] level in
            Task { @MainActor in
                self?.audioLevel = level
            }
        }

        capture.onError = { [weak self] error in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.errorMessage = error.localizedDescription
                self.statusText = "音频采集中断"
            }
        }
    }

    private func handleSpeech(text: String, isFinal: Bool) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            if isFinal { commitCurrent() }
            return
        }

        if isFinal {
            lastFinalText = cleaned
            updateCurrent(with: cleaned, isFinal: true)
            commitCurrent()
        } else {
            if currentRowID == nil && cleaned == lastFinalText { return }
            updateCurrent(with: cleaned, isFinal: false)
        }
    }

    private func updateCurrent(with text: String, isFinal: Bool) {
        if let id = currentRowID, let index = rows.firstIndex(where: { $0.id == id }) {
            guard rows[index].source != text || rows[index].isFinal != isFinal else { return }
            rows[index].source = text
            rows[index].sourceRevision += 1
            rows[index].isFinal = isFinal
            scheduleTranslation(rowID: id, immediate: isFinal)
        } else {
            let row = SubtitleRow(source: text, isFinal: isFinal)
            rows.append(row)
            currentRowID = row.id
            scheduleTranslation(rowID: row.id, immediate: false)
        }
        trimRows()
    }

    private func commitCurrent() {
        guard let id = currentRowID, let index = rows.firstIndex(where: { $0.id == id }) else {
            return
        }
        rows[index].isFinal = true
        rows[index].sourceRevision += 1
        scheduleTranslation(rowID: id, immediate: true)
        currentRowID = nil
        trimRows()
    }

    private func resetRows() {
        for task in translationTasks.values { task.cancel() }
        translationTasks.removeAll()
        for task in polishTasks.values { task.cancel() }
        polishTasks.removeAll()
        rows = []
        currentRowID = nil
        lastFinalText = ""
        audioLevel = 0
        statusText = "正在启动…"
    }

    private func trimRows() {
        let limit = 40
        guard rows.count > limit else { return }
        let dropped = rows.prefix(rows.count - limit)
        for row in dropped {
            translationTasks[row.id]?.cancel()
            translationTasks[row.id] = nil
            polishTasks[row.id]?.cancel()
            polishTasks[row.id] = nil
        }
        rows.removeFirst(rows.count - limit)
    }

    // MARK: - Translation

    private func scheduleTranslation(rowID: UUID, immediate: Bool) {
        guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return }
        let row = rows[index]
        let source = row.source
        let revision = row.sourceRevision
        guard !source.isEmpty else { return }

        translationTasks[rowID]?.cancel()
        polishTasks[rowID]?.cancel()
        polishTasks[rowID] = nil
        if let index = rows.firstIndex(where: { $0.id == rowID }) {
            rows[index].isPolished = false
        }

        if !settings.needsTranslation {
            if let index = rows.firstIndex(where: { $0.id == rowID }) {
                rows[index].translation = source
                rows[index].translatedSource = source
                rows[index].translationRevision += 1
            }
            return
        }

        if !immediate,
           row.translatedSource == source,
           !row.translation.isEmpty {
            return
        }

        let isFinal = row.isFinal
        let previous = row.translatedSource.isEmpty || !source.hasPrefix(row.translatedSource)
            ? nil
            : row.translation
        let context = rows
            .filter { $0.isFinal && $0.id != rowID && !$0.translation.isEmpty }
            .suffix(2)
            .map { (source: $0.source, translation: $0.translation) }

        translationTasks[rowID] = Task { [weak self] in
            guard let self else { return }
            if !immediate {
                try? await Task.sleep(nanoseconds: 260_000_000)
            }
            guard !Task.isCancelled else { return }

            if let index = self.rows.firstIndex(where: { $0.id == rowID }),
               self.rows[index].sourceRevision != revision {
                return
            }

            do {
                let translated = try await self.translator.translate(
                    text: source,
                    sourceLocale: self.settings.sourceLocale,
                    targetLocale: self.settings.targetLocale,
                    previous: previous,
                    isFinal: isFinal,
                    context: context,
                    settings: self.settings
                )
                guard !Task.isCancelled else { return }
                guard let index = self.rows.firstIndex(where: { $0.id == rowID }),
                      self.rows[index].sourceRevision == revision,
                      self.rows[index].source == source,
                      !self.rows[index].isPolished else {
                    return
                }
                self.rows[index].translation = translated
                self.rows[index].translatedSource = source
                self.rows[index].translationRevision += 1
                self.rows[index].isPolished = false

                if isFinal,
                   self.settings.provider == .local,
                   self.settings.use7BFinalPolish,
                   FinalPolishService.shared.state.isReady {
                    let polishContext = context.map { $0.source }
                    self.scheduleFinalPolish(
                        rowID: rowID,
                        revision: revision,
                        source: source,
                        draft: translated,
                        targetLocale: self.settings.targetLocale,
                        context: polishContext
                    )
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.statusText = "翻译失败"
                self.errorMessage = error.localizedDescription
            }

        }
    }

    private func scheduleFinalPolish(
        rowID: UUID,
        revision: Int,
        source: String,
        draft: String,
        targetLocale: String,
        context: [String]
    ) {
        polishTasks[rowID]?.cancel()
        polishTasks[rowID] = Task { [weak self] in
            guard let self else { return }
            do {
                let polished = try await FinalPolishService.shared.polish(
                    source: source,
                    draft: draft,
                    targetLocale: targetLocale,
                    context: context
                )
                guard !Task.isCancelled else { return }
                guard let index = self.rows.firstIndex(where: { $0.id == rowID }),
                      self.rows[index].sourceRevision == revision,
                      self.rows[index].source == source,
                      self.rows[index].isFinal else {
                    return
                }
                self.rows[index].translation = polished
                self.rows[index].translatedSource = source
                self.rows[index].translationRevision += 1
                self.rows[index].isPolished = true
            } catch {
                // Best effort: keep the 1.8B draft on screen.
            }
        }
    }

    func retranslateAll() {
        for task in translationTasks.values { task.cancel() }
        translationTasks.removeAll()
        for task in polishTasks.values { task.cancel() }
        polishTasks.removeAll()
        for index in rows.indices where !rows[index].source.isEmpty {
            rows[index].translation = ""
            rows[index].translatedSource = ""
            rows[index].translationRevision += 1
            rows[index].isPolished = false
        }
        for row in rows where !row.isFinal {
            scheduleTranslation(rowID: row.id, immediate: false)
        }
        for row in rows where row.isFinal {
            scheduleTranslation(rowID: row.id, immediate: true)
        }
    }

    // MARK: - Settings changes

    private func settingsDidChange(from old: AppSettings) {
        let overlayChanged = old.fontSize != settings.fontSize
            || old.backgroundOpacity != settings.backgroundOpacity
            || old.maxRows != settings.maxRows
            || old.overlayWidth != settings.overlayWidth
            || old.clickThrough != settings.clickThrough
            || old.showOriginal != settings.showOriginal
        if overlayChanged {
            overlay?.apply(settings: settings)
        }

        let translationChanged = old.targetLocale != settings.targetLocale
            || old.provider != settings.provider
            || old.openAIBaseURL != settings.openAIBaseURL
            || old.openAIModel != settings.openAIModel
        if translationChanged {
            retranslateAll()
            if settings.provider == .local {
                Task { try? await LocalTranslationService.shared.prepare() }
                if settings.use7BFinalPolish {
                    Task { try? await FinalPolishService.shared.prepare() }
                }
            } else {
                FinalPolishService.shared.stop()
            }
        }

        if old.use7BFinalPolish != settings.use7BFinalPolish {
            if settings.use7BFinalPolish, settings.provider == .local {
                Task { try? await FinalPolishService.shared.prepare() }
            } else {
                for task in polishTasks.values { task.cancel() }
                polishTasks.removeAll()
                FinalPolishService.shared.stop()
                // Keep the existing 7B badge: the text already on screen was
                // produced by 7B; only future finals fall back to 1.8B.
            }
        }

        let captureChanged = old.audioSource != settings.audioSource
            || old.sourceLocale != settings.sourceLocale
        if captureChanged, isRunning {
            restart()
        }
    }

    // MARK: - API key

    func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.delete("openAIKey")
            statusText = "已删除 API Key"
        } else {
            KeychainStore.set(trimmed, for: "openAIKey")
            statusText = "API Key 已保存到钥匙串"
        }
        retranslateAll()
    }

    func testTranslation() {
        Task {
            statusText = "正在测试翻译…"
            do {
                let result = try await translator.translate(
                    text: "Hello, this is a subtitle test.",
                    sourceLocale: "en-US",
                    targetLocale: settings.targetLocale,
                    previous: nil,
                    isFinal: true,
                    context: [],
                    settings: settings
                )
                statusText = "翻译测试通过：\(result.prefix(40))"
                errorMessage = nil
            } catch {
                statusText = "翻译测试失败"
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Permissions

    func requestMicrophonePermission() {
        Task {
            _ = await Permissions.requestMicrophone()
            permissionsVersion += 1
        }
    }

    func requestScreenPermission() {
        _ = Permissions.requestScreen()
        permissionsVersion += 1
    }

    func openScreenSettings() { Permissions.openScreenSettings() }
    func openMicrophoneSettings() { Permissions.openMicrophoneSettings() }

    // MARK: - Overlay

    func showOverlay() {
        if overlay == nil {
            overlay = OverlayWindowController(state: self)
        }
        overlay?.show(settings: settings)
        isOverlayVisible = true
    }

    func hideOverlay() {
        overlay?.hide()
        isOverlayVisible = false
    }

    func toggleOverlay() {
        if isOverlayVisible {
            hideOverlay()
        } else {
            showOverlay()
        }
    }

    func resetOverlayPosition() {
        overlay?.resetPosition()
    }

    // MARK: - Demo / snapshots

    func debugSimulateSpeech(_ text: String, isFinal: Bool) {
        handleSpeech(text: text, isFinal: isFinal)
    }

    func debugSetStatus(_ text: String) {
        statusText = text
    }

    func loadDemoRows() {
        let samples: [(String, String)] = [
            ("Last one, take your time.", "最后一个就慢慢来吧。"),
            ("I don't mind being assigned other work.", "被硬塞别的工作也麻烦啊。"),
            ("You can go somewhere else now.", "你现在可以走别的地方了。"),
            ("That water looks beautiful, as always.", "水的表现还是一如既往地漂亮。")
        ]
        rows = samples.enumerated().map { index, pair in
            SubtitleRow(
                source: pair.0,
                translation: pair.1,
                isFinal: true,
                sourceRevision: index + 1,
                translationRevision: index + 1,
                translatedSource: pair.0
            )
        }
        statusText = "演示模式"
    }

    func refreshSpeechLanguages() async {
        let locales = await SpeechTranscriber.supportedLocales
        let options = LanguageCatalog.options(from: locales)
        if !options.isEmpty {
            sourceOptions = options
            if !options.contains(where: { $0.id == settings.sourceLocale }),
               let first = options.first {
                settings.sourceLocale = first.id
            }
        }
    }

    // MARK: - Helpers

    private func fail(_ message: String) {
        errorMessage = message
        statusText = "未启动"
        capture.stop()
        recognizer.stop()
        isRunning = false
    }
}
