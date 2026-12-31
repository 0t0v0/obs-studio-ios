import SwiftUI

struct OBSStatusBar: View {
    @ObservedObject var engine: OBSStudioEngine
    let isCompact: Bool

    var body: some View {
        HStack(spacing: isCompact ? 6 : 12) {
            Text(engine.statusMessage)
                .font(.system(size: 10))
                .foregroundColor(OBSYami.textMuted)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            // LIVE indicator & timer
            HStack(spacing: 4) {
                Circle()
                    .fill(engine.isStreaming ? OBSYami.red : OBSYami.grey2)
                    .frame(width: 7, height: 7)
                Text("LIVE: \(OBSStats.formatDuration(engine.stats.liveDurationSeconds))")
                    .font(.system(size: 10, weight: engine.isStreaming ? .semibold : .regular, design: .monospaced))
                    .foregroundColor(engine.isStreaming ? OBSYami.text : OBSYami.textMuted)
            }

            // REC indicator & timer
            HStack(spacing: 4) {
                Circle()
                    .fill(recordDotColor)
                    .frame(width: 7, height: 7)
                Text("REC: \(OBSStats.formatDuration(engine.stats.recordDurationSeconds))")
                    .font(.system(size: 10, weight: engine.isRecording ? .semibold : .regular, design: .monospaced))
                    .foregroundColor(engine.isRecording ? OBSYami.text : OBSYami.textMuted)
            }

            if !isCompact {
                Divider()
                    .frame(height: 12)
                    .background(OBSYami.border)

                Text(String(format: "CPU: %.1f%%", engine.stats.cpuUsagePercent))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(OBSYami.textSecondary)

                Text(String(format: "%.2f fps", engine.stats.currentFPS))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(OBSYami.textSecondary)

                // OBS stream health square + bitrate
                HStack(spacing: 4) {
                    Rectangle()
                        .fill(healthColor)
                        .frame(width: 9, height: 9)
                        .cornerRadius(1.5)
                    Text(String(format: "%.0f kb/s", engine.stats.currentBitrateKbps))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(OBSYami.textSecondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(OBSYami.bgBase)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(OBSYami.border),
            alignment: .top
        )
    }

    private var recordDotColor: Color {
        if !engine.isRecording { return OBSYami.grey2 }
        return engine.isRecordingPaused ? OBSYami.yellow : OBSYami.red
    }

    private var healthColor: Color {
        switch engine.stats.connectionHealth {
        case .idle: return OBSYami.grey2
        case .connecting: return OBSYami.yellow
        case .good: return OBSYami.green
        case .fair: return OBSYami.yellow
        case .poor: return OBSYami.red
        }
    }
}
