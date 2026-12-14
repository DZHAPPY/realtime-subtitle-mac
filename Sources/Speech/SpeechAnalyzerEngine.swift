import Foundation
import Speech
import AVFoundation
import CoreMedia

/// Local, on-device streaming recognition using macOS 26's SpeechAnalyzer.
///
/// Unlike SFSpeechRecognizer, SpeechAnalyzer can download its language assets
/// and run entirely on the Mac. It emits volatile partials and finalized
/// phrases through an async result stream, which maps cleanly to our subtitle
/// rows: partials revise the current row, finals commit it.
final class SpeechAnalyzerEngine {
    var onText: ((String, Bool) -> Void)?
    var onError: ((String) -> Void)?
    var onStatus: ((String) -> Void)?

    private let lock = NSLock()
    private let appendQueue = DispatchQueue(label: "RealtimeSubtitle.speech-analyzer", qos: .userInitiated)
    private let inputFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    private var analyzer: SpeechAnalyzer?
    private var transcriber: SpeechTranscriber?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var converter: AudioFormatConverter?
    private var resultTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?
    private var running = false
    private var generation = 0

    func start(locale: Locale) async throws {
        stop()
        running = true
        generation += 1
        let currentGeneration = generation

        guard let matched = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw SpeechAnalyzerError.localeUnsupported(locale.identifier)
        }

        let transcriber = SpeechTranscriber(locale: matched, preset: .progressiveTranscription)
        self.transcriber = transcriber

        onStatus?("检查本地语音模型…")
        let status = await AssetInventory.status(forModules: [transcriber])
        if status != .installed {
            onStatus?("正在下载 \(LanguageCatalog.displayName(matched.identifier)) 语音模型…")
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
        }

        guard running, currentGeneration == generation else { return }

        onStatus?("正在加载语音模型…")
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw SpeechAnalyzerError.noCompatibleFormat
        }
        try await analyzer.prepareToAnalyze(in: analyzerFormat)

        guard running, currentGeneration == generation else { return }

        let converter = AudioFormatConverter(target: analyzerFormat)
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()

        withLock {
            self.analyzer = analyzer
            self.converter = converter
            self.continuation = continuation
        }

        resultTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self else { return }
                    let isCurrent = self.withLock { self.running && currentGeneration == self.generation }
                    guard isCurrent else { return }
                    let text = TextNormalizer.clean(String(result.text.characters))
                    guard !text.isEmpty else { continue }
                    await MainActor.run {
                        self.onText?(text, result.isFinal)
                    }
                }
            } catch {
                guard let self else { return }
                let isCurrent = self.withLock { self.running && currentGeneration == self.generation }
                guard isCurrent else { return }
                await MainActor.run {
                    self.onError?(error.localizedDescription)
                }
            }
        }

        startTask = Task { [weak self] in
            do {
                try await analyzer.start(inputSequence: stream)
            } catch {
                guard let self else { return }
                let isCurrent = self.withLock { self.running && currentGeneration == self.generation }
                guard isCurrent else { return }
                await MainActor.run {
                    self.onError?(error.localizedDescription)
                }
            }
        }

        onStatus?("正在聆听…")
    }

    func append(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        appendQueue.async { [weak self] in
            guard let self else { return }
            let state = self.withLock { (self.running, self.converter, self.continuation) }
            guard state.0, let converter = state.1, let continuation = state.2 else { return }
            guard let input = self.makeBuffer(samples) else { return }
            if let output = converter.convert(input) {
                continuation.yield(AnalyzerInput(buffer: output))
            }
        }
    }

    func stop() {
        let (continuation, analyzer) = withLock { () -> (AsyncStream<AnalyzerInput>.Continuation?, SpeechAnalyzer?) in
            running = false
            generation += 1
            let c = self.continuation
            let a = self.analyzer
            self.continuation = nil
            self.analyzer = nil
            self.converter = nil
            return (c, a)
        }

        continuation?.finish()
        resultTask?.cancel()
        resultTask = nil
        startTask?.cancel()
        startTask = nil
        transcriber = nil

        if let analyzer {
            Task {
                try? await analyzer.finalizeAndFinishThroughEndOfInput()
            }
        }
    }

    private func makeBuffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: inputFormat,
            frameCapacity: AVAudioFrameCount(samples.count)
        ) else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        guard let channel = buffer.floatChannelData?[0] else { return nil }
        samples.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { return }
            channel.update(from: base, count: samples.count)
        }
        return buffer
    }

    @discardableResult
    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

enum SpeechAnalyzerError: LocalizedError {
    case localeUnsupported(String)
    case noCompatibleFormat
    case assetDownloadFailed

    var errorDescription: String? {
        switch self {
        case .localeUnsupported(let id):
            return "系统本地语音模型不支持语言：\(id)"
        case .noCompatibleFormat:
            return "无法为当前语音模型准备音频格式。"
        case .assetDownloadFailed:
            return "语音模型下载失败，请检查网络后重试。"
        }
    }
}
