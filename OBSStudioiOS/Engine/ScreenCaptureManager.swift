import CoreMedia
import CoreVideo
import Foundation
import ReplayKit

final class ScreenCaptureManager {
    private let recorder = RPScreenRecorder.shared()
    private(set) var isCapturing = false

    var onScreenFrame: ((CVPixelBuffer, CMTime) -> Void)?
    var onAppAudioLevel: ((Float, Float) -> Void)?
    var onStatusChange: ((Bool, String) -> Void)?

    func startCapture() {
        guard !isCapturing else { return }
        guard recorder.isAvailable else {
            onStatusChange?(false, "ReplayKit screen capture is unavailable on this device")
            return
        }

        recorder.isMicrophoneEnabled = false
        recorder.startCapture { [weak self] sampleBuffer, sampleType, error in
            guard let self = self else { return }
            if let error = error {
                self.isCapturing = false
                self.onStatusChange?(false, "Screen capture error: \(error.localizedDescription)")
                return
            }

            switch sampleType {
            case .video:
                if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                    let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                    self.onScreenFrame?(pixelBuffer, pts)
                }
            case .audioApp:
                let (l, r) = AudioMeterHelper.measureDecibels(from: sampleBuffer)
                self.onAppAudioLevel?(l, r)
            case .audioMic:
                break
            @unknown default:
                break
            }
        } completionHandler: { [weak self] error in
            guard let self = self else { return }
            if let error = error {
                self.isCapturing = false
                self.onStatusChange?(false, "Screen capture declined: \(error.localizedDescription)")
            } else {
                self.isCapturing = true
                self.onStatusChange?(true, "ReplayKit Screen Capture active")
            }
        }
    }

    func stopCapture() {
        guard isCapturing else { return }
        recorder.stopCapture { [weak self] error in
            guard let self = self else { return }
            self.isCapturing = false
            if let error = error {
                self.onStatusChange?(false, "Screen capture stop warning: \(error.localizedDescription)")
            } else {
                self.onStatusChange?(false, "Screen capture stopped")
            }
        }
    }
}
