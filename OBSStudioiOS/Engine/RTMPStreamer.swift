import AudioToolbox
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import Network
import VideoToolbox

/// Pure-Swift RTMP / RTMPS 1.0 Publisher using Apple Network, VideoToolbox (H.264), and AudioToolbox (AAC).
final class RTMPStreamer {
    enum State {
        case disconnected
        case connecting
        case handshaking
        case publishing
        case failed(String)
    }

    private let queue = DispatchQueue(label: "com.obsstudio.ios.rtmp", qos: .userInitiated)
    private var connection: NWConnection?
    private var compressionSession: VTCompressionSession?

    private var audioConverter: AVAudioConverter?
    private var aacOutputFormat: AVAudioFormat?
    private var sentAudioHeader = false
    private var sentVideoHeader = false

    private var state: State = .disconnected
    private var receiveBuffer = Data()
    private var handshakeStep = 0

    private var appName: String = "live"
    private var tcURL: String = ""
    private var streamKey: String = ""
    private var videoWidth: Int = 1280
    private var videoHeight: Int = 720
    private var videoFPS: Int = 30
    private var videoBitrateKbps: Int = 4500
    private var audioBitrateKbps: Int = 160
    private var keyframeIntervalSec: Int = 2

    private var startTimestampMs: UInt32?
    private var bytesSentInWindow: Int = 0
    private var lastBitrateSampleTime = Date()
    private var droppedFrameCount: Int = 0
    private var totalFrameCount: Int = 0
    private var pendingWrites: Int = 0

    private let outboundChunkSize = 4096

    var onStateChange: ((StreamConnectionHealth, String) -> Void)?
    var onTelemetry: ((Double, Int, Int) -> Void)? // kbps, totalFrames, droppedFrames

    func start(settings: OBSSettings) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.stopLocked(notify: false)

            let trimmedURL = settings.streamServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedKey = settings.streamKey.trimmingCharacters(in: .whitespacesAndNewlines)

            guard !trimmedURL.isEmpty else {
                self.notifyState(.poor, "Stream Server URL is empty — configure in Settings > Stream")
                return
            }
            guard let parsed = Self.parseRTMPURL(trimmedURL) else {
                self.notifyState(.poor, "Invalid RTMP URL (expected rtmp:// or rtmps://)")
                return
            }

            self.appName = parsed.app
            self.tcURL = trimmedURL
            self.streamKey = trimmedKey.isEmpty ? "live" : trimmedKey
            self.videoWidth = settings.baseResolution.width
            self.videoHeight = settings.baseResolution.height
            self.videoFPS = settings.targetFPS
            self.videoBitrateKbps = settings.videoBitrateKbps
            self.audioBitrateKbps = settings.audioBitrateKbps
            self.keyframeIntervalSec = settings.keyframeIntervalSec

            self.receiveBuffer.removeAll()
            self.handshakeStep = 0
            self.sentVideoHeader = false
            self.sentAudioHeader = false
            self.startTimestampMs = nil
            self.bytesSentInWindow = 0
            self.droppedFrameCount = 0
            self.totalFrameCount = 0
            self.pendingWrites = 0
            self.lastBitrateSampleTime = Date()

            self.state = .connecting
            self.notifyState(.connecting, "Connecting to \(parsed.host):\(parsed.port)...")

            let host = NWEndpoint.Host(parsed.host)
            guard let port = NWEndpoint.Port(rawValue: parsed.port) else {
                self.notifyState(.poor, "Invalid RTMP port \(parsed.port)")
                return
            }

            let params: NWParameters = parsed.useTLS ? .tls : .tcp
            let conn = NWConnection(host: host, port: port, using: params)
            self.connection = conn

            conn.stateUpdateHandler = { [weak self] newState in
                guard let self = self else { return }
                switch newState {
                case .ready:
                    self.state = .handshaking
                    self.notifyState(.connecting, "RTMP connected, performing handshake...")
                    self.beginHandshake()
                case .failed(let error):
                    self.state = .failed(error.localizedDescription)
                    self.notifyState(.poor, "RTMP connection failed: \(error.localizedDescription)")
                case .waiting(let error):
                    self.notifyState(.fair, "RTMP waiting: \(error.localizedDescription)")
                case .cancelled:
                    break
                default:
                    break
                }
            }

            conn.start(queue: self.queue)
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopLocked(notify: true)
        }
    }

    func pushVideoFrame(_ pixelBuffer: CVPixelBuffer, presentationTime: CMTime) {
        queue.async { [weak self] in
            guard let self = self else { return }
            guard case .publishing = self.state, let vtSession = self.compressionSession else { return }

            // Backpressure guard: drop frame if network queue backs up
            if self.pendingWrites > 24 {
                self.droppedFrameCount += 1
                return
            }

            let duration = CMTime(value: 1, timescale: CMTimeScale(max(1, self.videoFPS)))
            var flags = VTEncodeInfoFlags()
            VTCompressionSessionEncodeFrame(
                vtSession,
                imageBuffer: pixelBuffer,
                presentationTimeStamp: presentationTime,
                duration: duration,
                frameProperties: nil,
                sourceFrameRefcon: nil,
                infoFlagsOut: &flags
            )
        }
    }

    func pushAudioSample(_ sampleBuffer: CMSampleBuffer) {
        queue.async { [weak self] in
            guard let self = self else { return }
            guard case .publishing = self.state else { return }
            self.encodeAndSendAudio(sampleBuffer)
        }
    }

    // MARK: - Shutdown

    private func stopLocked(notify: Bool) {
        if let vt = compressionSession {
            VTCompressionSessionInvalidate(vt)
            compressionSession = nil
        }
        audioConverter = nil
        aacOutputFormat = nil
        connection?.cancel()
        connection = nil
        state = .disconnected
        sentVideoHeader = false
        sentAudioHeader = false
        if notify {
            notifyState(.idle, "Disconnected from stream server")
        }
    }

    // MARK: - RTMP 1.0 Handshake & Publish

    private func beginHandshake() {
        // C0 (1 byte version 3) + C1 (1536 bytes)
        var c0c1 = Data(count: 1537)
        c0c1[0] = 0x03
        for i in 9..<1537 {
            c0c1[i] = UInt8.random(in: 0...255)
        }
        handshakeStep = 1
        sendRaw(c0c1)
        readLoop()
    }

    private func readLoop() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                self.receiveBuffer.append(data)
                self.processIncomingData()
            }
            if let error = error {
                self.notifyState(.poor, "RTMP receive error: \(error.localizedDescription)")
                return
            }
            if !isComplete, self.connection != nil {
                self.readLoop()
            }
        }
    }

    private func processIncomingData() {
        if handshakeStep == 1 {
            // Wait for S0 (1) + S1 (1536) + S2 (1536) = 3073 bytes
            guard receiveBuffer.count >= 3073 else { return }
            let s1 = receiveBuffer.subdata(in: 1..<1537)
            receiveBuffer.removeFirst(3073)
            handshakeStep = 2

            // Send C2 (echo S1)
            sendRaw(s1)
            // Send RTMP SetChunkSize + connect + releaseStream + FCPublish + createStream + publish
            sendPublishSequence()
        } else {
            // Keep buffer bounded during publishing (we read server acks/control messages)
            if receiveBuffer.count > 16384 {
                receiveBuffer.removeAll(keepingCapacity: true)
            }
        }
    }

    private func sendPublishSequence() {
        // 1. Set Outbound Chunk Size = 4096
        var chunkSizePayload = Data(count: 4)
        let csBE = UInt32(outboundChunkSize).bigEndian
        withUnsafeBytes(of: csBE) { chunkSizePayload.replaceSubrange(0..<4, with: $0) }
        sendRTMPMessage(csid: 2, timestamp: 0, typeId: 0x01, streamId: 0, payload: chunkSizePayload)

        // 2. connect
        var connectBody = Data()
        connectBody.append(AMF0.string("connect"))
        connectBody.append(AMF0.number(1))
        connectBody.append(AMF0.object([
            ("app", AMF0.string(appName)),
            ("type", AMF0.string("nonprivate")),
            ("flashVer", AMF0.string("FMLE/3.0 (compatible; OBSStudioiOS/31.0)")),
            ("tcUrl", AMF0.string(tcURL)),
            ("fpad", AMF0.boolean(false)),
            ("capabilities", AMF0.number(15)),
            ("audioCodecs", AMF0.number(3575)),
            ("videoCodecs", AMF0.number(252)),
            ("videoFunction", AMF0.number(1))
        ]))
        sendRTMPMessage(csid: 3, timestamp: 0, typeId: 0x14, streamId: 0, payload: connectBody)

        // 3. releaseStream
        var releaseBody = Data()
        releaseBody.append(AMF0.string("releaseStream"))
        releaseBody.append(AMF0.number(2))
        releaseBody.append(AMF0.null())
        releaseBody.append(AMF0.string(streamKey))
        sendRTMPMessage(csid: 3, timestamp: 0, typeId: 0x14, streamId: 0, payload: releaseBody)

        // 4. FCPublish
        var fcBody = Data()
        fcBody.append(AMF0.string("FCPublish"))
        fcBody.append(AMF0.number(3))
        fcBody.append(AMF0.null())
        fcBody.append(AMF0.string(streamKey))
        sendRTMPMessage(csid: 3, timestamp: 0, typeId: 0x14, streamId: 0, payload: fcBody)

        // 5. createStream
        var createBody = Data()
        createBody.append(AMF0.string("createStream"))
        createBody.append(AMF0.number(4))
        createBody.append(AMF0.null())
        sendRTMPMessage(csid: 3, timestamp: 0, typeId: 0x14, streamId: 0, payload: createBody)

        // 6. publish (after brief delay so server finishes createStream on streamId 1)
        queue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.connection != nil else { return }

            var publishBody = Data()
            publishBody.append(AMF0.string("publish"))
            publishBody.append(AMF0.number(5))
            publishBody.append(AMF0.null())
            publishBody.append(AMF0.string(self.streamKey))
            publishBody.append(AMF0.string("live"))
            self.sendRTMPMessage(csid: 4, timestamp: 0, typeId: 0x14, streamId: 1, payload: publishBody)

            // 7. @setDataFrame / onMetaData
            var metaBody = Data()
            metaBody.append(AMF0.string("@setDataFrame"))
            metaBody.append(AMF0.string("onMetaData"))
            metaBody.append(AMF0.ecmaArray([
                ("width", AMF0.number(Double(self.videoWidth))),
                ("height", AMF0.number(Double(self.videoHeight))),
                ("framerate", AMF0.number(Double(self.videoFPS))),
                ("videocodecid", AMF0.number(7)),
                ("videodatarate", AMF0.number(Double(self.videoBitrateKbps))),
                ("audiocodecid", AMF0.number(10)),
                ("audiodatarate", AMF0.number(Double(self.audioBitrateKbps))),
                ("audiosamplerate", AMF0.number(44100)),
                ("audiosamplesize", AMF0.number(16)),
                ("stereo", AMF0.boolean(true)),
                ("encoder", AMF0.string("OBS Studio iOS 31.0"))
            ]))
            self.sendRTMPMessage(csid: 4, timestamp: 0, typeId: 0x12, streamId: 1, payload: metaBody)

            self.setupVideoEncoder()
            self.state = .publishing
            self.notifyState(.good, "LIVE — Streaming to \(self.appName)")
        }
    }

    // MARK: - Hardware H.264 VideoToolbox Encoder

    private func setupVideoEncoder() {
        var sessionOut: VTCompressionSession?
        let callback: VTCompressionOutputCallback = { outputCallbackRefCon, _, status, _, sampleBuffer in
            guard status == noErr,
                  let refCon = outputCallbackRefCon,
                  let sampleBuffer = sampleBuffer else { return }
            let streamer = Unmanaged<RTMPStreamer>.fromOpaque(refCon).takeUnretainedValue()
            streamer.handleEncodedVideo(sampleBuffer)
        }

        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(videoWidth),
            height: Int32(videoHeight),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: callback,
            refcon: Unmanaged.passUnretained(self).toOpaque(),
            compressionSessionOut: &sessionOut
        )

        guard status == noErr, let vt = sessionOut else {
            notifyState(.poor, "VideoToolbox H.264 encoder failed (\(status))")
            return
        }

        VTSessionSetProperty(vt, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(vt, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Main_AutoLevel)
        VTSessionSetProperty(vt, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(vt, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: videoBitrateKbps * 1000))
        VTSessionSetProperty(vt, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: NSNumber(value: videoFPS))
        VTSessionSetProperty(vt, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: videoFPS * max(1, keyframeIntervalSec)))
        VTCompressionSessionPrepareToEncodeFrames(vt)
        compressionSession = vt
    }

    private func handleEncodedVideo(_ sampleBuffer: CMSampleBuffer) {
        queue.async { [weak self] in
            guard let self = self, case .publishing = self.state else { return }

            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let timestampMs = self.relativeTimestampMs(for: pts)

            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as NSArray?
            let firstAttachment = attachments?.firstObject as? NSDictionary
            let isNotSync = (firstAttachment?[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false
            let isKeyframe = !isNotSync

            if (!self.sentVideoHeader || isKeyframe),
               let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
               let avcHeader = Self.buildAVCDecoderConfig(from: formatDesc) {
                var tag = Data([0x17, 0x00, 0x00, 0x00, 0x00])
                tag.append(avcHeader)
                self.sendRTMPMessage(csid: 6, timestamp: timestampMs, typeId: 0x09, streamId: 1, payload: tag)
                self.sentVideoHeader = true
            }

            guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
            var lengthAtOffset: Int = 0
            var totalLength: Int = 0
            var dataPointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                dataBuffer,
                atOffset: 0,
                lengthAtOffsetOut: &lengthAtOffset,
                totalLengthOut: &totalLength,
                dataPointerOut: &dataPointer
            )
            guard status == kCMBlockBufferNoErr, let ptr = dataPointer, totalLength > 0 else { return }

            var flvTag = Data(capacity: totalLength + 5)
            flvTag.append(isKeyframe ? 0x17 : 0x27) // Keyframe/Interframe + AVC (7)
            flvTag.append(0x01)                      // AVC NALU
            flvTag.append(contentsOf: [0x00, 0x00, 0x00]) // CompositionTime = 0
            flvTag.append(UnsafeBufferPointer(start: UnsafeRawPointer(ptr).assumingMemoryBound(to: UInt8.self), count: totalLength))

            self.totalFrameCount += 1
            self.sendRTMPMessage(csid: 6, timestamp: timestampMs, typeId: 0x09, streamId: 1, payload: flvTag)
        }
    }

    private static func buildAVCDecoderConfig(from formatDesc: CMFormatDescription) -> Data? {
        var spsPtr: UnsafePointer<UInt8>?
        var spsLen: Int = 0
        var ppsPtr: UnsafePointer<UInt8>?
        var ppsLen: Int = 0

        let s1 = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            formatDesc, parameterSetIndex: 0,
            parameterSetPointerOut: &spsPtr, parameterSetSizeOut: &spsLen,
            parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil
        )
        let s2 = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            formatDesc, parameterSetIndex: 1,
            parameterSetPointerOut: &ppsPtr, parameterSetSizeOut: &ppsLen,
            parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil
        )
        guard s1 == noErr, s2 == noErr,
              let sps = spsPtr, let pps = ppsPtr,
              spsLen >= 4, ppsLen > 0 else { return nil }

        var config = Data()
        config.append(0x01)       // configurationVersion
        config.append(sps[1])     // AVCProfileIndication
        config.append(sps[2])     // profile_compatibility
        config.append(sps[3])     // AVCLevelIndication
        config.append(0xFF)       // 4-byte NALU length size minus 1
        config.append(0xE1)       // 1 SPS
        config.append(UInt8((spsLen >> 8) & 0xFF))
        config.append(UInt8(spsLen & 0xFF))
        config.append(sps, count: spsLen)
        config.append(0x01)       // 1 PPS
        config.append(UInt8((ppsLen >> 8) & 0xFF))
        config.append(UInt8(ppsLen & 0xFF))
        config.append(pps, count: ppsLen)
        return config
    }

    // MARK: - AAC Audio Encoding

    private func encodeAndSendAudio(_ sampleBuffer: CMSampleBuffer) {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else { return }

        if audioConverter == nil {
            var inASBD = asbdPtr.pointee
            guard let inFormat = AVAudioFormat(streamDescription: &inASBD) else { return }
            var outASBD = AudioStreamBasicDescription(
                mSampleRate: inASBD.mSampleRate > 0 ? inASBD.mSampleRate : 44100,
                mFormatID: kAudioFormatMPEG4AAC,
                mFormatFlags: 0,
                mBytesPerPacket: 0,
                mFramesPerPacket: 1024,
                mBytesPerFrame: 0,
                mChannelsPerFrame: min(2, max(1, inASBD.mChannelsPerFrame)),
                mBitsPerChannel: 0,
                mReserved: 0
            )
            guard let outFormat = AVAudioFormat(streamDescription: &outASBD),
                  let converter = AVAudioConverter(from: inFormat, to: outFormat) else { return }
            converter.bitRate = audioBitrateKbps * 1000
            self.aacOutputFormat = outFormat
            self.audioConverter = converter

            // Send AAC Sequence Header (2-byte AudioSpecificConfig)
            let sampleRateIndex: UInt8 = (outASBD.mSampleRate >= 48000) ? 3 : 4 // 3=48kHz, 4=44.1kHz
            let channels = UInt8(outASBD.mChannelsPerFrame)
            let asc0: UInt8 = (2 << 3) | (sampleRateIndex >> 1) // AAC-LC = 2
            let asc1: UInt8 = ((sampleRateIndex & 1) << 7) | (channels << 3)
            let headerTag = Data([0xAF, 0x00, asc0, asc1])
            sendRTMPMessage(csid: 5, timestamp: 0, typeId: 0x08, streamId: 1, payload: headerTag)
            sentAudioHeader = true
        }

        guard sentAudioHeader, let converter = audioConverter, let outFormat = aacOutputFormat else { return }

        let numSamples = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numSamples > 0 else { return }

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
        guard status == noErr, let srcData = abl.mBuffers.mData else { return }

        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: AVAudioFrameCount(numSamples)) else { return }
        pcmBuffer.frameLength = AVAudioFrameCount(numSamples)
        let copySize = min(Int(abl.mBuffers.mDataByteSize), Int(pcmBuffer.mutableAudioBufferList.pointee.mBuffers.mDataByteSize))
        if let dst = pcmBuffer.mutableAudioBufferList.pointee.mBuffers.mData, copySize > 0 {
            memcpy(dst, srcData, copySize)
        }

        let compressedBuffer = AVAudioCompressedBuffer(
            format: outFormat,
            packetCapacity: 1,
            maximumPacketSize: converter.maximumOutputPacketSize
        )

        var providedInput = false
        var error: NSError?
        converter.convert(to: compressedBuffer, error: &error) { _, outStatus in
            if providedInput {
                outStatus.pointee = .noDataNow
                return nil
            }
            providedInput = true
            outStatus.pointee = .haveData
            return pcmBuffer
        }

        let byteCount = Int(compressedBuffer.byteLength)
        guard byteCount > 0 else { return }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let tsMs = relativeTimestampMs(for: pts)
        var tag = Data(capacity: byteCount + 2)
        tag.append(0xAF) // AAC, 44kHz, 16-bit, stereo
        tag.append(0x01) // Raw AAC frame
        tag.append(UnsafeBufferPointer(start: compressedBuffer.data.assumingMemoryBound(to: UInt8.self), count: byteCount))
        sendRTMPMessage(csid: 5, timestamp: tsMs, typeId: 0x08, streamId: 1, payload: tag)
    }

    // MARK: - RTMP Chunk Framing & Transport

    private func sendRTMPMessage(csid: UInt8, timestamp: UInt32, typeId: UInt8, streamId: UInt32, payload: Data) {
        var packet = Data(capacity: payload.count + 32)
        let useExtendedTS = timestamp >= 0xFFFFFF
        let ts24 = useExtendedTS ? 0xFFFFFF : timestamp
        let length = payload.count

        // Type 0 chunk header (12 bytes)
        packet.append(csid & 0x3F)
        packet.append(UInt8((ts24 >> 16) & 0xFF))
        packet.append(UInt8((ts24 >> 8) & 0xFF))
        packet.append(UInt8(ts24 & 0xFF))
        packet.append(UInt8((length >> 16) & 0xFF))
        packet.append(UInt8((length >> 8) & 0xFF))
        packet.append(UInt8(length & 0xFF))
        packet.append(typeId)
        // Message stream ID is little-endian
        packet.append(UInt8(streamId & 0xFF))
        packet.append(UInt8((streamId >> 8) & 0xFF))
        packet.append(UInt8((streamId >> 16) & 0xFF))
        packet.append(UInt8((streamId >> 24) & 0xFF))

        if useExtendedTS {
            packet.append(UInt8((timestamp >> 24) & 0xFF))
            packet.append(UInt8((timestamp >> 16) & 0xFF))
            packet.append(UInt8((timestamp >> 8) & 0xFF))
            packet.append(UInt8(timestamp & 0xFF))
        }

        var offset = 0
        while offset < length {
            if offset > 0 {
                // Type 3 continuation header
                packet.append(0xC0 | (csid & 0x3F))
                if useExtendedTS {
                    packet.append(UInt8((timestamp >> 24) & 0xFF))
                    packet.append(UInt8((timestamp >> 16) & 0xFF))
                    packet.append(UInt8((timestamp >> 8) & 0xFF))
                    packet.append(UInt8(timestamp & 0xFF))
                }
            }
            let chunkEnd = min(offset + outboundChunkSize, length)
            packet.append(payload.subdata(in: offset..<chunkEnd))
            offset = chunkEnd
        }

        sendRaw(packet)
    }

    private func sendRaw(_ data: Data) {
        guard let conn = connection else { return }
        pendingWrites += 1
        bytesSentInWindow += data.count
        conn.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let self = self else { return }
            self.pendingWrites = max(0, self.pendingWrites - 1)
            if let error = error {
                self.notifyState(.poor, "RTMP send error: \(error.localizedDescription)")
            }
            self.sampleTelemetryIfNeeded()
        })
    }

    private func sampleTelemetryIfNeeded() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastBitrateSampleTime)
        if elapsed >= 1.0 {
            let kbps = (Double(bytesSentInWindow) * 8.0 / 1000.0) / elapsed
            bytesSentInWindow = 0
            lastBitrateSampleTime = now
            let total = totalFrameCount
            let dropped = droppedFrameCount
            DispatchQueue.main.async { [weak self] in
                self?.onTelemetry?(kbps, total, dropped)
            }
        }
    }

    private func relativeTimestampMs(for pts: CMTime) -> UInt32 {
        let seconds = CMTimeGetSeconds(pts)
        guard seconds.isFinite && seconds >= 0 else { return 0 }
        let ms = UInt32(seconds * 1000.0)
        if let start = startTimestampMs {
            return ms >= start ? (ms - start) : 0
        } else {
            startTimestampMs = ms
            return 0
        }
    }

    private func notifyState(_ health: StreamConnectionHealth, _ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(health, message)
        }
    }

    private static func parseRTMPURL(_ raw: String) -> (useTLS: Bool, host: String, port: UInt16, app: String)? {
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "rtmp" || scheme == "rtmps",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        let useTLS = (scheme == "rtmps")
        let port = UInt16(url.port ?? (useTLS ? 443 : 1935))
        var app = url.path
        if app.hasPrefix("/") { app.removeFirst() }
        if app.isEmpty { app = "live" }
        return (useTLS, host, port, app)
    }
}

/// Minimal AMF0 serializer for RTMP command and metadata payloads.
private enum AMF0 {
    static func number(_ value: Double) -> Data {
        var data = Data([0x00])
        var bits = value.bitPattern.bigEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        return data
    }

    static func boolean(_ value: Bool) -> Data {
        Data([0x01, value ? 0x01 : 0x00])
    }

    static func string(_ value: String) -> Data {
        let utf8 = Data(value.utf8)
        var data = Data([0x02])
        var len = UInt16(min(utf8.count, Int(UInt16.max))).bigEndian
        withUnsafeBytes(of: &len) { data.append(contentsOf: $0) }
        data.append(utf8)
        return data
    }

    static func null() -> Data {
        Data([0x05])
    }

    static func object(_ pairs: [(String, Data)]) -> Data {
        var data = Data([0x03])
        for (key, value) in pairs {
            let keyData = Data(key.utf8)
            var len = UInt16(keyData.count).bigEndian
            withUnsafeBytes(of: &len) { data.append(contentsOf: $0) }
            data.append(keyData)
            data.append(value)
        }
        data.append(contentsOf: [0x00, 0x00, 0x09])
        return data
    }

    static func ecmaArray(_ pairs: [(String, Data)]) -> Data {
        var data = Data([0x08])
        var count = UInt32(pairs.count).bigEndian
        withUnsafeBytes(of: &count) { data.append(contentsOf: $0) }
        for (key, value) in pairs {
            let keyData = Data(key.utf8)
            var len = UInt16(keyData.count).bigEndian
            withUnsafeBytes(of: &len) { data.append(contentsOf: $0) }
            data.append(keyData)
            data.append(value)
        }
        data.append(contentsOf: [0x00, 0x00, 0x09])
        return data
    }
}
