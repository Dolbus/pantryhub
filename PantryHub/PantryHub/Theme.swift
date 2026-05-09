import SwiftUI

// MARK: - Color Palette (adaptive light/dark)
extension Color {
    static let phGreen       = Color(hex: "#3A7D44")
    static let phGreenLight  = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#1B3A1F") : UIColor(hex: "#E8F5E9") })
    static let phGreenMid    = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#4CAF50") : UIColor(hex: "#A5D6A7") })
    static let phOrange      = Color(hex: "#F4845F")
    static let phOrangeLight = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#3D2418") : UIColor(hex: "#FFF3EE") })
    static let phRed         = Color(hex: "#E53935")
    static let phAmber       = Color(hex: "#F59E0B")
    static let phWarmCream   = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#1C1C1E") : UIColor(hex: "#FDF6EE") })
    static let phBackground  = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#000000") : UIColor(hex: "#FDF6EE") })
    static let phCard        = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#1C1C1E") : UIColor.white })
    static let phBorder      = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#38383A") : UIColor(hex: "#E8EAF0") })
    static let phTextPrimary = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.white : UIColor(hex: "#1A1F36") })
    static let phTextSecond  = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#A1A1A6") : UIColor(hex: "#6B7280") })
    static let phTextHint    = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#636366") : UIColor(hex: "#9CA3AF") })

    // Accent colors for option sheets (camera/gallery/files icons)
    static let phBlueLight   = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#1A3A5C") : UIColor(hex: "#E3F2FD") })
    static let phBlue        = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#64B5F6") : UIColor(hex: "#1565C0") })
    static let phFileOrangeLight = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#3D2A10") : UIColor(hex: "#FFF3E0") })
    static let phFileOrange  = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#FFB74D") : UIColor(hex: "#E65100") })
    static let phStarYellow  = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#FFD54F") : UIColor(hex: "#FFC107") })

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - Typography
// To swap in custom fonts later: replace Font.system(...) calls below with
// Font.custom("Bonbance", size:) for section headers and
// Font.custom("DMSans-Regular/Medium/Bold", size:) for body text.
// Then add .ttf/.otf files to the target and register in Info.plist.
extension Font {
    static let phLargeTitle  = Font.system(size: 28, weight: .bold,    design: .rounded)
    static let phTitle       = Font.system(size: 22, weight: .bold,    design: .rounded)
    static let phTitle2      = Font.system(size: 18, weight: .semibold, design: .rounded)
    static let phHeadline    = Font.system(size: 16, weight: .semibold, design: .rounded)
    static let phBody        = Font.system(size: 15, weight: .regular,  design: .rounded)
    static let phBodyMed     = Font.system(size: 15, weight: .medium,   design: .rounded)
    static let phCaption     = Font.system(size: 13, weight: .regular,  design: .rounded)
    static let phCaptionMed  = Font.system(size: 13, weight: .medium,   design: .rounded)
    static let phMicro       = Font.system(size: 11, weight: .semibold, design: .rounded)

    // Placeholder for Bonbance (section headers)
    static let phSectionHeader = Font.system(size: 20, weight: .bold, design: .rounded)
    // Placeholder for DM Sans (body text) — same as phBody for now
    static let phDMSansBody    = Font.system(size: 15, weight: .regular, design: .rounded)
    static let phDMSansMedium  = Font.system(size: 15, weight: .medium, design: .rounded)
}

// MARK: - Layout Constants
enum Theme {
    static let cornerRadius: CGFloat    = 16
    static let cardCornerRadius: CGFloat = 14
    static let smallCorner: CGFloat     = 8
    static let chipCorner: CGFloat      = 20
    static let padding: CGFloat         = 16
    static let smallPad: CGFloat        = 10
    static let cardShadowRadius: CGFloat = 6
    static let cardShadowY: CGFloat     = 2
    static let productCardWidth: CGFloat = 110
    static let productCardHeight: CGFloat = 140
    static let tabBarHeight: CGFloat    = 80

    static let cardShadow = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.black.withAlphaComponent(0.3) : UIColor.black.withAlphaComponent(0.08) })
}

// MARK: - Reusable Card Modifier
struct PHCardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.phCard)
            .cornerRadius(Theme.cardCornerRadius)
            .shadow(color: Theme.cardShadow, radius: Theme.cardShadowRadius, x: 0, y: Theme.cardShadowY)
    }
}

extension View {
    func phCard() -> some View {
        modifier(PHCardStyle())
    }

    /// Conditionally applies a modifier only when the condition is true
    @ViewBuilder
    func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}

// MARK: - UIColor Hex Initializer
extension UIColor {
    convenience init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            red: CGFloat(r) / 255,
            green: CGFloat(g) / 255,
            blue: CGFloat(b) / 255,
            alpha: CGFloat(a) / 255
        )
    }
}

// MARK: - Confidence Level Color + Honest Band Label
extension Double {
    var confidenceColor: Color {
        switch self {
        case 0.8...: return .phGreen
        case 0.5..<0.8: return .phOrange
        default: return .phRed
        }
    }

    /// Honest, qualitative confidence label. Replaces the false-precision "92%"
    /// presentation. The underlying float remains for filtering / grouping.
    var confidenceBandLabel: String {
        switch self {
        case 0.8...: return "Likely match"
        case 0.5..<0.8: return "Possible match"
        default: return "Unsure"
        }
    }

    /// Banded fullness label. Replaces exact-percentage display so users
    /// don't perceive false precision. Internal float remains for recipe
    /// scoring + deductions.
    var fullnessBandLabel: String {
        switch self {
        case 0..<0.05: return "Empty"
        case 0.05..<0.30: return "Low"
        case 0.30..<0.60: return "Half"
        case 0.60..<0.85: return "Most"
        default: return "Full"
        }
    }
}
