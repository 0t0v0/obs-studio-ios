import SwiftUI

enum OBSSettingsCategory: String, CaseIterable, Identifiable {
    case general = "General"
    case stream = "Stream"
    case output = "Output"
    case audio = "Audio"
    case video = "Video"
    case advanced = "Advanced"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .stream: return "dot.radiowaves.left.and.right"
        case .output: return "arrow.up.right.square.fill"
        case .audio: return "speaker.wave.2.fill"
        case .video: return "display"
        case .advanced: return "slider.horizontal.3"
        }
    }
}

/// Authentic OBS Studio Settings dialog with left category sidebar and Yami styling.
struct OBSSettingsView: View {
    @ObservedObject var engine: OBSStudioEngine
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCategory: OBSSettingsCategory = .stream
    @State private var draft: OBSSettings
    @State private var showStreamKey: Bool = false

    init(engine: OBSStudioEngine) {
        self.engine = engine
        _draft = State(initialValue: engine.settings)
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                // Authentic OBS Left Icon Sidebar
                VStack(spacing: 2) {
                    ForEach(OBSSettingsCategory.allCases) { category in
                        Button {
                            selectedCategory = category
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: category.icon)
                                    .font(.system(size: 13))
                                    .frame(width: 18)
                                Text(category.rawValue)
                                    .font(.system(size: 12, weight: selectedCategory == category ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .foregroundColor(OBSYami.text)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(selectedCategory == category ? OBSYami.primary : Color.clear)
                            .cornerRadius(OBSYami.radiusSmall)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(6)
                .frame(width: 128)
                .background(OBSYami.bgBase)
                .overlay(
                    Rectangle().frame(width: 1).foregroundColor(OBSYami.border),
                    alignment: .trailing
                )

                // Right Category Settings Panel
                Form {
                    switch selectedCategory {
                    case .general:
                        generalSection
                    case .stream:
                        streamSection
                    case .output:
                        outputSection
                    case .audio:
                        audioSection
                    case .video:
                        videoSection
                    case .advanced:
                        advancedSection
                    }
                }
                .scrollContentBackground(.hidden)
                .background(OBSYami.bgWindow)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply & OK") {
                        engine.saveSettings(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var generalSection: some View {
        Group {
            Section("Theme & Workspace") {
                HStack {
                    Text("Theme")
                    Spacer()
                    Text("Yami (Default)")
                        .foregroundColor(OBSYami.textMuted)
                }
                HStack {
                    Text("Profile")
                    Spacer()
                    TextField("Profile", text: $draft.profileName)
                        .multilineTextAlignment(.trailing)
                }
                Toggle("Keep iPhone Screen Awake", isOn: $draft.keepScreenAwake)
                Toggle("Show Safe Margins in Preview", isOn: $draft.showSafeMargins)
                Toggle("Snap Sources to Edges", isOn: $draft.snapSourcesToEdges)
            }
            .listRowBackground(OBSYami.bgBase)
        }
    }

    private var streamSection: some View {
        Group {
            Section("Destination") {
                Picker("Service", selection: $draft.streamService) {
                    ForEach(StreamServicePreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .onChange(of: draft.streamService) { newService in
                    draft.streamServerURL = newService.defaultServerURL
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Server (RTMP / RTMPS)")
                        .font(.caption)
                        .foregroundColor(OBSYami.textMuted)
                    TextField("rtmp://...", text: $draft.streamServerURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Stream Key")
                            .font(.caption)
                            .foregroundColor(OBSYami.textMuted)
                        Spacer()
                        Button(showStreamKey ? "Hide" : "Show") {
                            showStreamKey.toggle()
                        }
                        .font(.caption)
                    }
                    if showStreamKey {
                        TextField("Paste stream key", text: $draft.streamKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 13, design: .monospaced))
                    } else {
                        SecureField("Paste stream key", text: $draft.streamKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 13, design: .monospaced))
                    }
                }
            }
            .listRowBackground(OBSYami.bgBase)
        }
    }

    private var outputSection: some View {
        Group {
            Section("Streaming") {
                Stepper("Video Bitrate: \(draft.videoBitrateKbps) Kbps", value: $draft.videoBitrateKbps, in: 500...15000, step: 500)
                Picker("Audio Bitrate", selection: $draft.audioBitrateKbps) {
                    Text("96 Kbps").tag(96)
                    Text("128 Kbps").tag(128)
                    Text("160 Kbps").tag(160)
                    Text("192 Kbps").tag(192)
                    Text("256 Kbps").tag(256)
                }
                Picker("Video Encoder", selection: $draft.videoEncoder) {
                    ForEach(VideoEncoderOption.allCases) { enc in
                        Text(enc.rawValue).tag(enc)
                    }
                }
                Stepper("Keyframe Interval: \(draft.keyframeIntervalSec) s", value: $draft.keyframeIntervalSec, in: 1...5)
            }
            .listRowBackground(OBSYami.bgBase)

            Section("Recording") {
                Picker("Recording Format", selection: $draft.recordingFormat) {
                    ForEach(RecordingFormatOption.allCases) { fmt in
                        Text(fmt.rawValue).tag(fmt)
                    }
                }
                Toggle("Export Recordings to Photos Library", isOn: $draft.saveRecordingToPhotos)
                Text("Recordings are also saved in the iPhone Files app under On My iPhone → OBS Studio → Recordings.")
                    .font(.caption)
                    .foregroundColor(OBSYami.textMuted)
            }
            .listRowBackground(OBSYami.bgBase)
        }
    }

    private var audioSection: some View {
        Group {
            Section("General") {
                Picker("Sample Rate", selection: $draft.audioSampleRate) {
                    Text("44.1 kHz").tag(44100)
                    Text("48 kHz").tag(48000)
                }
                Picker("Channels", selection: $draft.audioChannels) {
                    Text("Stereo").tag(2)
                    Text("Mono").tag(1)
                }
            }
            .listRowBackground(OBSYami.bgBase)
        }
    }

    private var videoSection: some View {
        Group {
            Section("Canvas & Output") {
                Picker("Base (Canvas) Resolution", selection: $draft.baseResolution) {
                    ForEach(VideoResolutionPreset.allCases) { res in
                        Text(res.rawValue).tag(res)
                    }
                }
                Picker("Common FPS Values", selection: $draft.targetFPS) {
                    Text("24 fps").tag(24)
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
            }
            .listRowBackground(OBSYami.bgBase)
        }
    }

    private var advancedSection: some View {
        Group {
            Section("Network & Reconnect") {
                Toggle("Automatically Reconnect", isOn: $draft.reconnectAutomatically)
                Stepper("Retry Delay: \(draft.reconnectDelaySec) s", value: $draft.reconnectDelaySec, in: 1...30)
                Toggle("Low Latency Hardware Encoding", isOn: $draft.lowLatencyMode)
            }
            .listRowBackground(OBSYami.bgBase)
        }
    }
}
