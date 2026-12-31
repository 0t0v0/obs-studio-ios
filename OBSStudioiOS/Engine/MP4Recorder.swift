import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import Photos

final class MP4Recorder {
    private let writerQueue = DispatchQueue(label: "com.obsstudio.ios.recorder", qos: .userInitiated)

    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var audioInput: AVAssetWriterInput?

    private var isRecordingInternal = false
    private var isPausedInternal = false
    private var sessionStarted = false
    private var pauseStartPTS: CMTime?
    private var accumulatedPauseDuration: CMTime = .zero
    private var lastFramePTS: CMTime = .zero
    private var currentFileURL: URL?
    private var shouldSaveToPhotos = true

    var onStatusMessage: ((String) -> Void)?

    func start(settings: OBSSettings) {
        writerQueue.async { [weak self] in
            guard let self = self, !self.isRecordingInternal else { return }

            let dir = Self.recordingsDirectory()
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let filename = "OBS_\(formatter.string(from: Date())).\(settings.recordingFormat.fileExtension)"
            let url = dir.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
            }

            let fileType: AVFileType = (settings.recordingFormat == .mp4) ? .mp4 : .mov

            do {
                let writer = try AVAssetWriter(outputURL: url, fileType: fileType)

                let width = settings.baseResolution.width
                let height = settings.baseResolution.height
                let codec: AVVideoCodecType = (settings.videoEncoder == .hevc) ? .hevc : .h264

                let videoSettings: [String: Any] = [
                    AVVideoCodecKey: codec,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                    AVVideoCompressionPropertiesKey: [
                        AVVideoAverageBitRateKey: max(1500, settings.videoBitrateKbps) * 1000,
                        AVVideoExpectedSourceFrameRateKey: settings.targetFPS,
                        AVVideoMaxKeyFrameIntervalKey: settings.targetFPS * max(1, settings.keyframeIntervalSec)
                    ]
                ]

                let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
                vInput.expectsMediaDataInRealTime = true

                let sourceAttrs: [String: Any] = [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height
                ]
                let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                    assetWriterInput: vInput,
                    sourcePixelBufferAttributes: sourceAttrs
                )

                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: settings.audioSampleRate,
                    AVNumberOfChannelsKey: settings.audioChannels,
                    AVEncoderBitRateKey: settings.audioBitrateKbps * 1000
                ]
                let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                aInput.expectsMediaDataInRealTime = true

                if writer.canAdd(vInput) { writer.add(vInput) }
                if writer.canAdd(aInput) { writer.add(aInput) }

                guard writer.startWriting() else {
                    let msg = writer.error?.localizedDescription ?? "Unknown AVAssetWriter error"
                    self.onStatusMessage?("Recording failed: \(msg)")
                    return
                }

                self.assetWriter = writer
                self.videoInput = vInput
                self.pixelBufferAdaptor = adaptor
                self.audioInput = aInput
                self.currentFileURL = url
                self.shouldSaveToPhotos = settings.saveRecordingToPhotos
                self.sessionStarted = false
                self.isPausedInternal = false
                self.pauseStartPTS = nil
                self.accumulatedPauseDuration = .zero
                self.isRecordingInternal = true
                self.onStatusMessage?("Recording started (\(filename))")
            } catch {
                self.onStatusMessage?("Recorder init error: \(error.localizedDescription)")
            }
        }
    }

    func setPaused(_ paused: Bool) {
        writerQueue.async { [weak self] in
            guard let self = self, self.isRecordingInternal else { return }
            if paused && !self.isPausedInternal {
                self.isPausedInternal = true
                self.pauseStartPTS = self.lastFramePTS
                self.onStatusMessage?("Recording paused")
            } else if !paused && self.isPausedInternal {
                self.isPausedInternal = false
                if let start = self.pauseStartPTS, self.lastFramePTS > start {
                    let delta = CMTimeSubtract(self.lastFramePTS, start)
                    self.accumulatedPauseDuration = CMTimeAdd(self.accumulatedPauseDuration, delta)
                }
                self.pauseStartPTS = nil
                self.onStatusMessage?("Recording resumed")
            }
        }
    }

    func appendVideoFrame(_ pixelBuffer: CVPixelBuffer, presentationTime: CMTime) {
        writerQueue.async { [weak self] in
            guard let self = self,
                  self.isRecordingInternal,
                  let writer = self.assetWriter,
                  let vInput = self.videoInput,
                  let adaptor = self.pixelBufferAdaptor else { return }

            self.lastFramePTS = presentationTime
            guard !self.isPausedInternal else { return }

            let adjustedPTS = CMTimeSubtract(presentationTime, self.accumulatedPauseDuration)
            if !self.sessionStarted {
                writer.startSession(atSourceTime: adjustedPTS)
                self.sessionStarted = true
            }

            if vInput.isReadyForMoreMediaData {
                adaptor.append(pixelBuffer, withPresentationTime: adjustedPTS)
            }
        }
    }

    func appendAudioSample(_ sampleBuffer: CMSampleBuffer) {
        writerQueue.async { [weak self] in
            guard let self = self,
                  self.isRecordingInternal,
                  !self.isPausedInternal,
                  self.sessionStarted,
                  let aInput = self.audioInput,
                  aInput.isReadyForMoreMediaData else { return }

            if self.accumulatedPauseDuration == .zero {
                aInput.append(sampleBuffer)
            } else if let shifted = Self.adjustTimestamp(sampleBuffer, offset: self.accumulatedPauseDuration) {
                aInput.append(shifted)
            }
        }
    }

    func stop(completion: @escaping (URL?) -> Void) {
        writerQueue.async { [weak self] in
            guard let self = self, self.isRecordingInternal, let writer = self.assetWriter else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            self.isRecordingInternal = false
            self.isPausedInternal = false
            let outputURL = self.currentFileURL
            let exportToPhotos = self.shouldSaveToPhotos

            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()

            writer.finishWriting { [weak self] in
                let savedURL = (writer.status == .completed) ? outputURL : nil
                self?.assetWriter = nil
                self?.videoInput = nil
                self?.audioInput = nil
                self?.pixelBufferAdaptor = nil
                self?.sessionStarted = false

                if let url = savedURL {
                    if exportToPhotos {
                        self?.saveVideoToPhotos(url)
                    } else {
                        self?.onStatusMessage?("Saved to Files: \(url.lastPathComponent)")
                    }
                } else {
                    let err = writer.error?.localizedDescription ?? "Unknown error"
                    self?.onStatusMessage?("Recording finalize failed: \(err)")
                }

                DispatchQueue.main.async {
                    completion(savedURL)
                }
            }
        }
    }

    private func saveVideoToPhotos(_ url: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard status == .authorized || status == .limited else {
                self?.onStatusMessage?("Saved in Files (\(url.lastPathComponent)) — Photos access denied")
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, error in
                if success {
                    self?.onStatusMessage?("Recording saved to Photos & Files (\(url.lastPathComponent))")
                } else {
                    self?.onStatusMessage?("Saved to Files (Photos export error: \(error?.localizedDescription ?? "unknown"))")
                }
            }
        }
    }

    private static func adjustTimestamp(_ sample: CMSampleBuffer, offset: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return nil }
        var timings = Array(repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count)
        for i in 0..<timings.count {
            timings[i].presentationTimeStamp = CMTimeSubtract(timings[i].presentationTimeStamp, offset)
            if timings[i].decodeTimeStamp.isValid {
                timings[i].decodeTimeStamp = CMTimeSubtract(timings[i].decodeTimeStamp, offset)
            }
        }
        var outBuffer: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sample,
            sampleTimingEntryCount: count,
            sampleTimingArray: &timings,
            sampleBufferOut: &outBuffer
        )
        return outBuffer
    }

    static func recordingsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Recordings", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
}
