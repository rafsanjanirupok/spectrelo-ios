import Foundation

/// One answer that stands behind a number of My analysis.
public struct AnswerBehind: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, words: String, course: String?, day: String, result: PracticeAttempt.Result
    /// Not the first answer to that question; the solution was seen before; the key was put right later; the student marked it.
    public let isRepeat: Bool, sawFirst: Bool, wasRegraded: Bool, isOwnMark: Bool
    public init(from d: any Decoder) throws {
        struct Question: Decodable { struct Course: Decodable { let name: String }; let stem: String?, course: Course? }
        let r = try RowReader(d), q = r.may("question", Question.self)
        id = try r.must("id"); result = try r.must("result"); day = r.words("local_date") ?? ""
        words = q?.stem ?? ""; course = q?.course?.name
        isRepeat = r.words("kind") == "repeat"; sawFirst = r.flag("revealed_before_answer"); wasRegraded = r.words("regraded_from") != nil; isOwnMark = r.words("grading") == "self"
    }
}
public struct AnswersAsked: Hashable, Sendable {
    public enum Number: String, Sendable { case first = "fresh_accuracy", ownMark = "self_rated_recall", all }
    public let number: Number, days: Int, course: String?, chapter: String?
    public init(_ number: Number, days: Int, course: String? = nil, chapter: String? = nil) { self.number = number; self.days = days; self.course = course; self.chapter = chapter }
}
extension API {
    /// The newest first, at most 300.
    public func answers(_ a: AnswersAsked, token: String) async throws -> [AnswerBehind] {
        try await many(request("GET", "performance/attempts", token: token, query: ["metric": a.number.rawValue, "days": String(a.days), "course_id": a.course, "topic_id": a.chapter]))
    }
}
