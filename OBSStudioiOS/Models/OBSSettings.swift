import Foundation

enum StreamServicePreset: String, Codable, CaseIterable, Identifiable {
    case youtube = "YouTube - RTMPS / RTMP"
    case twitch = "Twitch"
    case kick = "Kick"
    case facebook = "Facebook Live"
    case custom = "Custom..."

    var id: String { rawValue }

    var defaultServerURL: String {
        switch self {
        case .youtube: return "rtmp://a.rtmp.youtube.com/live2"
        case .twitch: return "rtmp://live.twitch.tv/app"
        case .kick: return "rtmp://fa723fc1b171.global-contribute.live-video.net/app"
        case .facebook: return "rtmp://live-api-s.facebook.com:80/rtmp"
        case .custom: return "rtmp://192.168.1.100:1935/live"
        }
    }
}

enum VideoResolutionPreset: String, Codable, CaseIterable, Identifiable {
    case p1080Landscape = "1920x1080 (16:9)"
    case p720Landscape = "1280x720 (16:9)"
    case p1080Portrait = "1080x1920 (9:16 Vertical)"
    case p720Portrait = "720x1280 (9:16 Vertical)"

    var id: String { rawValue }

    var width: Int {
        switch self {
        case .p1080Landscape: return 1920
        case .p720Landscape: return 1280
        case .p1080Portrait: return 1080
        case .p720Portrait: return 720
        }
    }

    var height: Int {
        switch self {
        case .p1080Landscape: return 1080
        case .p720Landscape: return 720
        case .p1080Portrait: return 1920
        case .p720Portrait: return 1280
        }
    }

    var aspectRatio: CGFloat {
        CGFloat(width) / CGFloat(height)
    }
}

enum RecordingFormatOption: String, Codable, CaseIterable, Identifiable {
    case mp4 = "MPEG-4 (.mp4)"
    case mov = "QuickTime (.mov)"

    var id: String { rawValue }
    var fileExtension: String {
        switch self {
        case .mp4: return "mp4"
        case .mov: return "mov"
        }
    }
}

enum VideoEncoderOption: String, Codable, CaseIterable, Identifiable {
    case h264 = "Apple VT H264 Hardware Encoder"
    case hevc = "Apple VT HEVC Hardware Encoder"

    var id: String { rawValue }
}

struct OBSSettings: Codable, Equatable {
    // General
    var profileName: String = "Untitled"
    var sceneCollectionName: String = "Untitled"
    var confirmStartStream: Bool = false
    var confirmStopStream: Bool = true
    var keepScreenAwake: Bool = true
    var showSafeMargins: Bool = false
    var snapSourcesToEdges: Bool = true

    // Stream
    var streamService: StreamServicePreset = .youtube
    var streamServerURL: String = StreamServicePreset.youtube.defaultServerURL
    var streamKey: String = ""

    // Output
    var videoBitrateKbps: Int = 4500
    var audioBitrateKbps: Int = 160
    var keyframeIntervalSec: Int = 2
    var videoEncoder: VideoEncoderOption = .h264
    var recordingFormat: RecordingFormatOption = .mp4
    var saveRecordingToPhotos: Bool = true

    // Audio
    var audioSampleRate: Int = 44100
    var audioChannels: Int = 2

    // Video
    var baseResolution: VideoResolutionPreset = .p720Landscape
    var targetFPS: Int = 30

    // Advanced
    var reconnectAutomatically: Bool = true
    var reconnectDelaySec: Int = 5
    var lowLatencyMode: Bool = true

    private static let storageKey = "obs_studio_ios_settings_v1"

    static func load() -> OBSSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(OBSSettings.self, from: data) else {
            return OBSSettings()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
