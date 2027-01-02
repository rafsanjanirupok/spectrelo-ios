import Foundation

/// The form of a note: headings, lists and bold words, written with the same signs as on the website.
public enum NoteForm: CaseIterable, Sendable {
    case bold, heading, list
    public enum Line: Equatable, Sendable { case heading(String, level: Int), bullet(String), numbered(String, String), quote(String), words(String) }

    public static func lines(_ text: String) -> [Line] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let l = raw.trimmingCharacters(in: .whitespaces); guard !l.isEmpty else { return nil }
            if let m = l.firstMatch(of: #/^(#{1,6})\s+(.+)$/#) { return .heading(String(m.2), level: m.1.count) }
            if let m = l.firstMatch(of: #/^[-*+]\s+(.+)$/#) { return .bullet(String(m.1)) }
            if let m = l.firstMatch(of: #/^([0-9]{1,3})[.)]\s+(.+)$/#) { return .numbered(String(m.1), String(m.2)) }
            if let m = l.firstMatch(of: #/^>\s*(.+)$/#) { return .quote(String(m.1)) }
            return .words(l)
        }
    }
    /// The first line without its signs, for a list of notes.
    public static func plain(_ line: String) -> String { line.replacing(#/^\s*(?:#{1,6}|[-*+>])\s+/#) { _ in "" }.replacing("**", with: "") }

    /// Puts the signs around or before what is chosen, or takes them away; and where the cursor stands then, in characters.
    public func turned(_ text: String, _ chosen: Range<Int>) -> (text: String, chosen: Range<Int>) {
        let all = Array(text), from = min(max(0, chosen.lowerBound), all.count), to = min(max(from, chosen.upperBound), all.count)
        if self == .bold {
            let stars = Array("**"), inside = from >= 2 && to + 2 <= all.count && Array(all[(from - 2)..<from]) == stars && Array(all[to..<(to + 2)]) == stars
            if inside { return (String(all[..<(from - 2)] + all[from..<to] + all[(to + 2)...]), (from - 2)..<(to - 2)) }
            return (String(all[..<from] + stars + all[from..<to] + stars + all[to...]), (from + 2)..<(to + 2))
        }
        let sign = Array(self == .heading ? "## " : "- ")
        var start = from; while start > 0, !all[start - 1].isNewline { start -= 1 }
        var end = to; while end < all.count, !all[end].isNewline { end += 1 }
        var rows = all[start..<end].split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(Array.init)
        let isOn = rows.allSatisfy { $0.isEmpty || $0.starts(with: sign) } && rows.contains { !$0.isEmpty }
        rows = rows.map { r in isOn ? (r.isEmpty ? r : Array(r.dropFirst(sign.count))) : r.isEmpty && rows.count > 1 ? r : sign + r }
        let new = Array(rows.joined(separator: ["\n"])), last = start + new.count
        return (String(all[..<start] + new + all[end...]), from == to ? last..<last : start..<last)
    }
}
