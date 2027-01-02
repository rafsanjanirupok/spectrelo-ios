import Foundation

/// An exam as whoever runs the course sees it: with its questions, what may still change, and how many sat it.
public struct TaughtExam: Decodable, Identifiable, Equatable, Sendable {
    public struct Counts: Decodable, Equatable, Sendable { public let attempts: Int, students: Int, running: Int, to_mark: Int }
    public let exam: CourseExam, reason: String?, isDraft: Bool, isWithdrawn: Bool, counts: Counts?
    /// Somebody sat it: its questions and its time stand fast.
    public let isSat: Bool
    /// Only when one exam is opened, and then every one of them or none at all: their order is sent back whole.
    public let questions: [CourseQuestion]?
    /// The questions of the tutor's own that are in it already.
    public let taken: Set<String>
    public var id: String { exam.id }
    private struct From: Decodable { let from: String? }
    public init(from d: any Decoder) throws {
        let r = try RowReader(d); exam = try CourseExam(from: d)
        reason = r.words("taken_down_reason"); isDraft = r.words("published_at") == nil; isWithdrawn = r.words("withdrawn_at") != nil; counts = r.may("counts"); isSat = r.may("sat") ?? ((r.may("counts", Counts.self)?.attempts ?? 0) > 0)
        struct Rows: Decodable { let questions: [CourseQuestion]? }
        questions = try Rows(from: d).questions; taken = Set((r.may("questions", [From].self) ?? []).compactMap(\.from))
    }
    public var isFixed: Bool { isSat || exam.status == .takenDown }
    /// Published once; after a withdrawal never again.
    public var canPublish: Bool { isDraft && !exam.isKeyOut && exam.count > 0 && exam.status != .takenDown }
    public var canWithdraw: Bool { !isDraft && !isWithdrawn && exam.status != .takenDown }
    public var canDelete: Bool { !isSat && exam.status != .takenDown }
}

public struct ExamDraft: Equatable, Sendable {
    public static let mostTries = 10, mostPhotoMinutes = 30, mostMinutes = 300
    public var title: String, instructions: String, minutes: String, photoMinutes: Int, tries: Int, opens: Date?, closes: Date?, hasBoard: Bool
    public init(_ e: CourseExam) { title = e.title; instructions = e.instructions ?? ""; minutes = e.minutes.map { String($0) } ?? ""; photoMinutes = e.photoMinutes; tries = e.tries; opens = e.opensAt; closes = e.closesAt; hasBoard = e.hasBoard }
    private static func cut(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// nil inside: no limit. nil outside: not a number of minutes the server takes.
    private var limit: Int?? { switch TypedNumber(minutes) { case .none: .some(nil); case .number(let n): n == n.rounded() && (1...Double(Self.mostMinutes)).contains(n) ? .some(Int(n)) : nil; case .wrong: nil } }
    public var isReady: Bool { !Self.cut(title).isEmpty && limit != nil && (opens == nil || closes == nil || opens! < closes!) }
    /// Only what was changed goes: a time sent back untouched could move by its seconds, and a fixed one would be refused.
    func sent(from old: ExamDraft) -> [String: any Sendable] {
        var b: [String: any Sendable] = [:]
        if title != old.title { b["title"] = Self.cut(title) }
        if instructions != old.instructions { let t = Self.cut(instructions); b["instructions"] = orNull(t.isEmpty ? nil : t) }
        if minutes != old.minutes, let l = limit { b["time_limit_minutes"] = orNull(l) }
        if photoMinutes != old.photoMinutes { b["photo_minutes"] = photoMinutes }
        if tries != old.tries { b["max_attempts"] = tries }
        if opens != old.opens { b["opens_at"] = orNull(opens?.ISO8601Format()) }
        if closes != old.closes { b["closes_at"] = orNull(closes?.ISO8601Format()) }
        if hasBoard != old.hasBoard { b["leaderboard"] = hasBoard }
        return b
    }
}
/// One change to the questions of an exam. It is made to the list as it stands on the server now, so nothing added elsewhere is lost.
public enum ExamStep: Equatable, Sendable {
    case marks(String, Double), order([String]), remove(String)
    /// From a half to a hundred, by halves.
    public static func half(_ text: String) -> Double? { TypedNumber(text).value.flatMap { (0.5...100).contains($0) && ($0 * 2).rounded() == $0 * 2 ? $0 : nil } }
    func made(to all: [(key: String, marks: Double)]) -> [(key: String, marks: Double)] {
        switch self {
        case .marks(let k, let m): all.map { $0.key == k ? (k, m) : $0 }
        case .remove(let k): all.filter { $0.key != k }
        case .order(let ids): CourseLessons.arranged(all.map(\.key), ids).compactMap { k in all.first { $0.key == k } }
        }
    }
}

/// One finished try with whose it is.
public struct TaughtSitting: Decodable, Identifiable, Equatable, Sendable {
    public let paper: CoursePaper, student: String?, isBest: Bool
    public var id: String { paper.id }
    public init(from d: any Decoder) throws { let r = try RowReader(d); paper = try CoursePaper(from: d); student = r.flag("former_member") ? nil : r.words("student"); isBest = r.flag("best") }
}
public struct ExamResults: Equatable, Sendable { public let rows: [TaughtSitting], toMark: Int }

/// The marks and words for one try, being written.
public struct MarkDraft: Equatable, Sendable {
    public var scores: [String: String], comments: [String: String]
    public init(_ p: CoursePaper) {
        scores = [:]; comments = p.comments
        for q in p.questions where q.kind == .written { scores[q.id] = TypedNumber.text(p.given[q.id]?.score) }
    }
    /// An empty field takes the mark back.
    public static func isRight(_ text: String, of most: Double) -> Bool { switch TypedNumber(text) { case .none: true; case .number(let n): (0...most).contains(n) && (n * 2).rounded() == n * 2; case .wrong: false } }
    public func wrong(in p: CoursePaper) -> [String] { p.questions.filter { !Self.isRight(scores[$0.id] ?? "", of: $0.marks) }.map(\.id) }
    /// Only what was changed, so two tutors marking one paper do not undo each other.
    func sent(from old: MarkDraft) -> [String: any Sendable] {
        var all: [String: [String: any Sendable]] = [:]
        for (k, t) in scores where TypedNumber(t) != TypedNumber(old.scores[k] ?? "") { all[k, default: [:]]["score"] = orNull(TypedNumber(t).value) }
        for k in Set(comments.keys).union(old.comments.keys) where comments[k] ?? "" != old.comments[k] ?? "" {
            let t = (comments[k] ?? "").trimmingCharacters(in: .whitespacesAndNewlines); all[k, default: [:]]["comment"] = orNull(t.isEmpty ? nil : t)
        }
        return all
    }
}

extension API {
    private func path(_ course: String, _ exam: String) -> String { "spaces/\(course)/exams/\(exam)" }
    public func taughtExams(of course: String, token: String) async throws -> [TaughtExam] { try await many(request("GET", "spaces/\(course)/exams", token: token)) }
    public func taughtExam(_ id: String, of course: String, token: String) async throws -> TaughtExam { try await one(request("GET", path(course, id), token: token)) }
    public func add(exam title: String, to course: String, token: String) async throws -> TaughtExam { try await one(request("POST", "spaces/\(course)/exams", token: token, body: ["title": title.trimmingCharacters(in: .whitespacesAndNewlines)])) }
    public func change(exam id: String, from old: ExamDraft, to new: ExamDraft, of course: String, token: String) async throws -> TaughtExam { try await one(request("PATCH", path(course, id), token: token, body: new.sent(from: old))) }
    public func change(exam id: String, _ step: ExamStep, of course: String, token: String) async throws -> TaughtExam {
        guard let now = try await taughtExam(id, of: course, token: token).questions else { throw APIError.unreadable(status: 200) }
        let rows: [[String: any Sendable]] = step.made(to: now.map { ($0.id, $0.marks) }).map { ["key": $0.key, "marks": $0.marks] }
        return try await one(request("PATCH", path(course, id), token: token, body: ["questions": rows]))
    }
    /// Copies of the tutor's own questions, as they are now.
    public func add(questions ids: [String], toExam id: String, of course: String, token: String) async throws -> TaughtExam { try await one(request("POST", path(course, id) + "/questions", token: token, body: ["question_ids": ids])) }
    public func publish(exam id: String, of course: String, token: String) async throws -> TaughtExam { try await one(request("POST", path(course, id) + "/publish", token: token)) }
    /// Ends it for everyone, for good.
    public func withdraw(exam id: String, of course: String, token: String) async throws -> TaughtExam { try await one(request("POST", path(course, id) + "/withdraw", token: token)) }
    public func delete(exam id: String, of course: String, token: String) async throws { _ = try await send(request("DELETE", path(course, id), token: token)) }
    /// Every try or none: a paper that is left out would never be marked.
    public func results(ofExam id: String, of course: String, token: String) async throws -> ExamResults {
        struct Meta: Decodable { let to_mark: Int? }
        struct All: Decodable { let data: [TaughtSitting], meta: Meta? }
        let a = try await read(All.self, request("GET", path(course, id) + "/results", token: token)); return ExamResults(rows: a.data, toMark: a.meta?.to_mark ?? a.data.count { $0.paper.isProvisional })
    }
    public func sitting(_ paper: String, ofExam id: String, of course: String, token: String) async throws -> TaughtSitting { try await one(request("GET", path(course, id) + "/results/\(paper)", token: token)) }
    public func mark(_ paper: String, from old: MarkDraft, to new: MarkDraft, ofExam id: String, of course: String, token: String) async throws -> TaughtSitting {
        try await one(request("POST", path(course, id) + "/results/\(paper)/marks", token: token, body: ["marks": new.sent(from: old)]))
    }
}
