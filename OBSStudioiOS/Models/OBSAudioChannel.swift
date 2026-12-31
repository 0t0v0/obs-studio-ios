import Foundation

enum AudioMonitoringMode: String, Codable, CaseIterable, Identifiable {
    case monitorOff = "Monitor Off"
    case monitorOnly = "Monitor Only (mute output)"
    case monitorAndOutput = "Monitor and Output"

    var id: String { rawValue }
}

struct OBSAudioChannel: Identifiable, Equatable {
    var id: String
    var name: String
    var isActive: Bool = true
    var isMuted: Bool = false
    /// Linear slider volume 0.0...1.0 (mapped to -60 dB ... 0 dB in OBS cubic/log curve).
    var volume: Double = 0.85
    /// Extra gain boost in dB (-12...20 dB) for Advanced Audio Properties.
    var gainDB: Double = 0.0
    /// Sync offset in ms (-500...500).
    var syncOffsetMs: Int = 0
    var isMono: Bool = false
    /// Left (-1.0) to Right (+1.0)
    var balance: Double = 0.0
    var monitoringMode: AudioMonitoringMode = .monitorOff

    /// Live metered levels in dBFS (-60...0)
    var leftLevelDB: Float = -60.0
    var rightLevelDB: Float = -60.0
    var leftPeakDB: Float = -60.0
    var rightPeakDB: Float = -60.0

    var volumeDB: Double {
        if isMuted || volume <= 0.001 {
            return -.infinity
        }
        let baseDB = 20.0 * log10(pow(volume, 2.0))
        return max(-60.0, min(20.0, baseDB + gainDB))
    }

    var formattedDB: String {
        if isMuted || volume <= 0.001 {
            return "-inf dB"
        }
        return String(format: "%.1f dB", volumeDB)
    }

    /// Effective linear gain multiplier applied to PCM samples.
    var linearGain: Float {
        if isMuted || volume <= 0.001 { return 0.0 }
        let db = volumeDB
        return Float(pow(10.0, db / 20.0))
    }

    static func defaultChannels() -> [OBSAudioChannel] {
        [
            OBSAudioChannel(id: "mic_aux", name: "Mic/Aux", isActive: true, volume: 0.92),
            OBSAudioChannel(id: "app_audio", name: "Desktop / App Audio", isActive: true, volume: 0.80)
        ]
    }
}
