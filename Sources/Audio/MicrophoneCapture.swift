import Foundation
import AVFoundation

final class MicrophoneCapture {
    var onSamples: (([Float]) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onError: ((Error) -> Void)?

    private let engine = AVAudioEngine()
    private let converter = PCMConverter()
    private var running = false
    private var lastLevelTime: CFAbsoluteTime = 0

    func start() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw CaptureError.microphoneUnavailable
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw CaptureError.microphoneUnavailable
        }

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            let samples = self.converter.convert(buffer)
            guard !samples.isEmpty else { return }
            self.onSamples?(samples)

            let now = CFAbsoluteTimeGetCurrent()
            if now - self.lastLevelTime > 0.05 {
                self.lastLevelTime = now
                self.onLevel?(AudioMath.normalizedLevel(samples))
            }
        }

        engine.prepare()
        try engine.start()
        running = true
    }

    func stop() {
        guard running else { return }
        running = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}
