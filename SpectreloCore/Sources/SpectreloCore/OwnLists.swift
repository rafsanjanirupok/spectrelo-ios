import Foundation

/// A word with the student's own meaning.
public struct OwnTerm: Decodable, Identifiable, Hashable, Sendable {
    public enum Tongue: String, CaseIterable, Sendable { case en, bn, ar, la, other }
    public let id: String, term: String, meaning: String, tongue: Tongue, others: [String], course: String?, isByAI: Bool
    public init(from d: any Decoder) throws {
        let c = try d.plan(); id = try c.must("id"); term = try c.must("term"); meaning = c.get("definition") ?? ""; tongue = (c.get("language") as String?).flatMap(Tongue.init) ?? .other
        others = c.get("synonyms") ?? []; course = c.get("course_id"); isByAI = c.get("ai_generated") ?? false
    }
    public func has(_ w: String) -> Bool { w.isEmpty || ([term, meaning] + others).contains { $0.localizedStandardContains(w) } }
}
public struct OwnTermDraft: Sendable, Equatable {
    public var id: String?, term = "", meaning = "", tongue = OwnTerm.Tongue.en, others = "", course: String?
    public init() {}
    public init(_ t: OwnTerm) { id = t.id; term = t.term; meaning = t.meaning; tongue = t.tongue; others = t.others.joined(separator: ", "); course = t.course }
    private func tidy(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var canSave: Bool { !tidy(term).isEmpty && tidy(term).count <= 160 && !tidy(meaning).isEmpty && tidy(meaning).count <= 10_000 }
    var body: [String: any Sendable] {
        let o = others.split(whereSeparator: { ",،;\n".contains($0) }).map { String(tidy(String($0)).prefix(80)) }.filter { !$0.isEmpty }
        return ["term": tidy(term), "definition": tidy(meaning), "language": tongue.rawValue, "synonyms": Array(o.prefix(20)), "course_id": course.orNull]
    }
}

/// A website, a video or a tool the student comes back to.
public struct OwnLink: Decodable, Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case website, video, book, article, tool, external_tool, other }
    public let id: String, title: String, address: String, kind: Kind, about: String?, provider: String?, licence: String?, opened: Int, last: Date?, course: String?
    public var url: URL? { Self.safe(address) }
    public init(from d: any Decoder) throws {
        let c = try d.plan(); id = try c.must("id"); title = try c.must("title"); address = c.get("url") ?? ""; kind = (c.get("kind") as String?).flatMap(Kind.init) ?? .other
        about = c.get("description"); provider = c.get("provider"); licence = c.get("licence"); opened = c.get("opened_count") ?? 0; last = (c.get("last_opened_at") as String?).flatMap(serverDate); course = c.get("course_id")
    }
    /// Only a real web address may be opened.
    public static func safe(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines), u = URL(string: t.contains("://") ? t : "https://" + t)
        guard let u, ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let h = u.host(), h.contains("."), !h.hasPrefix("."), !h.hasSuffix(".") else { return nil }
        return u
    }
}
public struct OwnLinkDraft: Sendable, Equatable {
    public var id: String?, title = "", address = "", kind = OwnLink.Kind.website, about = "", provider = "", licence = "", course: String?
    public init() {}
    public init(_ l: OwnLink) { id = l.id; title = l.title; address = l.address; kind = l.kind; about = l.about ?? ""; provider = l.provider ?? ""; licence = l.licence ?? ""; course = l.course }
    private func tidy(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var canSave: Bool { !tidy(title).isEmpty && tidy(title).count <= 200 && tidy(address).count <= 2000 && OwnLink.safe(address) != nil && tidy(about).count <= 2000 && tidy(provider).count <= 200 && tidy(licence).count <= 200 }
    var body: [String: any Sendable] {
        func words(_ s: String) -> any Sendable { let t = tidy(s); return t.isEmpty ? NSNull() : t as any Sendable }
        return ["title": tidy(title), "url": OwnLink.safe(address)?.absoluteString ?? "", "kind": kind.rawValue, "description": words(about), "provider": words(provider), "licence": words(licence), "course_id": course.orNull]
    }
}

/// Something to pass before a term ends: a test, an assignment, an exam. It can hold smaller ones.
public struct Hurdle: Decodable, Identifiable, Hashable, Sendable {
    public enum State: String, CaseIterable, Sendable { case pending, cleared, retake }
    public let id: String, course: String, parent: String?, kind: String, title: String, due: String?, state: State, cleared: String?, score: String?
    public init(from d: any Decoder) throws {
        let c = try d.plan(); id = try c.must("id"); course = c.get("course_id") ?? ""; parent = c.get("parent_id"); kind = c.get("kind") ?? ""; title = try c.must("title")
        due = (c.get("due_date") as String?).map { String($0.prefix(10)) }; state = (c.get("status") as String?).flatMap(State.init) ?? .pending; cleared = (c.get("cleared_at") as String?).map { String($0.prefix(10)) }; score = c.get("score_text")
    }
    /// The one kind with a meaning of its own: an experiment of a subject's lab part.
    public static let experiment = "experiment"
    public var isExperiment: Bool { kind == Self.experiment }
    public struct Group: Identifiable, Sendable { public let card: Hurdle, parts: [Hurdle]; public var id: String { card.id } }
    /// In the server's order. A part whose card is missing stands alone.
    public static func groups(_ all: [Hurdle]) -> [Group] {
        let ids = Set(all.map(\.id))
        return all.filter { h in h.parent.map { !ids.contains($0) } ?? true }.map { c in Group(card: c, parts: all.filter { $0.parent == c.id }) }
    }
}
public struct HurdleDraft: Sendable, Equatable {
    public var id: String?, course: String, parent: String?, kind = "", title = "", due: String?, state = Hurdle.State.pending, score = ""
    public init(course: String, parent: String? = nil) { self.course = course; self.parent = parent }
    public init(_ h: Hurdle) { id = h.id; course = h.course; parent = h.parent; kind = h.kind; title = h.title; due = h.due; state = h.state; score = h.score ?? "" }
    private func tidy(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var canSave: Bool { !tidy(kind).isEmpty && tidy(kind).count <= 60 && !tidy(title).isEmpty && tidy(title).count <= 160 && tidy(score).count <= 40 }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = ["kind": tidy(kind), "title": tidy(title), "status": state.rawValue, "due_date": due.orNull, "parent_id": parent.orNull, "score_text": tidy(score).isEmpty ? NSNull() : tidy(score) as any Sendable]
        if id == nil { b["course_id"] = course }
        return b
    }
}
/// A pasted list: one on each line.
public enum LabLines {
    public static func read(_ text: String) -> [String] { text.split(whereSeparator: \.isNewline).map { String($0.trimmingCharacters(in: .whitespaces).prefix(160)) }.filter { !$0.isEmpty } }
}
/// What is left in one subject, and its next days.
public struct HurdleCount: Decodable, Identifiable, Hashable, Sendable {
    public struct Subject: Decodable, Hashable, Sendable { public let id: String, name: String }
    public struct Next: Decodable, Identifiable, Hashable, Sendable { public let id: String, title: String, due_date: String }
    public let course: Subject, pending: Int, retake: Int, cleared: Int, next: [Next]
    public var id: String { course.id }
}
extension Optional where Wrapped: Sendable { var orNull: any Sendable { self.map { $0 as any Sendable } ?? NSNull() } }

extension API {
    /// The three lists are kept the same way: written, changed, deleted, taken back, put away.
    public enum OwnList: String, Sendable { case glossary, resources, milestones }
    public func ownTerms(token: String) async throws -> [OwnTerm] { try await read(Wrapped<PlanRows<OwnTerm>>.self, request("GET", "glossary", token: token)).data.rows }
    public func links(token: String) async throws -> [OwnLink] { try await read(Wrapped<PlanRows<OwnLink>>.self, request("GET", "resources", token: token)).data.rows }
    public func hurdles(of course: String, token: String) async throws -> [Hurdle] { try await read(Wrapped<PlanRows<Hurdle>>.self, request("GET", "milestones", token: token, query: ["course_id": course])).data.rows }
    public func hurdleCounts(token: String) async throws -> [HurdleCount] { try await read(Wrapped<PlanRows<HurdleCount>>.self, request("GET", "milestones/overview", token: token)).data.rows }
    private func write(_ l: OwnList, _ id: String?, _ body: [String: any Sendable], token: String) async throws { try await plan(id == nil ? "POST" : "PATCH", id.map { "\(l.rawValue)/\($0)" } ?? l.rawValue, body, token: token) }
    public func save(term d: OwnTermDraft, token: String) async throws { try await write(.glossary, d.id, d.body, token: token) }
    public func save(link d: OwnLinkDraft, token: String) async throws { try await write(.resources, d.id, d.body, token: token) }
    public func save(hurdle d: HurdleDraft, token: String) async throws { try await write(.milestones, d.id, d.body, token: token) }
    public func set(hurdle id: String, _ s: Hurdle.State, token: String) async throws { try await write(.milestones, id, ["status": s.rawValue], token: token) }
    public func delete(_ id: String, in l: OwnList, token: String) async throws { try await plan("DELETE", "\(l.rawValue)/\(id)", token: token) }
    public func restore(_ id: String, in l: OwnList, token: String) async throws { try await plan("POST", "\(l.rawValue)/\(id)/restore", token: token) }
    public func put(_ id: String, in l: OwnList, away: Bool, token: String) async throws { try await plan("POST", "\(l.rawValue)/\(id)/\(away ? "archive" : "unarchive")", token: token) }
    public func away(in l: OwnList, token: String) async throws -> [AwayThing] { try await read(Wrapped<ReadableList<AwayThing>>.self, request("GET", l.rawValue, token: token, query: ["include_archived": "1"])).data.all.filter(\.isAway) }
    /// The visit is counted, nothing more: opening a website is no proof of learning.
    public func opened(link id: String, token: String) async throws { try await plan("POST", "resources/\(id)/open", token: token) }
    public func flashcard(front: String, back: String, course: String, token: String) async throws { try await plan("POST", "questions", ["type": "flashcard", "course_id": course, "stem": front, "model_answer": back], token: token) }
}
