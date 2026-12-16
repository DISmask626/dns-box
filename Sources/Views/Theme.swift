import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }

    static let appBg = Color(hex: 0xF2F5FA)
    static let ink = Color(hex: 0x101828)
    static let muted = Color(hex: 0x667085)
    static let line = Color(hex: 0xE3EAF3)
    static let primaryBlue = Color(hex: 0x2F6BFF)
    static let primarySoft = Color(hex: 0xEAF1FF)
    static let greenInk = Color(hex: 0x079455)
    static let greenSoft = Color(hex: 0xEDF9F2)
    static let greenBorder = Color(hex: 0xB7E4CE)
    static let redInk = Color(hex: 0xD92D20)
    static let redSoft = Color(hex: 0xFEF1F0)
    static let redBorder = Color(hex: 0xF5C2BD)
    static let orangeInk = Color(hex: 0xB54708)
    static let orangeSoft = Color(hex: 0xFFF7EA)
    static let orangeBorder = Color(hex: 0xF1D5A8)
    static let fieldBg = Color(hex: 0xFAFBFE)
    static let outBg = Color(hex: 0xF8FBFF)
}

enum HintKind {
    case muted, ok, bad, warn

    var color: Color {
        switch self {
        case .muted: return .muted
        case .ok: return .greenInk
        case .bad: return .redInk
        case .warn: return .orangeInk
        }
    }
}

func monoFont(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
    return Font.system(size: size, weight: weight, design: .monospaced)
}
