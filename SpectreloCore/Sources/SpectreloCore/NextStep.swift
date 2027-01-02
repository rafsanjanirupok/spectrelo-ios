import Foundation

/// The one thing to do next, with its reason. The website's own rules, in its order: the same facts always give the same list.
public struct PlanStep: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case replan(plan: String, count: Int)
        case deadline(id: String, name: String, date: String, days: Int)
        case review(count: Int, oldest: Date?)
        case weakTopic(id: String, name: String, course: String?, correct: Int, of: Int, days: Int)
        case mistakes(count: Int, days: Int)
        case unfinished(session: String, done: Int, of: Int, course: String?)
        case doubt(id: String, text: String, days: Int)
        case weakCourse(id: String, name: String, right: Double, of: Int, days: Int, part: Double)
        case noQuestions(course: String, name: String, topics: Int)
        case addCourse
        case practise(questions: Int)
        case firstQuestions(course: String, name: String)
    }
    public let kind: Kind
    public var id: String {
        switch kind {
        case .replan(let p, _): "replan-\(p)"; case .deadline(let i, _, _, _): "deadline-\(i)"; case .review: "review"; case .weakTopic(let i, _, _, _, _, _): "weak-topic-\(i)"; case .mistakes: "mistakes"
        case .unfinished(let s, _, _, _): "continue-\(s)"; case .doubt(let i, _, _): "doubt-\(i)"; case .weakCourse(let i, _, _, _, _, _): "weak-\(i)"; case .noQuestions(let c, _, _): "questions-\(c)"
        case .addCourse: "add-course"; case .practise: "practise"; case .firstQuestions: "first-questions"
        }
    }

    public static func list(_ f: PlanFacts, now: Date, today: String) -> [PlanStep] {
        var steps: [Kind] = []
        // Sessions of a plan left undone. A plan that ends today or is over has nothing left to spread, and a ready plan moves by itself.
        var missed: [(id: String, count: Int)] = []
        for t in f.late where !t.isDone && !t.isStep && t.due.map({ $0 < today }) == true {
            guard let p = t.plan, p.exam_date > today else { continue }
            if let i = missed.firstIndex(where: { $0.id == p.id }) { missed[i].count += 1 } else { missed.append((p.id, 1)) }
        }
        if let most = missed.map(\.count).max(), let m = missed.first(where: { $0.count == most }) { steps.append(.replan(plan: m.id, count: m.count)) }
        if let d = f.deadline, (0...3).contains(d.daysLeft) { steps.append(.deadline(id: d.id, name: d.name, date: d.date, days: d.daysLeft)) }
        if let r = f.review, r.due > 0 { steps.append(.review(count: r.due, oldest: r.oldest)) }
        let weak = f.results?.weak.first, days = f.results?.days ?? 30
        if let weak { steps.append(.weakTopic(id: weak.id, name: weak.name, course: weak.course, correct: weak.correct, of: weak.n, days: days)) }
        if let m = f.results?.mistakes, m > 0 { steps.append(.mistakes(count: m, days: days)) }
        if let s = f.sessions.filter({ !$0.isFinished && $0.answered < $0.questions && now.timeIntervalSince($0.started) < 7 * 86400 }).max(by: { $0.started < $1.started }) { steps.append(.unfinished(session: s.id, done: s.answered, of: s.questions, course: s.course)) }
        if let d = f.doubts.filter({ $0.isHigh && !$0.isResolved && now.timeIntervalSince($0.made) > 7 * 86400 }).min(by: { $0.made < $1.made }) { steps.append(.doubt(id: d.id, text: d.text.count > 60 ? d.text.prefix(57) + "…" : d.text, days: Int(now.timeIntervalSince(d.made) / 86400))) }
        let weakest = f.results?.courses.filter { $0.part < 0.8 }.min { $0.part < $1.part }
        if let w = weakest, weak == nil { steps.append(.weakCourse(id: w.id, name: w.name, right: w.right, of: w.n, days: days, part: w.part)) }
        let empty = f.courses.first { !$0.isArchived && $0.topics > 0 && $0.questions == 0 }
        if let e = empty { steps.append(.noQuestions(course: e.id, name: e.name, topics: e.topics)) }
        if f.courses.isEmpty { return (steps + [.addCourse]).map(PlanStep.init) }
        let total = f.courses.reduce(0) { $0 + $1.questions }
        if total > 0, weakest == nil { steps.append(.practise(questions: total)) } else if total == 0, empty == nil { steps.append(.firstQuestions(course: f.courses[0].id, name: f.courses[0].name)) }
        return steps.prefix(5).map(PlanStep.init)
    }
}

/// What the rules look at. Subjects, practice and doubts must be there; the rest only adds.
public struct PlanFacts: Sendable {
    public var courses: [PlanCourse] = [], sessions: [Practice] = [], doubts: [Doubt] = [], late: [PlanTask] = [], deadline: Deadline?, review: Review?, results: Results?
    public init() {}
    public var hasPractised: Bool { sessions.contains { $0.answered > 0 } }

    public struct Practice: Decodable, Sendable {
        let id: String, started: Date, isFinished: Bool, answered: Int, questions: Int, course: String?
        public init(from d: any Decoder) throws {
            let c = try d.plan(); id = try c.must("id"); isFinished = (c.get("finished_at") as String?) != nil; answered = c.get("attempts_count") ?? 0; questions = (c.list("question_ids") as [String]).count; course = (c.get("course") as PlanCourse?)?.name
            guard let s = serverDate(try c.must("started_at")) else { throw APIError.unreadable(status: 200) }; started = s
        }
    }
    public struct Doubt: Decodable, Sendable {
        let id: String, text: String, isHigh: Bool, isResolved: Bool, made: Date
        public init(from d: any Decoder) throws {
            let c = try d.plan(); id = try c.must("id"); text = c.get("question_text") ?? ""; isHigh = c.get("priority") == "high"; isResolved = c.get("status") == "resolved"
            guard let m = serverDate(try c.must("created_at")) else { throw APIError.unreadable(status: 200) }; made = m
        }
    }
    public struct Review: Decodable, Sendable { let due: Int, oldest: Date?; public init(from d: any Decoder) throws { let c = try d.plan(); due = try c.must("due"); oldest = (c.get("oldest_due_at") as String?).flatMap(serverDate) } }
    public struct Deadline: Decodable, Sendable { let id: String, name: String, date: String, daysLeft: Int; public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); name = try c.must("name"); date = try c.must("date"); daysLeft = try c.must("days_left") } }
    public struct TodaysDeadline: Decodable, Sendable { public let next: Deadline?; public init(from d: any Decoder) throws { next = try d.plan().get("next_deadline") } }
    public struct Results: Decodable, Sendable {
        struct Topic: Decodable, Sendable {
            let id: String, name: String, course: String?, n: Int, correct: Int
            init(from d: any Decoder) throws { let c = try d.plan(), t = try c.nestedContainer(keyedBy: PlanKey.self, forKey: "topic"); id = try t.must("id"); name = try t.must("name"); course = t.get("course_id"); n = try c.must("n"); correct = try c.must("correct") }
        }
        struct Course: Decodable, Sendable {
            let id: String, name: String, n: Int, right: Double, part: Double
            init(from d: any Decoder) throws {
                let c = try d.plan(), a = try c.nestedContainer(keyedBy: PlanKey.self, forKey: "fresh_accuracy"), k: PlanCourse = try c.must("course")
                guard a.get("state") == "ok" else { throw APIError.unreadable(status: 200) } // too few answers say nothing yet
                id = k.id; name = k.name; n = a.get("n") ?? 0; right = (a.get("correct") ?? 0) + (a.get("partial") ?? 0) * 0.5; part = try a.must("value")
            }
        }
        let days: Int, mistakes: Int, weak: [Topic], courses: [Course]
        public init(from d: any Decoder) throws {
            let c = try d.plan(); days = (try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "window"))?.get("days") ?? 30; mistakes = c.get("recurring_mistakes") ?? 0
            weak = (try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "weak_topics"))?.list("weak") ?? []; courses = c.list("by_course")
        }
    }
}
extension API {
    public static let stepSessions = PlanAsk<PlanRows<PlanFacts.Practice>>("practice-sessions"), stepDoubts = PlanAsk<PlanRows<PlanFacts.Doubt>>("doubts", ["status": "open"]), stepReview = PlanAsk<PlanFacts.Review>("review/summary")
    public static let stepResults = PlanAsk<PlanFacts.Results>("performance/overview", ["days": "30"]), stepDeadline = PlanAsk<PlanFacts.TodaysDeadline>("today")
    public static func stepLate(before today: String) -> PlanAsk<PlanRows<PlanTask>> { .init("tasks", ["status": "open", "to": PlanDate.adding(-1, to: today)]) }
}
