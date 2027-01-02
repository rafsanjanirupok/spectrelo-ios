import Foundation

/// How far one is with a lecture or a chapter. The student says so.
public enum Covered: String, CaseIterable, Sendable { case notStarted = "not_started", inClass = "covered_in_class", alone = "self_studied", revised }

/// A lecture of an own subject, with its slides and what was written about them.
public struct Lecture: Decodable, Identifiable, Equatable, Sendable {
    public struct File: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, title: String, progress: Double, isRead: Bool
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); title = try c.must("title"); progress = c.get("progress") ?? 0; isRead = c.get("completed") ?? false }
    }
    public let id: String, title: String, teacher: String?, date: String?, chapter: PlanTask.Topic?, chapterID: String?
    public let covered: Covered?, coveredOn: String?, files: [File], notes: Int, doubts: Int, questions: Int
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); title = try c.must("title"); teacher = c.get("instructor"); date = c.get("date"); chapter = c.get("topic"); chapterID = c.get("topic_id") ?? chapter?.id
        covered = (c.get("coverage") as String?).flatMap(Covered.init); coveredOn = c.get("coverage_on"); files = c.list("sources")
        notes = c.get("notes_count") ?? 0; doubts = c.get("doubts_count") ?? 0; questions = c.get("questions_count") ?? 0
    }
}
public struct LectureDraft: Equatable, Sendable {
    public let id: String?, course: String
    public var title = "", teacher = "", date: String?, chapter: String?
    public init(course: String, date: String? = nil) { id = nil; self.course = course; self.date = date }
    public init(_ l: Lecture, course: String) { id = l.id; self.course = course; title = l.title; teacher = l.teacher ?? ""; date = l.date; chapter = l.chapterID }
    public var isReady: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var body: [String: any Sendable] {
        let who = teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        var b: [String: any Sendable] = ["title": title.trimmingCharacters(in: .whitespacesAndNewlines), "instructor": orNull(who.isEmpty ? nil : who), "date": orNull(date), "topic_id": orNull(chapter)]
        if id == nil { b["course_id"] = course }
        return b
    }
}

/// What one wants to be able to do at the end of a subject, with the questions that test it.
public struct Aim: Decodable, Identifiable, Equatable, Sendable {
    public struct Link: Decodable, Equatable, Sendable { public let id: String, name: String; public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); name = c.get("title") ?? c.get("name") ?? "" } }
    private struct Asked: Decodable { let id: String }
    public let id: String, text: String, chapterID: String?, questions: [String], file: Link?, lecture: Link?, exam: Link?
    public init(from d: any Decoder) throws {
        let c = try d.plan(), q: [Asked] = c.list("questions")
        id = try c.must("id"); text = try c.must("text"); chapterID = c.get("topic_id"); questions = q.map(\.id); file = c.get("source"); lecture = c.get("lecture"); exam = c.get("assessment")
    }
}
public struct AimDraft: Equatable, Sendable {
    public let id: String?, course: String
    public var text = "", chapter: String?, questions: [String] = [], file: String?, lecture: String?, exam: String?
    public static let mostQuestions = 100
    public init(course: String) { id = nil; self.course = course }
    public init(_ a: Aim, course: String) { id = a.id; self.course = course; text = a.text; chapter = a.chapterID; questions = a.questions; file = a.file?.id; lecture = a.lecture?.id; exam = a.exam?.id }
    public var isReady: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public mutating func pick(_ q: String) { if questions.contains(q) { questions.removeAll { $0 == q } } else if questions.count < Self.mostQuestions { questions.append(q) } }
    var body: [String: any Sendable] {
        ["course_id": course, "topic_id": orNull(chapter), "text": text.trimmingCharacters(in: .whitespacesAndNewlines), "question_ids": questions, "source_id": orNull(file), "lecture_id": orNull(lecture), "assessment_id": orNull(exam)]
    }
}

extension API {
    public enum SubjectThing: String, Sendable { case lectures, objectives, references, worksheets, audio }
    public func lectures(of course: String, token: String) async throws -> [Lecture] { try await read(Wrapped<PlanRows<Lecture>>.self, request("GET", "lectures", token: token, query: ["course_id": course])).data.rows }
    public func save(lecture d: LectureDraft, token: String) async throws { try await plan(d.id == nil ? "POST" : "PATCH", d.id.map { "lectures/\($0)" } ?? "lectures", d.body, token: token) }
    /// nil takes the mark away. The server writes down the day.
    public func cover(lecture id: String, _ c: Covered?, token: String) async throws { try await plan("PUT", "lectures/\(id)/coverage", ["coverage": orNull(c?.rawValue)], token: token) }
    public func cover(chapter id: String, _ c: Covered?, token: String) async throws { try await plan("PUT", "topics/\(id)/coverage", ["coverage": orNull(c?.rawValue)], token: token) }
    public func aims(of course: String, token: String) async throws -> [Aim] { try await read(Wrapped<PlanRows<Aim>>.self, request("GET", "objectives", token: token, query: ["course_id": course])).data.rows }
    public func save(aim d: AimDraft, token: String) async throws { try await plan(d.id == nil ? "POST" : "PATCH", d.id.map { "objectives/\($0)" } ?? "objectives", d.body, token: token) }
    public func delete(_ id: String, in t: SubjectThing, token: String) async throws { try await plan("DELETE", "\(t.rawValue)/\(id)", token: token) }
    public func restore(_ id: String, in t: SubjectThing, token: String) async throws { try await plan("POST", "\(t.rawValue)/\(id)/restore", token: token) }
    public func put(_ id: String, in t: SubjectThing, away: Bool, token: String) async throws { try await plan("POST", "\(t.rawValue)/\(id)/\(away ? "archive" : "unarchive")", token: token) }
    public func away(in t: SubjectThing, course: String, token: String) async throws -> [AwayThing] { try await read(Wrapped<ReadableList<AwayThing>>.self, request("GET", t.rawValue, token: token, query: ["include_archived": "1", "course_id": course])).data.all.filter(\.isAway) }
}
