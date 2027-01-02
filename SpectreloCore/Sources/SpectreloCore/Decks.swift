import Foundation

/// A student's own file of questions, before and after it is taken into the bank. The server reads it each time and keeps nothing.
public enum Deck {
    public enum Format: String, Sendable { case ankiText = "anki_text", csv, apkg, own = "fahmilo" }
    public enum SaveAs: String, CaseIterable, Sendable { case csv, anki, own = "fahmilo" }
    public enum Skip: String, CaseIterable, Sendable { case duplicate, empty, too_long, invalid, invalid_cloze }
    public enum Left: String, CaseIterable, Sendable { case images, matching_sets, calculations, cases, statements, structured }
    public enum Warning: String, Sendable { case extra_fields, tags_trimmed, topic_unmatched }
    public static let endings = ["txt", "csv", "tsv", "apkg", "json"]
    /// The server's own limit for each kind of file.
    public static func most(_ ending: String) -> Int { (ending.lowercased() == "apkg" ? 50 : 5) << 20 }

    /// Which column of a table is which side of a card.
    public struct Columns: Equatable, Sendable {
        public enum Side: String, CaseIterable, Sendable { case front, back, tags, topic }
        private var place: [Side: Int] = [:]
        public init() {}
        init(_ d: [String: Int?]) { for s in Side.allCases { place[s] = d[s.rawValue] ?? nil } }
        public subscript(_ s: Side) -> Int? { get { place[s] } set { place[s] = newValue } }
        var fields: [(String, String)] { Side.allCases.compactMap { s in place[s].map { ("map_\(s.rawValue)", String($0)) } } }
    }
    public struct File: Equatable, Sendable {
        public let url: URL, name: String
        public init(url: URL, name: String) { self.url = url; self.name = name }
    }
    public struct Preview: Decodable, Sendable {
        public struct Note: Decodable, Sendable { public let stem: String, answer: String?, tags: [String]? }
        public let format: Format?, count: Int, kinds: [(kind: OwnQuestion.Kind, count: Int)], skipped: [Skip: Int], mediaSkipped: Int, warnings: [(kind: Warning, count: Int)], sample: [Note]
        public let hasBlanks: Bool, names: [String], columns: Columns, asksColumns: Bool, hasHeader: Bool
        public init(from d: any Decoder) throws {
            struct W: Decodable { let code: String, count: Int? }
            let c = try d.plan(), by: [String: Int] = c.get("by_type") ?? [:]
            format = (c.get("format") as String?).flatMap(Format.init); count = c.get("importable") ?? 0; mediaSkipped = c.get("media_skipped") ?? 0
            kinds = OwnQuestion.Kind.allCases.compactMap { k in by[k.rawValue].map { (k, $0) } }; skipped = Deck.skips(c.get("skipped"))
            warnings = (c.list("warnings") as [W]).compactMap { w in Warning(rawValue: w.code).map { ($0, w.count ?? 1) } }; sample = c.list("sample")
            hasBlanks = c.get("has_cloze") ?? false; names = c.get("columns") ?? []; columns = Columns(c.get("mapping") ?? [:]); asksColumns = c.get("needs_mapping") ?? false; hasHeader = c.get("header") ?? true
        }
    }
    public struct Added: Decodable, Sendable {
        public let count: Int, wasDone: Bool, skipped: [Skip: Int]
        public init(from d: any Decoder) throws { let c = try d.plan(); count = try c.must("created"); wasDone = c.get("replayed") ?? false; skipped = Deck.skips(c.get("skipped")) }
    }
    public struct Saved: Decodable, Sendable {
        public let name: String, content: String, count: Int, left: [Left: Int]
        public init(from d: any Decoder) throws {
            let c = try d.plan(), l: [String: Int] = c.get("skipped") ?? [:]; content = try c.must("content"); count = try c.must("exported")
            // Only the last part of a name: it becomes a file on the phone.
            name = (try c.must("filename") as String).split(separator: "/").last.map(String.init) ?? "questions.txt"
            left = Dictionary(uniqueKeysWithValues: Left.allCases.compactMap { k in l[k.rawValue].flatMap { $0 > 0 ? (k, $0) : nil } })
        }
    }
    static func skips(_ d: [String: Int]?) -> [Skip: Int] { Dictionary(uniqueKeysWithValues: Skip.allCases.compactMap { k in d?[k.rawValue].flatMap { $0 > 0 ? (k, $0) : nil } }) }
}

extension API {
    private func form(_ f: Deck.File, course: String, columns: Deck.Columns?, header: Bool?) -> UploadForm {
        var fields = [("course_id", course)]
        if let columns { fields += columns.fields }
        if let header { fields.append(("header", header ? "1" : "0")) }
        return UploadForm(fields: fields, files: [.init(field: "file", name: f.name, type: "application/octet-stream", source: .file(f.url))])
    }
    /// Reads the file and stores nothing.
    public func deckPreview(_ f: Deck.File, course: String, columns: Deck.Columns? = nil, header: Bool? = nil, token: String) async throws -> Deck.Preview {
        try JSONDecoder().decode(Wrapped<Deck.Preview>.self, from: try await upload(form(f, course: course, columns: columns, header: header), to: "questions/import/preview", token: token) { _ in }).data
    }
    /// `key` stays the same when it is sent again after a lost answer: the questions are added once.
    public func addDeck(_ f: Deck.File, course: String, topic: String?, columns: Deck.Columns?, header: Bool?, key: UUID, token: String) async throws -> Deck.Added {
        var form = form(f, course: course, columns: columns, header: header); form.fields.append(("import_key", key.uuidString.lowercased()))
        if let topic { form.fields.append(("topic_id", topic)) }
        return try JSONDecoder().decode(Wrapped<Deck.Added>.self, from: try await upload(form, to: "questions/import", token: token) { _ in }).data
    }
    public func saveDeck(_ f: OwnQuestionFilter, as format: Deck.SaveAs, token: String) async throws -> Deck.Saved {
        var q = f.query; q["flagged"] = .some(nil); q["type"] = f.kind?.rawValue; q["format"] = format.rawValue
        return try await read(Wrapped<Deck.Saved>.self, request("GET", "questions/export", token: token, query: q.compactMapValues { $0 })).data
    }
}
