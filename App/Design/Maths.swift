import SpectreloCore
import SwiftUI

/// The formulas of questions, drawn by the app itself. Reading one happens away from the main thread, before its question is
/// shown; what was drawn once is kept while the app runs.
@MainActor
final class Maths {
    static let shared = Maths()
    nonisolated struct Drawn: Sendable { let images: [UIImage], depths: [CGFloat], words: String }
    private nonisolated final class Box: Sendable { let drawn: Drawn?; init(_ d: Drawn?) { drawn = d } }
    private let made: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 4000; return c }()
    private nonisolated static let engine = FormulaEngine(folder: Bundle.main.resourceURL ?? Bundle.main.bundleURL) { CTFontCreateCopyWithAttributes(CTFontCreateWithName("Kalpurush" as CFString, $0, nil), $0, nil, nil) }

    /// `isLarge`: on a line of its own.
    struct Wanted: Hashable { let tex: String; var isLarge = false }
    private static func key(_ w: Wanted, _ em: CGFloat) -> NSString { [String(Int(em * 4)), w.isLarge ? "large" : "small", w.tex].joined(separator: " ") as NSString }

    static func wanted(_ source: String, isRich: Bool) -> [Wanted] {
        guard isRich else { return Piece.split(source).compactMap { if case .formula(let t) = $0 { Wanted(tex: t) } else { nil } } }
        return RichText.blocks(source).flatMap { b -> [Wanted] in
            switch b {
            case .line(let l): l.compactMap { if case .formula(let t) = $0 { Wanted(tex: t) } else { nil } }
            case .table(let rows): rows.joined().joined().compactMap { if case .formula(let t) = $0 { Wanted(tex: t) } else { nil } }
            case .display(let t): [Wanted(tex: t, isLarge: true)]
            case .program, .picture: []
            }
        }
    }
    /// Reads and draws what is not there yet, in the order given. `isRich`: texts of the exam bank.
    func prepare(_ sources: [String], em: CGFloat, isRich: Bool = false) async { await prepare(sources.flatMap { Self.wanted($0, isRich: isRich) }, em: em) }
    func prepare(_ all: [Wanted], em: CGFloat) async {
        var seen = Set<Wanted>()
        for w in all where seen.insert(w).inserted && made.object(forKey: Self.key(w, em)) == nil {
            let d = await Self.draw(w.tex, isLarge: w.isLarge, em: em, scale: UITraitCollection.current.displayScale)
            if Task.isCancelled { return }
            made.setObject(Box(d), forKey: Self.key(w, em))
        }
    }
    func isReady(_ all: [Wanted], em: CGFloat) -> Bool { all.allSatisfy { made.object(forKey: Self.key($0, em)) != nil } }

    /// A wide formula is made smaller, never cut: 280 points is the room beside an answer's letter on the narrowest iPhone.
    @concurrent private nonisolated static func draw(_ tex: String, isLarge: Bool, em: CGFloat, scale: CGFloat) async -> Drawn? {
        guard let f = try? engine.read(tex, isLarge: isLarge) else { return nil }
        let em = min(em, 280 / max(f.parts.map(\.width).max() ?? 1, 1)), hair = 1 / max(scale, 1)
        let format = UIGraphicsImageRendererFormat(); format.scale = max(scale, 1); format.opaque = false
        var images: [UIImage] = [], depths: [CGFloat] = []
        for p in f.parts where p.width > 0 {
            // A little air above and below: some letters reach past the box the engine counts.
            let up = (p.height * em + 1).rounded(.up), down = (p.depth * em + 1).rounded(.up), size = CGSize(width: max(p.width * em, 1), height: max(up + down, 1))
            images.append(UIGraphicsImageRenderer(size: size, format: format).image { g in
                g.cgContext.translateBy(x: 0, y: up)
                engine.draw(p, em: em, hair: hair, ink: UIColor.black.cgColor, in: g.cgContext)
            }.withRenderingMode(.alwaysTemplate))
            depths.append(down)
        }
        return Drawn(images: images, depths: depths, words: f.words)
    }

    /// nil: something in it is not ready yet. A formula nobody can read stands as it was written, as on the website.
    func text(_ source: String, em: CGFloat) -> Text? {
        text(Piece.split(source).map { switch $0 { case .words(let w): .words(w, isBold: false); case .formula(let t): .formula(t) } }, em: em, bold: nil, code: nil)
    }
    func text(_ pieces: [RichText.Piece], em: CGFloat, isLarge: Bool = false, bold: Font?, code: Font?) -> Text? {
        var text = Text(verbatim: ""), spoken: [String] = [], isGlued = false
        for piece in pieces {
            switch piece {
            case .words(let w, let isBold):
                // A comma or a full stop never starts a line of its own after a formula.
                let t = Text(verbatim: (isGlued && w.first?.isWhitespace == false ? "\u{2060}" : "") + w)
                text = text + (isBold && bold != nil ? t.font(bold) : t); spoken.append(w); isGlued = false
            case .code(let c): text = text + Text(verbatim: c).font(code); spoken.append(c); isGlued = false
            case .formula(let tex):
                guard let box = made.object(forKey: Self.key(Wanted(tex: tex, isLarge: isLarge), em)) else { return nil }
                guard let d = box.drawn else { text = text + Text(verbatim: tex); spoken.append(tex); continue }
                for (i, image) in d.images.enumerated() { text = text + Text(Image(uiImage: image)).baselineOffset(-d.depths[i]) }
                spoken.append(d.words); isGlued = true
            }
        }
        return text.accessibilityLabel(Text(verbatim: spoken.joined(separator: " ")))
    }
}

extension TypeStyle {
    /// Points of a formula's em beside this text: a tenth larger, as on the website.
    func em(at size: DynamicTypeSize) -> CGFloat {
        (UIFontMetrics(forTextStyle: textStyle).scaledValue(for: spec.size, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))) * 1.1 * 4).rounded() / 4
    }
}

/// Words with formulas between them, on one line and with lines that break between words. Reads left to right in every language.
struct MathText: View {
    let source: String
    var style = TypeStyle.body
    @Environment(\.dynamicTypeSize) private var size
    @State private var turns = 0

    init(_ source: String, _ style: TypeStyle = .body) { self.source = source; self.style = style }

    var body: some View {
        let em = style.em(at: size), text = Maths.shared.text(source, em: em)
        let _ = turns
        (text ?? Text(verbatim: Piece.split(source).map { if case .words(let w) = $0 { w } else { "      " } }.joined()))
            .font(style.font(at: size)).lineSpacing(Space.xs).multilineTextAlignment(.leading)
            .opacity(text == nil ? 0 : 1).fixedSize(horizontal: false, vertical: true)
            .environment(\.layoutDirection, .leftToRight)
            .task(id: "\(em) \(source)") {
                guard Maths.shared.text(source, em: em) == nil else { return }
                await Maths.shared.prepare([source], em: em); turns += 1
            }
    }
}

/// A text of the exam bank: lines with formulas, code and bold words, formulas and programs on lines of their own, and pictures.
struct BankText: View {
    let source: String, figures: [String: ExamPicture]
    var style = TypeStyle.body
    /// Inside an answer a tap picks it, also on its picture.
    var opensPictures = true
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var turns = 0

    init(_ source: String, _ figures: [String: ExamPicture], _ style: TypeStyle = .body, opensPictures: Bool = true) { self.source = source; self.figures = figures; self.style = style; self.opensPictures = opensPictures }

    var body: some View {
        let em = style.em(at: size), blocks = RichText.blocks(source), wanted = Maths.wanted(source, isRich: true), isReady = Maths.shared.isReady(wanted, em: em)
        let _ = turns
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b {
                case .line(let l): words(l, em: em)
                case .display(let t): words([.formula(t)], em: em, isLarge: true).frame(maxWidth: .infinity)
                case .program(let p):
                    ScrollView(.horizontal) { Text(verbatim: p).font(code).fixedSize().padding(Space.m) }
                        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.07), in: .rect(cornerRadius: Space.m))
                case .table(let rows): table(rows, em: em)
                case .picture(let name): if let p = figures[name] { ExamPictureView(picture: p, exams: model.exams, opens: opensPictures) }
                }
            }
        }
        .opacity(isReady ? 1 : 0).environment(\.layoutDirection, .leftToRight)
        .task(id: "\(em) \(source)") { if !Maths.shared.isReady(wanted, em: em) { await Maths.shared.prepare(wanted, em: em); turns += 1 } }
    }
    /// A wide table moves sideways under the finger; the page around it stays.
    private func table(_ rows: [[[RichText.Piece]]], em: CGFloat) -> some View {
        let shown = rows.first?.allSatisfy(\.isEmpty) == true ? Array(rows.dropFirst()) : rows, hasHead = shown.count == rows.count
        return ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Rectangle().fill(.primary.opacity(0.18)).frame(height: 1).gridCellUnsizedAxes(.horizontal) }
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            AtMost(width: 220) { words(hasHead && i == 0 ? cell.map(\.bold) : cell, em: em) }.padding(.horizontal, Space.m).padding(.vertical, Space.s)
                        }
                    }
                }
            }
            .overlay { RoundedRectangle(cornerRadius: Space.s).strokeBorder(.primary.opacity(0.18), lineWidth: 1) }
        }
        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
    /// Programs only: letters of one width, a little smaller than the words around them.
    private var code: Font { .system(size: style.em(at: size) * 0.82, design: .monospaced) }
    private func words(_ l: [RichText.Piece], em: CGFloat, isLarge: Bool = false) -> some View {
        (Maths.shared.text(l, em: em, isLarge: isLarge, bold: Font(TypeStyle.font(em / 1.1, "SemiBold") as CTFont), code: code) ?? Text(verbatim: "      "))
            .font(style.font(at: size)).lineSpacing(Space.xs).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }
}

extension RichText.Piece { var bold: Self { if case .words(let w, _) = self { .words(w, isBold: true) } else { self } } }

/// As wide as its words, up to a width where they start a new line. A table's cell has no width of its own to go by.
private struct AtMost: Layout {
    let width: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let one = v.sizeThatFits(.unspecified)
        return one.width <= width ? one : v.sizeThatFits(.init(width: width, height: nil))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(width: min(width, bounds.width), height: nil))
    }
}
