import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import Network
import ReplayKit

/// Manages BOTH:
/// 1. Full-device iOS System Screen Broadcast via `OBSBroadcastExtension` over loopback TCP (127.0.0.1:19835)
/// 2. Fallback In-App `RPScreenRecorder` capture
/// Also maintains a silent background audio keepalive while broadcasting so iOS does not suspend OBS in the background.
final class ScreenCaptureManager {
    private let recorder = RPScreenRecorder.shared()
    private let serverQueue = DispatchQueue(label: "com.obsstudio.ios.screen.server", qos: .userInteractive)

    private var listener: NWListener?
    private var activeConnection: NWConnection?
    private var receiveBuffer = Data()
    private let listenPort: UInt16 = 19835

    private var keepAliveEngine: AVAudioEngine?
    private var keepAliveNode: AVAudioSourceNode?

    private(set) var isSystemBroadcastActive = false
    private(set) var isInAppCapturing = false

    var isCapturing: Bool {
        isSystemBroadcastActive || isInAppCapturing
    }

    var onScreenImage: ((CIImage) -> Void)?
    var onAppAudioLevel: ((Float, Float) -> Void)?
    var onStatusChange: ((Bool, String) -> Void)?

    // MARK: - Loopback Receiver for Full-Device ReplayKit Broadcast Extension

    func startBroadcastReceiver() {
        serverQueue.async { [weak self] in
            guard let self = self, self.listener == nil else { return }
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            guard let port = NWEndpoint.Port(rawValue: self.listenPort),
                  let newListener = try? NWListener(using: params, on: port) else {
                self.onStatusChange?(false, "Screen broadcast listener failed to bind port \(self.listenPort)")
                return
            }

            newListener.newConnectionHandler = { [weak self] conn in
                self?.acceptBroadcastConnection(conn)
            }

            newListener.stateUpdateHandler = { [weak self] state in
                if case .failed = state {
                    self?.listener?.cancel()
                    self?.listener = nil
                    self?.serverQueue.asyncAfter(deadline: .now() + 1.0) {
                        self?.startBroadcastReceiver()
                    }
                }
            }

            newListener.start(queue: self.serverQueue)
            self.listener = newListener
        }
    }

    func enableBackgroundKeepAlive() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.keepAliveEngine == nil else { return }
            let engine = AVAudioEngine()
            let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
            let sourceNode = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                for buffer in abl {
                    if let mData = buffer.mData {
                        memset(mData, 0, Int(buffer.mDataByteSize))
                    }
                }
                return noErr
            }
            engine.attach(sourceNode)
            engine.connect(sourceNode, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.0
            do {
                try engine.start()
                self.keepAliveEngine = engine
                self.keepAliveNode = sourceNode
            } catch {
                // Non-fatal; audio session from CameraCaptureManager may already keep app active
            }
        }
    }

    func disableBackgroundKeepAlive() {
        DispatchQueue.main.async { [weak self] in
            self?.keepAliveEngine?.stop()
            self?.keepAliveEngine = nil
            self?.keepAliveNode = nil
        }
    }

    private func acceptBroadcastConnection(_ conn: NWConnection) {
        activeConnection?.cancel()
        activeConnection = conn
        receiveBuffer.removeAll(keepingCapacity: true)

        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.isSystemBroadcastActive = true
                self.enableBackgroundKeepAlive()
                self.onStatusChange?(true, "System Screen Broadcast active (Full iPhone Screen)")
                self.receiveLoop(conn)
            case .failed, .cancelled:
                if self.activeConnection === conn {
                    self.activeConnection = nil
                    self.isSystemBroadcastActive = false
                    self.disableBackgroundKeepAlive()
                    self.onStatusChange?(self.isInAppCapturing, "System Screen Broadcast ended")
                }
            default:
                break
            }
        }
        conn.start(queue: serverQueue)
    }

    private func receiveLoop(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 262144) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                self.receiveBuffer.append(data)
                self.parseFrames()
            }
            if isComplete || error != nil {
                if self.activeConnection === conn {
                    self.activeConnection = nil
                    self.isSystemBroadcastActive = false
                    self.disableBackgroundKeepAlive()
                    self.onStatusChange?(self.isInAppCapturing, "System Screen Broadcast finished")
                }
                return
            }
            if self.activeConnection === conn {
                self.receiveLoop(conn)
            }
        }
    }

    private func parseFrames() {
        while receiveBuffer.count >= 5 {
            let type = receiveBuffer[receiveBuffer.startIndex]
            let b1 = UInt32(receiveBuffer[receiveBuffer.startIndex + 1]) << 24
            let b2 = UInt32(receiveBuffer[receiveBuffer.startIndex + 2]) << 16
            let b3 = UInt32(receiveBuffer[receiveBuffer.startIndex + 3]) << 8
            let b4 = UInt32(receiveBuffer[receiveBuffer.startIndex + 4])
            let payloadLen = Int(b1 | b2 | b3 | b4)

            if payloadLen < 0 || payloadLen > 8_000_000 {
                // Resync safety guard
                receiveBuffer.removeAll(keepingCapacity: true)
                return
            }

            let totalLen = 5 + payloadLen
            guard receiveBuffer.count >= totalLen else { return }

            let payload = receiveBuffer.subdata(in: (receiveBuffer.startIndex + 5)..<(receiveBuffer.startIndex + totalLen))
            receiveBuffer.removeFirst(totalLen)

            switch type {
            case 0x01: // JPEG Video Frame
                if let ciImage = CIImage(data: payload) {
                    if !isSystemBroadcastActive {
                        isSystemBroadcastActive = true
                        onStatusChange?(true, "System Screen Broadcast active (Full iPhone Screen)")
                    }
                    onScreenImage?(ciImage)
                }
            case 0x02: // App Audio RMS dB (4-byte Float)
                if payload.count >= MemoryLayout<Float>.size {
                    let db: Float = payload.withUnsafeBytes { $0.load(as: Float.self) }
                    onAppAudioLevel?(db, db)
                }
            case 0x04: // Broadcast started/resumed
                isSystemBroadcastActive = true
                onStatusChange?(true, "System Screen Broadcast active")
            case 0x05: // Broadcast finished
                isSystemBroadcastActive = false
                disableBackgroundKeepAlive()
                onStatusChange?(isInAppCapturing, "System Screen Broadcast stopped")
            default:
                break
            }
        }
    }

    // MARK: - Fallback In-App ReplayKit Capture

    func startInAppCapture() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.isInAppCapturing else { return }
            guard self.recorder.isAvailable else {
                self.onStatusChange?(self.isCapturing, "ReplayKit screen capture is unavailable on this device")
                return
            }

            self.recorder.isMicrophoneEnabled = false
            self.recorder.startCapture { [weak self] sampleBuffer, sampleType, error in
                guard let self = self else { return }
                if let error = error {
                    self.isInAppCapturing = false
                    self.onStatusChange?(self.isCapturing, "In-app screen capture error: \(error.localizedDescription)")
                    return
                }
                switch sampleType {
                case .video:
                    if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                        var ci = CIImage(cvPixelBuffer: pixelBuffer)
                        if let orientNum = CMGetAttachment(
                            sampleBuffer,
                            key: RPVideoSampleOrientationKey as CFString,
                            attachmentModeOut: nil
                        ) as? NSNumber,
                           let cgOrient = CGImagePropertyOrientation(rawValue: orientNum.uint32Value),
                           cgOrient != .up {
                            ci = ci.oriented(cgOrient)
                        }
                        self.onScreenImage?(ci)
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
                    self.isInAppCapturing = false
                    self.onStatusChange?(self.isCapturing, "In-app screen capture declined: \(error.localizedDescription)")
                } else {
                    self.isInAppCapturing = true
                    self.onStatusChange?(true, "In-app ReplayKit capture active")
                }
            }
        }
    }

    func stopInAppCapture() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isInAppCapturing else { return }
            self.recorder.stopCapture { [weak self] error in
                guard let self = self else { return }
                self.isInAppCapturing = false
                if let error = error {
                    self.onStatusChange?(self.isCapturing, "Stop screen capture warning: \(error.localizedDescription)")
                } else {
                    self.onStatusChange?(self.isCapturing, "In-app screen capture stopped")
                }
            }
        }
    }
}
