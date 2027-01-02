import Foundation

// MARK: One answer

/// What the student gives as an answer. It is kept on the phone until the server has it.
public struct PracticeResponse: Codable, Equatable, Sendable {
    /// Options; "a:t" and "a:f" for true and false statements; the typed number of a calculation.
    public var selected: [String] = [], rating: PracticeRating? = nil, text = "", answers: [String: String] = [:], ticked: [String] = [], seconds: Int? = nil
    public init(selected: [String] = []) { self.selected = selected }
    public init(from d: any Decoder) throws { let c = try d.plan(); selected = c.list("selected"); rating = c.get("rating"); text = c.get("text") ?? ""; answers = c.map("answers"); ticked = c.list("ticked"); seconds = c.get("seconds") }
    public var isEmpty: Bool { selected.isEmpty && rating == nil && !hasWords && ticked.isEmpty }
    public var hasWords: Bool { !Self.trim(text).isEmpty || answers.values.contains { !Self.trim($0).isEmpty } }
    static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// As the server wants it for this question.
    func body(for q: OwnQuestion) -> [String: any Sendable] {
        if q.kind == .sum { return ["selected": selected.map(Self.trim)] }
        if q.isMarked { return ["selected": selected] }
        var b: [String: any Sendable] = ["rating": (rating ?? .again).rawValue]
        if q.kind == .written { b["answers"] = answers.mapValues { String(Self.trim($0).prefix(10_000)) }.filter { !$0.value.isEmpty }; b["ticked"] = ticked; b["seconds"] = max(0, seconds ?? 0) }
        else if q.kind == .short, !Self.trim(text).isEmpty { b["text"] = Self.trim(text) }
        return b
    }
    /// Whether it can be handed in for this question.
    public func answers(_ q: OwnQuestion) -> Bool { q.kind == .sum ? OwnNumber.read(selected.first ?? "", unit: q.sum?.unit) != nil : q.isMarked ? !selected.isEmpty : rating != nil }
    public mutating func pick(_ option: String, in q: OwnQuestion) {
        if q.kind != .several { selected = [option] } else if let i = selected.firstIndex(of: option) { selected.remove(at: i) } else { selected.append(option) }
    }
    /// What was said about a statement; nil: left out.
    public func says(_ statement: String) -> Bool? { selected.contains(statement + ":t") ? true : selected.contains(statement + ":f") ? false : nil }
    public mutating func say(_ v: Bool?, about statement: String, in q: OwnQuestion) {
        let old = self
        selected = q.options.compactMap { o in (o.id == statement ? v : old.says(o.id)).map { o.id + ($0 ? ":t" : ":f") } }
    }
}
public enum PracticeRating: String, Codable, CaseIterable, Sendable {
    case again, hard, good, easy
    /// What the ticked points speak for. The student chooses.
    public static func suggested(_ earned: Double, of max: Double) -> PracticeRating { let s = max > 0 ? earned / max : 0; return s >= 0.9 ? .easy : s >= 0.6 ? .good : s >= 0.3 ? .hard : .again }
}

/// An answer the server has, with its mark.
public struct PracticeAttempt: Decodable, Equatable, Sendable {
    public enum Result: String, Decodable, Sendable { case correct, partial, incorrect, again, hard, good, easy }
    public let id: String, result: Result, isRated: Bool, isRepeat: Bool, isReview: Bool, sawFirst: Bool, response: PracticeResponse
    public init(from d: any Decoder) throws {
        let c = try d.plan(), kind: String? = c.get("kind")
        id = try c.must("id"); result = try c.must("result"); isRated = (c.get("grading") as String?) == "self"; isRepeat = kind == "repeat"; isReview = kind == "review"; sawFirst = c.get("revealed_before_answer") ?? false; response = c.get("response") ?? PracticeResponse()
    }
    public var isGood: Bool { [.correct, .good, .easy].contains(result) }
}
/// One answer on its way. Its id is made on the phone: sent again after a lost answer, it counts once.
public struct PracticeAnswer: Equatable, Sendable {
    public let id: String, session: String, question: OwnQuestion, response: PracticeResponse, at: Date, took: Int, zone: String
    public init(session: String, question: OwnQuestion, response: PracticeResponse, shown: Date, at: Date = .now, zone: TimeZone) {
        id = UUID().uuidString.lowercased(); self.session = session; self.question = question; self.response = response; self.at = at; took = max(0, Int(at.timeIntervalSince(shown) * 1000)); self.zone = zone.identifier
    }
    var body: [String: any Sendable] {
        ["id": id, "question_id": question.id, "practice_session_id": session, "response": response.body(for: question), "answered_at": at.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted)), "client_tz": zone, "latency_ms": took]
    }
}
public struct PracticeOutcome: Decodable, Equatable, Sendable {
    /// nil: the server did not take it, and will not.
    public let attempt: PracticeAttempt?, key: OwnKey?, isGone: Bool
    public init(from d: any Decoder) throws { let c = try d.plan(), s: String? = c.get("status"); attempt = s == "rejected" ? nil : c.get("attempt"); key = c.get("feedback"); isGone = (c.get("reason") as String?) == "question_unavailable" }
}

// MARK: A session

public struct PracticeItem: Decodable, Identifiable, Equatable, Sendable {
    public var question: OwnQuestion, attempt: PracticeAttempt?, wasShown: Bool
    /// The key is here, so it may stand on the page.
    public var isOpen = false
    public var id: String { question.id }
    public init(from d: any Decoder) throws { question = try OwnQuestion(from: d); let c = try d.plan(); attempt = c.get("attempt"); wasShown = c.get("revealed") ?? false; isOpen = attempt != nil }
}
public struct PracticeSession: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, isReview: Bool, course: String?, isDone: Bool
    public var items: [PracticeItem]
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); isReview = (c.get("mode") as String?) == "review"; course = c.get("course_id"); isDone = (c.get("finished_at") as String?) != nil || (c.get("closed") as String?) != nil; items = c.list("questions")
    }
}
/// Going through a session, one question after another.
public struct PracticeRun: Equatable, Sendable {
    public private(set) var session: PracticeSession
    /// One past the last question is the end page.
    public var at: Int
    public init(_ s: PracticeSession) { session = s; at = s.isDone ? s.items.count : s.items.firstIndex { $0.attempt == nil } ?? s.items.count }
    public var item: PracticeItem? { session.items.indices.contains(at) ? session.items[at] : nil }
    public var isOver: Bool { at >= session.items.count }
    public var answered: Int { session.items.count { $0.attempt != nil } }
    public var score: PracticeScore { PracticeScore(session.items) }
    public mutating func take(_ o: PracticeOutcome, for question: String) {
        guard let i = session.items.firstIndex(where: { $0.id == question }), let a = o.attempt else { return }
        session.items[i].attempt = a; session.items[i].isOpen = true; if let k = o.key { session.items[i].question.learn(k) }
    }
    public mutating func show(_ k: OwnKey, for question: String) {
        guard let i = session.items.firstIndex(where: { $0.id == question }) else { return }
        session.items[i].question.learn(k); session.items[i].wasShown = true; session.items[i].isOpen = true
    }
    public mutating func flag(_ at: String?, for question: String) { if let i = session.items.firstIndex(where: { $0.id == question }) { session.items[i].question.flaggedAt = at } }
}
/// The numbers of the end page. What was shown before answering counts for nothing.
public struct PracticeScore: Equatable, Sendable {
    public private(set) var right = 0, partly = 0, wrong = 0, rated = 0, shown = 0, answered = 0, firstTries = 0
    public init(_ items: [PracticeItem]) {
        for a in items.compactMap(\.attempt) {
            answered += 1
            if a.isRated { rated += 1 } else if a.sawFirst { shown += 1 } else {
                switch a.result { case .correct: right += 1; case .partial: partly += 1; default: wrong += 1 }
                if !a.isRepeat, !a.isReview { firstTries += 1 }
            }
        }
    }
    public var marked: Int { right + partly + wrong }
    public var points: Double { Double(right) + Double(partly) / 2 }
}

/// How an option stands after the answer.
public enum PracticeMark: Equatable, Sendable {
    case idle, picked, right, missed, wrong, other
    public init(_ option: String, picked: Bool, key: [String]?, isAnswered: Bool) {
        guard isAnswered, let key else { self = picked ? .picked : .idle; return }
        self = key.contains(option) ? picked ? .right : .missed : picked ? .wrong : .other
    }
}
/// The student's own marks from the points they ticked, part by part, to the half mark.
public struct PracticeSelfMarks: Equatable, Sendable {
    public let parts: [String: Double], earned: Double, most: Double
    public init(_ all: [OwnQuestion.Part], ticked: [String]) {
        var p: [String: Double] = [:]
        for x in all { let hit = x.points.indices.count { ticked.contains("\(x.id).\($0)") }; p[x.id] = x.points.isEmpty ? 0 : (x.marks * Double(hit) / Double(x.points.count) * 2).rounded() / 2 }
        parts = p; earned = p.values.reduce(0, +); most = all.reduce(0) { $0 + $1.marks }
    }
}
/// The marks of true and false statements: one for a right one, the penalty off for a wrong one, nothing for a blank.
public struct PracticeStatementMarks: Equatable, Sendable {
    public let right: Int, wrong: Int, blank: Int, earned: Double
    public init(_ q: OwnQuestion, _ r: PracticeResponse) {
        var ok = 0, no = 0, none = 0
        for o in q.options { if let v = r.says(o.id) { if v == (q.key.right ?? []).contains(o.id) { ok += 1 } else { no += 1 } } else { none += 1 } }
        right = ok; wrong = no; blank = none; earned = ((Double(ok) - Double(no) * q.penalty) * 100).rounded() / 100
    }
}

// MARK: Setting one up

public struct PracticeSetup: Codable, Hashable, Sendable {
    public enum Focus: String, Codable, CaseIterable, Sendable { case all, unanswered, missed }
    public static let counts = [5, 10, 20, 30], most = 50
    public var course: String? = nil, topics: [String] = [], kinds: [OwnQuestion.Kind] = [], count = 10, focus = Focus.all, onlyPapers = false, year: Int? = nil, tags: [String] = [], difficulty: [Int] = [], onlyFlagged = false
    /// These and no others.
    public var questions: [String] = []
    public init(course: String? = nil, topics: [String] = [], count: Int = 10, focus: Focus = .all, questions: [String] = []) { self.course = course; self.topics = topics; self.count = count; self.focus = focus; self.questions = questions }
    public var hasFilters: Bool { onlyPapers || !tags.isEmpty || !difficulty.isEmpty || onlyFlagged }
    var query: [String: String?] {
        var q: [String: String?] = ["course_id": course, "focus": focus.rawValue]
        func list(_ name: String, _ v: [String]) { for (i, x) in v.enumerated() { q["\(name)[\(i)]"] = x } }
        list("topic_ids", topics); list("types", kinds.map(\.rawValue)); list("tags", tags); list("difficulty", difficulty.map { String($0) })
        if onlyPapers { q["past_paper"] = "1"; q["past_year"] = year.map { String($0) } }
        if onlyFlagged { q["flagged"] = "1" }
        return q
    }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = ["count": min(Self.most, max(1, count))]
        guard questions.isEmpty else { b["question_ids"] = Array(questions.prefix(Self.most)); return b }
        b["focus"] = focus.rawValue; if let course { b["course_id"] = course }
        if !topics.isEmpty { b["topic_ids"] = topics }; if !kinds.isEmpty { b["types"] = kinds.map(\.rawValue) }; if !tags.isEmpty { b["tags"] = tags }; if !difficulty.isEmpty { b["difficulty"] = difficulty }
        if onlyPapers { b["past_paper"] = true; if let year { b["past_year"] = year } }
        if onlyFlagged { b["flagged"] = true }
        return b
    }
}

/// A session in the list.
public struct PracticeRow: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, course: PlanCourse?, topic: String?, moreTopics: Int, type: String?, isReview: Bool, answered: Int, total: Int, started: Date?, finished: Date?, last: Date?, closed: String?
    private struct Label: Decodable { let topic: String?, topics: Int?, type: String? }
    public init(from d: any Decoder) throws {
        let c = try d.plan(), l: Label? = c.get("label"), q: [String] = c.list("question_ids")
        id = try c.must("id"); course = c.get("course"); topic = l?.topic; moreTopics = max(0, (l?.topics ?? 1) - 1); type = l?.type; isReview = (c.get("mode") as String?) == "review"; answered = c.get("attempts_count") ?? 0; total = q.count
        started = (c.get("started_at") as String?).flatMap(serverDate); finished = (c.get("finished_at") as String?).flatMap(serverDate); last = (c.get("last_activity_at") as String?).flatMap(serverDate); closed = c.get("closed")
    }
    public var isOpen: Bool { finished == nil && closed == nil && answered < total }
}

// MARK: Review and mistakes

public struct PracticeReview: Decodable, Equatable, Sendable {
    public struct CatchUp: Decodable, Equatable, Sendable { public let behind: Int, perDay: Int, incoming: Int, days: Int?, until: String?
        /// What the server proposes a day, and whether the student set a limit already.
        public let suggested: Int, isChosen: Bool
        public init(from d: any Decoder) throws { let c = try d.plan(); behind = try c.must("backlog"); perDay = try c.must("per_day"); incoming = c.get("incoming_per_day") ?? 0; suggested = min(500, max(5, c.get("suggested_per_day") ?? perDay)); isChosen = c.get("from_cap") ?? false; days = c.get("days"); until = c.get("finish_on") } }
    private struct Today: Decodable { let done: Int, cap: Int?, left: Int?, newDone: Int, newCap: Int?
        init(from d: any Decoder) throws { let c = try d.plan(); done = c.get("reviews_done") ?? 0; cap = c.get("review_cap"); left = c.get("review_left"); newDone = c.get("new_done") ?? 0; newCap = c.get("new_cap") } }
    private struct Pull: Decodable { struct Exam: Decodable { let name: String?, days_left: Int? }; let count: Int?, exam: Exam? }
    public let due: Int, oldest: Date?, next: Date?, scheduled: Int, forgotten: Int
    public let done: Int, cap: Int?, left: Int?, newDone: Int, newCap: Int?, catchUp: CatchUp?
    /// Cards that would come up only after an exam that is near.
    public let beforeExam: Int, exam: String?, examIn: Int
    public init(from d: any Decoder) throws {
        let c = try d.plan(), t: Today? = c.get("today"), p: Pull? = c.get("exam_pull")
        due = try c.must("due"); oldest = (c.get("oldest_due_at") as String?).flatMap(serverDate); next = (c.get("next_due_at") as String?).flatMap(serverDate); scheduled = c.get("scheduled") ?? 0; forgotten = c.get("leeches") ?? 0
        done = t?.done ?? 0; cap = t?.cap; left = t?.left; newDone = t?.newDone ?? 0; newCap = t?.newCap; catchUp = c.get("catch_up"); beforeExam = p?.count ?? 0; exam = p?.exam?.name; examIn = p?.exam?.days_left ?? 0
    }
    /// Today's own limit is used up while more is due.
    public var isCapped: Bool { due > 0 && left == 0 }
}
/// A question that went wrong again and again: `count` times missed, or forgotten.
public struct PracticeTrouble: Decodable, Identifiable, Equatable, Sendable {
    public let question: OwnQuestion, count: Int, last: Date?
    public var id: String { question.id }
    public init(from d: any Decoder) throws { let c = try d.plan(), missed: String? = c.get("last_missed_at"), seen: String? = c.get("last_reviewed_at"); question = try c.must("question"); count = c.get("misses") ?? c.get("lapses") ?? 0; last = (missed ?? seen).flatMap(serverDate) }
}

extension API {
    private struct PracticeID: Decodable, Sendable { let id: String; init(from d: any Decoder) throws { id = try d.plan().must("id") } }
    private struct PracticeResults: Decodable { let results: [PracticeOutcome] }
    private struct Flag: Decodable { let flagged_at: String? }
    private func rows<T: Decodable & Sendable>(_ path: String, _ query: [String: String?] = [:], token: String) async throws -> [T] { try await read(Wrapped<PlanRows<T>>.self, request("GET", path, token: token, query: query)).data.rows }

    public func practiceRows(token: String) async throws -> [PracticeRow] { try await rows("practice-sessions", token: token) }
    public func practiceCourses(token: String) async throws -> [PlanCourse] { try await rows("courses", token: token) }
    public func practiceTopics(of course: String, token: String) async throws -> [PlanTask.Topic] { try await read(Wrapped<PlanCourse.Whole>.self, request("GET", "courses/\(course)", token: token)).data.topics }
    public func practiceCount(_ s: PracticeSetup, token: String) async throws -> Int { try await read(Wrapped<Recall.Ready>.self, request("GET", "practice-sessions/available", token: token, query: s.query)).data.count }
    public func startPractice(_ s: PracticeSetup, token: String) async throws -> String { try await plan("POST", "practice-sessions", s.body, as: PracticeID.self, token: token).id }
    public func startReview(beforeExam: Bool = false, anyway: Bool = false, token: String) async throws -> String {
        var b: [String: any Sendable] = [:]; if beforeExam { b["include_exam"] = true }; if anyway { b["ignore_cap"] = true }
        return try await plan("POST", "review/sessions", b, as: PracticeID.self, token: token).id
    }
    public func practice(_ id: String, token: String) async throws -> PracticeSession { try await read(Wrapped<PracticeSession>.self, request("GET", "practice-sessions/\(id)", token: token)).data }
    public func showKey(of question: String, in session: String, token: String) async throws -> OwnKey { try await plan("POST", "practice-sessions/\(session)/reveal/\(question)", nil, as: OwnKey.self, token: token) }
    public func send(_ a: PracticeAnswer, token: String) async throws -> PracticeOutcome {
        let r = try await read(PracticeResults.self, request("POST", "attempts", token: token, body: ["attempts": [a.body]])).results
        guard let o = r.first else { throw APIError.unreadable(status: 200) }; return o
    }
    public func finishPractice(_ id: String, token: String) async throws { try await plan("POST", "practice-sessions/\(id)/finish", token: token) }
    public func discardPractice(_ id: String, token: String) async throws { try await plan("POST", "practice-sessions/\(id)/discard", token: token) }
    public func practiceReview(token: String) async throws -> PracticeReview { try await read(Wrapped<PracticeReview>.self, request("GET", "review/summary", token: token)).data }
    public func mistakes(days: Int, token: String) async throws -> [PracticeTrouble] { try await rows("mistakes", ["days": String(days)], token: token) }
    public func forgotten(token: String) async throws -> [PracticeTrouble] { try await rows("review/leeches", token: token) }
    /// Kept for later, or let go. Gives back when it was kept.
    public func flag(_ question: String, _ on: Bool, token: String) async throws -> String? { try await read(Wrapped<Flag>.self, request(on ? "POST" : "DELETE", "questions/\(question)/flag", token: token)).data.flagged_at }
}
