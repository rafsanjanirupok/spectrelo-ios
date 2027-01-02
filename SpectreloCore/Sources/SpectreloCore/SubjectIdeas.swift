import Foundation

/// Subjects AI thinks are usual for what the student studies. Nothing is added until they choose.
public struct SubjectIdeas: Decodable, Equatable, Sendable {
    public enum Sureness: String, Decodable, Sendable { case high, medium, low }
    public struct Idea: Decodable, Equatable, Sendable {
        public let name: String
        /// A subject that is there already: only its new chapters are offered.
        public let own: String?
        public let sureness: Sureness, chapters: [String]
        public init(from d: any Decoder) throws { let r = try RowReader(d); name = try r.must("name"); own = r.words("existing_course_id"); sureness = r.words("confidence").flatMap(Sureness.init) ?? .low; chapters = r.list("topics") }
        public init(name: String, own: String? = nil, sureness: Sureness = .low, chapters: [String]) { self.name = name; self.own = own; self.sureness = sureness; self.chapters = chapters }
    }
    public let ideas: [Idea], school: String?, programme: String?, year: Int?
    private struct Basis: Decodable { let school: String?, programme: String?, year: Int?; init(from d: any Decoder) throws { let r = try RowReader(d); school = r.words("institution"); programme = r.words("programme"); year = r.may("year") } }
    public init(from d: any Decoder) throws { let r = try RowReader(d), b = r.may("basis", Basis.self); ideas = r.list("courses"); school = b?.school; programme = b?.programme; year = b?.year }
}

/// What is ticked. A chapter of a new subject brings the subject along; without the subject its chapters go too.
public struct IdeaChoice: Equatable, Sendable {
    private struct Chapter: Hashable { let idea: Int, number: Int }
    public let ideas: [SubjectIdeas.Idea]
    private var subjects: Set<Int> = [], chapters: Set<Chapter> = []
    public init(_ ideas: [SubjectIdeas.Idea]) { self.ideas = ideas; all(true) }
    public mutating func all(_ on: Bool) {
        subjects = on ? Set(ideas.indices.filter { ideas[$0].own == nil }) : []
        chapters = on ? Set(ideas.indices.flatMap { i in ideas[i].chapters.indices.map { Chapter(idea: i, number: $0) } }) : []
    }
    public func has(_ i: Int) -> Bool { subjects.contains(i) }
    public func has(_ i: Int, chapter n: Int) -> Bool { chapters.contains(Chapter(idea: i, number: n)) }
    public mutating func turn(_ i: Int) { if subjects.remove(i) != nil { chapters = chapters.filter { $0.idea != i } } else { subjects.insert(i) } }
    public mutating func turn(_ i: Int, chapter n: Int) {
        let c = Chapter(idea: i, number: n)
        if chapters.remove(c) == nil { chapters.insert(c); if ideas[i].own == nil { subjects.insert(i) } }
    }
    /// Each new subject and each chapter.
    public var count: Int { subjects.count + chapters.count }
    var body: [[String: any Sendable]] {
        ideas.indices.compactMap { i in
            let idea = ideas[i], names = idea.chapters.indices.filter { has(i, chapter: $0) }.map { idea.chapters[$0] }
            if let own = idea.own { return names.isEmpty ? nil : ["name": idea.name, "existing_course_id": own, "topics": names] }
            return has(i) ? ["name": idea.name, "topics": names] : nil
        }
    }
}

extension API {
    public func subjectIdeas(token: String) async throws -> SubjectIdeas { try await read(Wrapped<SubjectIdeas>.self, slow(request("POST", "ai/discovery", token: token))).data }
    public func add(_ c: IdeaChoice, token: String) async throws { _ = try await send(request("POST", "ai/discovery/apply", token: token, body: ["courses": c.body])) }
    /// The student's own questions a doubt is about.
    public func link(questions: [String], to doubt: String, token: String) async throws { _ = try await send(request("PATCH", "doubts/\(doubt)", token: token, body: ["question_ids": Array(questions.prefix(50))])) }
}
