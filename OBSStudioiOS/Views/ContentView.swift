import SwiftUI
import UIKit

enum PortraitDockTab: String, CaseIterable, Identifiable {
    case scenesSources = "Scenes & Sources"
    case audioMixer = "Audio Mixer"
    case controls = "Controls & Trans."

    var id: String { rawValue }
}

struct ContentView: View {
    @StateObject private var engine = OBSStudioEngine()
    @State private var portraitTab: PortraitDockTab = .scenesSources

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            VStack(spacing: 0) {
                OBSMenuBar(engine: engine, isCompact: !isLandscape)

                if isLandscape {
                    landscapeOBSDesktopLayout(totalHeight: geo.size.height)
                } else {
                    portraitResponsiveLayout(totalHeight: geo.size.height)
                }

                OBSStatusBar(engine: engine, isCompact: !isLandscape)
            }
            .background(OBSYami.bgWindow.ignoresSafeArea())
            .onChange(of: isLandscape) { newLandscape in
                notifyOrientation(isLandscape: newLandscape)
            }
            .onAppear {
                engine.startIfNeeded()
                notifyOrientation(isLandscape: isLandscape)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $engine.showAddSourceSheet) {
            AddSourceSheet(engine: engine)
        }
        .sheet(isPresented: $engine.showSourcePropertiesSheet) {
            if let src = engine.selectedSource {
                SourcePropertiesSheet(engine: engine, source: src)
            }
        }
        .sheet(isPresented: $engine.showSettingsSheet) {
            OBSSettingsView(engine: engine)
        }
        .sheet(isPresented: $engine.showStatsSheet) {
            OBSStatsView(engine: engine)
        }
        .sheet(isPresented: $engine.showAdvancedAudioSheet) {
            AdvancedAudioPropertiesView(engine: engine)
        }
        .sheet(isPresented: $engine.showScreenCaptureSheet) {
            ScreenCaptureSheet(engine: engine)
        }
    }

    // MARK: - Landscape: Exact Desktop OBS Studio 5-Dock Layout
    private func landscapeOBSDesktopLayout(totalHeight: CGFloat) -> some View {
        let dockHeight = max(145, min(200, totalHeight * 0.43))

        return VStack(spacing: 4) {
            // Top Preview Canvas (or Studio Mode split)
            OBSPreviewCanvas(engine: engine)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Authentic 5-column OBS Studio Bottom Docks Row
            HStack(spacing: 4) {
                ScenesDockView(engine: engine)
                    .frame(minWidth: 115, maxWidth: .infinity)

                SourcesDockView(engine: engine)
                    .frame(minWidth: 135, maxWidth: .infinity)

                AudioMixerDockView(engine: engine)
                    .frame(minWidth: 165, maxWidth: .infinity)

                TransitionsDockView(engine: engine)
                    .frame(width: 138)

                ControlsDockView(engine: engine, isCompact: true)
                    .frame(width: 138)
            }
            .frame(height: dockHeight)
            .padding(.horizontal, 4)
            .padding(.bottom, 4)
        }
    }

    // MARK: - Portrait: Responsive OBS Studio Layout
    private func portraitResponsiveLayout(totalHeight: CGFloat) -> some View {
        VStack(spacing: 4) {
            // Live Preview Canvas (top ~42%)
            OBSPreviewCanvas(engine: engine)
                .frame(height: max(210, totalHeight * 0.38))

            // Quick OBS Action Strip (Stream / Rec / Studio / Settings) always reachable in Portrait
            HStack(spacing: 6) {
                Button {
                    engine.toggleStreaming()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(engine.isStreaming ? OBSYami.red : OBSYami.grey1)
                            .frame(width: 6, height: 6)
                        Text(engine.isStreaming ? "Stop Live" : "Stream")
                    }
                }
                .buttonStyle(OBSButtonStyle(isActive: engine.isStreaming, isCompact: true))

                Button {
                    engine.toggleRecording()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(engine.isRecording ? OBSYami.red : OBSYami.grey1)
                            .frame(width: 6, height: 6)
                        Text(engine.isRecording ? "Stop Rec" : "Record")
                    }
                }
                .buttonStyle(OBSButtonStyle(isActive: engine.isRecording, isCompact: true))

                Button {
                    engine.toggleScreenCapture()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                            .font(.system(size: 10))
                        Text("Screen")
                    }
                }
                .buttonStyle(OBSButtonStyle(isActive: engine.isScreenCapturing, isCompact: true))

                Button {
                    engine.isStudioMode.toggle()
                } label: {
                    Text("Studio")
                }
                .buttonStyle(OBSButtonStyle(isActive: engine.isStudioMode, isCompact: true))

                Button {
                    engine.showSettingsSheet = true
                } label: {
                    Image(systemName: "gearshape.fill")
                }
                .buttonStyle(OBSButtonStyle(isCompact: true))
                .frame(width: 36)
            }
            .padding(.horizontal, 6)

            // Dock Switcher Segmented Bar (Yami styled)
            HStack(spacing: 4) {
                ForEach(PortraitDockTab.allCases) { tab in
                    Button {
                        portraitTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: portraitTab == tab ? .semibold : .medium))
                            .foregroundColor(portraitTab == tab ? OBSYami.text : OBSYami.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(portraitTab == tab ? OBSYami.primary : OBSYami.bgBase)
                            .cornerRadius(OBSYami.radiusSmall)
                            .overlay(
                                RoundedRectangle(cornerRadius: OBSYami.radiusSmall)
                                    .stroke(OBSYami.border, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)

            // Active Dock Area
            Group {
                switch portraitTab {
                case .scenesSources:
                    HStack(spacing: 4) {
                        ScenesDockView(engine: engine)
                        SourcesDockView(engine: engine)
                    }
                case .audioMixer:
                    AudioMixerDockView(engine: engine)
                case .controls:
                    HStack(spacing: 4) {
                        TransitionsDockView(engine: engine)
                        ControlsDockView(engine: engine)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 4)
            .frame(maxHeight: .infinity)
        }
    }

    private func notifyOrientation(isLandscape: Bool) {
        let orientation = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }
            .first ?? (isLandscape ? .landscapeRight : .portrait)
        engine.updateDeviceOrientation(isLandscape: isLandscape, interfaceOrientation: orientation)
    }
}
