import SwiftUI

struct SourcesDockView: View {
    @ObservedObject var engine: OBSStudioEngine

    var body: some View {
        OBSDockContainer(title: "Sources") {
            ScrollView {
                LazyVStack(spacing: 1) {
                    if let scene = engine.activeEditableScene {
                        ForEach(scene.sources) { source in
                            let isSelected = source.id == engine.selectedSourceID
                            HStack(spacing: 6) {
                                Image(systemName: source.kind.systemImage)
                                    .font(.system(size: 11))
                                    .foregroundColor(source.isVisible ? source.kind.iconColor : OBSYami.textMuted)
                                    .frame(width: 14)

                                Text(source.name)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                    .foregroundColor(source.isVisible ? OBSYami.text : OBSYami.textMuted)
                                    .lineLimit(1)

                                Spacer(minLength: 2)

                                // Eye visibility button
                                Button {
                                    engine.toggleSourceVisibility(source.id)
                                } label: {
                                    Image(systemName: source.isVisible ? "eye" : "eye.slash")
                                        .font(.system(size: 11))
                                        .foregroundColor(source.isVisible ? OBSYami.textSecondary : OBSYami.textMuted)
                                }
                                .buttonStyle(.plain)

                                // Lock button
                                Button {
                                    engine.toggleSourceLock(source.id)
                                } label: {
                                    Image(systemName: source.isLocked ? "lock.fill" : "lock.open")
                                        .font(.system(size: 10))
                                        .foregroundColor(source.isLocked ? OBSYami.yellow : OBSYami.textMuted.opacity(0.6))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .background(isSelected ? OBSYami.primary : Color.clear)
                            .cornerRadius(OBSYami.radiusSmall)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                engine.selectedSourceID = source.id
                            }
                            .onTapGesture(count: 2) {
                                engine.selectedSourceID = source.id
                                engine.showSourcePropertiesSheet = true
                            }
                        }
                    }
                }
                .padding(4)
            }
            .background(OBSYami.bgWindow)
            .padding(4)
        } footer: {
            HStack(spacing: 2) {
                Button {
                    engine.showAddSourceSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(OBSToolbarIconButtonStyle())

                Button {
                    engine.removeSelectedSource()
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(OBSToolbarIconButtonStyle(isEnabled: engine.selectedSource != nil))
                .disabled(engine.selectedSource == nil)

                Button {
                    engine.showSourcePropertiesSheet = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(OBSToolbarIconButtonStyle(isEnabled: engine.selectedSource != nil))
                .disabled(engine.selectedSource == nil)

                Divider()
                    .frame(height: 14)
                    .background(OBSYami.border)
                    .padding(.horizontal, 3)

                Button {
                    engine.moveSelectedSource(up: true)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(OBSToolbarIconButtonStyle(isEnabled: engine.selectedSource != nil))
                .disabled(engine.selectedSource == nil)

                Button {
                    engine.moveSelectedSource(up: false)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(OBSToolbarIconButtonStyle(isEnabled: engine.selectedSource != nil))
                .disabled(engine.selectedSource == nil)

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
