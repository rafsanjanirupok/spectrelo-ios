import SpectreloCore
import SwiftUI

/// The website's nine themes in the website's own colours; only the light and its wall are the app's. A theme changes colours only, never fonts or layout.
/// The colours are in Themes.swift, which scripts/themes.py writes after checking that every word can be read.
enum Theme: String, CaseIterable, Identifiable {
    case system, light, dark, paper, desert, night, vice, rose, plum
    var id: String { rawValue }
    var name: LocalizedStringResource {
        switch self {
        case .system: "Like the phone"; case .light: "Light"; case .dark: "Dark"; case .paper: "Paper"; case .desert: "Desert"
        case .night: "Night"; case .vice: "Vice"; case .rose: "Rose Petal"; case .plum: "Plum Velvet"
        }
    }
    /// nil: day and night follow the phone.
    var scheme: ColorScheme? { switch self { case .light, .desert: .light; case .dark, .night, .vice: .dark; case .system, .paper, .rose, .plum: nil } }
}

nonisolated struct Palette: Sendable {
    let paper, card, ink, muted, track, field, brand, onBrand, night, gem, right, wrong, mutedStrong, trackStrong, brandStrong: UInt32
    let lights, texts: [Subject: UInt32]
}

/// Every view that uses one of our colours reads the theme here, so all of them are drawn again when it changes.
@Observable
final class Themes {
    static let shared = Themes()
    var now: Theme = .system
    /// "High contrast" in Settings: the same tones the phone's own Increase Contrast brings.
    var strong = false

    static func tone(_ part: (Palette) -> UInt32, strong: ((Palette) -> UInt32)? = nil) -> Color {
        let (day, night) = shared.now.looks
        if shared.strong, let strong { return Color(uiColor: dynamic(day: strong(day), night: strong(night), strongDay: strong(day), strongNight: strong(night))) }
        return Color(uiColor: dynamic(day: part(day), night: part(night), strongDay: strong?(day) ?? part(day), strongNight: strong?(night) ?? part(night)))
    }
    private nonisolated static func dynamic(day: UInt32, night: UInt32, strongDay: UInt32, strongNight: UInt32) -> UIColor {
        UIColor { t in
            let strong = t.accessibilityContrast == .high
            return UIColor(hex: t.userInterfaceStyle == .dark ? (strong ? strongNight : night) : (strong ? strongDay : day))
        }
    }
}

extension UIColor {
    nonisolated convenience init(hex: UInt32) { self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
}

extension Color {
    static var paper: Color { Themes.tone(\.paper) }
    static var card: Color { Themes.tone(\.card) }
    static var ink: Color { Themes.tone(\.ink) }
    static var muted: Color { Themes.tone(\.muted, strong: \.mutedStrong) }
    static var track: Color { Themes.tone(\.track, strong: \.trackStrong) }
    /// The wall the light falls on. White can be read on it in every theme.
    static var field: Color { Themes.tone(\.field) }
    static var brand: Color { Themes.tone(\.brand, strong: \.brandStrong) }
    static var onBrand: Color { Themes.tone(\.onBrand) }
    /// Ink on a band of light, the prism or a cover, by day and by night.
    static var night: Color { Themes.tone(\.night) }
    static var gem: Color { Themes.tone(\.gem) }
    static var right: Color { Themes.tone(\.right) }
    static var wrong: Color { Themes.tone(\.wrong) }
}

extension Subject {
    /// The subject's light: fills only.
    var light: Color { Themes.tone { $0.lights[self]! } }
    /// The same hue, moved until it can be read as words on paper.
    var text: Color { Themes.tone { $0.texts[self]! } }
    var name: LocalizedStringResource {
        switch self {
        case .physics: "Physics"; case .chemistry: "Chemistry"; case .maths: "Higher maths"; case .biology: "Biology"
        case .ict: "ICT"; case .bangla: "Bangla"; case .english: "English"
        }
    }
}

/// The app in small, in the colours of a theme: what a student chooses by.
struct ThemeTile: View {
    let theme: Theme, isOn: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let looks = theme.looks, p = (theme.scheme ?? scheme) == .dark ? looks.1 : looks.0
        VStack(spacing: 7) {
            Canvas { c, size in
                func fill(_ path: Path, _ hex: UInt32) { c.fill(path, with: .color(Color(uiColor: UIColor(hex: hex)))) }
                let wall = CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.68), g = PrismGeometry(size: wall.size, x: 0.32, y: 0.5, reach: 0.27, top: 0.05, bottom: 0.95)
                fill(Path(CGRect(origin: .zero, size: size)), p.paper); fill(Path(wall), p.field)
                for (i, s) in [Subject.physics, .chemistry, .maths, .biology].enumerated() { fill(BandShape(start: Double(i) / 4, end: Double(i + 1) / 4, open: 1, geometry: g).path(in: wall), p.lights[s]!) }
                fill(BeamShape(arrive: 1, geometry: g).path(in: wall), 0xFFFFFF)
                let side = g.radius * 1.5, gem = Path(roundedRect: CGRect(x: -side / 2, y: -side / 2, width: side, height: side), cornerRadius: side * 0.1)
                fill(gem.applying(CGAffineTransform(rotationAngle: .pi / 4).concatenating(CGAffineTransform(translationX: g.center.x, y: g.center.y))), p.gem)
                let y = size.height * 0.77, h = size.height * 0.14
                fill(Path(roundedRect: CGRect(x: size.width * 0.08, y: y, width: size.width * 0.5, height: h), cornerRadius: h / 2), p.brand)
                fill(Path(roundedRect: CGRect(x: size.width * 0.64, y: y, width: size.width * 0.28, height: h), cornerRadius: h / 2), p.track)
            }
            .flipsForRightToLeftLayoutDirection(true)
            .aspectRatio(1.35, contentMode: .fit).clipShape(.rect(cornerRadius: 16))
            .padding(3).overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(isOn ? Color.brand : Color.track, lineWidth: isOn ? 3 : 1) }
            HStack(spacing: 4) {
                if isOn { Image(systemName: "checkmark").font(.caption2.bold()) }
                Text(theme.name).type(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(isOn ? Color.brand : Color.ink)
        }
        .contentShape(.rect)
    }
}
