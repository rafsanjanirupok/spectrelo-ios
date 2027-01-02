import Foundation

/// What a study pack is made from, and how much.
public struct PackWish: Equatable, Sendable {
    public enum From: Equatable, Sendable { case file(String, pages: Int?), recording(String) }
    public static let counts = [0, 5, 10], mostPages = 10
    public let from: From
    public var first = 1, last = 5, cards = 5, course: String?
    public init(from: From, course: String?, page: Int = 1) {
        self.from = from; self.course = course; first = max(1, page); last = first + 4
        if case .file(_, let n?) = from { first = min(first, max(1, n)); last = min(last, max(1, n)) }
    }
    public var hasGoodPages: Bool {
        guard case .file(_, let n) = from else { return true }
        return first >= 1 && last >= first && last - first < Self.mostPages && last <= n ?? .max
    }
    /// Cards need a subject to stand in; an outline does not.
    public var isReady: Bool { hasGoodPages && (cards == 0 || course != nil) }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = ["cards": cards, "course_id": orNull(course)]
        switch from {
        case .file(let id, _): b["source_id"] = id; b["page_from"] = first; b["page_to"] = last
        case .recording(let id): b["audio_item_id"] = id
        }
        return b
    }
}

/// An outline, key words and cards from own pages or a recording. Every line says where it comes from.
public struct StudyPack: Decodable, Equatable, Sendable {
    public enum Place: Hashable, Sendable { case page(Int), second(Int) }
    public struct Line: Decodable, Equatable, Sendable {
        public let text: String, isUnder: Bool, place: Place
        public init(from d: any Decoder) throws { let c = try d.plan(); text = try c.must("text"); isUnder = (c.get("level") as Int?) == 2; place = try StudyPack.place(d) }
    }
    public struct Term: Decodable, Equatable, Sendable {
        public let term: String, meaning: String, place: Place
        public init(from d: any Decoder) throws { let c = try d.plan(); term = try c.must("term"); meaning = try c.must("definition"); place = try StudyPack.place(d) }
    }
    public let title: String, from: String, course: String?, outline: [Line], terms: [Term], cards: Int
    private struct Origin: Decodable { let id: String, title: String }
    private struct Card: Decodable { let id: String }
    private static func place(_ d: any Decoder) throws -> Place { let c = try d.plan(); if let s: Int = c.get("at") { return .second(s) }; return .page(try c.must("page")) }
    public init(from d: any Decoder) throws {
        let c = try d.plan(), o: Origin = try c.must("origin"), k: [Card] = c.list("cards")
        title = o.title; from = o.id; course = c.get("course_id"); outline = c.list("outline"); terms = c.list("terms"); cards = k.count
    }
    /// The outline as the words of a note; `cite` says a place in the student's language.
    public func note(_ cite: (Place) -> String) -> String { outline.map { ($0.isUnder ? "  - " : "- ") + $0.text + " (" + cite($0.place) + ")" }.joined(separator: "\n") }
    /// All of its words, for a report.
    public var words: String { (outline.map(\.text) + terms.map { $0.term + ": " + $0.meaning }).joined(separator: "\n") }
}

extension API {
    public func studyPack(_ w: PackWish, token: String) async throws -> StudyPack { try await read(Wrapped<StudyPack>.self, slow(request("POST", "ai/study-pack", token: token, body: w.body))).data }
    /// Into the student's own glossary.
    public func keep(terms: [StudyPack.Term], course: String?, token: String) async throws {
        try await plan("POST", "ai/study-pack/terms", ["course_id": orNull(course), "terms": terms.map { ["term": $0.term, "definition": $0.meaning] as [String: any Sendable] }], token: token)
    }
}
