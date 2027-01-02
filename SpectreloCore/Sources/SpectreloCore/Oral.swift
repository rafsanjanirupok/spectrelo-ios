import Foundation

/// Practice for an oral exam: a question from the own bank, an answer said aloud, and one's own judgement of it.
/// Nothing of it counts for practice or reviews, and there is no total mark.
public struct OralQuestion: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, version: Int, words: String, model: String?, right: [String], explanation: String?, points: [String], chapter: PlanTask.Topic?, isOwn: Bool
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("question_id"); version = c.get("question_version") ?? 1; words = c.get("stem") ?? ""; model = c.get("model_answer"); right = c.list("correct_options")
        explanation = c.get("explanation"); points = c.list("key_points"); chapter = c.get("topic"); isOwn = c.get("own") ?? false
    }
}
public struct OralSetup: Hashable, Sendable {
    public static let counts = 3...20, times = [30, 60, 90, 120, 180, 300, 600]
    public var course: String?, chapters: [String] = [], count = 5, seconds = 90, records = false
    public init(course: String? = nil) { self.course = course }
    public mutating func pick(_ chapter: String) { if chapters.contains(chapter) { chapters.removeAll { $0 == chapter } } else if chapters.count < 50 { chapters.append(chapter) } }
}
public struct OralPool: Decodable, Equatable, Sendable {
    public let available: Int, own: Int
    public init(from d: any Decoder) throws { let c = try d.plan(); available = c.get("available") ?? 0; own = c.get("own") ?? 0 }
}
public enum OralRating: String, CaseIterable, Sendable { case got, partly, missed }
public struct OralAnswer: Equatable, Sendable {
    public var rating: OralRating?, ticked: Set<Int> = [], words = "", keepsWords = false
    public init() {}
}

/// The run: a question against the time, then its answer without a clock, then the next.
public struct OralRun: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case ready, answer, review, over }
    public let setup: OralSetup, questions: [OralQuestion]
    public private(set) var phase = Phase.ready, index = 0, ends: Date?, left: TimeInterval?, began: Date?, ended: Date?, isTimeUp = false, wasStopped = false
    public var answers: [String: OralAnswer] = [:]
    public init(setup: OralSetup, questions: [OralQuestion]) { self.setup = setup; self.questions = questions }
    public var now: OralQuestion { questions[min(index, questions.count - 1)] }
    public var isPaused: Bool { left != nil }
    public var isLast: Bool { index + 1 >= questions.count }
    public mutating func begin(_ at: Date) { guard phase == .ready, !questions.isEmpty else { return }; phase = .answer; began = at; ends = at.addingTimeInterval(Double(setup.seconds)) }
    /// True once, when the time ran out.
    public mutating func tick(_ at: Date) -> Bool { guard phase == .answer, let ends, at >= ends else { return false }; phase = .review; self.ends = nil; isTimeUp = true; return true }
    public mutating func done() { guard phase == .answer else { return }; phase = .review; ends = nil; left = nil; isTimeUp = false }
    public mutating func pause(_ at: Date) { guard phase == .answer, let ends else { return }; left = max(0, ends.timeIntervalSince(at)); self.ends = nil }
    public mutating func resume(_ at: Date) { guard let left else { return }; ends = at.addingTimeInterval(left); self.left = nil }
    public mutating func next(_ at: Date) {
        guard phase == .review else { return }
        if isLast { phase = .over; ended = at; return }
        index += 1; phase = .answer; ends = at.addingTimeInterval(Double(setup.seconds)); isTimeUp = false
    }
    /// The question on the screen counts as asked; the ones after it do not.
    public mutating func stop(_ at: Date) { guard phase == .answer || phase == .review else { return }; phase = .over; ends = nil; left = nil; ended = at; wasStopped = true }
    public var asked: [OralQuestion] { Array(questions.prefix(index + 1)) }
    public func count(_ r: OralRating?) -> Int { asked.count { answers[$0.id]?.rating == r } }
    var body: [String: any Sendable] {
        let items: [[String: any Sendable]] = asked.map { q in
            let a = answers[q.id] ?? OralAnswer(), said = a.words.trimmingCharacters(in: .whitespacesAndNewlines)
            return ["question_id": q.id, "question_version": q.version, "rating": orNull(a.rating?.rawValue), "key_points_ticked": a.ticked.filter { q.points.indices.contains($0) }.sorted(), "transcript": orNull(a.keepsWords && !said.isEmpty ? String(said.prefix(6000)) : nil)]
        }
        let settings: [String: any Sendable] = ["seconds": setup.seconds, "count": setup.count, "topic_ids": setup.chapters]
        return ["course_id": orNull(setup.course), "settings": settings, "started_at": orNull(began?.formatted(.iso8601)), "finished_at": orNull(ended?.formatted(.iso8601)), "items": items]
    }
}

/// A run that was kept.
public struct OralSession: Decodable, Identifiable, Equatable, Sendable {
    public struct Item: Decodable, Equatable, Sendable {
        public let words: String, rating: OralRating?, points: [String], ticked: [Int], said: String?, model: String?, right: [String], explanation: String?, isGone: Bool
        private struct Content: Decodable { let stem: String?, model_answer: String?, correct_options: [String]?, explanation: String? }
        public init(from d: any Decoder) throws {
            let c = try d.plan(), now: Content? = c.get("content")
            words = now?.stem ?? c.get("prompt") ?? ""; rating = (c.get("rating") as String?).flatMap(OralRating.init); points = c.list("key_points"); ticked = c.list("key_points_ticked"); said = c.get("transcript")
            model = now?.model_answer; right = now?.correct_options ?? []; explanation = now?.explanation; isGone = now == nil
        }
    }
    private struct Counts: Decodable { let got: Int?, partly: Int?, missed: Int?, unrated: Int?, total: Int? }
    private struct Settings: Decodable { let seconds: Int? }
    public let id: String, title: String, course: PlanCourse?, seconds: Int, began: Date?, got: Int, partly: Int, missed: Int, unrated: Int, total: Int, items: [Item]
    public init(from d: any Decoder) throws {
        let c = try d.plan(), n: Counts? = c.get("counts"), s: Settings? = c.get("settings")
        id = try c.must("id"); title = c.get("title") ?? ""; course = c.get("course"); seconds = s?.seconds ?? 0; began = (c.get("started_at") as String?).flatMap(serverDate)
        got = n?.got ?? 0; partly = n?.partly ?? 0; missed = n?.missed ?? 0; unrated = n?.unrated ?? 0; total = n?.total ?? 0; items = c.list("items")
    }
}
/// What AI found in the words, held against the model answer. A draft, never a mark.
public struct OralCompared: Decodable, Equatable, Sendable {
    public let covered: [String], missed: [String], unsure: [String]
    public init(from d: any Decoder) throws { let c = try d.plan(); covered = c.list("covered"); missed = c.list("missed"); unsure = c.list("unsure") }
}

extension API {
    private struct Began: Decodable, Sendable { let prompts: [OralQuestion] }
    public func oralPool(_ s: OralSetup, token: String) async throws -> OralPool {
        var q: [String: String?] = ["course_id": s.course]; for (i, t) in s.chapters.enumerated() { q["topic_ids[\(i)]"] = t }
        return try await read(Wrapped<OralPool>.self, request("GET", "viva/pool", token: token, query: q)).data
    }
    public func beginOral(_ s: OralSetup, token: String) async throws -> OralRun {
        var b: [String: any Sendable] = ["course_id": orNull(s.course), "count": s.count, "seconds": s.seconds]; if !s.chapters.isEmpty { b["topic_ids"] = s.chapters }
        return OralRun(setup: s, questions: try await read(Wrapped<Began>.self, request("POST", "viva/start", token: token, body: b)).data.prompts)
    }
    public func keep(oral r: OralRun, token: String) async throws -> OralSession { try await read(Wrapped<OralSession>.self, request("POST", "viva-sessions", token: token, body: r.body)).data }
    public func orals(token: String) async throws -> [OralSession] { try await read(Wrapped<PlanRows<OralSession>>.self, request("GET", "viva-sessions", token: token)).data.rows }
    public func oral(_ id: String, token: String) async throws -> OralSession { try await read(Wrapped<OralSession>.self, request("GET", "viva-sessions/\(id)", token: token)).data }
    public func delete(oral id: String, token: String) async throws { try await plan("DELETE", "viva-sessions/\(id)", token: token) }
    public func restore(oral id: String, token: String) async throws { try await plan("POST", "viva-sessions/\(id)/restore", token: token) }
    public func compare(oral q: String, version: Int, words: String, token: String) async throws -> OralCompared {
        try await read(Wrapped<OralCompared>.self, slow(request("POST", "ai/viva/compare", token: token, body: ["question_id": q, "question_version": version, "transcript": String(words.prefix(6000))]))).data
    }
}
