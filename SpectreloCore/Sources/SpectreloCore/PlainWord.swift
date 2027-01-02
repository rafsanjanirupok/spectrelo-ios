import Foundation

/// What an ordinary dictionary says to a word, and which of the two dictionaries stands first. English only.
public struct PlainWord: Decodable, Equatable, Sendable {
    public struct Study: Decodable, Equatable, Sendable { public let slug: String, term: String }
    public struct Sense: Decodable, Equatable, Sendable {
        public let text: String, isOld: Bool
        private enum Key: String, CodingKey { case text, obsolete }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); text = try c.decode(String.self, forKey: .text); isOld = c.soft(.obsolete) ?? false }
    }
    public struct Entry: Decodable, Equatable, Sendable {
        public let word: String, part: String?, isOld: Bool, senses: [Sense]
        private enum Key: String, CodingKey { case word, pos, old, senses }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); word = try c.decode(String.self, forKey: .word); part = c.softWords(.pos); isOld = c.soft(.old) ?? false; senses = c.softList(.senses) }
        private init(_ e: Entry) { word = e.word; part = e.part; isOld = e.isOld; senses = Array(e.senses.prefix(1)) }
        var short: Entry { Entry(self) }
    }
    public enum First: String, Sendable { case study, plain }
    /// `study`: our entry that is this very word, or its base form. `first` is the server's word; a server before 1.36.0 says nothing.
    public let study: Study?, entries: [Entry], first: First?
    private enum Key: String, CodingKey { case study, plain, first }
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); study = c.soft(.study); entries = c.softList(.plain, Entry.self).filter { !$0.senses.isEmpty }; first = c.softWords(.first).flatMap(First.init) }
    public var isFromOldBook: Bool { entries.contains(where: \.isOld) }

    /// Worth asking: two English letters side by side, and no more than the server takes.
    public static func asked(_ words: String) -> String? { let w = String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)); return w.range(of: "[A-Za-z]{2}", options: .regularExpression) != nil ? w : nil }
}

/// The matches of the study dictionary and the ordinary meaning, in the order the server gives. The app never compares words itself.
public struct WordOrder: Equatable, Sendable {
    public enum Lead: Equatable, Sendable { case none, words([DictionaryEntry]), base(PlainWord.Study), meaning(PlainWord) }
    public let lead: Lead
    /// Under our own entry: the first ordinary meaning and no more.
    public let short: PlainWord.Entry?
    public let rest: [DictionaryEntry]
    public init(_ rows: [DictionaryEntry], _ plain: PlainWord?) {
        // An older server was asked only where ours had nothing.
        let old: PlainWord.First? = rows.isEmpty ? (plain?.study != nil ? .study : .plain) : nil
        if let p = plain, let first = p.first ?? old {
            if first == .plain, !p.entries.isEmpty { lead = .meaning(p); short = nil; rest = rows; return }
            if first == .study, let s = p.study {
                let own = rows.filter { $0.id == s.slug }
                lead = own.isEmpty ? .base(s) : .words(own); short = p.entries.first?.short; rest = rows.filter { $0.id != s.slug }; return
            }
        }
        lead = .none; short = nil; rest = rows
    }
    /// Something stands before the rest: then the rest has a heading.
    public var isRelated: Bool { lead != .none && !rest.isEmpty }
    public var isEmpty: Bool { lead == .none && rest.isEmpty }
}
extension API {
    public func plainWord(_ word: String, token: String) async throws -> PlainWord { try await read(Wrapped<PlainWord>.self, request("GET", "dictionary/plain", token: token, query: ["word": word])).data }
}
