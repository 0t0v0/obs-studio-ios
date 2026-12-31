import AVFoundation
import CoreVideo
import Foundation
import UIKit

final class CameraCaptureManager: NSObject {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.obsstudio.ios.camera.session", qos: .userInitiated)
    private let outputQueue = DispatchQueue(label: "com.obsstudio.ios.camera.output", qos: .userInteractive)

    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()

    private var isConfigured = false
    private(set) var currentPosition: CameraPositionOption = .back

    var onVideoFrame: ((CVPixelBuffer, CMTime) -> Void)?
    var onAudioSample: ((CMSampleBuffer, Float, Float) -> Void)?
    var onStatusMessage: ((String) -> Void)?

    func requestPermissionsAndStart(position: CameraPositionOption = .back) {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] videoGranted in
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] audioGranted in
                guard let self = self else { return }
                if !videoGranted {
                    self.onStatusMessage?("Camera permission denied — enable in iOS Settings")
                }
                self.sessionQueue.async {
                    self.configureSession(
                        position: position,
                        enableVideo: videoGranted,
                        enableAudio: audioGranted
                    )
                    if !self.session.isRunning {
                        self.session.startRunning()
                    }
                }
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func switchCamera(to position: CameraPositionOption) {
        guard position != currentPosition || videoInput == nil else { return }
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.session.beginConfiguration()
            if let existing = self.videoInput {
                self.session.removeInput(existing)
                self.videoInput = nil
            }
            if let device = self.discoverCamera(for: position),
               let input = try? AVCaptureDeviceInput(device: device),
               self.session.canAddInput(input) {
                self.session.addInput(input)
                self.videoInput = input
                self.currentPosition = position
                self.updateVideoOrientationLocked()
            }
            self.session.commitConfiguration()
        }
    }

    func updateOrientation(isLandscape: Bool, interfaceOrientation: UIInterfaceOrientation) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard let connection = self.videoOutput.connection(with: .video),
                  connection.isVideoOrientationSupported else { return }

            let targetOrientation: AVCaptureVideoOrientation
            switch interfaceOrientation {
            case .landscapeLeft:
                targetOrientation = .landscapeLeft
            case .landscapeRight:
                targetOrientation = .landscapeRight
            case .portraitUpsideDown:
                targetOrientation = .portraitUpsideDown
            default:
                targetOrientation = isLandscape ? .landscapeRight : .portrait
            }
            connection.videoOrientation = targetOrientation
            if connection.isVideoMirroringSupported {
                connection.isVideoMirrored = (self.currentPosition == .front)
            }
        }
    }

    private func configureSession(position: CameraPositionOption, enableVideo: Bool, enableAudio: Bool) {
        guard !isConfigured else { return }

        configureAudioSession()

        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }

        if enableVideo, let device = discoverCamera(for: position),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
            currentPosition = position
        }

        if enableAudio, let mic = AVCaptureDevice.default(for: .audio),
           let input = try? AVCaptureDeviceInput(device: mic),
           session.canAddInput(input) {
            session.addInput(input)
            audioInput = input
        }

        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: outputQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }

        audioOutput.setSampleBufferDelegate(self, queue: outputQueue)
        if session.canAddOutput(audioOutput) {
            session.addOutput(audioOutput)
        }

        updateVideoOrientationLocked()
        session.commitConfiguration()
        isConfigured = true
    }

    private func configureAudioSession() {
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(
                .playAndRecord,
                mode: .videoRecording,
                options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers]
            )
            try audioSession.setPreferredSampleRate(44100)
            try audioSession.setActive(true)
        } catch {
            onStatusMessage?("Audio session warning: \(error.localizedDescription)")
        }
    }

    private func discoverCamera(for position: CameraPositionOption) -> AVCaptureDevice? {
        switch position {
        case .front:
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        case .ultraWide:
            return AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        case .back:
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
    }

    private func updateVideoOrientationLocked() {
        guard let connection = videoOutput.connection(with: .video),
              connection.isVideoOrientationSupported else { return }
        connection.videoOrientation = .landscapeRight
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = (currentPosition == .front)
        }
    }
}

extension CameraCaptureManager: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        if output === videoOutput {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            onVideoFrame?(pixelBuffer, pts)
        } else if output === audioOutput {
            let (leftDB, rightDB) = AudioMeterHelper.measureDecibels(from: sampleBuffer)
            onAudioSample?(sampleBuffer, leftDB, rightDB)
        }
    }
}

/// Computes stereo L/R RMS decibels (-60...0 dBFS) from PCM CMSampleBuffer.
enum AudioMeterHelper {
    static func measureDecibels(from sampleBuffer: CMSampleBuffer) -> (Float, Float) {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return (-60.0, -60.0)
        }
        let asbd = asbdPtr.pointee
        var blockBuffer: CMBlockBuffer?
        var audioBufferList = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 0, mDataByteSize: 0, mData: nil)
        )

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: UInt32(kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment),
            blockBufferOut: &blockBuffer
        )

        guard status == noErr,
              let data = audioBufferList.mBuffers.mData,
              audioBufferList.mBuffers.mDataByteSize > 0 else {
            return (-60.0, -60.0)
        }

        let byteSize = Int(audioBufferList.mBuffers.mDataByteSize)
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let channels = max(1, Int(asbd.mChannelsPerFrame))

        var sumLeft: Double = 0
        var sumRight: Double = 0
        var countPerChannel = 0

        if isFloat {
            let sampleCount = byteSize / MemoryLayout<Float>.size
            let samples = data.bindMemory(to: Float.self, capacity: sampleCount)
            if channels >= 2 {
                let frames = sampleCount / channels
                for i in 0..<frames {
                    let l = Double(samples[i * channels])
                    let r = Double(samples[i * channels + 1])
                    sumLeft += l * l
                    sumRight += r * r
                }
                countPerChannel = max(1, frames)
            } else {
                for i in 0..<sampleCount {
                    let s = Double(samples[i])
                    sumLeft += s * s
                }
                sumRight = sumLeft
                countPerChannel = max(1, sampleCount)
            }
        } else {
            let sampleCount = byteSize / MemoryLayout<Int16>.size
            let samples = data.bindMemory(to: Int16.self, capacity: sampleCount)
            let scale = 1.0 / 32768.0
            if channels >= 2 {
                let frames = sampleCount / channels
                for i in 0..<frames {
                    let l = Double(samples[i * channels]) * scale
                    let r = Double(samples[i * channels + 1]) * scale
                    sumLeft += l * l
                    sumRight += r * r
                }
                countPerChannel = max(1, frames)
            } else {
                for i in 0..<sampleCount {
                    let s = Double(samples[i]) * scale
                    sumLeft += s * s
                }
                sumRight = sumLeft
                countPerChannel = max(1, sampleCount)
            }
        }

        let rmsL = sqrt(sumLeft / Double(countPerChannel))
        let rmsR = sqrt(sumRight / Double(countPerChannel))
        let dbL = rmsL > 1e-6 ? Float(max(-60.0, min(0.0, 20.0 * log10(rmsL)))) : -60.0
        let dbR = rmsR > 1e-6 ? Float(max(-60.0, min(0.0, 20.0 * log10(rmsR)))) : -60.0
        return (dbL, dbR)
    }
}
