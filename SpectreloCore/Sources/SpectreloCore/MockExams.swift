import Foundation

/// The shape of a real paper: parts that run one after another, each with its own time, and what a wrong answer costs.
public struct MockPaper: Decodable, Equatable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case any, choice = "single_best", several = "multiple_correct", trueFalse = "true_false", statements = "multiple_tf", sum = "calculation"
        public var question: OwnQuestion.Kind? { OwnQuestion.Kind(rawValue: rawValue) }
    }
    public struct Part: Decodable, Equatable, Hashable, Sendable {
        public var title = ""
        public var counts: [Kind: Int] = [.any: 20]
        public var minutes = 30
        /// Minutes of rest after it.
        public var pause = 0
        public init() {}
        public init(from d: any Decoder) throws {
            let c = try d.plan(), all: [String: Int] = c.map("counts")
            title = c.get("title") ?? ""; minutes = c.get("minutes") ?? 0; pause = c.get("break_minutes") ?? 0
            counts = Dictionary(all.compactMap { k, n in Kind(rawValue: k).map { ($0, n) } }) { a, _ in a }
        }
        public var total: Int { counts.values.reduce(0, +) }
        var body: [String: any Sendable] {
            let n: [String: any Sendable] = Dictionary(uniqueKeysWithValues: counts.filter { $0.value > 0 }.map { ($0.key.rawValue, $0.value as any Sendable) })
            return ["title": title.trimmingCharacters(in: .whitespacesAndNewlines), "counts": n, "minutes": minutes, "break_minutes": pause]
        }
    }
    public enum Fault: Sendable { case emptyPart, size }
    public static let penalties = [0, 0.25, 0.5, 1], mostParts = 4, least = 10, most = 300
    public var parts = [Part()]
    public var penalty = 0.0
    public init() {}
    public init(from d: any Decoder) throws { let c = try d.plan(); parts = c.list("sections"); penalty = c.get("negative_marking") ?? 0 }
    public var total: Int { parts.reduce(0) { $0 + $1.total } }
    public var minutes: Int { parts.reduce(0) { $0 + $1.minutes } }
    public var fault: Fault? { parts.contains { $0.total == 0 } ? .emptyPart : (Self.least...Self.most).contains(total) ? nil : .size }
    var body: [String: any Sendable] { let p: [[String: any Sendable]] = parts.map(\.body); return ["sections": p, "negative_marking": penalty] }
}

/// What a new mock exam is made of.
public struct MockSetup: Equatable, Hashable, Sendable {
    public static let counts = [10, 20, 30, 50, 100], times = [15, 30, 60, 90, 120], countRange = 10...100, timeRange = 5...300
    public var title = ""
    /// Which questions may come: subject, chapters, tags, how hard. The rest of a practice's choices is not used.
    public var from = PracticeSetup()
    public var count = 20
    public var minutes = 30
    /// nil: one part without a break.
    public var paper: MockPaper? = nil
    public init() {}
    var query: [String: String?] { from.query.filter { !$0.key.hasPrefix("types") && $0.key != "focus" } }
    func body(zone: TimeZone) -> [String: any Sendable] {
        var b: [String: any Sendable] = ["client_tz": zone.identifier]
        for (k, v) in from.body where !["count", "focus", "types", "question_ids"].contains(k) { b[k] = v }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { b["title"] = String(t.prefix(160)) }
        if let paper { b["paper"] = paper.body } else { b["count"] = count; b["duration_minutes"] = minutes }
        return b
    }
}

/// How sure the student was. It is never marked.
public enum MockSure: String, Codable, CaseIterable, Sendable { case sure, unsure, guess }

public struct MockScore: Decodable, Equatable, Sendable {
    public let total: Int, correct: Int, partial: Int, wrong: Int, blank: Int, withdrawn: Int, points: Double, marks: Double, most: Double
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        total = c.get("total") ?? 0; correct = c.get("correct") ?? 0; partial = c.get("partial") ?? 0; wrong = c.get("incorrect") ?? 0; blank = c.get("unanswered") ?? 0; withdrawn = c.get("withdrawn") ?? 0
        let p: Double = c.get("points") ?? 0; points = p; marks = c.get("marks") ?? p; most = c.get("max_marks") ?? Double(total)
    }
}

/// A mock exam as it stands in the list.
public struct MockRow: Decodable, Identifiable, Equatable, Sendable {
    public enum Status: String, Decodable, Sendable { case draft, running, submitted }
    public let id: String, title: String, course: PlanCourse?, count: Int, minutes: Int, status: Status, handedIn: Date?, byClock: Bool, paper: MockPaper?, score: MockScore?
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); title = c.get("title") ?? ""; course = c.get("course"); count = c.get("question_count") ?? 0; minutes = c.get("duration_minutes") ?? 0; status = try c.must("status")
        handedIn = (c.get("submitted_at") as String?).flatMap(serverDate); byClock = c.get("auto_submitted") ?? false; paper = c.get("paper"); score = c.get("score")
    }
}

/// One question of a mock exam, with what was given and, after handing in, its marks.
public struct MockItem: Decodable, Identifiable, Equatable, Sendable {
    public let question: OwnQuestion, part: Int
    public var selected: [String], isFlagged: Bool, seconds: Int?, sure: MockSure?
    public let result: PracticeAttempt.Result?, isWithdrawn: Bool, marks: Double, most: Double
    public var id: String { question.id }
    public init(from d: any Decoder) throws {
        question = try OwnQuestion(from: d); let c = try d.plan()
        part = c.get("section") ?? 0; selected = c.list("selected"); isFlagged = c.get("flagged") ?? false; seconds = c.get("seconds"); sure = c.get("confidence")
        result = c.get("result"); isWithdrawn = c.get("withdrawn") ?? false; marks = c.get("marks") ?? 0; most = c.get("max_marks") ?? 1
    }
    public mutating func take(_ p: MockPatch) { if let s = p.selected { selected = s }; if let f = p.isFlagged { isFlagged = f }; if let s = p.seconds { seconds = s }; if let s = p.sure { sure = s.value } }
}

/// What was changed at one question and is not with the server yet. Later changes win.
public struct MockPatch: Codable, Equatable, Sendable {
    /// Also "taken back" must be told.
    public struct Sure: Codable, Equatable, Sendable { public var value: MockSure?; public init(_ v: MockSure?) { value = v } }
    public var selected: [String]?, isFlagged: Bool?, seconds: Int?, sure: Sure?
    public init(selected: [String]? = nil, isFlagged: Bool? = nil, seconds: Int? = nil, sure: Sure? = nil) { self.selected = selected; self.isFlagged = isFlagged; self.seconds = seconds; self.sure = sure }
    public func followed(by n: MockPatch) -> MockPatch { MockPatch(selected: n.selected ?? selected, isFlagged: n.isFlagged ?? isFlagged, seconds: n.seconds ?? seconds, sure: n.sure ?? sure) }
    /// Time alone is nothing the student would miss.
    public var hasAnswer: Bool { selected != nil || isFlagged != nil || sure != nil }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = [:]
        if let selected { b["selected"] = selected }; if let isFlagged { b["flagged"] = isFlagged }; if let seconds { b["seconds"] = max(0, seconds) }; if let sure { b["confidence"] = orNull(sure.value?.rawValue) }
        return b
    }
}

/// A mock exam that is open. The clock is the server's: `clock` counts from the moment its answer came.
public struct MockExam: Decodable, Identifiable, Equatable, Sendable {
    public struct Now: Decodable, Equatable, Sendable {
        public let part: Int, isBreak: Bool, ends: Date?
        public init(from d: any Decoder) throws { let c = try d.plan(); part = c.get("index") ?? 0; isBreak = (c.get("phase") as String?) == "break"; ends = (c.get("ends_at") as String?).flatMap(serverDate) }
    }
    public let row: MockRow, now: Now?, clock: ExamClock?
    public var items: [MockItem]
    public var id: String { row.id }
    public init(from d: any Decoder) throws {
        row = try MockRow(from: d); let c = try d.plan(), n: Now? = c.get("sections")
        now = n; items = c.list("questions")
        let end = n?.ends ?? (c.get("deadline_at") as String?).flatMap(serverDate), server = (c.get("server_now") as String?).flatMap(serverDate) ?? .now
        clock = row.status == .running ? end.map { ExamClock(deadline: $0, now: server, pausedAt: nil) } : nil
    }
    /// The questions that may be answered now: only those of the part that runs.
    public var open: [MockItem] { guard row.paper != nil, let now else { return items }; return items.filter { $0.part == now.part } }
    public var isLastPart: Bool { guard let p = row.paper, let now else { return true }; return now.part >= p.parts.count - 1 }
    public var part: MockPaper.Part? { now.flatMap { n in row.paper.flatMap { $0.parts.indices.contains(n.part) ? $0.parts[n.part] : nil } } }
    public var nextPart: MockPaper.Part? { now.flatMap { n in row.paper.flatMap { $0.parts.indices.contains(n.part + 1) ? $0.parts[n.part + 1] : nil } } }
    public mutating func take(_ p: MockPatch, for question: String) { if let i = items.firstIndex(where: { $0.id == question }) { items[i].take(p) } }
}

/// One line of the debrief, from the numbers, with the questions behind it.
public struct MockLine: Decodable, Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable { case topic(name: String?, lost: Double), penalty(marks: Double, guesses: Int), fast(usual: Int), sureWrong, luckyGuess }
    public let kind: Kind, questions: [String], id: String
    public init(from d: any Decoder) throws {
        let c = try d.plan(), key: String = try c.must("key"); questions = c.list("question_ids")
        switch key {
        case "topic_cost": kind = .topic(name: c.get("name"), lost: c.get("lost") ?? 0)
        case "negative": kind = .penalty(marks: c.get("marks") ?? 0, guesses: c.get("guesses") ?? 0)
        case "fast_wrong": kind = .fast(usual: c.get("median_seconds") ?? 0)
        case "sure_wrong": kind = .sureWrong
        case "lucky_guesses": kind = .luckyGuess
        default: throw APIError.unreadable(status: 200)
        }
        id = key + "-" + (c.get("topic_id") ?? "")
    }
    /// What cost the most stands first.
    var rank: Int { switch kind { case .topic: 0; case .penalty: 1; case .fast: 2; case .sureWrong: 3; case .luckyGuess: 4 } }
}

public struct MockResult: Decodable, Equatable, Sendable {
    public struct Topic: Decodable, Equatable, Identifiable, Sendable {
        public let id: String, name: String?, score: MockScore
        public init(from d: any Decoder) throws { let c = try d.plan(); id = c.get("topic_id") ?? ""; name = c.get("name"); score = try MockScore(from: d) }
    }
    public let row: MockRow, score: MockScore, penalty: Double, lines: [MockLine], topics: [Topic], used: Int, allowed: Int, items: [MockItem]
    public init(from d: any Decoder) throws {
        row = try MockRow(from: d); let c = try d.plan(), l: [MockLine] = c.list("debrief")
        score = try c.must("score"); penalty = c.get("negative_marking") ?? 0; topics = c.list("by_topic"); used = c.get("time_used_seconds") ?? 0; allowed = c.get("time_allowed_seconds") ?? 0; items = c.list("questions")
        lines = l.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element)
    }
    public func items(of line: MockLine?) -> [MockItem] { guard let line else { return items }; return items.filter { line.questions.contains($0.id) } }
}

extension API {
    private struct Count: Decodable { let count: Int }
    public enum MockStep: String, Sendable { case start, submit, next = "next-section" }
    public func mocks(token: String) async throws -> [MockRow] { try await read(Wrapped<PlanRows<MockRow>>.self, request("GET", "mock-exams", token: token)).data.rows }
    public func mockCount(_ s: MockSetup, token: String) async throws -> Int { try await read(Wrapped<Count>.self, request("GET", "mock-exams/available", token: token, query: s.query)).data.count }
    public func makeMock(_ s: MockSetup, zone: TimeZone, token: String) async throws -> MockExam { try await plan("POST", "mock-exams", s.body(zone: zone), as: MockExam.self, token: token) }
    public func mock(_ id: String, token: String) async throws -> MockExam { try await read(Wrapped<MockExam>.self, request("GET", "mock-exams/\(id)", token: token)).data }
    public func stepMock(_ id: String, _ s: MockStep, token: String) async throws -> MockExam { try await plan("POST", "mock-exams/\(id)/\(s.rawValue)", nil, as: MockExam.self, token: token) }
    public func saveMock(_ p: MockPatch, for question: String, in id: String, token: String) async throws { try await plan("PUT", "mock-exams/\(id)/responses/\(question)", p.body, token: token) }
    public func mockResult(_ id: String, token: String) async throws -> MockResult { try await read(Wrapped<MockResult>.self, request("GET", "mock-exams/\(id)/analysis", token: token)).data }
}
extension APIError {
    /// The time was over before this answer came: the exam, or its part, is closed.
    public var isMockClosed: Bool { if case .refused(_, let p) = self { return ["exam_not_running", "section_closed"].contains(p?.code ?? "") }; return false }
}
