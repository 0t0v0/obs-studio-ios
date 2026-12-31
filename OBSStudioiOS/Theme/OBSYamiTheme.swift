import SwiftUI

/// Exact color palette and styling extracted from official OBS Studio `Yami.obt` theme.
enum OBSYami {
    // MARK: - Core Backgrounds (Yami.obt)
    static let bgPreview = Color(hex: 0x13141A)     // --grey8 / --bg_preview
    static let bgWindow = Color(hex: 0x1D1F26)      // --grey7 / --bg_window
    static let bgBase = Color(hex: 0x272A33)        // --grey6 / --bg_base
    static let bgDockHeader = Color(hex: 0x23262F)  // Dock title strip
    static let bgControl = Color(hex: 0x323540)     // --grey5 (buttons, inputs)
    static let bgControlHover = Color(hex: 0x3C404D)// --grey4 (hover/borders)
    static let border = Color(hex: 0x3C404D)        // --grey4
    static let borderLight = Color(hex: 0x464B59)   // --grey3
    static let grey2 = Color(hex: 0x4E5566)
    static let grey1 = Color(hex: 0x5B6273)

    // MARK: - OBS Primary Accent (Blue)
    static let primary = Color(hex: 0x284CB8)       // --blue3 / --primary
    static let primaryLight = Color(hex: 0x476BD7)  // --blue2 / --primary_light
    static let primaryLighter = Color(hex: 0x718CDC)// --blue1 / --primary_lighter
    static let primaryDark = Color(hex: 0x213E97)   // --blue4

    // MARK: - Status & Audio Meter Colors
    static let red = Color(hex: 0xE33B57)           // --red2 (peak / bounding box / rec dot)
    static let redDark = Color(hex: 0xC01C37)       // --red3
    static let green = Color(hex: 0x37D247)         // --green2 (nominal audio / live health)
    static let greenDark = Color(hex: 0x25A231)     // --green3
    static let yellow = Color(hex: 0xE5AF24)        // --yellow2 (warning audio / caution)
    static let teal = Color(hex: 0x16B1F3)          // --teal2
    static let purple = Color(hex: 0x805FD3)        // --purple2

    // MARK: - Text Colors
    static let text = Color(hex: 0xFFFFFF)          // --white1
    static let textSecondary = Color(hex: 0xE1E1E1) // --white2
    static let textMuted = Color(hex: 0x969696)     // --white5

    // MARK: - Corner Radii
    static let radiusSmall: CGFloat = 3
    static let radiusMedium: CGFloat = 4
    static let radiusLarge: CGFloat = 6
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(hexString: String) {
        var cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        var value: UInt64 = 0x284CB8
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(hex: UInt32(value & 0xFFFFFF))
    }

    func toHexString() -> String {
        let uiColor = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ri = Int(max(0, min(255, round(r * 255))))
        let gi = Int(max(0, min(255, round(g * 255))))
        let bi = Int(max(0, min(255, round(b * 255))))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}

/// Authentic OBS Studio flat-beveled button style matching Yami.obt QPushButton.
struct OBSButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var isDanger: Bool = false
    var isCompact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: isCompact ? 11 : 12, weight: .medium))
            .foregroundColor(OBSYami.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, isCompact ? 5 : 6.5)
            .padding(.horizontal, isCompact ? 6 : 10)
            .background(backgroundColor(pressed: configuration.isPressed))
            .overlay(
                RoundedRectangle(cornerRadius: OBSYami.radiusMedium)
                    .stroke(borderColor(pressed: configuration.isPressed), lineWidth: 1)
            )
            .cornerRadius(OBSYami.radiusMedium)
    }

    private func backgroundColor(pressed: Bool) -> Color {
        if isDanger {
            return pressed ? OBSYami.redDark : OBSYami.red
        }
        if isActive {
            return pressed ? OBSYami.primaryDark : OBSYami.primary
        }
        return pressed ? OBSYami.bgControlHover : OBSYami.bgControl
    }

    private func borderColor(pressed: Bool) -> Color {
        if isDanger {
            return OBSYami.red
        }
        if isActive {
            return OBSYami.primaryLight
        }
        return pressed ? OBSYami.grey1 : OBSYami.borderLight
    }
}

/// Small icon button used in OBS dock bottom toolbars (+, -, gear, up, down).
struct OBSToolbarIconButtonStyle: ButtonStyle {
    var isEnabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(isEnabled ? OBSYami.textSecondary : OBSYami.textMuted.opacity(0.4))
            .frame(width: 24, height: 22)
            .background(configuration.isPressed && isEnabled ? OBSYami.bgControlHover : Color.clear)
            .cornerRadius(OBSYami.radiusSmall)
    }
}
