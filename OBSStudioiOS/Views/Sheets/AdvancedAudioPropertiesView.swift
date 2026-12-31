import SwiftUI

struct AdvancedAudioPropertiesView: View {
    @ObservedObject var engine: OBSStudioEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach($engine.audioChannels) { $channel in
                    Section(channel.name) {
                        Toggle("Mute", isOn: $channel.isMuted)

                        VStack(alignment: .leading) {
                            HStack {
                                Text("Volume")
                                Spacer()
                                Text(channel.formattedDB)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(OBSYami.textMuted)
                            }
                            Slider(value: $channel.volume, in: 0...1)
                                .tint(OBSYami.primaryLight)
                        }

                        VStack(alignment: .leading) {
                            HStack {
                                Text("Gain Boost")
                                Spacer()
                                Text(String(format: "%+.1f dB", channel.gainDB))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(OBSYami.textMuted)
                            }
                            Slider(value: $channel.gainDB, in: -12...20, step: 0.5)
                                .tint(OBSYami.yellow)
                        }

                        Toggle("Mono", isOn: $channel.isMono)

                        Stepper("Sync Offset: \(channel.syncOffsetMs) ms", value: $channel.syncOffsetMs, in: -500...500, step: 10)

                        Picker("Audio Monitoring", selection: $channel.monitoringMode) {
                            ForEach(AudioMonitoringMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                    }
                    .listRowBackground(OBSYami.bgBase)
                }
            }
            .scrollContentBackground(.hidden)
            .background(OBSYami.bgWindow)
            .navigationTitle("Advanced Audio Properties")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
