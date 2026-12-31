import SwiftUI

struct AddSourceSheet: View {
    @ObservedObject var engine: OBSStudioEngine
    @Environment(\.dismiss) private var dismiss

    @State private var selectedKind: OBSSourceKind = .camera
    @State private var sourceName: String = "Video Capture Device"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                List {
                    Section("Select Source Type") {
                        ForEach(OBSSourceKind.allCases) { kind in
                            Button {
                                selectedKind = kind
                                sourceName = kind.shortName
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: kind.systemImage)
                                        .font(.system(size: 15))
                                        .foregroundColor(kind.iconColor)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(kind.rawValue)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(OBSYami.text)
                                        Text(descriptionFor(kind))
                                            .font(.system(size: 11))
                                            .foregroundColor(OBSYami.textMuted)
                                    }
                                    Spacer()
                                    if selectedKind == kind {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(OBSYami.primaryLight)
                                    }
                                }
                            }
                            .listRowBackground(selectedKind == kind ? OBSYami.primary.opacity(0.25) : OBSYami.bgBase)
                        }
                    }

                    Section("Create New") {
                        TextField("Source Name", text: $sourceName)
                            .foregroundColor(OBSYami.text)
                            .listRowBackground(OBSYami.bgBase)
                    }
                }
                .scrollContentBackground(.hidden)
                .background(OBSYami.bgWindow)
            }
            .navigationTitle("Create/Select Source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        createAndAddSource()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func createAndAddSource() {
        let name = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? selectedKind.shortName : name
        var newSource = OBSSource(name: finalName, kind: selectedKind)

        switch selectedKind {
        case .text:
            newSource.transform = OBSTransform(x: 0.10, y: 0.10, width: 0.45, height: 0.14, opacity: 1.0, rotationDegrees: 0)
            newSource.textContent = "LIVE STREAM"
        case .image:
            newSource.transform = OBSTransform(x: 0.68, y: 0.05, width: 0.28, height: 0.28, opacity: 1.0, rotationDegrees: 0)
        case .colorSource:
            newSource.fillColorHex = "#284CB8"
        default:
            newSource.transform = .fullScreen
        }

        engine.addSource(newSource)
        if selectedKind == .image || selectedKind == .text {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                engine.showSourcePropertiesSheet = true
            }
        }
    }

    private func descriptionFor(_ kind: OBSSourceKind) -> String {
        switch kind {
        case .camera: return "Capture live video from iPhone back, front, or ultra-wide camera"
        case .screenCapture: return "Capture live iPhone screen via Apple ReplayKit"
        case .text: return "Render custom styled title, badge, or ticker text overlay"
        case .image: return "Import logo, webcam frame, or overlay image from Photos"
        case .colorSource: return "Solid color background or matte panel"
        case .audioInput: return "Microphone audio input track for Audio Mixer"
        }
    }
}
