import Foundation

enum StreamConnectionHealth {
    case idle
    case connecting
    case good
    case fair
    case poor
}

struct OBSStats: Equatable {
    var cpuUsagePercent: Double = 0.0
    var memoryUsageMB: Double = 0.0
    var availableDiskGB: Double = 0.0
    var currentFPS: Double = 30.0
    var averageRenderTimeMs: Double = 4.2
    var droppedFrames: Int = 0
    var totalFramesSent: Int = 0
    var currentBitrateKbps: Double = 0.0
    var liveDurationSeconds: TimeInterval = 0
    var recordDurationSeconds: TimeInterval = 0
    var connectionHealth: StreamConnectionHealth = .idle

    var droppedPercent: Double {
        guard totalFramesSent + droppedFrames > 0 else { return 0 }
        return (Double(droppedFrames) / Double(totalFramesSent + droppedFrames)) * 100.0
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
}
