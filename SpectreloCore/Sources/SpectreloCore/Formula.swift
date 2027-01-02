import CoreGraphics
import CoreText
import Foundation
import JavaScriptCore

/// A formula as the website shows it, in flat boxes: letters, lines and shapes. Lengths are in ems of the text around it.
public struct Formula: Sendable, Equatable {
    /// A piece no line may break inside.
    public struct Part: Sendable, Equatable { public let width: CGFloat, height: CGFloat, depth: CGFloat; let marks: [Mark] }
    struct Mark: Decodable, Sendable, Equatable {
        let k: String, x: CGFloat, y: CGFloat, c: String
        let s: CGFloat?, t: String?, f: String?, w: CGFloat?, h: CGFloat?, d: String?, sx: CGFloat?, sy: CGFloat?, cx: CGFloat?, cy: CGFloat?
    }
    public let parts: [Part]
    /// How it is read aloud, in English as the engine says it; the formula's own source when it cannot.
    public let words: String

    init(json: Data, source: String) throws {
        struct Raw: Decodable { struct P: Decodable { let w: CGFloat, h: CGFloat, d: CGFloat, i: [Mark] }; let words: String, parts: [P] }
        let raw = try JSONDecoder().decode(Raw.self, from: json)
        parts = raw.parts.map { Part(width: $0.w, height: $0.h, depth: $0.d, marks: $0.i) }
        words = raw.words.isEmpty ? source : raw.words
    }
}

/// The website's formula engine, run without a page. Starting it takes a moment, so it starts with the first formula; it does one
/// at a time and must be asked away from the main thread.
public final class FormulaEngine: @unchecked Sendable {
    public struct Unreadable: Error { public let why: String }
    private let folder: URL, local: (_ size: CGFloat) -> CTFont, lock = NSLock()
    private var call: JSValue?, faces: [String: CGFont] = [:], shapes: [String: CGPath] = [:]

    /// `folder` holds App/Resources/Formula; `local` is the font for words of the student's own language inside a formula.
    public init(folder: URL, local: @escaping @Sendable (_ size: CGFloat) -> CTFont) { self.folder = folder; self.local = local }

    /// `isLarge`: on a line of its own, with the limits of a sum above and below it.
    public func read(_ tex: String, isLarge: Bool = false) throws -> Formula {
        lock.lock(); defer { lock.unlock() }
        let call = try started()
        call.context.exception = nil
        guard let said = call.call(withArguments: [tex, isLarge]), call.context.exception == nil, let text = said.toString() else { throw Unreadable(why: call.context.exception?.toString() ?? "no answer") }
        return try Formula(json: Data(text.utf8), source: tex)
    }

    private func started() throws -> JSValue {
        if let call { return call }
        guard let js = JSContext() else { throw Unreadable(why: "no engine") }
        let measure: @convention(block) (String, String) -> Double = { [unowned self] text, face in
            Double(CTLineGetTypographicBounds(line(text, face, 100), nil, nil, nil) / 100)
        }
        js.setObject(measure, forKeyedSubscript: "measure" as NSString)
        for name in ["katex", "mhchem"] { js.evaluateScript(try String(contentsOf: folder.appending(path: name + ".js.txt"), encoding: .utf8)) }
        js.evaluateScript("var module = { exports: {} }, exports = module.exports, require = function () { return katex }")
        for name in ["words", "draw"] { js.evaluateScript(try String(contentsOf: folder.appending(path: name + ".js.txt"), encoding: .utf8)) }
        guard js.exception == nil, let made = js.objectForKeyedSubscript("formula"), !made.isUndefined else { throw Unreadable(why: js.exception?.toString() ?? "not loaded") }
        call = made
        return made
    }

    private func line(_ text: String, _ face: String, _ size: CGFloat) -> CTLine {
        var font = self.face(face).map { CTFontCreateWithGraphicsFont($0, size, nil, nil) } ?? local(size)
        // A sign the formula's letters do not have (a written °) comes from the text around it, as in a browser.
        let letters = Array(text.utf16); var glyphs = [CGGlyph](repeating: 0, count: letters.count)
        if !face.isEmpty, !CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count) { font = local(size) }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorFromContextAttributeName as String): true]))
    }
    private func face(_ name: String) -> CGFont? {
        if name.isEmpty { return nil }
        if let had = faces[name] { return had }
        let from = name.first == "S" && name.dropFirst().first?.isNumber == true ? "Size" + name.dropFirst() : name
        faces[name] = CGDataProvider(url: folder.appending(path: "KaTeX_\(from).ttf") as CFURL).flatMap(CGFont.init)
        return faces[name]
    }

    /// Draws one part with its letters standing at (0, 0) and y growing downwards, `em` points to the em, in the colour the context holds.
    /// `hair` is the thinnest line that can still be seen.
    public func draw(_ part: Formula.Part, em: CGFloat, hair: CGFloat, ink: CGColor, in g: CGContext) {
        lock.lock(); defer { lock.unlock() }
        for m in part.marks {
            g.saveGState(); defer { g.restoreGState() }
            let color = m.c.isEmpty ? ink : Self.color(m.c) ?? ink
            g.setFillColor(color)
            switch m.k {
            case "g":
                g.textMatrix = .identity; g.translateBy(x: m.x * em, y: m.y * em); g.scaleBy(x: 1, y: -1); g.textPosition = .zero
                CTLineDraw(line(m.t ?? "", m.f ?? "", (m.s ?? 1) * em), g)
            case "r":
                let h = max(hair, (m.h ?? 0) * em), w = max(hair, (m.w ?? 0) * em)
                g.fill(CGRect(x: m.x * em, y: m.y * em + (m.h ?? 0) * em - h, width: w, height: h))
            case "b":
                let t = max(hair, 0.04 * em)
                g.setStrokeColor(color); g.stroke(CGRect(x: m.x * em, y: m.y * em, width: (m.w ?? 0) * em, height: (m.h ?? 0) * em).insetBy(dx: t / 2, dy: t / 2), width: t)
            default:
                g.clip(to: CGRect(x: (m.cx ?? 0) * em, y: (m.cy ?? 0) * em, width: (m.w ?? 0) * em, height: (m.h ?? 0) * em))
                g.translateBy(x: m.x * em, y: m.y * em); g.scaleBy(x: (m.sx ?? 0) * em, y: (m.sy ?? 0) * em)
                g.addPath(shape(m.d ?? "")); g.fillPath()
            }
        }
    }

    private static func color(_ name: String) -> CGColor? {
        let named = ["red": "#ff0000", "blue": "#0000ff", "green": "#008000", "black": "#000000", "white": "#ffffff", "gray": "#808080", "orange": "#ffa500", "purple": "#800080"]
        var hex = (named[name.lowercased()] ?? name).drop { $0 == "#" }.lowercased()
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let n = Int(hex, radix: 16) else { return nil }
        return CGColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }

    private func shape(_ d: String) -> CGPath {
        if let had = shapes[d] { return had }
        let made = Self.path(d); shapes[d] = made
        return made
    }

    /// The commands of an SVG path that the engine uses.
    static func path(_ d: String) -> CGPath {
        let p = CGMutablePath(), text = Array(d.utf8); var i = 0, command: UInt8 = 0, at = CGPoint.zero, start = CGPoint.zero, turn: CGPoint?
        func number() -> CGFloat? {
            while i < text.count, text[i] <= 32 || text[i] == 44 { i += 1 }
            let from = i
            if i < text.count, text[i] == 45 || text[i] == 43 { i += 1 }
            var dot = false
            while i < text.count, (48...57).contains(text[i]) || (text[i] == 46 && !dot) || text[i] == 101 || (text[i] == 45 && text[i - 1] == 101) { if text[i] == 46 { dot = true }; i += 1 }
            return i > from ? Double(String(decoding: text[from..<i], as: UTF8.self)).map { CGFloat($0) } : nil
        }
        func point(_ relative: Bool) -> CGPoint? { guard let x = number(), let y = number() else { return nil }; return relative ? CGPoint(x: at.x + x, y: at.y + y) : CGPoint(x: x, y: y) }
        while i < text.count {
            while i < text.count, text[i] <= 32 || text[i] == 44 { i += 1 }
            guard i < text.count else { break }
            if text[i] >= 65 { command = text[i]; i += 1; if command | 32 == 122 { p.closeSubpath(); at = start; turn = nil; continue } }
            let near = command >= 97, was = i
            switch command | 32 {
            case 109: if let t = point(near) { p.move(to: t); at = t; start = t; command = near ? 108 : 76 }; turn = nil
            case 108: if let t = point(near) { p.addLine(to: t); at = t }; turn = nil
            case 104: if let x = number() { at.x = near ? at.x + x : x; p.addLine(to: at) }; turn = nil
            case 118: if let y = number() { at.y = near ? at.y + y : y; p.addLine(to: at) }; turn = nil
            case 99: if let a = point(near), let b = point(near), let t = point(near) { p.addCurve(to: t, control1: a, control2: b); at = t; turn = b }
            case 115: if let b = point(near), let t = point(near) { let a = turn.map { CGPoint(x: 2 * at.x - $0.x, y: 2 * at.y - $0.y) } ?? at; p.addCurve(to: t, control1: a, control2: b); at = t; turn = b }
            case 113: if let a = point(near), let t = point(near) { p.addQuadCurve(to: t, control: a); at = t; turn = nil }
            default: return p
            }
            if i == was { return p }
        }
        return p
    }
}

/// "text $formula$ text", as the questions are written: the dollars always come in pairs.
public enum Piece: Equatable, Sendable {
    case words(String), formula(String)
    public static func split(_ source: String) -> [Piece] {
        source.split(separator: "$", omittingEmptySubsequences: false).enumerated().compactMap { i, part in part.isEmpty ? nil : i % 2 == 0 ? .words(String(part)) : .formula(String(part)) }
    }
}
