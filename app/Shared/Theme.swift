import SwiftUI

/// Crumbs palette: midnight + tomato + cream, taken from the app icon.
enum Theme {
    static let tomato = Color(hex: "#E8503A")
    static let tomatoVivid = Color(hex: "#F2442A")
    static let tomatoDusty = Color(hex: "#C9968C")
    static let cream = Color(hex: "#FBF6EE")
    static let midnight = Color(hex: "#151A24")
    static let midnightRaised = Color(hex: "#1E2533")

    /// Want-to-go pins: midnight on a light map, cream on a dark map.
    static let want = Color(light: Color(hex: "#1E2533"), dark: Color(hex: "#F3EEE6"))
    static let wantIcon = Color(light: Color(hex: "#F3EEE6"), dark: Color(hex: "#1E2533"))

    /// Beli-style soft price dots.
    static func price(_ tier: PriceTier) -> Color {
        switch tier {
        case .cheap: Color(hex: "#8FCFAE")
        case .medium: Color(hex: "#F4D78A")
        case .pricey: Color(hex: "#F0A6A6")
        }
    }

    /// Been pins brighten with your rating: dusty for a 1, vivid tomato for a 5.
    static func been(rating: Double?) -> Color {
        let t = (rating ?? 3.0) / 5.0
        return Color.blend(tomatoDusty, tomatoVivid, t: max(0, min(1, (t - 0.1) / 0.9)))
    }

    static func pinColor(_ place: Place) -> Color {
        place.status == .been ? been(rating: place.rating) : want
    }

    static let googleGreen = Color(hex: "#3F9C6D")
    static let starGold = Color(hex: "#F2A93B")
    static let card = Color(light: .white, dark: Color(hex: "#1E2533"))
    static let background = Color(light: Color(hex: "#F7F4EF"), dark: Color(hex: "#11151D"))
    static let hairline = Color(light: Color.black.opacity(0.08), dark: Color.white.opacity(0.08))
}

/// Place names: serif (Beli-ish) or classic sans (Letterboxd-ish). User picks in Settings.
enum NameStyle: String, CaseIterable, Identifiable {
    case serif, sans
    var id: String { rawValue }
    var label: String { self == .serif ? "Serif" : "Classic" }
    var design: Font.Design { self == .serif ? .serif : .default }
}

extension Font {
    static func placeName(_ size: CGFloat, _ style: NameStyle) -> Font {
        .system(size: size, weight: style == .serif ? .bold : .semibold, design: style.design)
    }
}

extension Color {
    init(hex: String) { self.init(uiColor: UIColor(hex: hex)) }

    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
    }

    static func blend(_ a: Color, _ b: Color, t: Double) -> Color {
        let ua = UIColor(a), ub = UIColor(b)
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        ua.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        ub.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t = CGFloat(t)
        return Color(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t)
    }
}

enum Haptics {
    static func tap() { UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
