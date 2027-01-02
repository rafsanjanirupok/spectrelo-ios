import SpectreloCore
import SwiftUI

/// Inter, with Kalpurush for Bangla and IBM Plex Sans Arabic for Arabic inside the same line. Sizes follow the
/// student's text size setting. Kalpurush has one weight, so Bangla headings stand out by size and colour.
enum TypeStyle {
    case display, title, heading, headline, body, detail, caption

    /// The phone's own style that ours grows with.
    var textStyle: UIFont.TextStyle {
        switch self { case .display: .largeTitle; case .title: .title1; case .heading: .title3; case .headline: .headline; case .body: .body; case .detail: .subheadline; case .caption: .footnote }
    }

    /// Words a person wrote (a book's title), where our own translated words usually stand. Never translated.
    static func own(_ words: String) -> LocalizedStringResource { "\(words)" }

    static func font(_ size: CGFloat, _ weight: String = "Bold") -> UIFont {
        let next = [UIFontDescriptor(name: "Kalpurush", size: size), UIFontDescriptor(name: "IBMPlexSansArabic-\(weight)", size: size)]
        return UIFont(descriptor: UIFontDescriptor(name: "Inter-\(weight)", size: size).addingAttributes([.cascadeList: next]), size: size)
    }

    func font(at size: DynamicTypeSize, scale: CGFloat = 1) -> Font {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        return Font(Self.font(UIFontMetrics(forTextStyle: textStyle).scaledValue(for: spec.size * scale, compatibleWith: traits), spec.weight) as CTFont)
    }

    /// The Quran's letters, as on the website: Amiri, for verses only.
    static func quran(at size: DynamicTypeSize) -> Font {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)), points = UIFontMetrics(forTextStyle: .title3).scaledValue(for: 24, compatibleWith: traits)
        return .custom("Amiri-Regular", fixedSize: points)
    }

    /// Bars are drawn by the system: they get our fonts once, at the start.
    static func dressBars() {
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: font(34), maximumPointSize: 46)]
        bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: font(17, "SemiBold"), maximumPointSize: 22)]
        for state in [UIControl.State.normal, .selected] { UITabBarItem.appearance().setTitleTextAttributes([.font: font(10.5, "SemiBold")], for: state) }
    }
}

private struct TypeModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.locale) private var locale
    let style: TypeStyle, digits: Bool, scale: CGFloat

    func body(content: Content) -> some View {
        // Arabic letters are joined and Bangla ones hang together: only Latin headings are drawn tighter.
        let latin = locale.language.languageCode?.identifier == "en"
        let font = style.font(at: size, scale: scale), spec = style.spec
        content.font(digits ? font.monospacedDigit() : font).tracking(latin ? spec.tracking : 0).lineHeight(.multiple(factor: latin ? spec.line : spec.tall))
    }
}

extension View {
    func type(_ style: TypeStyle, digits: Bool = false, scale: CGFloat = 1) -> some View { modifier(TypeModifier(style: style, digits: digits, scale: scale)) }
}
