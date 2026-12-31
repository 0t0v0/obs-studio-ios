import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import Network
import QuartzCore
import ReplayKit

/// ReplayKit Broadcast Upload Extension capturing full-device iPhone screen & app audio
/// and streaming lightweight frames over loopback TCP (127.0.0.1:19835) to OBS Studio iOS.
final class SampleHandler: RPBroadcastSampleHandler {
    private let sendQueue = DispatchQueue(label: "com.obsstudio.ios.broadcast.send", qos: .userInteractive)
    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    private var connection: NWConnection?
    private var isConnected = false
    private var isSendingVideo = false
    private var lastFrameTimestamp: CFTimeInterval = 0
    private var isStopped = false

    private let minFrameInterval: CFTimeInterval = 1.0 / 24.0
    private let targetPort: UInt16 = 19835

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        isStopped = false
        connectToHostApp()
    }

    override func broadcastPaused() {
        sendControlPacket(type: 0x03) // Paused
    }

    override func broadcastResumed() {
        sendControlPacket(type: 0x04) // Resumed
    }

    override func broadcastFinished() {
        isStopped = true
        sendControlPacket(type: 0x05) // Finished
        sendQueue.async { [weak self] in
            self?.connection?.cancel()
            self?.connection = nil
            self?.isConnected = false
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard !isStopped else { return }

        switch sampleBufferType {
        case .video:
            handleVideoSample(sampleBuffer)
        case .audioApp:
            handleAudioSample(sampleBuffer)
        case .audioMic:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Loopback TCP Connection

    private func connectToHostApp() {
        sendQueue.async { [weak self] in
            guard let self = self, !self.isStopped else { return }
            self.connection?.cancel()

            let params = NWParameters.tcp
            params.prohibitedInterfaceTypes = []
            let conn = NWConnection(
                host: NWEndpoint.Host("127.0.0.1"),
                port: NWEndpoint.Port(rawValue: self.targetPort)!,
                using: params
            )
            self.connection = conn

            conn.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    self.isConnected = true
                    self.sendControlPacket(type: 0x04)
                case .failed, .waiting:
                    self.isConnected = false
                    if !self.isStopped {
                        self.sendQueue.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                            self?.connectToHostApp()
                        }
                    }
                case .cancelled:
                    self.isConnected = false
                default:
                    break
                }
            }
            conn.start(queue: self.sendQueue)
        }
    }

    // MARK: - Low-Memory Video Frame Encoding (< 20 MB RAM)

    private func handleVideoSample(_ sampleBuffer: CMSampleBuffer) {
        let now = CACurrentMediaTime()
        guard now - lastFrameTimestamp >= minFrameInterval else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Read ReplayKit orientation attachment so landscape games render upright
        var orientation: CGImagePropertyOrientation = .up
        if let orientationAttachment = CMGetAttachment(
            sampleBuffer,
            key: RPVideoSampleOrientationKey as CFString,
            attachmentModeOut: nil
        ) as? NSNumber,
           let cgOrientation = CGImagePropertyOrientation(rawValue: orientationAttachment.uint32Value) {
            orientation = cgOrientation
        }

        lastFrameTimestamp = now

        sendQueue.async { [weak self] in
            guard let self = self, self.isConnected, !self.isSendingVideo else { return }
            self.isSendingVideo = true

            var jpegData: Data?
            autoreleasepool {
                var image = CIImage(cvPixelBuffer: pixelBuffer)
                if orientation != .up {
                    image = image.oriented(orientation)
                }

                let extent = image.extent
                let maxDim = max(extent.width, extent.height)
                if maxDim > 960.0 {
                    let scale = 960.0 / maxDim
                    image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                }

                jpegData = self.ciContext.jpegRepresentation(
                    of: image,
                    colorSpace: self.colorSpace,
                    options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.62]
                )
            }

            guard let payload = jpegData, !payload.isEmpty else {
                self.isSendingVideo = false
                return
            }

            self.sendFramedPacket(type: 0x01, payload: payload) { [weak self] in
                self?.isSendingVideo = false
            }
        }
    }

    // MARK: - App Audio Level Packet

    private func handleAudioSample(_ sampleBuffer: CMSampleBuffer) {
        let db = Self.measureRMSdB(from: sampleBuffer)
        sendQueue.async { [weak self] in
            guard let self = self, self.isConnected else { return }
            var value = db
            let payload = Data(bytes: &value, count: MemoryLayout<Float>.size)
            self.sendFramedPacket(type: 0x02, payload: payload, completion: nil)
        }
    }

    // MARK: - Packet Framing ([1 byte type][4 bytes UInt32BE length][payload])

    private func sendControlPacket(type: UInt8) {
        sendQueue.async { [weak self] in
            guard let self = self, self.isConnected else { return }
            self.sendFramedPacket(type: type, payload: Data(), completion: nil)
        }
    }

    private func sendFramedPacket(type: UInt8, payload: Data, completion: (() -> Void)?) {
        guard let conn = connection, isConnected else {
            completion?()
            return
        }
        var packet = Data(capacity: 5 + payload.count)
        packet.append(type)
        var lenBE = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &lenBE) { packet.append(contentsOf: $0) }
        if !payload.isEmpty {
            packet.append(payload)
        }

        conn.send(content: packet, completion: .contentProcessed { _ in
            completion?()
        })
    }

    private static func measureRMSdB(from sampleBuffer: CMSampleBuffer) -> Float {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return -60.0
        }
        let asbd = asbdPtr.pointee
        var blockBuffer: CMBlockBuffer?
        var abl = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 0, mDataByteSize: 0, mData: nil)
        )
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &abl,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr, let data = abl.mBuffers.mData, abl.mBuffers.mDataByteSize > 0 else {
            return -60.0
        }
        let bytes = Int(abl.mBuffers.mDataByteSize)
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        var sumSq: Double = 0
        var count = 0

        if isFloat {
            let n = bytes / MemoryLayout<Float>.size
            let ptr = data.bindMemory(to: Float.self, capacity: n)
            let step = max(1, n / 256)
            var i = 0
            while i < n {
                let s = Double(ptr[i])
                sumSq += s * s
                count += 1
                i += step
            }
        } else {
            let n = bytes / MemoryLayout<Int16>.size
            let ptr = data.bindMemory(to: Int16.self, capacity: n)
            let step = max(1, n / 256)
            var i = 0
            while i < n {
                let s = Double(ptr[i]) / 32768.0
                sumSq += s * s
                count += 1
                i += step
            }
        }

        guard count > 0 else { return -60.0 }
        let rms = sqrt(sumSq / Double(count))
        return rms > 1e-6 ? Float(max(-60.0, min(0.0, 20.0 * log10(rms)))) : -60.0
    }
}
