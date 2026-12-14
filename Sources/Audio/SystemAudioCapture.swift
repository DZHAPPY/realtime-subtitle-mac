import Foundation
import ScreenCaptureKit
import AVFoundation
import CoreMedia
import CoreGraphics

/// Captures the audio of the whole system through ScreenCaptureKit.
///
/// ScreenCaptureKit is the only supported way to capture other apps' audio on
/// modern macOS without installing a virtual audio device. It requires the
/// Screen Recording TCC permission, which is why the app has an explicit
/// permission onboarding step.
final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    var onSamples: (([Float]) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onError: ((Error) -> Void)?

    private var stream: SCStream?
    private let audioQueue = DispatchQueue(label: "RealtimeSubtitle.system-audio", qos: .userInitiated)
    private let converter = PCMConverter()
    private var lastLevelTime: CFAbsoluteTime = 0

    func start() async throws {
        guard CGPreflightScreenCaptureAccess() else {
            throw CaptureError.screenPermission
        }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else {
            throw CaptureError.noDisplay
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.sampleRate = 16_000
        config.channelCount = 1
        config.excludesCurrentProcessAudio = true
        config.showsCursor = false
        config.width = 64
        config.height = 64
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() {
        guard let stream else { return }
        self.stream = nil
        stream.stopCapture { error in
            if let error {
                NSLog("System audio stop error: \(error)")
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription),
              let format = AVAudioFormat(streamDescription: streamDescription) else {
            return
        }

        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)) else {
            return
        }
        pcm.frameLength = AVAudioFrameCount(frameCount)

        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(frameCount),
            into: pcm.mutableAudioBufferList
        )
        guard status == noErr else { return }

        let samples = converter.convert(pcm)
        guard !samples.isEmpty else { return }
        onSamples?(samples)
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastLevelTime > 0.05 {
            lastLevelTime = now
            onLevel?(AudioMath.normalizedLevel(samples))
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onError?(error)
    }
}

enum CaptureError: LocalizedError {
    case screenPermission
    case noDisplay
    case microphoneUnavailable

    var errorDescription: String? {
        switch self {
        case .screenPermission:
            return "没有屏幕录制权限。请在系统设置 → 隐私与安全性 → 屏幕录制中允许本应用，然后重新打开应用。"
        case .noDisplay:
            return "没有找到可捕获的显示器。"
        case .microphoneUnavailable:
            return "麦克风不可用，请检查输入设备。"
        }
    }
}

enum AudioMath {
    static func normalizedLevel(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples {
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(samples.count))
        let db = 20 * log10(max(rms, 1e-6))
        return max(0, min(1, (db + 55) / 55))
    }
}
