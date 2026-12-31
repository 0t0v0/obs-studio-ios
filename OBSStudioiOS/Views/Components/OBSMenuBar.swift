import SwiftUI

/// Authentic OBS Studio top menu bar (File, Edit, View, Profile, Scene Collection, Tools, Help).
struct OBSMenuBar: View {
    @ObservedObject var engine: OBSStudioEngine
    let isCompact: Bool

    var body: some View {
        HStack(spacing: isCompact ? 6 : 10) {
            // OBS Studio mini badge
            HStack(spacing: 5) {
                Image(systemName: "record.circle.fill")
                    .font(.system(size: 12))
                    .foregroundColor(engine.isStreaming ? OBSYami.red : OBSYami.textSecondary)
                if !isCompact {
                    Text("OBS 31.0")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(OBSYami.text)
                }
            }
            .padding(.trailing, 4)

            // File Menu
            Menu("File") {
                Button("Settings...") { engine.showSettingsSheet = true }
                Divider()
                Button(engine.isRecording ? "Stop Recording" : "Start Recording") {
                    engine.toggleRecording()
                }
                Button(engine.isStreaming ? "Stop Streaming" : "Start Streaming") {
                    engine.toggleStreaming()
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(OBSYami.textSecondary)

            // Edit Menu
            Menu("Edit") {
                Button("Transform → Fit to Screen") {
                    engine.fitSelectedSourceToScreen()
                }
                .disabled(engine.selectedSource == nil)

                Button("Source Properties...") {
                    if engine.selectedSource != nil {
                        engine.showSourcePropertiesSheet = true
                    }
                }
                .disabled(engine.selectedSource == nil)

                Divider()
                Button("Advanced Audio Properties") {
                    engine.showAdvancedAudioSheet = true
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(OBSYami.textSecondary)

            // View Menu
            Menu("View") {
                Button(engine.isStudioMode ? "Exit Studio Mode" : "Studio Mode") {
                    engine.isStudioMode.toggle()
                }
                Button(engine.isPreviewLocked ? "Unlock Preview" : "Lock Preview") {
                    engine.isPreviewLocked.toggle()
                }
                Button("Stats") {
                    engine.showStatsSheet = true
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(OBSYami.textSecondary)

            if !isCompact {
                // Profile Menu
                Menu("Profile") {
                    Text("Current: \(engine.settings.profileName)")
                    Divider()
                    Button("1080p 16:9 Landscape") {
                        var s = engine.settings
                        s.baseResolution = .p1080Landscape
                        engine.saveSettings(s)
                    }
                    Button("720p 16:9 Landscape") {
                        var s = engine.settings
                        s.baseResolution = .p720Landscape
                        engine.saveSettings(s)
                    }
                    Button("1080p 9:16 Vertical (TikTok/Shorts)") {
                        var s = engine.settings
                        s.baseResolution = .p1080Portrait
                        engine.saveSettings(s)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(OBSYami.textSecondary)

                // Scene Collection Menu
                Menu("Scene Collection") {
                    Text("Collection: \(engine.settings.sceneCollectionName)")
                    Divider()
                    Button("New Scene") {
                        engine.addScene()
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(OBSYami.textSecondary)

                // Tools Menu
                Menu("Tools") {
                    Button(engine.isScreenCapturing ? "Stop ReplayKit Screen Capture" : "Start ReplayKit Screen Capture") {
                        engine.toggleScreenCapture()
                    }
                    Button("Stats Monitor") {
                        engine.showStatsSheet = true
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(OBSYami.textSecondary)
            }

            Spacer(minLength: 4)

            // Quick right-side indicators (Resolution + Quick Settings)
            Text("\(engine.settings.baseResolution.width)×\(engine.settings.baseResolution.height)")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(OBSYami.textMuted)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(OBSYami.bgWindow)
                .cornerRadius(3)

            Button {
                engine.showSettingsSheet = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12))
                    .foregroundColor(OBSYami.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(OBSYami.bgBase)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(OBSYami.border),
            alignment: .bottom
        )
    }
}
