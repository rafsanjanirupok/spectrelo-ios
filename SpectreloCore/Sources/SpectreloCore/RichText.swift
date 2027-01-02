import Foundation

/// A text of the exam bank, in pieces from top to bottom, read by the website's rules (web/src/features/exambank/text.ts):
/// code first, so that a $ or a <p> inside a program is never read as a formula or as markup.
public enum RichText {
    public enum Piece: Equatable, Sendable { case words(String, isBold: Bool), code(String), formula(String) }
    public enum Block: Equatable, Sendable { case line([Piece]), program(String), display(String), picture(String)
        /// Its first row is the head; a head without words is not drawn.
        case table([[[Piece]]]) }

    // A $ inside a formula's braces belongs to the formula, as in \ce{A ->[$\Delta$] B}.
    private static let inBraces = (0..<5).reduce(#"\{(?:[^{}\\]|\\[\s\S])*\}"#) { inner, _ in #"\{(?:[^{}\\]|\\[\s\S]|"# + inner + #")*\}"# }
    private nonisolated(unsafe) static let pattern = try! NSRegularExpression(pattern: #"(?<![^\n])(\|[^\n]*\|[ \t]*\n\|[ \t]*:?-{3,}[-| \t:]*(?:\n\|[^\n]*\|[ \t]*(?![^\n]))*)|```[a-z]*\n?([\s\S]*?)```|(?<!`)`(?!`)([^`\n]+)`(?!`)|\$\$([\s\S]*?)\$\$|\[\[img:(\w+)\]\]|\$((?:[^$\{\}\\]|\\[\s\S]|"# + inBraces.replacingOccurrences(of: "[^{}", with: #"[^\{\}"#) + #")*)\$|\n|\*\*"#)
    private nonisolated(unsafe) static let closes = try! NSRegularExpression(pattern: #"^[^\s*][^\n]*?\*\*"#)

    public static func blocks(_ source: String) -> [Block] {
        let all = source as NSString
        var out: [Block] = [], line: [Piece] = [], isBold = false, at = 0
        func flush() {
            isBold = false
            if line.contains(where: { if case .words(let w, _) = $0 { !w.allSatisfy(\.isWhitespace) } else { true } }) { out.append(.line(line)) }
            line = []
        }
        func words(to end: Int) { if end > at { line.append(.words(plain(all.substring(with: NSRange(location: at, length: end - at))), isBold: isBold)) } }
        for m in pattern.matches(in: source, range: NSRange(location: 0, length: all.length)) {
            func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : all.substring(with: m.range(at: i)) }
            let end = m.range.upperBound, isStars = all.substring(with: m.range) == "**"
            if isStars {
                // Words between two ** are bold, over formulas too, within one line; ** alone stays as it is.
                if !isBold, closes.firstMatch(in: source, options: [.anchored], range: NSRange(location: end, length: all.length - end)) == nil { continue }
                words(to: m.range.location); at = end; isBold.toggle(); continue
            }
            words(to: m.range.location); at = end
            if let c = group(3) { line.append(.code(c)) } else if let f = group(6) { line.append(.formula(readable(f))) } else {
                flush()
                if let t = group(1) { out.append(.table(table(t))) } else if let p = group(2) { out.append(.program(p.hasSuffix("\n") ? String(p.dropLast()) : p)) } else if let d = group(4) { out.append(.display(readable(d))) } else if let p = group(5) { out.append(.picture(p)) }
            }
        }
        words(to: all.length); flush()
        return out
    }

    /// Every row gets as many cells as the head has. A cell is a line like any other.
    private static func table(_ s: String) -> [[[Piece]]] {
        var rows = s.split(separator: "\n", omittingEmptySubsequences: false).map { cells(String($0)) }
        if rows.count > 1 { rows.remove(at: 1) } // the line under the head
        let wide = rows.first?.count ?? 0
        return rows.map { r in (0..<wide).map { i in i < r.count ? words(blocks(r[i])) : [] } }
    }
    private static func words(_ all: [Block]) -> [Piece] { var out: [Piece] = []; for case .line(let l) in all { out += l }; return out }
    /// A | inside a formula ($|z|$) belongs to the formula.
    static func cells(_ row: String) -> [String] {
        var s = Substring(row.trimmingCharacters(in: .whitespaces)); if s.first == "|" { s.removeFirst() }; if s.last == "|" { s.removeLast() }
        var out = [""], at = s.startIndex
        while at < s.endIndex {
            if s[at] == "$", let end = closing(s, after: at) { out[out.count - 1] += s[at...end]; at = s.index(after: end); continue }
            if s[at] == "|" { out.append("") } else { out[out.count - 1].append(s[at]) }
            at = s.index(after: at)
        }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }
    private static func closing(_ s: Substring, after start: Substring.Index) -> Substring.Index? {
        var i = s.index(after: start)
        while i < s.endIndex {
            if s[i] == "$" { return i }
            if s[i] == "\\" { i = s.index(after: i); if i == s.endIndex { return nil } }
            i = s.index(after: i)
        }
        return nil
    }

    /// Outside formulas and code a few habits of TeX are left in the words: \% for a percent sign, -- for a dash, `` and '' for quotation marks.
    private static func plain(_ s: String) -> String {
        guard s.contains(where: { "\\-`'".contains($0) }) else { return s }
        var s = s.replacing(#"\\([%_"])"#, "$1").replacing(#"\\(?:quad|par|ttfamily)(?![a-z])"#, " ")
        s = s.replacing("(?<!-)--(?!-)", "–").replacingOccurrences(of: "``", with: "“").replacingOccurrences(of: "''", with: "”")
        return s
    }
    /// Two things TeX reads and the engine does not: a raised circle in the words over an arrow, and a formula inside words.
    private static func readable(_ tex: String) -> String {
        guard tex.contains(#"\ce{"#) else { return tex }
        return tex.replacing(#"\^\{?\\circ\}?\s*C"#, " °C").replacing(#"(\\text\{[^\{\}]*)(\\ce\{[^\{\}]*\})(?=[^\{\}]*\})"#, #"$1\$$2\$"#)
    }
}

private extension String {
    func replacing(_ pattern: String, _ new: String) -> String { replacingOccurrences(of: pattern, with: new, options: .regularExpression) }
}

extension ExamQuestion {
    public var home: ExamHome { isRich ? .bank : .chapters }
    /// Every text of this question that may hold a formula.
    public var texts: [String] { [passage, stem].compactMap(\.self) + statements + options + parts.flatMap { [$0.question, $0.answer ?? ""] } + [solution ?? "", note ?? ""] }
    /// The numbers of statements, the same on every paper.
    public static func roman(_ i: Int) -> String { ["i.", "ii.", "iii.", "iv.", "v."][min(max(i, 0), 4)] }
    /// Printed under statements i, ii and iii in every language of the app.
    public static let which = "নিচের কোনটি সঠিক?"
}
