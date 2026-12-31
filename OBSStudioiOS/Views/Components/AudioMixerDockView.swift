import SwiftUI

struct AudioMixerDockView: View {
    @ObservedObject var engine: OBSStudioEngine

    var body: some View {
        OBSDockContainer(title: "Audio Mixer") {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(engine.audioChannels) { channel in
                        AudioChannelRow(
                            channel: channel,
                            onVolumeChange: { engine.setVolume(channelID: channel.id, volume: $0) },
                            onToggleMute: { engine.toggleMute(channelID: channel.id) },
                            onOpenProperties: { engine.showAdvancedAudioSheet = true }
                        )
                    }
                }
                .padding(6)
            }
            .background(OBSYami.bgWindow)
            .padding(4)
        } footer: {
            HStack {
                Button {
                    engine.showAdvancedAudioSheet = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(OBSToolbarIconButtonStyle())

                Text("Advanced Audio")
                    .font(.system(size: 10))
                    .foregroundColor(OBSYami.textMuted)
                Spacer()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(OBSYami.bgBase)
            .overlay(
                Rectangle().frame(height: 1).foregroundColor(OBSYami.border),
                alignment: .top
            )
        }
    }
}

private struct AudioChannelRow: View {
    let channel: OBSAudioChannel
    let onVolumeChange: (Double) -> Void
    let onToggleMute: () -> Void
    let onOpenProperties: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(channel.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(channel.isMuted ? OBSYami.textMuted : OBSYami.text)
                    .lineLimit(1)
                Spacer()
                Text(channel.formattedDB)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(OBSYami.textMuted)
            }

            // Authentic OBS 3-zone Stereo VU Meter (Green -60..-20, Yellow -20..-9, Red -9..0)
            OBSStereoVUMeter(
                leftDB: channel.leftLevelDB,
                rightDB: channel.rightLevelDB,
                leftPeakDB: channel.leftPeakDB,
                rightPeakDB: channel.rightPeakDB,
                isMuted: channel.isMuted
            )

            // dB Scale labels
            HStack {
                ForEach(["-60", "-40", "-20", "-9", "0"], id: \.self) { label in
                    Text(label)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundColor(OBSYami.textMuted.opacity(0.7))
                    if label != "0" { Spacer() }
                }
            }

            // Volume Slider + Mute + Options
            HStack(spacing: 6) {
                Slider(
                    value: Binding(
                        get: { channel.volume },
                        set: { onVolumeChange($0) }
                    ),
                    in: 0...1
                )
                .tint(channel.isMuted ? OBSYami.grey1 : OBSYami.primaryLight)

                Button(action: onToggleMute) {
                    Image(systemName: channel.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 12))
                        .foregroundColor(channel.isMuted ? OBSYami.red : OBSYami.textSecondary)
                        .frame(width: 24, height: 22)
                        .background(OBSYami.bgControl)
                        .cornerRadius(3)
                }
                .buttonStyle(.plain)

                Button(action: onOpenProperties) {
                    Image(systemName: "ellipsis")
                        .rotationEffect(.degrees(90))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(OBSYami.textSecondary)
                        .frame(width: 18, height: 22)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(OBSYami.bgBase)
        .cornerRadius(OBSYami.radiusSmall)
        .overlay(
            RoundedRectangle(cornerRadius: OBSYami.radiusSmall)
                .stroke(OBSYami.border, lineWidth: 1)
        )
    }
}

private struct OBSStereoVUMeter: View {
    let leftDB: Float
    let rightDB: Float
    let leftPeakDB: Float
    let rightPeakDB: Float
    let isMuted: Bool

    var body: some View {
        VStack(spacing: 2) {
            singleBar(levelDB: leftDB, peakDB: leftPeakDB)
            singleBar(levelDB: rightDB, peakDB: rightPeakDB)
        }
        .frame(height: 10)
    }

    private func singleBar(levelDB: Float, peakDB: Float) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let normLevel = normalized(levelDB)
            let normPeak = normalized(peakDB)

            // OBS zone thresholds: -60..-20 (66.7%), -20..-9 (18.3%), -9..0 (15.0%)
            let greenEnd = w * 0.667
            let yellowEnd = w * 0.850
            let activeW = isMuted ? 0 : w * normLevel

            ZStack(alignment: .leading) {
                // Dim background zones (exact OBS Yami meter backdrop)
                HStack(spacing: 0) {
                    Rectangle().fill(OBSYami.greenDark.opacity(0.22)).frame(width: greenEnd)
                    Rectangle().fill(OBSYami.yellow.opacity(0.22)).frame(width: yellowEnd - greenEnd)
                    Rectangle().fill(OBSYami.red.opacity(0.22)).frame(width: max(0, w - yellowEnd))
                }

                // Active lit level clipped to activeW
                HStack(spacing: 0) {
                    Rectangle().fill(OBSYami.green).frame(width: greenEnd)
                    Rectangle().fill(OBSYami.yellow).frame(width: yellowEnd - greenEnd)
                    Rectangle().fill(OBSYami.red).frame(width: max(0, w - yellowEnd))
                }
                .mask(
                    HStack(spacing: 0) {
                        Rectangle().frame(width: activeW)
                        Spacer(minLength: 0)
                    }
                )

                // Peak hold tick
                if !isMuted && normPeak > 0.02 {
                    Rectangle()
                        .fill(peakColor(normPeak))
                        .frame(width: 2)
                        .offset(x: min(w - 2, max(0, w * normPeak - 1)))
                }
            }
            .cornerRadius(1.5)
        }
        .frame(height: 4)
    }

    private func normalized(_ db: Float) -> CGFloat {
        let clamped = max(-60.0, min(0.0, db))
        return CGFloat((clamped + 60.0) / 60.0)
    }

    private func peakColor(_ norm: CGFloat) -> Color {
        if norm >= 0.85 { return OBSYami.red }
        if norm >= 0.667 { return OBSYami.yellow }
        return OBSYami.green
    }
}
