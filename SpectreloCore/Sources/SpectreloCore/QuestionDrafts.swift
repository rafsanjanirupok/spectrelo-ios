import Foundation

/// A question AI wrote from the student's own pages. It is asked nowhere until the student accepts it.
public struct QuestionDraft: Decodable, Identifiable, Equatable, Sendable {
    /// Where it was written from: a page of a file that may be gone by now, or one of the student's notes.
    public enum Origin: Equatable, Sendable { case page(file: String, title: String?, number: Int), note, recording }
    public let question: OwnQuestion, origin: Origin?
    public var id: String { question.id }
    private struct Source: Decodable { let id: String, title: String?, page: Int? }
    private struct From: Decodable { let kind: String? }
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        question = try OwnQuestion(from: d)
        if let s = r.may("source", Source.self), let p = s.page { origin = .page(file: s.id, title: s.title, number: p) } else {
            origin = switch r.may("origin", From.self)?.kind { case "note": .note; case "audio": .recording; default: nil }
        }
    }
    /// All of it in words, for a report.
    public var words: String {
        let right = Set(question.key.right ?? [])
        let options = question.options.map { (right.contains($0.id) ? "✓ " : "- ") + $0.text }
        let sum = question.key.sum.flatMap { s in s.answer.map { "\($0) \(s.unit ?? "")" } }
        return ([question.line] + options + [question.key.model, sum, question.key.explanation].compactMap { $0 }).joined(separator: "\n")
    }
}

/// What the student asks for.
public struct DraftWish: Equatable, Sendable {
    public enum From: Equatable, Sendable { case file(String, pages: Int?), note(String), recording(String, from: Double) }
    public static let kinds: [OwnQuestion.Kind] = [.choice, .several, .trueFalse, .card, .blanks, .short, .sum], counts = [1, 3, 5, 10], mostPages = 10
    public let from: From
    public var first = 1, last = 2, count = 5, kind = OwnQuestion.Kind.choice, course: String?
    public init(from: From, course: String?, page: Int = 1) {
        self.from = from; self.course = course; first = max(1, page); last = first + 1
        if case .file(_, let n?) = from { first = min(first, max(1, n)); last = min(last, max(1, n)) }
    }
    public var hasGoodPages: Bool {
        guard case .file(_, let n) = from else { return true }
        return first >= 1 && last >= first && last - first < Self.mostPages && last <= n ?? .max
    }
    public var isReady: Bool { hasGoodPages && course != nil }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = ["count": count, "type": kind.rawValue]
        if let course { b["course_id"] = course }
        switch from {
        case .file(let id, _): b["source_id"] = id; b["page_from"] = first; b["page_to"] = last
        case .note(let id): b["note_id"] = id
        case .recording(let id, let t): b["audio_item_id"] = id; b["from_ms"] = Int(max(0, t) * 1000); b["to_ms"] = Int(max(0, t) * 1000) + 600_000
        }
        return b
    }
}

/// How many came, and the pages that were too long to be sent along.
public struct DraftsMade: Decodable, Equatable, Sendable {
    public let count: Int, leftOut: [Int]
    public init(from d: any Decoder) throws {
        struct Meta: Decodable { let saved: Int, left_out: [Int]? }
        let m: Meta = try RowReader(d).must("meta")
        count = m.saved; leftOut = m.left_out ?? []
    }
}

extension API {
    public enum Rework: String, Sendable { case reword, split }
    public func drafts(token: String) async throws -> [QuestionDraft] { try await many(request("GET", "ai/drafts", token: token)) }
    public func draft(_ w: DraftWish, token: String) async throws -> DraftsMade { try await read(DraftsMade.self, slow(request("POST", "ai/drafts", token: token, body: w.body))) }
    /// From now on it is asked, reviewed and counted like any other question.
    public func accept(draft id: String, paper: OwnQuestion.Paper?, token: String) async throws {
        _ = try await send(request("POST", "ai/drafts/\(id)/accept", token: token, body: paper.map { ["past_paper": ["label": $0.label, "year": $0.year] as [String: any Sendable]] as [String: any Sendable] } ?? [:]))
    }
    public func refuse(draft id: String, token: String) async throws { _ = try await send(request("DELETE", "ai/drafts/\(id)", token: token)) }
    /// A question that is always forgotten, in other words or as two. The old one stays as it is.
    public func rework(question id: String, _ way: Rework, token: String) async throws -> DraftsMade { try await read(DraftsMade.self, slow(request("POST", "ai/questions/\(id)/rework", token: token, body: ["mode": way.rawValue]))) }
    /// From a solved doubt: its question and the answer the student confirmed. No AI writes here.
    public func draftQuestion(from doubt: String, course: String?, token: String) async throws { _ = try await send(request("POST", "doubts/\(doubt)/draft-question", token: token, body: course.map { ["course_id": $0] as [String: any Sendable] } ?? [:])) }
}
