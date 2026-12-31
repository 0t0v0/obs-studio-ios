import SwiftUI

struct TransitionsDockView: View {
    @ObservedObject var engine: OBSStudioEngine

    var body: some View {
        OBSDockContainer(title: "Scene Transitions") {
            VStack(alignment: .leading, spacing: 8) {
                Menu {
                    ForEach(OBSTransitionKind.allCases) { kind in
                        Button {
                            engine.transitionKind = kind
                        } label: {
                            HStack {
                                Text(kind.rawValue)
                                if engine.transitionKind == kind {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(engine.transitionKind.rawValue)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OBSYami.text)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10))
                            .foregroundColor(OBSYami.textMuted)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(OBSYami.bgControl)
                    .overlay(
                        RoundedRectangle(cornerRadius: OBSYami.radiusSmall)
                            .stroke(OBSYami.borderLight, lineWidth: 1)
                    )
                    .cornerRadius(OBSYami.radiusSmall)
                }

                HStack(spacing: 6) {
                    Text("Duration")
                        .font(.system(size: 11))
                        .foregroundColor(OBSYami.textSecondary)

                    Spacer()

                    HStack(spacing: 4) {
                        Button {
                            engine.transitionDurationMs = max(0, engine.transitionDurationMs - 50)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(OBSYami.text)
                                .frame(width: 20, height: 22)
                                .background(OBSYami.bgControl)
                                .cornerRadius(3)
                        }
                        .buttonStyle(.plain)

                        Text("\(engine.transitionDurationMs) ms")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(OBSYami.text)
                            .frame(minWidth: 46)

                        Button {
                            engine.transitionDurationMs = min(2000, engine.transitionDurationMs + 50)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(OBSYami.text)
                                .frame(width: 20, height: 22)
                                .background(OBSYami.bgControl)
                                .cornerRadius(3)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(8)
        }
    }
}
