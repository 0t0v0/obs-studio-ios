import SwiftUI

struct ControlsDockView: View {
    @ObservedObject var engine: OBSStudioEngine
    var isCompact: Bool = false

    var body: some View {
        OBSDockContainer(title: "Controls") {
            ScrollView {
                VStack(spacing: 5) {
                    // Start / Stop Streaming
                    Button {
                        engine.toggleStreaming()
                    } label: {
                        HStack(spacing: 5) {
                            if engine.isStreaming {
                                Circle()
                                    .fill(OBSYami.red)
                                    .frame(width: 7, height: 7)
                            }
                            Text(engine.isStreaming ? "Stop Streaming" : "Start Streaming")
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(OBSButtonStyle(isActive: engine.isStreaming, isCompact: isCompact))

                    // Start / Stop Recording (+ OBS inline Pause button when recording)
                    HStack(spacing: 4) {
                        Button {
                            engine.toggleRecording()
                        } label: {
                            HStack(spacing: 5) {
                                if engine.isRecording {
                                    Circle()
                                        .fill(engine.isRecordingPaused ? OBSYami.yellow : OBSYami.red)
                                        .frame(width: 7, height: 7)
                                }
                                Text(engine.isRecording ? "Stop Recording" : "Start Recording")
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(OBSButtonStyle(isActive: engine.isRecording, isCompact: isCompact))

                        if engine.isRecording {
                            Button {
                                engine.toggleRecordingPause()
                            } label: {
                                Image(systemName: engine.isRecordingPaused ? "play.fill" : "pause.fill")
                                    .frame(width: 18)
                            }
                            .buttonStyle(OBSButtonStyle(isActive: engine.isRecordingPaused, isCompact: isCompact))
                            .frame(width: 34)
                        }
                    }

                    // Screen Capture (ReplayKit)
                    Button {
                        engine.toggleScreenCapture()
                    } label: {
                        Text(engine.isScreenCapturing ? "Stop Screen Cap" : "Screen Capture")
                            .lineLimit(1)
                    }
                    .buttonStyle(OBSButtonStyle(isActive: engine.isScreenCapturing, isCompact: isCompact))

                    // Studio Mode
                    Button {
                        engine.isStudioMode.toggle()
                    } label: {
                        Text("Studio Mode")
                            .lineLimit(1)
                    }
                    .buttonStyle(OBSButtonStyle(isActive: engine.isStudioMode, isCompact: isCompact))

                    // Settings
                    Button {
                        engine.showSettingsSheet = true
                    } label: {
                        Text("Settings")
                            .lineLimit(1)
                    }
                    .buttonStyle(OBSButtonStyle(isCompact: isCompact))

                    // Stats
                    Button {
                        engine.showStatsSheet = true
                    } label: {
                        Text("Stats")
                            .lineLimit(1)
                    }
                    .buttonStyle(OBSButtonStyle(isCompact: isCompact))
                }
                .padding(6)
            }
        }
    }
}
