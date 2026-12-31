import SwiftUI

struct ScenesDockView: View {
    @ObservedObject var engine: OBSStudioEngine
    @State private var showAddAlert = false
    @State private var newSceneName = ""

    var body: some View {
        OBSDockContainer(title: "Scenes") {
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(engine.scenes) { scene in
                        let isSelected = scene.id == engine.activeEditableSceneID
                        let isProgram = scene.id == engine.programSceneID && engine.isStudioMode

                        Button {
                            engine.selectScene(scene)
                        } label: {
                            HStack(spacing: 6) {
                                Text(scene.name)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                    .foregroundColor(OBSYami.text)
                                    .lineLimit(1)
                                Spacer()
                                if isProgram {
                                    Text("PGM")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(OBSYami.red)
                                        .cornerRadius(2)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(isSelected ? OBSYami.primary : Color.clear)
                            .cornerRadius(OBSYami.radiusSmall)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
            }
            .background(OBSYami.bgWindow)
            .padding(4)
        } footer: {
            HStack(spacing: 2) {
                Button {
                    newSceneName = "Scene \(engine.scenes.count + 1)"
                    showAddAlert = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(OBSToolbarIconButtonStyle())

                Button {
                    engine.removeSelectedScene()
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(OBSToolbarIconButtonStyle(isEnabled: engine.scenes.count > 1))
                .disabled(engine.scenes.count <= 1)

                Divider()
                    .frame(height: 14)
                    .background(OBSYami.border)
                    .padding(.horizontal, 3)

                Button {
                    engine.moveSelectedScene(up: true)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(OBSToolbarIconButtonStyle())

                Button {
                    engine.moveSelectedScene(up: false)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(OBSToolbarIconButtonStyle())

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
        .alert("Add Scene", isPresented: $showAddAlert) {
            TextField("Scene name", text: $newSceneName)
            Button("OK") {
                let trimmed = newSceneName.trimmingCharacters(in: .whitespacesAndNewlines)
                engine.addScene(named: trimmed.isEmpty ? nil : trimmed)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please enter the name of the scene")
        }
    }
}
