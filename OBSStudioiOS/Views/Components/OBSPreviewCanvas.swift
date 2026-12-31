import SwiftUI

/// Live OBS Preview Canvas with interactive red selection handles and Studio Mode dual Preview/Program split.
struct OBSPreviewCanvas: View {
    @ObservedObject var engine: OBSStudioEngine

    var body: some View {
        ZStack {
            OBSYami.bgPreview

            if engine.isStudioMode {
                studioModeLayout
            } else {
                singlePreviewLayout
            }
        }
        .clipped()
    }

    private var singlePreviewLayout: some View {
        VStack(spacing: 0) {
            CanvasFrameView(
                cgImage: engine.programPreviewImage,
                aspectRatio: engine.settings.baseResolution.aspectRatio,
                scene: engine.programScene,
                selectedSourceID: engine.selectedSourceID,
                isInteractive: !engine.isPreviewLocked,
                showSafeMargins: engine.settings.showSafeMargins,
                label: nil,
                accentLabelColor: OBSYami.textMuted,
                onSelectSource: { engine.selectedSourceID = $0 },
                onUpdateTransform: { id, transform in
                    engine.updateSourceTransform(sourceID: id, transform: transform)
                }
            )
            .padding(6)
        }
    }

    private var studioModeLayout: some View {
        HStack(spacing: 6) {
            // Left: Preview (Editable)
            CanvasFrameView(
                cgImage: engine.studioPreviewImage ?? engine.programPreviewImage,
                aspectRatio: engine.settings.baseResolution.aspectRatio,
                scene: engine.previewScene,
                selectedSourceID: engine.selectedSourceID,
                isInteractive: !engine.isPreviewLocked,
                showSafeMargins: engine.settings.showSafeMargins,
                label: "Preview: \(engine.previewScene?.name ?? "")",
                accentLabelColor: OBSYami.teal,
                onSelectSource: { engine.selectedSourceID = $0 },
                onUpdateTransform: { id, transform in
                    engine.updateSourceTransform(sourceID: id, transform: transform)
                }
            )

            // Center: OBS Studio Mode Transition Bar & T-Bar
            VStack(spacing: 8) {
                Button {
                    engine.executeStudioTransition()
                } label: {
                    Text("Transition")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .buttonStyle(OBSButtonStyle(isActive: true, isCompact: true))

                Text(engine.transitionKind.rawValue)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(OBSYami.textMuted)

                // T-Bar Slider (vertical)
                VStack(spacing: 2) {
                    Text("T-Bar")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(OBSYami.textMuted)
                    Slider(value: $engine.tBarProgress, in: 0...1) { editing in
                        if !editing && engine.tBarProgress > 0.85 {
                            engine.executeStudioTransition()
                        } else if !editing && engine.tBarProgress < 0.15 {
                            engine.tBarProgress = 0
                        }
                    }
                    .tint(OBSYami.primaryLight)
                }
            }
            .frame(width: 86)
            .padding(.horizontal, 4)

            // Right: Program (Live Output)
            CanvasFrameView(
                cgImage: engine.programPreviewImage,
                aspectRatio: engine.settings.baseResolution.aspectRatio,
                scene: engine.programScene,
                selectedSourceID: nil,
                isInteractive: false,
                showSafeMargins: false,
                label: "Program: \(engine.programScene?.name ?? "")",
                accentLabelColor: engine.isStreaming ? OBSYami.red : OBSYami.green,
                onSelectSource: { _ in },
                onUpdateTransform: { _, _ in }
            )
        }
        .padding(6)
    }
}

private struct CanvasFrameView: View {
    let cgImage: CGImage?
    let aspectRatio: CGFloat
    let scene: OBSScene?
    let selectedSourceID: UUID?
    let isInteractive: Bool
    let showSafeMargins: Bool
    let label: String?
    let accentLabelColor: Color
    let onSelectSource: (UUID?) -> Void
    let onUpdateTransform: (UUID, OBSTransform) -> Void

    @State private var dragStartTransform: OBSTransform?
    @State private var resizeStartTransform: OBSTransform?

    var body: some View {
        VStack(spacing: 3) {
            if let label = label {
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(accentLabelColor)
                    .lineLimit(1)
            }

            GeometryReader { geo in
                let fitted = fittedSize(in: geo.size, aspect: aspectRatio)
                ZStack {
                    // Black video canvas
                    Rectangle()
                        .fill(Color.black)

                    if let cgImage = cgImage {
                        Image(decorative: cgImage, scale: 1.0)
                            .resizable()
                            .interpolation(.medium)
                            .scaledToFill()
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "video.slash")
                                .font(.system(size: 22))
                                .foregroundColor(OBSYami.grey1)
                            Text("Initializing Video Engine...")
                                .font(.system(size: 11))
                                .foregroundColor(OBSYami.textMuted)
                        }
                    }

                    // Safe Margins Guide
                    if showSafeMargins {
                        Rectangle()
                            .stroke(OBSYami.yellow.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .padding(fitted.width * 0.05)
                    }

                    // OBS Red Bounding Box & Resize Handles for Selected Visual Source
                    if isInteractive,
                       let source = scene?.sources.first(where: { $0.id == selectedSourceID && $0.isVisible && $0.kind.isVisual }) {
                        let boxW = max(24, CGFloat(source.transform.width) * fitted.width)
                        let boxH = max(20, CGFloat(source.transform.height) * fitted.height)
                        let boxX = CGFloat(source.transform.x) * fitted.width + boxW * 0.5
                        let boxY = CGFloat(source.transform.y) * fitted.height + boxH * 0.5

                        ZStack {
                            Rectangle()
                                .stroke(source.isLocked ? OBSYami.grey1 : OBSYami.red, lineWidth: 1.5)
                                .background(Color.clear)

                            if !source.isLocked {
                                // Corner handles
                                obsHandle.position(x: 0, y: 0)
                                obsHandle.position(x: boxW, y: 0)
                                obsHandle.position(x: 0, y: boxH)
                                // Bottom-right interactive resize handle
                                obsHandle
                                    .frame(width: 24, height: 24)
                                    .contentShape(Rectangle())
                                    .position(x: boxW, y: boxH)
                                    .gesture(
                                        DragGesture()
                                            .onChanged { value in
                                                if resizeStartTransform == nil {
                                                    resizeStartTransform = source.transform
                                                }
                                                guard var t = resizeStartTransform else { return }
                                                let dw = Double(value.translation.width / max(1, fitted.width))
                                                let dh = Double(value.translation.height / max(1, fitted.height))
                                                t.width = max(0.08, min(1.0, t.width + dw))
                                                t.height = max(0.06, min(1.0, t.height + dh))
                                                onUpdateTransform(source.id, t)
                                            }
                                            .onEnded { _ in
                                                resizeStartTransform = nil
                                            }
                                    )
                            }
                        }
                        .frame(width: boxW, height: boxH)
                        .contentShape(Rectangle())
                        .position(x: boxX, y: boxY)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    guard !source.isLocked else { return }
                                    if dragStartTransform == nil {
                                        dragStartTransform = source.transform
                                    }
                                    guard var t = dragStartTransform else { return }
                                    let dx = Double(value.translation.width / max(1, fitted.width))
                                    let dy = Double(value.translation.height / max(1, fitted.height))
                                    t.x = max(-0.5, min(0.95, t.x + dx))
                                    t.y = max(-0.5, min(0.95, t.y + dy))
                                    onUpdateTransform(source.id, t)
                                }
                                .onEnded { _ in
                                    dragStartTransform = nil
                                }
                        )
                    }
                }
                .frame(width: fitted.width, height: fitted.height)
                .clipped()
                .overlay(
                    Rectangle()
                        .stroke(OBSYami.border, lineWidth: 1)
                )
                .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
            }
        }
    }

    private var obsHandle: some View {
        Rectangle()
            .fill(OBSYami.red)
            .frame(width: 7, height: 7)
            .overlay(Rectangle().stroke(Color.white, lineWidth: 0.7))
    }

    private func fittedSize(in container: CGSize, aspect: CGFloat) -> CGSize {
        guard container.width > 0, container.height > 0, aspect > 0 else {
            return CGSize(width: 160, height: 90)
        }
        let containerAspect = container.width / container.height
        if containerAspect > aspect {
            let h = container.height
            return CGSize(width: h * aspect, height: h)
        } else {
            let w = container.width
            return CGSize(width: w, height: w / aspect)
        }
    }
}
