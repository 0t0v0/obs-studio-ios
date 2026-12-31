import SwiftUI

struct OBSStatsView: View {
    @ObservedObject var engine: OBSStudioEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("System & Rendering") {
                    statRow("CPU Usage", String(format: "%.1f%%", engine.stats.cpuUsagePercent))
                    statRow("Memory Usage", String(format: "%.1f MB", engine.stats.memoryUsageMB))
                    statRow("Disk Space Available", String(format: "%.1f GB", engine.stats.availableDiskGB))
                    statRow("Active FPS", String(format: "%.2f / %d", engine.stats.currentFPS, engine.settings.targetFPS))
                    statRow("Average time to render frame", String(format: "%.2f ms", engine.stats.averageRenderTimeMs))
                    statRow("Canvas Resolution", "\(engine.settings.baseResolution.width)x\(engine.settings.baseResolution.height)")
                }
                .listRowBackground(OBSYami.bgBase)

                Section("Output Telemetry") {
                    statRow("Streaming", engine.isStreaming ? "Active (\(OBSStats.formatDuration(engine.stats.liveDurationSeconds)))" : "Inactive")
                    statRow("Recording", engine.isRecording ? "Active (\(OBSStats.formatDuration(engine.stats.recordDurationSeconds)))" : "Inactive")
                    statRow("Current Bitrate", String(format: "%.0f kb/s", engine.stats.currentBitrateKbps))
                    statRow(
                        "Dropped Frames (Network)",
                        String(format: "%d / %d (%.1f%%)", engine.stats.droppedFrames, engine.stats.totalFramesSent, engine.stats.droppedPercent)
                    )
                }
                .listRowBackground(OBSYami.bgBase)
            }
            .scrollContentBackground(.hidden)
            .background(OBSYami.bgWindow)
            .navigationTitle("Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(OBSYami.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundColor(OBSYami.text)
        }
    }
}
