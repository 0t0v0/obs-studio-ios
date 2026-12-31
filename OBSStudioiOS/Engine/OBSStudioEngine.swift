import AVFoundation
import Combine
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Darwin.Mach
import Foundation
import QuartzCore
import SwiftUI
import UIKit

@MainActor
final class OBSStudioEngine: ObservableObject {
    // MARK: - Scenes & Sources State
    @Published var scenes: [OBSScene] = []
    @Published var programSceneID: UUID
    @Published var previewSceneID: UUID
    @Published var selectedSourceID: UUID?

    // MARK: - Transitions & Studio Mode
    @Published var isStudioMode: Bool = false
    @Published var transitionKind: OBSTransitionKind = .fade
    @Published var transitionDurationMs: Int = 300
    @Published var tBarProgress: Double = 0.0

    // MARK: - Audio Mixer
    @Published var audioChannels: [OBSAudioChannel] = OBSAudioChannel.defaultChannels()

    // MARK: - Output & Capture States
    @Published var isStreaming: Bool = false
    @Published var isRecording: Bool = false
    @Published var isRecordingPaused: Bool = false
    @Published var isScreenCapturing: Bool = false
    @Published var isInAppScreenCapturing: Bool = false
    @Published var isPreviewLocked: Bool = false

    // MARK: - Live Frames for SwiftUI Canvas
    @Published var programPreviewImage: CGImage?
    @Published var studioPreviewImage: CGImage?

    // MARK: - Settings, Stats & Status
    @Published var settings: OBSSettings
    @Published var stats: OBSStats = OBSStats()
    @Published var statusMessage: String = "Ready — OBS Studio iOS 31.0"

    // MARK: - Sheet / Modal Navigation
    @Published var showSettingsSheet: Bool = false
    @Published var showAddSourceSheet: Bool = false
    @Published var showSourcePropertiesSheet: Bool = false
    @Published var showStatsSheet: Bool = false
    @Published var showAdvancedAudioSheet: Bool = false
    @Published var showScreenCaptureSheet: Bool = false

    // MARK: - Internal Subsystems
    private let cameraManager = CameraCaptureManager()
    private let screenManager = ScreenCaptureManager()
    nonisolated(unsafe) private let compositor = VideoCompositor()
    nonisolated(unsafe) private let recorder = MP4Recorder()
    nonisolated(unsafe) private let streamer = RTMPStreamer()

    nonisolated private let renderQueue = DispatchQueue(label: "com.obsstudio.ios.render", qos: .userInteractive)
    nonisolated private let bufferLock = NSLock()
    nonisolated(unsafe) private var latestCameraBuffer: CVPixelBuffer?
    nonisolated(unsafe) private var latestScreenImage: CIImage?

    private var hasStartedPipeline = false
    private var renderTimer: DispatchSourceTimer?
    private var telemetryTimer: Timer?
    private var frameCounter: Int = 0
    private var lastFPSCheck = Date()
    private var streamStartDate: Date?
    private var recordStartDate: Date?

    // Active transition animation state
    private var transitioningFromScene: OBSScene?
    private var transitionStartDate: Date?

    private static let scenesStorageKey = "obs_studio_ios_scenes_v1"

    init() {
        let loadedSettings = OBSSettings.load()
        self.settings = loadedSettings

        var initialScenes = Self.loadScenes()
        if !initialScenes.contains(where: { scene in scene.sources.contains(where: { $0.kind == .screenCapture }) }) {
            let screenScene = OBSScene(
                name: "Screen Capture",
                sources: [
                    OBSSource(name: "Display Capture", kind: .screenCapture, transform: .fullScreen),
                    OBSSource.defaultMic()
                ]
            )
            initialScenes.insert(screenScene, at: min(1, initialScenes.count))
        }
        self.scenes = initialScenes
        let firstID = initialScenes.first?.id ?? UUID()
        self.programSceneID = firstID
        self.previewSceneID = firstID
        self.selectedSourceID = initialScenes.first?.sources.first?.id
    }

    func startIfNeeded() {
        guard !hasStartedPipeline else { return }
        hasStartedPipeline = true
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
        bindCallbacks()
        screenManager.startBroadcastReceiver()
        startCapturePipeline()
        startRenderLoop()
        startTelemetryTimer()
    }

    // MARK: - Computed Helpers

    var activeEditableSceneID: UUID {
        isStudioMode ? previewSceneID : programSceneID
    }

    var activeEditableSceneIndex: Int? {
        scenes.firstIndex(where: { $0.id == activeEditableSceneID })
    }

    var programScene: OBSScene? {
        scenes.first(where: { $0.id == programSceneID })
    }

    var previewScene: OBSScene? {
        scenes.first(where: { $0.id == previewSceneID })
    }

    var activeEditableScene: OBSScene? {
        scenes.first(where: { $0.id == activeEditableSceneID })
    }

    var selectedSource: OBSSource? {
        guard let sid = selectedSourceID else { return nil }
        return activeEditableScene?.sources.first(where: { $0.id == sid })
    }

    // MARK: - Scene Operations

    func selectScene(_ scene: OBSScene) {
        if isStudioMode {
            previewSceneID = scene.id
            selectedSourceID = scene.sources.first?.id
        } else {
            transitionToScene(scene)
        }
        syncCameraPositionForVisibleScenes()
    }

    func executeStudioTransition() {
        guard let target = previewScene else { return }
        transitionToScene(target)
        tBarProgress = 0.0
    }

    private func transitionToScene(_ target: OBSScene) {
        guard target.id != programSceneID else { return }
        if transitionKind != .cut && transitionDurationMs > 0 {
            transitioningFromScene = programScene
            transitionStartDate = Date()
        } else {
            transitioningFromScene = nil
            transitionStartDate = nil
        }
        programSceneID = target.id
        if !isStudioMode {
            previewSceneID = target.id
        }
        selectedSourceID = target.sources.first?.id
        syncCameraPositionForVisibleScenes()
    }

    func addScene(named name: String? = nil) {
        let newName = name ?? "Scene \(scenes.count + 1)"
        let newScene = OBSScene(name: newName, sources: [OBSSource.defaultCamera()])
        scenes.append(newScene)
        selectScene(newScene)
        persistScenes()
        statusMessage = "Added scene '\(newName)'"
    }

    func removeSelectedScene() {
        guard scenes.count > 1, let idx = activeEditableSceneIndex else { return }
        let removed = scenes.remove(at: idx)
        let fallback = scenes[max(0, idx - 1)]
        if programSceneID == removed.id { programSceneID = fallback.id }
        if previewSceneID == removed.id { previewSceneID = fallback.id }
        selectedSourceID = activeEditableScene?.sources.first?.id
        persistScenes()
        statusMessage = "Removed scene '\(removed.name)'"
    }

    func moveSelectedScene(up: Bool) {
        guard let idx = activeEditableSceneIndex else { return }
        let target = up ? idx - 1 : idx + 1
        guard scenes.indices.contains(target) else { return }
        scenes.swapAt(idx, target)
        persistScenes()
    }

    // MARK: - Source Operations

    func addSource(_ source: OBSSource) {
        guard let idx = activeEditableSceneIndex else { return }
        scenes[idx].sources.insert(source, at: 0)
        selectedSourceID = source.id
        if source.kind == .camera {
            cameraManager.switchCamera(to: source.cameraPosition)
        } else if source.kind == .screenCapture && !isScreenCapturing {
            toggleScreenCapture()
        }
        persistScenes()
        statusMessage = "Added source '\(source.name)'"
    }

    func removeSelectedSource() {
        guard let sceneIdx = activeEditableSceneIndex,
              let srcID = selectedSourceID,
              let srcIdx = scenes[sceneIdx].sources.firstIndex(where: { $0.id == srcID }) else { return }
        let removed = scenes[sceneIdx].sources.remove(at: srcIdx)
        selectedSourceID = scenes[sceneIdx].sources.first?.id
        persistScenes()
        statusMessage = "Removed source '\(removed.name)'"
    }

    func moveSelectedSource(up: Bool) {
        guard let sceneIdx = activeEditableSceneIndex,
              let srcID = selectedSourceID,
              let srcIdx = scenes[sceneIdx].sources.firstIndex(where: { $0.id == srcID }) else { return }
        let target = up ? srcIdx - 1 : srcIdx + 1
        guard scenes[sceneIdx].sources.indices.contains(target) else { return }
        scenes[sceneIdx].sources.swapAt(srcIdx, target)
        persistScenes()
    }

    func toggleSourceVisibility(_ sourceID: UUID) {
        guard let sceneIdx = activeEditableSceneIndex,
              let srcIdx = scenes[sceneIdx].sources.firstIndex(where: { $0.id == sourceID }) else { return }
        scenes[sceneIdx].sources[srcIdx].isVisible.toggle()
        persistScenes()
    }

    func toggleSourceLock(_ sourceID: UUID) {
        guard let sceneIdx = activeEditableSceneIndex,
              let srcIdx = scenes[sceneIdx].sources.firstIndex(where: { $0.id == sourceID }) else { return }
        scenes[sceneIdx].sources[srcIdx].isLocked.toggle()
        persistScenes()
    }

    func updateSource(_ updated: OBSSource) {
        guard let sceneIdx = activeEditableSceneIndex,
              let srcIdx = scenes[sceneIdx].sources.firstIndex(where: { $0.id == updated.id }) else { return }
        scenes[sceneIdx].sources[srcIdx] = updated
        if updated.kind == .camera {
            cameraManager.switchCamera(to: updated.cameraPosition)
        }
        if updated.kind == .image, let fileName = updated.imageFileName {
            compositor.invalidateImageCache(fileName: fileName)
        }
        persistScenes()
    }

    func updateSourceTransform(sourceID: UUID, transform: OBSTransform) {
        guard let sceneIdx = activeEditableSceneIndex,
              let srcIdx = scenes[sceneIdx].sources.firstIndex(where: { $0.id == sourceID }),
              !scenes[sceneIdx].sources[srcIdx].isLocked else { return }
        scenes[sceneIdx].sources[srcIdx].transform = transform
    }

    func fitSelectedSourceToScreen() {
        guard let src = selectedSource else { return }
        var updated = src
        updated.transform = .fullScreen
        updateSource(updated)
    }

    // MARK: - Streaming, Recording, Screen Capture

    func toggleStreaming() {
        if isStreaming {
            streamer.stop()
            isStreaming = false
            streamStartDate = nil
            stats.liveDurationSeconds = 0
            stats.currentBitrateKbps = 0
            stats.connectionHealth = .idle
        } else {
            if settings.streamKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
               settings.streamService != .custom {
                statusMessage = "Enter Stream Key in Settings > Stream before going LIVE"
                showSettingsSheet = true
                return
            }
            isStreaming = true
            streamStartDate = Date()
            stats.droppedFrames = 0
            stats.totalFramesSent = 0
            streamer.start(settings: settings)
        }
    }

    func toggleRecording() {
        if isRecording {
            recorder.stop { [weak self] _ in
                self?.isRecording = false
                self?.isRecordingPaused = false
                self?.recordStartDate = nil
                self?.stats.recordDurationSeconds = 0
            }
        } else {
            isRecording = true
            isRecordingPaused = false
            recordStartDate = Date()
            recorder.start(settings: settings)
        }
    }

    func toggleRecordingPause() {
        guard isRecording else { return }
        isRecordingPaused.toggle()
        recorder.setPaused(isRecordingPaused)
    }

    func toggleScreenCapture() {
        prepareForScreenBroadcast()
        showScreenCaptureSheet = true
    }

    func prepareForScreenBroadcast() {
        screenManager.startBroadcastReceiver()
        screenManager.enableBackgroundKeepAlive()
        ensureScreenCaptureSourceVisible()
    }

    func toggleInAppScreenCapture() {
        if screenManager.isInAppCapturing {
            screenManager.stopInAppCapture()
        } else {
            ensureScreenCaptureSourceVisible()
            screenManager.startInAppCapture()
        }
    }

    func ensureScreenCaptureSourceVisible() {
        // If current program scene already has a visible screen capture source, keep it
        if let idx = activeEditableSceneIndex,
           let srcIdx = scenes[idx].sources.firstIndex(where: { $0.kind == .screenCapture }) {
            scenes[idx].sources[srcIdx].isVisible = true
            selectedSourceID = scenes[idx].sources[srcIdx].id
            persistScenes()
            return
        }

        // Otherwise switch to an existing scene that has a screen capture source
        if let screenScene = scenes.first(where: { $0.sources.contains(where: { $0.kind == .screenCapture }) }) {
            selectScene(screenScene)
            if isStudioMode {
                executeStudioTransition()
            }
            return
        }

        // Or insert Display Capture at the top of the current scene
        if let idx = activeEditableSceneIndex {
            let newDisplay = OBSSource(name: "Display Capture", kind: .screenCapture, transform: .fullScreen)
            scenes[idx].sources.insert(newDisplay, at: 0)
            selectedSourceID = newDisplay.id
            persistScenes()
        }
    }

    func saveSettings(_ newSettings: OBSSettings) {
        settings = newSettings
        settings.save()
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake
        restartRenderLoop()
        statusMessage = "Settings applied (\(settings.baseResolution.rawValue) @ \(settings.targetFPS) fps)"
    }

    func updateDeviceOrientation(isLandscape: Bool, interfaceOrientation: UIInterfaceOrientation) {
        cameraManager.updateOrientation(isLandscape: isLandscape, interfaceOrientation: interfaceOrientation)
    }

    func saveImportedImageData(_ data: Data) -> String? {
        let name = "img_\(UUID().uuidString.prefix(8)).png"
        let url = VideoCompositor.imagesDirectory().appendingPathComponent(name)
        do {
            try data.write(to: url)
            compositor.invalidateImageCache(fileName: name)
            return name
        } catch {
            statusMessage = "Image import failed: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Audio Mixer Helpers

    func toggleMute(channelID: String) {
        guard let idx = audioChannels.firstIndex(where: { $0.id == channelID }) else { return }
        audioChannels[idx].isMuted.toggle()
    }

    func setVolume(channelID: String, volume: Double) {
        guard let idx = audioChannels.firstIndex(where: { $0.id == channelID }) else { return }
        audioChannels[idx].volume = max(0, min(1, volume))
    }

    // MARK: - Internal Pipeline Wiring

    private func bindCallbacks() {
        cameraManager.onVideoFrame = { [weak self] pixelBuffer, _ in
            guard let self = self else { return }
            self.bufferLock.lock()
            self.latestCameraBuffer = pixelBuffer
            self.bufferLock.unlock()
        }

        cameraManager.onAudioSample = { [weak self] sampleBuffer, leftDB, rightDB in
            guard let self = self else { return }
            Task { @MainActor in
                self.updateAudioMeter(channelID: "mic_aux", leftDB: leftDB, rightDB: rightDB)
                let micMuted = self.audioChannels.first(where: { $0.id == "mic_aux" })?.isMuted ?? false
                if !micMuted {
                    if self.isRecording {
                        self.recorder.appendAudioSample(sampleBuffer)
                    }
                    if self.isStreaming {
                        self.streamer.pushAudioSample(sampleBuffer)
                    }
                }
            }
        }

        cameraManager.onStatusMessage = { [weak self] message in
            Task { @MainActor in
                self?.statusMessage = message
            }
        }

        screenManager.onScreenImage = { [weak self] ciImage in
            guard let self = self else { return }
            self.bufferLock.lock()
            self.latestScreenImage = ciImage
            self.bufferLock.unlock()
        }

        screenManager.onAppAudioLevel = { [weak self] leftDB, rightDB in
            Task { @MainActor in
                self?.updateAudioMeter(channelID: "app_audio", leftDB: leftDB, rightDB: rightDB)
            }
        }

        screenManager.onStatusChange = { [weak self] active, msg in
            Task { @MainActor in
                guard let self = self else { return }
                let wasActive = self.isScreenCapturing
                self.isScreenCapturing = active
                self.isInAppScreenCapturing = self.screenManager.isInAppCapturing
                self.statusMessage = msg
                if active && !wasActive {
                    self.ensureScreenCaptureSourceVisible()
                }
            }
        }

        recorder.onStatusMessage = { [weak self] msg in
            Task { @MainActor in
                self?.statusMessage = msg
            }
        }

        streamer.onStateChange = { [weak self] health, msg in
            Task { @MainActor in
                self?.stats.connectionHealth = health
                self?.statusMessage = msg
                if health == .poor && msg.contains("failed") {
                    self?.isStreaming = false
                }
            }
        }

        streamer.onTelemetry = { [weak self] kbps, total, dropped in
            Task { @MainActor in
                self?.stats.currentBitrateKbps = kbps
                self?.stats.totalFramesSent = total
                self?.stats.droppedFrames = dropped
            }
        }
    }

    private func startCapturePipeline() {
        let initialCam = programScene?.sources.first(where: { $0.kind == .camera })?.cameraPosition ?? .back
        cameraManager.requestPermissionsAndStart(position: initialCam)
    }

    private func syncCameraPositionForVisibleScenes() {
        let targetScene = isStudioMode ? previewScene : programScene
        if let cam = targetScene?.sources.first(where: { $0.kind == .camera && $0.isVisible }) {
            cameraManager.switchCamera(to: cam.cameraPosition)
        }
    }

    private func updateAudioMeter(channelID: String, leftDB: Float, rightDB: Float) {
        guard let idx = audioChannels.firstIndex(where: { $0.id == channelID }) else { return }
        let ch = audioChannels[idx]
        if ch.isMuted {
            audioChannels[idx].leftLevelDB = -60
            audioChannels[idx].rightLevelDB = -60
            audioChannels[idx].leftPeakDB = max(-60, ch.leftPeakDB - 1.5)
            audioChannels[idx].rightPeakDB = max(-60, ch.rightPeakDB - 1.5)
            return
        }
        let gainOffset = Float(ch.volumeDB.isFinite ? ch.volumeDB : -60)
        let adjL = max(-60, min(0, leftDB + gainOffset))
        let adjR = max(-60, min(0, rightDB + gainOffset))

        // Smooth decay just like OBS ballistics
        audioChannels[idx].leftLevelDB = max(adjL, ch.leftLevelDB - 2.2)
        audioChannels[idx].rightLevelDB = max(adjR, ch.rightLevelDB - 2.2)
        audioChannels[idx].leftPeakDB = max(adjL, ch.leftPeakDB - 0.6)
        audioChannels[idx].rightPeakDB = max(adjR, ch.rightPeakDB - 0.6)
    }

    // MARK: - 30/60 FPS Compositing Loop

    private func startRenderLoop() {
        let fps = max(15, min(60, settings.targetFPS))
        let timer = DispatchSource.makeTimerSource(queue: renderQueue)
        timer.schedule(deadline: .now(), repeating: 1.0 / Double(fps), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            self?.renderTick()
        }
        timer.resume()
        renderTimer = timer
    }

    private func restartRenderLoop() {
        renderTimer?.cancel()
        renderTimer = nil
        startRenderLoop()
    }

    private nonisolated func renderTick() {
        let tickStart = CACurrentMediaTime()

        Task { @MainActor [weak self] in
            guard let self = self, let progScene = self.programScene else { return }

            let prevScene = self.previewScene
            let studioMode = self.isStudioMode
            let fromScene = self.transitioningFromScene
            let transKind = self.transitionKind
            let transDuration = Double(max(1, self.transitionDurationMs)) / 1000.0
            let transStart = self.transitionStartDate
            let manualTBar = self.tBarProgress
            let canvasSize = CGSize(
                width: self.settings.baseResolution.width,
                height: self.settings.baseResolution.height
            )
            let needEncode = self.isRecording || self.isStreaming
            let isRec = self.isRecording
            let isLive = self.isStreaming

            var progress: Double = 1.0
            var effectiveFrom = fromScene
            if let start = transStart {
                let elapsed = Date().timeIntervalSince(start)
                progress = min(1.0, elapsed / transDuration)
                if progress >= 1.0 {
                    self.transitioningFromScene = nil
                    self.transitionStartDate = nil
                }
            } else if studioMode && manualTBar > 0.01 && manualTBar < 0.99, let pScene = prevScene {
                // Live T-Bar blend in Studio Mode
                effectiveFrom = progScene
                progress = manualTBar
                self.renderFrameOnWorker(
                    programScene: pScene,
                    previewScene: pScene,
                    fromScene: effectiveFrom,
                    transition: transKind,
                    progress: progress,
                    studioMode: studioMode,
                    canvasSize: canvasSize,
                    needEncode: needEncode,
                    isRecording: isRec,
                    isStreaming: isLive,
                    tickStart: tickStart
                )
                return
            }

            self.renderFrameOnWorker(
                programScene: progScene,
                previewScene: prevScene,
                fromScene: effectiveFrom,
                transition: transKind,
                progress: progress,
                studioMode: studioMode,
                canvasSize: canvasSize,
                needEncode: needEncode,
                isRecording: isRec,
                isStreaming: isLive,
                tickStart: tickStart
            )
        }
    }

    private nonisolated func renderFrameOnWorker(
        programScene: OBSScene,
        previewScene: OBSScene?,
        fromScene: OBSScene?,
        transition: OBSTransitionKind,
        progress: Double,
        studioMode: Bool,
        canvasSize: CGSize,
        needEncode: Bool,
        isRecording: Bool,
        isStreaming: Bool,
        tickStart: CFTimeInterval
    ) {
        renderQueue.async { [weak self] in
            guard let self = self else { return }

            self.bufferLock.lock()
            let cam = self.latestCameraBuffer
            let scr = self.latestScreenImage
            self.bufferLock.unlock()

            let programCI = self.compositor.composeWithTransition(
                from: fromScene,
                to: programScene,
                transition: transition,
                progress: progress,
                canvasSize: canvasSize,
                cameraBuffer: cam,
                screenImage: scr
            )

            if needEncode, let pb = self.compositor.renderPixelBuffer(from: programCI, size: canvasSize) {
                let pts = CMClockGetTime(CMClockGetHostTimeClock())
                if isRecording {
                    self.recorder.appendVideoFrame(pb, presentationTime: pts)
                }
                if isStreaming {
                    self.streamer.pushVideoFrame(pb, presentationTime: pts)
                }
            }

            // Downscale preview slightly for crisp 60Hz SwiftUI display without burning battery
            let previewScale = min(1.0, 720.0 / max(canvasSize.width, canvasSize.height))
            let previewSize = CGSize(
                width: floor(canvasSize.width * previewScale),
                height: floor(canvasSize.height * previewScale)
            )
            let scaledProgCI = programCI.transformed(by: CGAffineTransform(scaleX: previewScale, y: previewScale))
            let progCG = self.compositor.renderCGImage(from: scaledProgCI, size: previewSize)

            var studioCG: CGImage? = nil
            if studioMode, let pScene = previewScene {
                let pCI = self.compositor.composeCIImage(
                    scene: pScene,
                    canvasSize: canvasSize,
                    cameraBuffer: cam,
                    screenImage: scr
                ).transformed(by: CGAffineTransform(scaleX: previewScale, y: previewScale))
                studioCG = self.compositor.renderCGImage(from: pCI, size: previewSize)
            }

            let renderMs = (CACurrentMediaTime() - tickStart) * 1000.0
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.programPreviewImage = progCG
                if studioMode {
                    self.studioPreviewImage = studioCG
                }
                self.frameCounter += 1
                self.stats.averageRenderTimeMs = self.stats.averageRenderTimeMs * 0.85 + renderMs * 0.15
            }
        }
    }

    // MARK: - Telemetry & Persistence

    private func startTelemetryTimer() {
        telemetryTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let now = Date()
                let elapsed = now.timeIntervalSince(self.lastFPSCheck)
                if elapsed > 0.2 {
                    self.stats.currentFPS = Double(self.frameCounter) / elapsed
                    self.frameCounter = 0
                    self.lastFPSCheck = now
                }
                if let start = self.streamStartDate, self.isStreaming {
                    self.stats.liveDurationSeconds = now.timeIntervalSince(start)
                }
                if self.recordStartDate != nil, self.isRecording, !self.isRecordingPaused {
                    self.stats.recordDurationSeconds += 1.0
                }
                self.stats.cpuUsagePercent = Self.sampleProcessCPU()
                self.stats.memoryUsageMB = Self.sampleMemoryMB()
                self.stats.availableDiskGB = Self.sampleAvailableDiskGB()

                // Gentle decay on idle app audio channel
                if !self.isScreenCapturing {
                    self.updateAudioMeter(channelID: "app_audio", leftDB: -60, rightDB: -60)
                }
            }
        }
    }

    private static func loadScenes() -> [OBSScene] {
        guard let data = UserDefaults.standard.data(forKey: scenesStorageKey),
              let decoded = try? JSONDecoder().decode([OBSScene].self, from: data),
              !decoded.isEmpty else {
            return OBSScene.defaultScenes()
        }
        return decoded
    }

    private func persistScenes() {
        if let data = try? JSONEncoder().encode(scenes) {
            UserDefaults.standard.set(data, forKey: Self.scenesStorageKey)
        }
    }

    private static func sampleProcessCPU() -> Double {
        var threadList: thread_act_array_t?
        var threadCount: mach_msg_type_number_t = 0
        let kr = task_threads(mach_task_self_, &threadList, &threadCount)
        guard kr == KERN_SUCCESS, let threads = threadList else { return 4.5 }
        defer {
            let size = vm_size_t(Int(threadCount) * MemoryLayout<thread_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: threads), size)
        }

        var totalCPU: Double = 0
        for i in 0..<Int(threadCount) {
            var info = thread_basic_info()
            var count = mach_msg_type_number_t(THREAD_INFO_MAX)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
                }
            }
            if result == KERN_SUCCESS && (info.flags & TH_FLAGS_IDLE) == 0 {
                totalCPU += Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100.0
            }
        }
        return min(100.0, max(0.0, totalCPU))
    }

    private static func sampleMemoryMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 120.0 }
        return Double(info.resident_size) / (1024.0 * 1024.0)
    }

    private static func sampleAvailableDiskGB() -> Double {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        if let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let bytes = values.volumeAvailableCapacityForImportantUsage {
            return Double(bytes) / 1_000_000_000.0
        }
        return 0.0
    }
}
