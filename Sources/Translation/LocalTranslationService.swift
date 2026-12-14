import Foundation
import Combine
import Darwin
import AppKit

enum LocalTranslationState: Equatable {
    case idle
    case downloading(Double)
    case loading
    case ready
    case failed(String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    var isPreparing: Bool {
        switch self {
        case .downloading, .loading: return true
        default: return false
        }
    }
}

/// On-device translation through a bundled llama.cpp server and the
/// Hy-MT3-1.8B-StreamRevise GGUF model. The model is downloaded once into
/// Application Support; the runtime is shipped inside the app bundle.
@MainActor
final class LocalTranslationService: ObservableObject {
    static let shared = LocalTranslationService()

    static let modelFilename = "Hy-MT3-1.8B-StreamRevise-Q4_K_M.gguf"
    static let modelByteCount: Int64 = 1_133_080_672
    static let modelURLs = [
        "https://huggingface.co/febilly/Hy-MT3-1.8B-StreamRevise-GGUF/resolve/main/\(modelFilename)",
        "https://hf-mirror.com/febilly/Hy-MT3-1.8B-StreamRevise-GGUF/resolve/main/\(modelFilename)"
    ]

    @Published private(set) var state: LocalTranslationState = .idle
    @Published private(set) var statusText = "本地翻译尚未准备"
    @Published private(set) var progress: Double = 0

    private var process: Process?
    private var serverPort: Int?
    private var prepareTask: Task<Void, Error>?
    private var downloader: LocalModelDownloader?
    private var serverLogHandle: FileHandle?
    private var stopping = false

    private init() {}

    var modelURL: URL {
        if let override = ProcessInfo.processInfo.environment["RTS_LLAMA_MODEL"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("RealtimeSubtitleMac", isDirectory: true)
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent(Self.modelFilename)
    }

    var runtimeDirectory: URL? {
        if let override = ProcessInfo.processInfo.environment["RTS_LLAMA_RUNTIME"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return Bundle.main.resourceURL?.appendingPathComponent("llama", isDirectory: true)
    }

    var modelDirectory: URL {
        modelURL.deletingLastPathComponent()
    }

    func prepare() async throws {
        if state.isReady, process?.isRunning == true {
            return
        }
        if let prepareTask {
            try await prepareTask.value
            return
        }

        let task = Task { try await self.doPrepare() }
        prepareTask = task
        defer { prepareTask = nil }
        do {
            try await task.value
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            state = .failed(error.localizedDescription)
            statusText = "本地翻译准备失败"
            throw error
        }
    }

    func cancelPreparation() {
        prepareTask?.cancel()
        downloader?.cancel()
        prepareTask = nil
        if !state.isReady {
            state = .idle
            statusText = "已取消本地模型准备"
        }
    }

    func stop() {
        stopping = true
        prepareTask?.cancel()
        prepareTask = nil
        downloader?.cancel()
        downloader = nil
        process?.terminate()
        process = nil
        serverPort = nil
        serverLogHandle?.closeFile()
        serverLogHandle = nil
        state = .idle
        statusText = "本地翻译服务已停止"
        progress = 0
    }

    func openModelDirectory() {
        let dir = modelDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    // MARK: - Prepare


    private func doPrepare() async throws {
        state = .loading
        statusText = "检查本地翻译模型…"
        progress = 0

        if !modelIsValid() {
            try await downloadModel()
        }

        try await startServer()
        state = .ready
        progress = 1
        statusText = "本地翻译已就绪"
    }

    private func modelIsValid() -> Bool {
        let path = modelURL.path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber,
              size.int64Value == Self.modelByteCount else {
            return false
        }
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        let magic = try? handle.read(upToCount: 4)
        return magic == Data("GGUF".utf8)
    }

    private func downloadModel() async throws {
        state = .downloading(0)
        statusText = "正在下载本地翻译模型（约 1.1 GB）…"
        progress = 0

        do {
            try FileManager.default.createDirectory(at: modelDirectory, withIntermediateDirectories: true)
        } catch {
            throw LocalTranslationError.downloadFailed(error.localizedDescription)
        }

        let partURL = modelURL.appendingPathExtension("part")
        var lastError: Error?

        for urlString in Self.modelURLs {
            guard let url = URL(string: urlString) else { continue }
            do {
                let downloader = LocalModelDownloader()
                self.downloader = downloader
                try await downloader.download(
                    from: url,
                    to: partURL,
                    expectedBytes: Self.modelByteCount
                ) { written, expected in
                    let total = expected > 0 ? expected : Self.modelByteCount
                    let value = min(1, max(0, Double(written) / Double(total)))
                    Task { @MainActor in
                        self.state = .downloading(value)
                        self.progress = value
                        self.statusText = "正在下载本地翻译模型 \(Int(value * 100))%"
                    }
                }
                self.downloader = nil

                guard fileSize(partURL) == Self.modelByteCount, hasGGUFMagic(partURL) else {
                    try? FileManager.default.removeItem(at: partURL)
                    throw LocalTranslationError.downloadFailed("下载的模型文件不完整。")
                }

                if FileManager.default.fileExists(atPath: modelURL.path) {
                    try FileManager.default.removeItem(at: modelURL)
                }
                try FileManager.default.moveItem(at: partURL, to: modelURL)
                return
            } catch {
                self.downloader = nil
                try? FileManager.default.removeItem(at: partURL)
                lastError = error
            }
        }

        let message = lastError?.localizedDescription ?? "未知错误"
        state = .failed(message)
        statusText = "本地翻译模型下载失败"
        throw LocalTranslationError.downloadFailed(message)
    }

    // MARK: - llama.cpp server

    private func startServer() async throws {
        if let process, process.isRunning, let port = serverPort, await isHealthy(port) {
            return
        }
        stopServerProcess()

        guard let runtimeDirectory else {
            throw LocalTranslationError.runtimeMissing
        }
        let binary = runtimeDirectory.appendingPathComponent("llama-server")
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw LocalTranslationError.runtimeMissing
        }
        guard modelIsValid() else {
            throw LocalTranslationError.modelMissing
        }

        let port = findFreePort()
        let logURL = self.logURL
        try FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !FileManager.default.fileExists(atPath: logURL.path) {
            guard FileManager.default.createFile(atPath: logURL.path, contents: nil) else {
                throw LocalTranslationError.serverFailed("无法创建 llama-server 日志文件。")
            }
        }
        guard let logHandle = try? FileHandle(forWritingTo: logURL) else {
            throw LocalTranslationError.serverFailed("无法打开 llama-server 日志文件。")
        }
        try? logHandle.truncate(atOffset: 0)
        serverLogHandle = logHandle

        let process = Process()
        process.executableURL = binary
        process.currentDirectoryURL = runtimeDirectory
        process.arguments = [
            "-m", modelURL.path,
            "-c", "2048",
            "--host", "127.0.0.1",
            "--port", "\(port)",
            "-ngl", "99",
            "--no-webui",
            "--parallel", "1"
        ]
        var environment = ProcessInfo.processInfo.environment
        environment["DYLD_LIBRARY_PATH"] = runtimeDirectory.path
        process.environment = environment
        process.standardOutput = logHandle
        process.standardError = logHandle

        state = .loading
        statusText = "正在加载本地翻译模型…"
        progress = 0.98

        stopping = false
        process.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                guard let self, self.process === finished else { return }
                if self.stopping { return }
                self.process = nil
                self.serverPort = nil
                if self.state.isReady || self.state.isLoading {
                    self.state = .failed("本地翻译服务已退出")
                    self.statusText = "本地翻译服务已退出，请重新准备"
                }
            }
        }

        do {
            try process.run()
        } catch {
            throw LocalTranslationError.serverFailed(error.localizedDescription)
        }

        self.process = process
        self.serverPort = port

        for _ in 0..<240 {
            if Task.isCancelled {
                stopServerProcess()
                throw CancellationError()
            }
            if !process.isRunning {
                let log = tailLog()
                throw LocalTranslationError.serverFailed("llama-server 启动失败。\n\(log)")
            }
            if await isHealthy(port) {
                return
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }

        stopServerProcess()
        throw LocalTranslationError.serverTimeout(tailLog())
    }

    private func stopServerProcess() {
        stopping = true
        process?.terminate()
        process = nil
        serverPort = nil
        serverLogHandle?.closeFile()
        serverLogHandle = nil
    }

    private func isHealthy(_ port: Int) async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1.5
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private func findFreePort() -> Int {
        for port in 18777..<18840 where isPortFree(port) {
            return port
        }
        return Int.random(in: 20000...40000)
    }

    private func isPortFree(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    private func tailLog() -> String {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return "" }
        return String(text.suffix(1600))
    }

    // MARK: - Translation

    func translate(
        text: String,
        targetLocale: String,
        previous: String?,
        isFinal: Bool,
        context: [String]
    ) async throws -> String {
        try await prepare()
        guard let port = serverPort else {
            throw LocalTranslationError.serverFailed("本地翻译服务没有启动。")
        }

        let prompt = Self.renderPrompt(
            text: text,
            targetName: LanguageCatalog.chineseName(for: targetLocale),
            previous: previous,
            isFinal: isFinal,
            history: context
        )

        let body: [String: Any] = [
            "prompt": prompt,
            "n_predict": 192,
            "temperature": 0,
            "top_k": 1,
            "repeat_penalty": 1.0,
            "cache_prompt": true,
            "stream": false,
            "stop": ["<｜hy_place▁holder▁no▁2｜>", "<｜hy_end▁of▁sentence｜>"]
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        guard let url = URL(string: "http://127.0.0.1:\(port)/completion") else {
            throw LocalTranslationError.invalidResponse
        }

        var lastError: Error = LocalTranslationError.invalidResponse
        for attempt in 0..<2 {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 90
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = data

            do {
                let (responseData, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw LocalTranslationError.invalidResponse
                }
                guard (200..<300).contains(http.statusCode) else {
                    throw LocalTranslationError.http(
                        http.statusCode,
                        String(data: responseData, encoding: .utf8) ?? ""
                    )
                }
                guard let object = try JSONSerialization.jsonObject(with: responseData) as? [String: Any],
                      let content = object["content"] as? String else {
                    throw LocalTranslationError.invalidResponse
                }
                let cleaned = Self.cleanOutput(content)
                guard !cleaned.isEmpty else {
                    throw LocalTranslationError.emptyResponse
                }
                return cleaned
            } catch {
                lastError = error
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    continue
                }
            }
        }
        throw lastError
    }

    // MARK: - Prompt

    static func renderPrompt(
        text: String,
        targetName: String,
        previous: String?,
        isFinal: Bool,
        history: [String]
    ) -> String {
        let instruction = "这是实时语音字幕翻译：结合上下文与上一版译文，尽量沿用仍然正确的前缀；进行中可输出半句且不猜后文，本句结束时补全结尾。"

        var background = [instruction]
        let context = history.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .suffix(5)
        if !context.isEmpty {
            background.append("前文上下文：\n" + context.joined(separator: "\n"))
        }
        if let previous, !previous.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            background.append("上一版译文：\n" + previous.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        background.append("状态：" + (isFinal ? "本句结束" : "进行中"))

        let content = "【背景信息】\n"
            + background.joined(separator: "\n\n")
            + "\n\n请结合背景信息将以下文本翻译为\(targetName)，注意只需要输出翻译后的结果，不要额外解释。\n\n"
            + "【待翻译文本】\n\(text)"

        return "<｜hy_begin▁of▁sentence｜><｜hy_User｜>\(content)<｜hy_Assistant｜>"
    }

    static func cleanOutput(_ raw: String) -> String {
        var text = raw
        // Different llama.cpp builds emit end-of-sentence tokens either as
        // the full special token or as a truncated/garbled variant. Truncate
        // at the *earliest* marker; never use a greedy leading `.*` here or
        // the whole translation would be deleted.
        var cut: String.Index?
        for marker in ["<｜", "<|", "｜hy_", "hy_end", "hy_place", "<�|"] {
            if let range = text.range(of: marker),
               cut == nil || range.lowerBound < cut! {
                cut = range.lowerBound
            }
        }
        if let cut {
            text = String(text[..<cut])
        }
        text = text.replacingOccurrences(of: "[<｜|�]+$", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\r", with: "")
        text = text.replacingOccurrences(of: "\n", with: " ")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        for prefix in ["Translation:", "翻译：", "译文：", "【译文】", "【待翻译文本】"] {
            if text.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if text.count >= 2,
           let first = text.first, let last = text.last,
           (first == "\"" && last == "\"") || (first == "“" && last == "”") {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    // MARK: - File helpers

    private func fileSize(_ url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return nil }
        return size.int64Value
    }

    private func hasGGUFMagic(_ url: URL) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: url.path) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 4)) == Data("GGUF".utf8)
    }

    private var logURL: URL {
        modelDirectory.appendingPathComponent("llama-server.log")
    }
}

// MARK: - Downloader

final class LocalModelDownloader: NSObject, URLSessionDownloadDelegate {
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var destination: URL?
    private var expectedBytes: Int64 = 0
    private var onProgress: ((Int64, Int64) -> Void)?
    private var finished = false

    func download(
        from url: URL,
        to destination: URL,
        expectedBytes: Int64,
        onProgress: @escaping (Int64, Int64) -> Void
    ) async throws {
        self.destination = destination
        self.expectedBytes = expectedBytes
        self.onProgress = onProgress
        self.finished = false

        try? FileManager.default.removeItem(at: destination)

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 3600
        configuration.waitsForConnectivity = true

        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        self.session = session
        let task = session.downloadTask(with: url)
        self.task = task

        _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            self.continuation = continuation
            task.resume()
        }
        session.finishTasksAndInvalidate()
        self.session = nil
        self.task = nil
    }

    func cancel() {
        task?.cancel()
        session?.invalidateAndCancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedBytes
        onProgress?(totalBytesWritten, total)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let destination else {
            finish(.failure(LocalTranslationError.downloadFailed("模型下载路径无效。")))
            return
        }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success(destination))
        } catch {
            finish(.failure(LocalTranslationError.downloadFailed(error.localizedDescription)))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(LocalTranslationError.downloadFailed(error.localizedDescription)))
        } else if !finished {
            finish(.failure(LocalTranslationError.downloadFailed("模型下载未完成。")))
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        switch result {
        case .success(let url):
            continuation?.resume(returning: url)
        case .failure(let error):
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }
}

enum LocalTranslationError: LocalizedError {
    case runtimeMissing
    case modelMissing
    case downloadFailed(String)
    case serverFailed(String)
    case serverTimeout(String)
    case invalidResponse
    case emptyResponse
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .runtimeMissing:
            return "应用内没有找到 llama-server 运行时。请重新构建或重新下载应用。"
        case .modelMissing:
            return "本地翻译模型不存在或文件不完整。请重新准备本地模型。"
        case .downloadFailed(let detail):
            return "本地翻译模型下载失败：\(detail)"
        case .serverFailed(let detail):
            return "本地翻译服务启动失败：\(detail)"
        case .serverTimeout(let log):
            return "本地翻译服务启动超时。\n\(log)"
        case .invalidResponse:
            return "本地翻译服务返回了无法解析的内容。"
        case .emptyResponse:
            return "本地翻译服务返回为空。"
        case .http(let code, let body):
            return "本地翻译请求失败（HTTP \(code)）：\(body.prefix(180))"
        }
    }
}
