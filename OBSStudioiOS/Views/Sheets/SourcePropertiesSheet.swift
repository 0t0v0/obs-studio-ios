import PhotosUI
import SwiftUI

struct SourcePropertiesSheet: View {
    @ObservedObject var engine: OBSStudioEngine
    @Environment(\.dismiss) private var dismiss

    @State private var draft: OBSSource
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var textColor: Color
    @State private var textBgColor: Color
    @State private var fillColor: Color

    init(engine: OBSStudioEngine, source: OBSSource) {
        self.engine = engine
        _draft = State(initialValue: source)
        _textColor = State(initialValue: Color(hexString: source.textColorHex))
        _textBgColor = State(initialValue: Color(hexString: source.textBackgroundHex))
        _fillColor = State(initialValue: Color(hexString: source.fillColorHex))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("General") {
                    HStack {
                        Text("Name")
                        Spacer()
                        TextField("Source Name", text: $draft.name)
                            .multilineTextAlignment(.trailing)
                    }
                    Toggle("Visible", isOn: $draft.isVisible)
                    Toggle("Locked on Canvas", isOn: $draft.isLocked)
                }
                .listRowBackground(OBSYami.bgBase)

                // Kind-specific Properties
                switch draft.kind {
                case .camera:
                    Section("Video Capture Device Properties") {
                        Picker("Device", selection: $draft.cameraPosition) {
                            ForEach(CameraPositionOption.allCases) { pos in
                                Text(pos.rawValue).tag(pos)
                            }
                        }
                        Toggle("Flip Horizontally (Mirror)", isOn: $draft.mirrorCamera)
                    }
                    .listRowBackground(OBSYami.bgBase)

                case .screenCapture:
                    Section("Display Capture (ReplayKit)") {
                        Button(engine.isScreenCapturing ? "Manage Active Screen Broadcast..." : "Open Screen Broadcast Picker...") {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                engine.showScreenCaptureSheet = true
                            }
                        }
                        .foregroundColor(engine.isScreenCapturing ? OBSYami.red : OBSYami.primaryLighter)
                    }
                    .listRowBackground(OBSYami.bgBase)

                case .text:
                    Section("Text (FreeType 2) Properties") {
                        TextField("Text Content", text: $draft.textContent, axis: .vertical)
                            .lineLimit(2...5)
                        VStack(alignment: .leading) {
                            Text("Font Size: \(Int(draft.fontSize)) pt")
                                .font(.caption)
                                .foregroundColor(OBSYami.textMuted)
                            Slider(value: $draft.fontSize, in: 16...140, step: 2)
                        }
                        ColorPicker("Text Color", selection: $textColor, supportsOpacity: false)
                        ColorPicker("Background Color", selection: $textBgColor, supportsOpacity: false)
                        VStack(alignment: .leading) {
                            Text("Background Opacity: \(Int(draft.textBackgroundOpacity * 100))%")
                                .font(.caption)
                                .foregroundColor(OBSYami.textMuted)
                            Slider(value: $draft.textBackgroundOpacity, in: 0...1)
                        }
                    }
                    .listRowBackground(OBSYami.bgBase)

                case .image:
                    Section("Image File") {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label(
                                draft.imageFileName == nil ? "Browse Photo Library..." : "Replace Image (\(draft.imageFileName ?? ""))",
                                systemImage: "photo.on.rectangle"
                            )
                            .foregroundColor(OBSYami.primaryLighter)
                        }
                    }
                    .listRowBackground(OBSYami.bgBase)

                case .colorSource:
                    Section("Color Source") {
                        ColorPicker("Color", selection: $fillColor, supportsOpacity: false)
                    }
                    .listRowBackground(OBSYami.bgBase)

                case .audioInput:
                    Section("Audio Device") {
                        Text("Using iPhone Built-in / Connected Microphone")
                            .font(.caption)
                            .foregroundColor(OBSYami.textMuted)
                        Button("Open Advanced Audio Properties") {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                engine.showAdvancedAudioSheet = true
                            }
                        }
                    }
                    .listRowBackground(OBSYami.bgBase)
                }

                if draft.kind.isVisual {
                    Section("Transform & Compositing") {
                        sliderRow("Position X", value: $draft.transform.x, range: -0.5...0.95, format: "%.2f")
                        sliderRow("Position Y", value: $draft.transform.y, range: -0.5...0.95, format: "%.2f")
                        sliderRow("Width", value: $draft.transform.width, range: 0.08...1.0, format: "%.2f")
                        sliderRow("Height", value: $draft.transform.height, range: 0.06...1.0, format: "%.2f")
                        sliderRow("Opacity", value: $draft.transform.opacity, range: 0.0...1.0, format: "%.2f")
                        sliderRow("Rotation (°)", value: $draft.transform.rotationDegrees, range: -180...180, format: "%.0f°")

                        Button("Reset Transform (Fit to Screen)") {
                            draft.transform = .fullScreen
                        }
                        .foregroundColor(OBSYami.primaryLighter)
                    }
                    .listRowBackground(OBSYami.bgBase)
                }
            }
            .scrollContentBackground(.hidden)
            .background(OBSYami.bgWindow)
            .navigationTitle("Properties for '\(draft.name)'")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        draft.textColorHex = textColor.toHexString()
                        draft.textBackgroundHex = textBgColor.toHexString()
                        draft.fillColorHex = fillColor.toHexString()
                        engine.updateSource(draft)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onChange(of: selectedPhotoItem) { newItem in
                guard let item = newItem else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let savedName = engine.saveImportedImageData(data) {
                        draft.imageFileName = savedName
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(OBSYami.textMuted)
            }
            Slider(value: value, in: range)
                .tint(OBSYami.primaryLight)
        }
    }
}
