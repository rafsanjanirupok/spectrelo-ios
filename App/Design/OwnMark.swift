import SpectreloCore
import SwiftUI

/// "Spectrelo · 8B0D8B": pale and slanted over a book's pages, slides and exams, so that a copy can be told by its account. No name, no email.
/// It stands still while the pages move under it: it takes no touch, and a screen reader does not say it.
struct OwnMark: View {
    /// The website's own numbers (1 Jan 2027). Its strength follows what lies under it, not the reader's look: the same letters
    /// twice, once only darkening what is light and once only lightening what is dark.
    static let onLight = 0.11, onDark = 0.21, onFilm = 0.30
    @Environment(AppModel.self) private var model
    var body: some View {
        if let u = model.saved?.user {
            ZStack {
                MarkTiles(words: "Spectrelo · \(u.code)").opacity(Self.onLight).blendMode(.multiply)
                MarkTiles(words: "Spectrelo · \(u.code)").opacity(Self.onDark).blendMode(.screen)
            }
            .environment(\.layoutDirection, .leftToRight).allowsHitTesting(false).accessibilityHidden(true)
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "heard") { Heard() }
            #endif
        }
    }
    /// Its letters keep their size, whatever the phone's text size is.
    static func words(_ u: User, size: CGFloat) -> some View { Text(verbatim: "Spectrelo · \(u.code)").font(.custom("Inter-Medium", fixedSize: size)).lineLimit(1).fixedSize() }
}

/// The words of one tone over the whole page. Letters drawn by layers in one plain view: a screen reader has nothing here to find
/// (words in the page were read however they were hidden), and the page under it stays within its reach (a `Canvas` hid it on iOS 26).
private struct MarkTiles: UIViewRepresentable {
    let words: String
    func makeUIView(context: Context) -> Tiles { Tiles(words) }
    func updateUIView(_ v: Tiles, context: Context) { v.words = words }

    final class Tiles: UIView {
        var words: String { didSet { if words != oldValue { drawn = .zero; setNeedsLayout() } } }
        private var drawn = CGSize.zero
        init(_ w: String) {
            words = w; super.init(frame: .zero)
            isUserInteractionEnabled = false; isAccessibilityElement = false; accessibilityElementsHidden = true; clipsToBounds = true; backgroundColor = .clear
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != drawn, bounds.width > 0, bounds.height > 0 else { return }
            drawn = bounds.size; layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            let isWide = min(bounds.width, bounds.height) >= 700, tile = isWide ? CGSize(width: 560, height: 520) : CGSize(width: 360, height: 340)
            // Higher up on a phone, so that a low, wide slide holds a whole one in each half.
            let places = isWide ? [CGPoint(x: 0.25, y: 0.25), CGPoint(x: 0.75, y: 0.75)] : [CGPoint(x: 0.25, y: 0.18), CGPoint(x: 0.75, y: 0.46)]
            let size: CGFloat = isWide ? 11 : 9, font = UIFont(name: "Inter-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium)
            let text = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: UIColor(hex: 0x6B6B85)]), box = text.size()
            let columns = Int(bounds.width / tile.width) + 1, rows = Int(bounds.height / tile.height) + 1
            for row in 0..<rows { for column in 0..<columns { for p in places {
                let l = CATextLayer()
                l.string = text; l.contentsScale = max(traitCollection.displayScale, 2); l.bounds = CGRect(x: 0, y: 0, width: ceil(box.width) + 2, height: ceil(box.height))
                l.position = CGPoint(x: (CGFloat(column) + p.x) * tile.width, y: (CGFloat(row) + p.y) * tile.height)
                l.transform = CATransform3DMakeRotation(-24 * .pi / 180, 0, 0, 1)
                layer.addSublayer(l)
            } } }
        }
    }
}

#if DEBUG
/// What a screen reader is given on this screen, counted from inside the app: a test sees hidden words too, a screen reader does not.
private struct Heard: View {
    @State private var said = ""
    var body: some View {
        Text(verbatim: said).font(.system(size: 8)).allowsHitTesting(false).accessibilityIdentifier("heard").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(2)); said = Self.count() } }
    }
    private static func count() -> String {
        var words: [String] = []
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { for w in scene.windows { walk(w, 0, &words) } }
        return "mark \(words.filter { $0.hasPrefix("Spectrelo ·") }.count) all \(words.count)"
    }
    private static func walk(_ o: NSObject, _ depth: Int, _ words: inout [String]) {
        if depth > 80 || o.accessibilityElementsHidden { return }
        if let v = o as? UIView, v.isHidden || v.alpha == 0 { return }
        if o.isAccessibilityElement { words.append(o.accessibilityLabel ?? ""); return }
        if let inner = o.accessibilityElements { for case let e as NSObject in inner { walk(e, depth + 1, &words) } }
        else if let v = o as? UIView { for e in v.subviews { walk(e, depth + 1, &words) } }
    }
}
#endif

/// Over a lesson's video: one small line, and now and then in another corner.
struct FilmMark: View {
    let user: User
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var corner = 0
    private static let corners: [Alignment] = [.topTrailing, .bottomLeading, .topLeading, .bottomTrailing]
    var body: some View {
        GeometryReader { box in
            OwnMark.words(user, size: box.size.width >= 700 ? 11 : 9).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 1).opacity(OwnMark.onFilm)
                .padding(.horizontal, Space.l).padding(.vertical, 44) // clear of the player's own buttons
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Self.corners[corner])
        }
        .environment(\.layoutDirection, .leftToRight).allowsHitTesting(false).accessibilityHidden(true)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(40)); if Task.isCancelled { return }
                if still { corner = (corner + 1) % 4 } else { withAnimation(.easeInOut(duration: 6)) { corner = (corner + 1) % 4 } }
            }
        }
    }
}
