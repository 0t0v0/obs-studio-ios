import Foundation
import SwiftUI

enum OBSSourceKind: String, Codable, CaseIterable, Identifiable {
    case camera = "Video Capture Device"
    case screenCapture = "Screen Capture (ReplayKit)"
    case text = "Text (FreeType 2)"
    case image = "Image"
    case colorSource = "Color Source"
    case audioInput = "Audio Input Capture"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .camera: return "Video Capture Device"
        case .screenCapture: return "Display Capture"
        case .text: return "Text"
        case .image: return "Image"
        case .colorSource: return "Color Source"
        case .audioInput: return "Audio Input Capture"
        }
    }

    var systemImage: String {
        switch self {
        case .camera: return "video.fill"
        case .screenCapture: return "iphone.gen3.radiowaves.left.and.right"
        case .text: return "textformat"
        case .image: return "photo.fill"
        case .colorSource: return "square.fill"
        case .audioInput: return "mic.fill"
        }
    }

    var iconColor: Color {
        switch self {
        case .camera: return OBSYami.teal
        case .screenCapture: return OBSYami.purple
        case .text: return OBSYami.yellow
        case .image: return OBSYami.green
        case .colorSource: return OBSYami.primaryLighter
        case .audioInput: return OBSYami.red
        }
    }

    var isVisual: Bool {
        self != .audioInput
    }
}

enum CameraPositionOption: String, Codable, CaseIterable, Identifiable {
    case back = "Back Wide"
    case front = "Front Camera"
    case ultraWide = "Back Ultra Wide"

    var id: String { rawValue }
}

/// Normalized transform in canvas space (0.0...1.0 relative to canvas width/height).
struct OBSTransform: Codable, Equatable {
    var x: Double = 0.0
    var y: Double = 0.0
    var width: Double = 1.0
    var height: Double = 1.0
    var opacity: Double = 1.0
    var rotationDegrees: Double = 0.0

    static let fullScreen = OBSTransform(x: 0.0, y: 0.0, width: 1.0, height: 1.0, opacity: 1.0, rotationDegrees: 0.0)
}

struct OBSSource: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var kind: OBSSourceKind
    var isVisible: Bool = true
    var isLocked: Bool = false
    var transform: OBSTransform = .fullScreen

    // Camera settings
    var cameraPosition: CameraPositionOption = .back
    var mirrorCamera: Bool = false

    // Text settings
    var textContent: String = "LIVE ON OBS iOS"
    var fontSize: Double = 54.0
    var textColorHex: String = "#FFFFFF"
    var textBackgroundHex: String = "#13141A"
    var textBackgroundOpacity: Double = 0.65

    // Color Source settings
    var fillColorHex: String = "#1D1F26"

    // Image Source settings (stored as filename inside app Documents/Images)
    var imageFileName: String? = nil

    static func defaultCamera() -> OBSSource {
        OBSSource(
            name: "iPhone Camera",
            kind: .camera,
            transform: .fullScreen,
            cameraPosition: .back
        )
    }

    static func defaultMic() -> OBSSource {
        OBSSource(
            name: "Mic/Aux",
            kind: .audioInput,
            transform: .fullScreen
        )
    }

    static func defaultOverlayText(_ text: String = "OBS STUDIO • LIVE") -> OBSSource {
        OBSSource(
            name: "Live Badge",
            kind: .text,
            transform: OBSTransform(x: 0.03, y: 0.04, width: 0.34, height: 0.11, opacity: 0.95, rotationDegrees: 0),
            textContent: text,
            fontSize: 42,
            textColorHex: "#FFFFFF",
            textBackgroundHex: "#C01C37",
            textBackgroundOpacity: 0.85
        )
    }

    static func defaultBRBBackground() -> OBSSource {
        OBSSource(
            name: "Studio Backdrop",
            kind: .colorSource,
            transform: .fullScreen,
            fillColorHex: "#162A64"
        )
    }
}

struct OBSScene: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    /// Ordered top-to-bottom as displayed in OBS Sources dock (index 0 renders on top).
    var sources: [OBSSource]

    static func defaultScenes() -> [OBSScene] {
        [
            OBSScene(
                name: "Scene",
                sources: [
                    OBSSource.defaultOverlayText("OBS STUDIO • LIVE"),
                    OBSSource.defaultCamera(),
                    OBSSource.defaultMic()
                ]
            ),
            OBSScene(
                name: "Screen Capture",
                sources: [
                    OBSSource(
                        name: "Display Capture",
                        kind: .screenCapture,
                        transform: .fullScreen
                    ),
                    OBSSource.defaultMic()
                ]
            ),
            OBSScene(
                name: "Front Cam",
                sources: [
                    OBSSource(
                        name: "Selfie Camera",
                        kind: .camera,
                        transform: .fullScreen,
                        cameraPosition: .front,
                        mirrorCamera: true
                    ),
                    OBSSource.defaultMic()
                ]
            ),
            OBSScene(
                name: "Starting Soon",
                sources: [
                    OBSSource(
                        name: "Title Text",
                        kind: .text,
                        transform: OBSTransform(x: 0.15, y: 0.38, width: 0.70, height: 0.24, opacity: 1.0, rotationDegrees: 0),
                        textContent: "STREAM STARTING SOON",
                        fontSize: 64,
                        textColorHex: "#FFFFFF",
                        textBackgroundHex: "#13141A",
                        textBackgroundOpacity: 0.0
                    ),
                    OBSSource.defaultBRBBackground()
                ]
            )
        ]
    }
}

enum OBSTransitionKind: String, Codable, CaseIterable, Identifiable {
    case fade = "Fade"
    case cut = "Cut"
    case slide = "Slide"
    case swipe = "Swipe"

    var id: String { rawValue }
}
