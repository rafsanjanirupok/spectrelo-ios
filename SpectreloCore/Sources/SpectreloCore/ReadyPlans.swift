import Foundation

/// A ready study plan the student has: written by us, given to a batch or started by themselves.
public struct ReadyPlan: Decodable, Identifiable, Equatable, Sendable {
    public enum State: String, Sendable { case running, paused, ended }
    /// It moved, and why. `undo`: the move can be taken back today.
    public struct Notice: Decodable, Equatable, Sendable { public let kind: String, day: Int, by: Int, canUndo: Bool; public init(from d: any Decoder) throws { let c = try d.plan(); kind = try c.must("kind"); day = c.get("day") ?? 0; by = c.get("by") ?? 0; canUndo = c.get("undo") ?? false } }
    /// The rest does not fit before the end. `busiest`: minutes of the fullest day when it is fitted in; nil: it cannot be.
    public struct Stuck: Decodable, Equatable, Sendable { public let need: Int, left: Int, busiest: Int?; public init(from d: any Decoder) throws { let c = try d.plan(); need = try c.must("need"); left = try c.must("left"); busiest = c.get("busiest") } }
    public let id: String, plan: String, name: String, batch: String?, batchID: String?, day: Int, days: Int, start: String, last: String, state: State, pausedOn: String?, done: Int, total: Int, today: Int, notice: Notice?, stuck: Stuck?
    public init(from d: any Decoder) throws {
        let c = try d.plan(); id = try c.must("id"); plan = try c.must("exam_plan_id"); name = try c.must("name"); let b = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "batch"); batch = b?.get("title"); batchID = b?.get("id")
        day = c.get("day") ?? 0; days = c.get("days") ?? 0; start = c.get("start_on") ?? ""; last = c.get("last_on") ?? ""; state = State(rawValue: c.get("state") ?? "") ?? .running; pausedOn = c.get("paused_on")
        done = c.get("done") ?? 0; total = c.get("total") ?? 0; today = c.get("today") ?? 0; notice = c.get("notice"); stuck = c.get("stuck")
    }
    public var part: Double { total == 0 ? 0 : Double(done) / Double(total) }

    /// One that can be started. The server tells its name, a line about it and its length, not what is in it.
    public struct Offer: Decodable, Identifiable, Hashable, Sendable { public let id: String, name: String, note: String?, days: Int; public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); name = try c.must("name"); note = c.get("note"); days = c.get("days") ?? 0 } }
}
/// Both lists stand beside each other in one answer.
public struct ReadyPlans: Decodable, Equatable, Sendable {
    public var mine: [ReadyPlan], offered: [ReadyPlan.Offer]
    public init(from d: any Decoder) throws { let c = try d.plan(); guard c.contains("data") else { throw APIError.unreadable(status: 200) }; mine = c.list("data"); offered = c.list("offered") }
}
/// The whole plan, day by day.
public struct ReadyPlanPage: Decodable, Equatable, Sendable {
    public struct Item: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, title: String, note: String?, minutes: Int?, time: String?, kind: String, isOpen: Bool; public var isDone: Bool
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("task_id"); title = try c.must("title"); note = c.get("note"); minutes = c.get("minutes"); time = c.get("time"); isDone = c.get("done") ?? false; kind = c.get("kind") ?? "note"; isOpen = c.get("open") ?? false }
    }
    public struct Day: Decodable, Equatable, Sendable { public let date: String?, day: Int?; public var items: [Item]; public init(from d: any Decoder) throws { let c = try d.plan(); date = c.get("date"); day = c.get("day"); items = c.list("items") } }
    public let card: ReadyPlan, note: String?, today: String, lateDays: Int, canStartOver: Bool, end: String?; public var list: [Day]
    public init(from d: any Decoder) throws { card = try ReadyPlan(from: d); let c = try d.plan(); note = c.get("note"); today = c.get("now") ?? ""; lateDays = c.get("before") ?? 0; canStartOver = c.get("can_start_over") ?? false; end = c.get("end"); list = c.list("list") }
}
public enum ReadyPress: String, Sendable { case pause, resume, undo, fit, leave, fromStart = "from-start", seen }

/// What the student's batches and courses hold for one HSC chapter.
public struct HscHeld: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, name: String, books: [String], sets: Int, best: Int?, exams: [String]
    public init(from d: any Decoder) throws {
        struct One: Decodable { let title: String?, best: Double? }
        let c = try d.plan(), s: [One] = c.list("sets"), e: [One] = c.list("exams")
        id = try c.must("id"); name = try c.must("name"); books = c.list("books"); sets = s.count; best = s.compactMap(\.best).max().map { Int($0.rounded()) }; exams = e.compactMap(\.title)
    }
}

/// What a batch or course the student is not in has for a chapter: how many exams, and books that open as their first pages.
public struct HscOffer: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, name: String, books: [String], mcq: Int, cq: Int, exams: Int
    public init(from d: any Decoder) throws {
        struct One: Decodable { let id: String }
        let c = try d.plan(), b: [One] = c.list("books")
        id = try c.must("id"); name = try c.must("title"); books = b.map(\.id); mcq = c.get("mcq") ?? 0; cq = c.get("cq") ?? 0; exams = c.get("exams") ?? 0
    }
    public var hasExams: Bool { mcq + cq + exams > 0 }
}
public struct HscHolds: Decodable, Equatable, Sendable {
    public var mine: [HscHeld] = [], others: [HscOffer] = []
    public init() {}
    public init(from d: any Decoder) throws { let c = try d.plan(); mine = c.list("data"); others = c.list("previews") }
}

extension API {
    public static let readyPlans = PlanAsk<ReadyPlans>("study-plans", isBare: true)
    public static func readyPlan(_ id: String) -> PlanAsk<ReadyPlanPage> { .init("study-plans/\(id)") }
    public static func hscHeld(_ key: String) -> PlanAsk<HscHolds> { .init("hsc/chapters/\(key)/member", isBare: true) }
    /// The planner was opened: new plans are written and missed days are moved. What was ticked on the phone must be sent before.
    public func arrive(token: String) async throws -> ReadyPlans { try await read(ReadyPlans.self, request("POST", "study-plans/arrive", token: token)) }
    public func press(_ p: ReadyPress, on id: String, token: String) async throws -> ReadyPlanPage { try await plan("POST", "study-plans/\(id)/\(p.rawValue)", as: ReadyPlanPage.self, token: token) }
    public func start(offer id: String, token: String) async throws -> ReadyPlan { try await plan("POST", "study-plans/offered/\(id)", as: ReadyPlan.self, token: token) }
}
