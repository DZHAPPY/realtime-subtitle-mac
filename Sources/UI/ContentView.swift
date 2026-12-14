import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var state: AppState

    @StateObject private var ui = ContentUIState()
    @StateObject private var local = LocalTranslationService.shared
    @StateObject private var polish = FinalPolishService.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !state.screenAuthorized || (state.settings.audioSource == .microphone && !state.microphoneAuthorized) {
                    permissionBanner
                }
                if let error = state.errorMessage {
                    errorBanner(error)
                }
                audioCard
                translationCard
                overlayCard
                permissionsCard
                footer
            }
            .padding(24)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 720, minHeight: 640)
        .onAppear {
            ui.apiKeyDraft = KeychainStore.get("openAIKey") ?? ""
            state.permissionsVersion += 1
        }
        .onChange(of: state.settings.provider) { _, provider in
            if provider == .local {
                Task { try? await local.prepare() }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.9), Color.cyan.opacity(0.65)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 52, height: 52)
                Image(systemName: "captions.bubble.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Realtime Subtitle Mac")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text("系统音频 → 实时识别 → 翻译 → 悬浮字幕")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)
            statusPill

            Button {
                if state.isRunning {
                    state.stop()
                } else {
                    state.start()
                }
            } label: {
                Label(
                    state.isRunning ? "停止" : "开始",
                    systemImage: state.isRunning ? "stop.fill" : "play.fill"
                )
                .frame(minWidth: 72)
            }
            .buttonStyle(.borderedProminent)
            .tint(state.isRunning ? Color.red : Color.blue)
            .controlSize(.large)
        }
    }

    private var statusPill: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(state.isRunning ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
            Text(state.statusText)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule().fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.settings.audioSource == .microphone ? "需要麦克风权限" : "需要屏幕录制权限")
                    .font(.system(size: 12, weight: .semibold))
                Text(state.settings.audioSource == .microphone
                     ? "允许后即可采集麦克风并生成字幕。"
                     : "允许 Realtime Subtitle Mac 录制屏幕后，才能捕获系统音频；授权后请退出并重新打开应用。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("打开系统设置") {
                if state.settings.audioSource == .microphone {
                    state.openMicrophoneSettings()
                } else {
                    state.openScreenSettings()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button("重新检查") {
                state.permissionsVersion += 1
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11))
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.orange.opacity(0.12))
        )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button {
                state.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.orange.opacity(0.12))
        )
    }

    // MARK: - Permissions

    private var permissionsCard: some View {
        card(title: "权限", icon: "lock.shield") {
            VStack(spacing: 10) {
                PermissionRow(
                    title: "屏幕录制",
                    detail: "捕获系统正在播放的声音",
                    granted: state.screenAuthorized,
                    actionTitle: "授权",
                    action: state.requestScreenPermission,
                    settingsAction: state.openScreenSettings
                )
                Divider()
                PermissionRow(
                    title: "麦克风",
                    detail: "仅在音频来源选择麦克风时需要",
                    granted: state.microphoneAuthorized,
                    actionTitle: "授权",
                    action: state.requestMicrophonePermission,
                    settingsAction: state.openMicrophoneSettings
                )
            }
            Text("修改屏幕录制权限后，macOS 通常要求退出并重新打开应用。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Audio

    private var audioCard: some View {
        card(title: "音频", icon: "waveform") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("音频来源", selection: $state.settings.audioSource) {
                    ForEach(AudioSource.allCases) { source in
                        Label(source.title, systemImage: source.symbol).tag(source)
                    }
                }
                .pickerStyle(.segmented)

                Text(state.settings.audioSource.hint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Text("识别语言")
                    Picker("", selection: $state.settings.sourceLocale) {
                        ForEach(sourceLanguages, id: \.id) { language in
                            Text(language.name).tag(language.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 260)
                    Spacer()
                }

                Text("语音识别完全在本机运行；首次选择某种语言时会自动下载对应模型。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Image(systemName: "speaker.wave.2")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.15))
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [.green, .yellow, .red],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(4, proxy.size.width * CGFloat(state.audioLevel)))
                        }
                    }
                    .frame(height: 6)
                    Text(state.isRunning ? "LIVE" : "IDLE")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(state.isRunning ? .green : .secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
        }
    }

    private var sourceLanguages: [LanguageOption] {
        let options = state.sourceOptions
        if options.contains(where: { $0.id == state.settings.sourceLocale }) {
            return options
        }
        return [LanguageOption(id: state.settings.sourceLocale, name: LanguageCatalog.displayName(state.settings.sourceLocale))] + options
    }

    // MARK: - Translation

    private var translationCard: some View {
        card(title: "翻译", icon: "character.bubble") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Text("翻译为")
                    Picker("", selection: $state.settings.targetLocale) {
                        ForEach(LanguageOption.targets) { language in
                            Text(language.name).tag(language.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                    Spacer()
                    Toggle("显示原文", isOn: $state.settings.showOriginal)
                        .toggleStyle(.switch)
                }

                HStack {
                    Picker("翻译服务", selection: $state.settings.provider) {
                        ForEach(TranslationProvider.allCases) { provider in
                            Text(provider.title).tag(provider)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button("测试翻译") {
                        state.testTranslation()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if state.settings.provider == .local {
                    localTranslationCard
                } else if state.settings.provider == .google {
                    Text("无需 API Key。使用 Google 的公共翻译接口，速度快，但可能受网络环境影响；中国大陆网络建议改用本地模型或 OpenAI 兼容 API。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("接口地址", text: $state.settings.openAIBaseURL)
                                .textFieldStyle(.roundedBorder)
                            TextField("模型", text: $state.settings.openAIModel)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 180)
                        }

                        HStack(spacing: 8) {
                            Group {
                                if ui.showAPIKey {
                                    TextField("API Key", text: $ui.apiKeyDraft)
                                } else {
                                    SecureField("API Key", text: $ui.apiKeyDraft)
                                }
                            }
                            .textFieldStyle(.roundedBorder)

                            Button(ui.showAPIKey ? "隐藏" : "显示") {
                                ui.showAPIKey.toggle()
                            }
                            .buttonStyle(.borderless)

                            Button("保存") {
                                state.saveAPIKey(ui.apiKeyDraft)
                                ui.keyStatus = KeychainStore.get("openAIKey") == nil ? nil : "已保存到钥匙串"
                            }
                            .buttonStyle(.bordered)

                            Button("测试") {
                                state.testTranslation()
                            }
                            .buttonStyle(.bordered)
                        }

                        Text("Key 保存在 macOS 钥匙串中，不会写入配置文件。界面使用 OpenAI 兼容的 /chat/completions 协议。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        if let keyStatus = ui.keyStatus {
                            Text(keyStatus)
                                .font(.system(size: 11))
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Local model

    private var localTranslationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(localStateColor)
                    .frame(width: 8, height: 8)
                Text(local.statusText)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                if local.state.isReady {
                    Button("停止服务") {
                        local.stop()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                } else if local.state.isPreparing {
                    Button("取消") {
                        local.cancelPreparation()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                } else {
                    Button("准备模型") {
                        Task { try? await local.prepare() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if case .failed(let message) = local.state {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if case .downloading(let value) = local.state {
                ProgressView(value: value)
                    .progressViewStyle(.linear)
                Text("已下载 \(Int(value * 100))% · 约 1.1 GB")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            } else if case .loading = local.state {
                ProgressView()
                    .controlSize(.small)
            }

            Text("Hy-MT3 1.8B StreamRevise（Q4_K_M）· 完全离线。首次使用需要下载约 1.1 GB 模型；之后启动只需加载几秒。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button("打开模型目录") {
                    local.openModelDirectory()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))

                if !local.state.isPreparing {
                    Button("重新准备") {
                        Task { try? await local.prepare() }
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                }
            }

            Divider()
                .padding(.vertical, 2)

            sevenBPolishSection

        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.primary.opacity(0.035))
        )
    }

    private var sevenBPolishSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("7B final 润色")
                            .font(.system(size: 12, weight: .semibold))
                        Text("可选")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.cyan)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.cyan.opacity(0.12)))
                    }
                    Text("整句结束后用 7B 基础模型重新精翻，并替换 1.8B 草稿。质量更好，但更慢、更占内存。")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: $state.settings.use7BFinalPolish)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            if state.settings.use7BFinalPolish {
                HStack(spacing: 8) {
                    Circle()
                        .fill(polishStateColor)
                        .frame(width: 7, height: 7)
                    Text(polish.statusText)
                        .font(.system(size: 11, weight: .medium))
                    Spacer()

                    if polish.state.isReady {
                        Button("停止 7B") {
                            polish.stop()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 10))
                    } else if polish.state.isPreparing {
                        Button("取消") {
                            polish.cancelPreparation()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 10))
                    } else {
                        Button("准备 7B") {
                            Task { try? await polish.prepare() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if case .downloading(let value) = polish.state {
                    ProgressView(value: value)
                        .progressViewStyle(.linear)
                    Text("已下载 \(Int(value * 100))% · 约 5.2 GB")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else if case .loading = polish.state {
                    ProgressView()
                        .controlSize(.small)
                }

                if case .failed(let message) = polish.state {
                    Text(message)
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 12) {
                    Button("打开模型目录") {
                        polish.openModelDirectory()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))

                    Text("约 5.2 GB 下载 · 与 1.8B 同时运行约占 8 GB 内存；16 GB 机器建议关闭其他大型应用。")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var polishStateColor: Color {
        switch polish.state {
        case .ready: return .cyan
        case .failed: return .red
        case .downloading, .loading: return .orange
        case .idle: return .secondary
        }
    }

    private var localStateColor: Color {
        switch local.state {
        case .ready: return .green
        case .failed: return .red
        case .downloading, .loading: return .orange
        case .idle: return .secondary
        }
    }

    // MARK: - Overlay

    private var overlayCard: some View {
        card(title: "悬浮字幕", icon: "rectangle.on.rectangle") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(
                    "显示悬浮字幕",
                    isOn: Binding(
                        get: { state.isOverlayVisible },
                        set: { $0 ? state.showOverlay() : state.hideOverlay() }
                    )
                )
                .toggleStyle(.switch)

                HStack(spacing: 16) {
                    sliderRow(
                        title: "字号",
                        value: $state.settings.fontSize,
                        range: 18...48,
                        suffix: "\(Int(state.settings.fontSize)) pt"
                    )
                    sliderRow(
                        title: "背景",
                        value: $state.settings.backgroundOpacity,
                        range: 0.2...0.95,
                        suffix: "\(Int(state.settings.backgroundOpacity * 100))%"
                    )
                }

                HStack(spacing: 16) {
                    HStack(spacing: 8) {
                        Text("行数")
                        Picker("", selection: $state.settings.maxRows) {
                            ForEach(1...5, id: \.self) { count in
                                Text("\(count) 行").tag(count)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 90)
                    }

                    HStack(spacing: 8) {
                        Text("宽度")
                        Slider(value: $state.settings.overlayWidth, in: 600...1400, step: 20)
                            .frame(width: 160)
                        Text("\(Int(state.settings.overlayWidth))")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }

                HStack(spacing: 16) {
                    Toggle("鼠标穿透（不可拖动）", isOn: $state.settings.clickThrough)
                    Spacer()
                    Button("重置位置") {
                        state.resetOverlayPosition()
                    }
                    .buttonStyle(.borderless)
                }

                Text("拖动悬浮窗顶部的手柄移动位置；鼠标穿透适合全屏观看，开启后无法拖动，可从菜单栏关闭穿透。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        suffix: String
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Slider(value: value, in: range)
            Text(suffix)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .font(.system(size: 10))
            Text("语音识别在本机完成；只有翻译文本会发送给你选择的翻译服务。")
            Spacer()
            Link(
                "灵感来自 realtime-subtitle",
                destination: URL(string: "https://github.com/febilly/realtime-subtitle")!
            )
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.top, 4)
    }

    // MARK: - Card

    private func card<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.72))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                )
        )
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let actionTitle: String
    let action: () -> Void
    let settingsAction: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(granted ? .green : .secondary)
                .font(.system(size: 16))

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if granted {
                Text("已授权")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("系统设置", action: settingsAction)
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
            }
        }
    }
}


private final class ContentUIState: ObservableObject {
    @Published var apiKeyDraft = ""
    @Published var showAPIKey = false
    @Published var keyStatus: String?
}
