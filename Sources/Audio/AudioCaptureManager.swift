import Foundation
import AppKit
import AVFoundation

@MainActor
final class AudioCaptureManager {
    var onSamples: (([Float]) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onError: ((Error) -> Void)?

    private var systemCapture: SystemAudioCapture?
    private var microphoneCapture: MicrophoneCapture?
    private(set) var isRunning = false

    func start(source: AudioSource) async throws {
        stop()

        switch source {
        case .system:
            let capture = SystemAudioCapture()
            capture.onSamples = { [weak self] samples in self?.onSamples?(samples) }
            capture.onLevel = { [weak self] level in self?.onLevel?(level) }
            capture.onError = { [weak self] error in self?.onError?(error) }
            try await capture.start()
            systemCapture = capture

        case .microphone:
            if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
                let granted = await Permissions.requestMicrophone()
                guard granted else { throw CaptureError.microphoneUnavailable }
            }
            let capture = MicrophoneCapture()
            capture.onSamples = { [weak self] samples in self?.onSamples?(samples) }
            capture.onLevel = { [weak self] level in self?.onLevel?(level) }
            capture.onError = { [weak self] error in self?.onError?(error) }
            try capture.start()
            microphoneCapture = capture
        }

        isRunning = true
    }

    func stop() {
        systemCapture?.stop()
        systemCapture = nil
        microphoneCapture?.stop()
        microphoneCapture = nil
        isRunning = false
    }
}
