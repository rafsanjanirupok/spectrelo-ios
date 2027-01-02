import Foundation

/// A plan in the list: made for an exam, for some weeks, for the HSC, or copied from a ready one.
public struct PlanCard: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, examDate: String, kind: String, isHsc: Bool, isReady: Bool, tasks: Int, done: Int, isComing: Bool, courses: [PlanCourse]
    public var name: String
    public init(from d: any Decoder) throws {
        let c = try d.plan(); id = try c.must("id"); name = try c.must("name"); examDate = try c.must("exam_date"); kind = c.get("kind") ?? "exam"; isHsc = c.get("hsc") ?? false
        isReady = c.contains("study") && (try? c.decodeNil(forKey: "study")) == false; tasks = c.get("tasks") ?? 0; done = c.get("done") ?? 0; isComing = c.get("upcoming") ?? true; courses = c.list("courses")
    }
    /// A plan by length ends the day before the date it is kept under.
    public var end: String { kind == "length" ? PlanDate.adding(-1, to: examDate) : examDate }
}

/// Why a topic stands on a day, in facts; the words belong to the app.
public struct PlanReason: Decodable, Equatable, Sendable {
    public let key: String, numbers: [String: Double]
    public init(from d: any Decoder) throws { let c = try d.plan(); key = try c.must("key"); numbers = c.map("params") }
}
public struct PlanBlock: Decodable, Equatable, Sendable {
    public let topic: String, words: String?, minutes: Int, activity: String, reason: PlanReason?, reasonText: String?, isAI: Bool, task: String?
    public init(from d: any Decoder) throws { let c = try d.plan(); topic = try c.must("topic_id"); words = c.get("topic"); minutes = c.get("minutes") ?? 0; activity = c.get("activity") ?? "read"; reason = c.get("reason"); reasonText = c.get("reason_text"); isAI = c.get("source") == "ai"; task = c.get("task_id") }
}
public struct PlanDayBlocks: Decodable, Equatable, Identifiable, Sendable {
    public let date: String, hours: Int, busy: Int, free: Int, isReview: Bool, blocks: [PlanBlock]
    public var id: String { date }
    public init(from d: any Decoder) throws { let c = try d.plan(); date = try c.must("date"); hours = c.get("hours_minutes") ?? 0; busy = c.get("busy_minutes") ?? 0; free = c.get("capacity_minutes") ?? 0; isReview = c.get("review_day") ?? false; blocks = c.list("allocations") }
    public var minutes: Int { blocks.reduce(0) { $0 + $1.minutes } }
}
public struct PlanTopicRef: Decodable, Equatable, Sendable { public let id: String, name: String, course: String?, chapter: String?; public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); name = c.get("name") ?? ""; course = c.get("course_id"); chapter = c.get("chapter_key") } }

/// What the student can do about too little time.
public struct PlanShort: Decodable, Equatable, Sendable {
    public struct More: Equatable, Sendable { public let weekday: Int, minutes: Int }
    public let missing: Int, drop: [String], dropSaves: Int, dropIsEnough: Bool, everyDay: Int?, onDays: [More], earlier: String?, earlierGains: Int
    public init(from d: any Decoder) throws {
        let c = try d.plan(); missing = try c.must("missing_minutes")
        struct Drop: Decodable { let id: String; init(from d: any Decoder) throws { id = try d.plan().must("topic_id") } }
        struct Day: Decodable { let more: More, can: Bool; init(from d: any Decoder) throws { let c = try d.plan(); more = More(weekday: try c.must("weekday"), minutes: try c.must("minutes_per_day")); can = c.get("possible") ?? false } }
        let t = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "drop_topics"), a = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "add_minutes"), e = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "start_earlier")
        drop = (t?.list("topics") as [Drop]?)?.map(\.id) ?? []; dropSaves = t?.get("saves_minutes") ?? 0; dropIsEnough = t?.get("enough") ?? false
        everyDay = a?.get("every_day"); onDays = (a?.list("weekdays") as [Day]?)?.filter(\.can).map(\.more) ?? []; earlier = e?.get("start_date"); earlierGains = e?.get("gains_minutes") ?? 0
    }
}
public struct PlanDraft: Decodable, Equatable, Sendable {
    public let start: String, examDate: String, days: [PlanDayBlocks], topics: [PlanTopicRef], warnings: [String], needed: Int, available: Int, planned: Int, tasks: Int, short: PlanShort?
    public init(from d: any Decoder) throws {
        let c = try d.plan(), t = try c.nestedContainer(keyedBy: PlanKey.self, forKey: "totals")
        start = try c.must("start_date"); examDate = try c.must("exam_date"); days = c.list("days"); topics = c.list("topics"); warnings = c.list("warnings")
        needed = t.get("needed_minutes") ?? 0; available = t.get("available_minutes") ?? 0; planned = t.get("planned_minutes") ?? 0; tasks = t.get("tasks") ?? 0; short = c.get("shortfall")
    }
}
public struct PlanPreview: Decodable, Equatable, Sendable {
    public let plan: PlanDraft, name: String, removes: Int?, adds: Int?
    public init(from d: any Decoder) throws {
        let c = try d.plan(); plan = try c.must("plan"); name = (try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "exam"))?.get("name") ?? ""
        let r = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "replace"); removes = r?.get("delete"); adds = r?.get("create")
    }
}

/// A plan that stands in the student's days.
public struct PlanSaved: Decodable, Equatable, Sendable {
    public struct Row: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, title: String, topic: String?, course: String?, minutes: Int?, due: String?; public var isDone: Bool
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); title = try c.must("title"); topic = c.get("topic_id"); course = c.get("course_id"); minutes = c.get("estimate_minutes"); due = c.get("due_date"); isDone = c.get("done") ?? false }
    }
    public struct Hsc: Decodable, Equatable, Sendable {
        public let bySelection: Bool, perWeek: Int, hours: Int, cycle: String?, subjects: [String: String]
        public init(from d: any Decoder) throws { let c = try d.plan(); bySelection = c.get("order") == "selection"; perWeek = c.get("per_week") ?? 7; hours = c.get("hours") ?? 5; cycle = c.get("cycle_start"); subjects = c.map("subjects") }
    }
    public let id: String, examDate: String, start: String, kind: String, isHsc: Bool, courses: [PlanCourse], topics: [PlanTopicRef], today: String, suggestsReplan: Bool, canCatchUp: Bool, missed: Int
    public var name: String, tasks: [Row]
    public let days: [PlanDayBlocks], chosen: [(id: String, weight: Double)], hsc: Hsc?
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); name = try c.must("name"); examDate = try c.must("exam_date"); start = try c.must("start_date"); kind = c.get("kind") ?? "exam"; isHsc = c.get("hsc") ?? false; courses = c.list("courses"); topics = c.list("topics"); tasks = c.list("tasks")
        today = try c.must("today"); suggestsReplan = c.get("replan_suggested") ?? false; canCatchUp = c.get("catch_up") ?? false
        missed = (try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "progress"))?.get("missed") ?? 0; days = (try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "summary"))?.list("days") ?? []
        struct Pick: Decodable { let id: String, weight: Double; init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); weight = c.get("weight") ?? 1 } }
        let i = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "inputs"); chosen = (i?.list("topics") as [Pick]?)?.map { ($0.id, $0.weight) } ?? []; hsc = i?.get("hsc")
    }
    public static func == (a: PlanSaved, b: PlanSaved) -> Bool { a.id == b.id && a.name == b.name && a.tasks == b.tasks && a.days == b.days && a.examDate == b.examDate && a.missed == b.missed }

    public var end: String { kind == "length" ? PlanDate.adding(-1, to: examDate) : examDate }
    public var done: Int { tasks.count(where: \.isDone) }
    public var part: Double { tasks.isEmpty ? 0 : Double(done) / Double(tasks.count) }
    /// The days as they stand in the student's own plan now: a session moved or deleted there is moved or gone here.
    public var byDay: [(day: String, rows: [Row])] { Dictionary(grouping: tasks.filter { $0.due != nil }) { $0.due! }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) } }
    /// The reason a session was planned: found by its own id, else by its topic on that day.
    public func block(of r: Row) -> PlanBlock? {
        for d in days { if let b = d.blocks.first(where: { $0.task == r.id }) { return b } }
        return days.first { $0.date == r.due }?.blocks.first { $0.topic == r.topic && $0.task == nil }
    }
}

/// What a new plan is made from. Kept while the student goes back and forth.
public struct PlanInputs: Hashable, Sendable {
    public enum Order: String, CaseIterable, Sendable { case need, book, mine }
    public struct Topic: Hashable, Identifiable, Sendable { public let id: String; public var weight = 1.0, isOn = true; public init(id: String) { self.id = id } }
    public var exam: String?, courses: [String] = [], date: String?, weeks = 4, name = "", order = Order.need, start: String?, hours: [Int: Double] = [:], topics: [Topic] = []
    public init() {}
    /// Low half, normal one, high double.
    public static let weights: [Double] = [0.5, 1, 2]
    public static func clamp(_ h: Double) -> Double { max(0, min(16, (h * 4).rounded() / 4)) }
    public var weekHours: Double { hours.values.reduce(0, +) }
    /// A way out of too little time: some minutes more on one weekday, or on all.
    public mutating func add(minutes: Int, on weekday: Int?) { for w in 1...7 where weekday == nil || weekday == w { hours[w] = Self.clamp((hours[w] ?? 0) + (Double(minutes) / 15).rounded(.up) * 0.25) } }
    public mutating func move(_ id: String, by n: Int) { guard let i = topics.firstIndex(where: { $0.id == id }), topics.indices.contains(i + n) else { return }; topics.swapAt(i, i + n) }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = ["order": order.rawValue, "hours": Dictionary(uniqueKeysWithValues: (1...7).map { (String($0), hours[$0] ?? 0) }), "topics": topics.filter(\.isOn).map { ["id": $0.id, "weight": $0.weight] as [String: any Sendable] }]
        if let exam { b["assessment_id"] = exam } else {
            b["course_ids"] = courses; if let date { b["exam_date"] = date } else { b["weeks"] = weeks }
            let n = name.trimmingCharacters(in: .whitespacesAndNewlines); if !n.isEmpty { b["name"] = n }
        }
        if let start { b["start_date"] = start }
        return b
    }
}
public struct PlanSyllabus: Decodable, Sendable {
    public struct Topic: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, name: String, course: String?, accuracy: Double?, attempts: Int, isCovered: Bool, due: Int, doubts: Int
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); name = c.get("name") ?? ""; course = c.get("course_id"); accuracy = c.get("measured_accuracy"); attempts = c.get("attempts") ?? 0; isCovered = c.get("covered") ?? false; due = c.get("due_reviews") ?? 0; doubts = c.get("doubts_open") ?? 0 }
    }
    public let name: String, date: String?, topics: [Topic], hours: [Int: Double]
    public init(from d: any Decoder) throws {
        let c = try d.plan(), e = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "exam"); name = e?.get("name") ?? ""; date = e?.get("date"); topics = c.list("topics")
        let h: [String: Double] = c.map("default_hours"); hours = Dictionary(uniqueKeysWithValues: h.compactMap { k, v in Int(k).map { ($0, v) } })
    }
}

// MARK: The HSC

/// The chapters of the whole syllabus. Their names stay in Bangla, as the books have them.
public struct HscSubject: Decodable, Identifiable, Equatable, Sendable {
    public struct Chapter: Decodable, Identifiable, Hashable, Sendable {
        public let key: String, name: String, number: Int?, exam: String?, topic: String?, mySets: Int, myBest: Int?
        public var id: String { key }
        public init(from d: any Decoder) throws {
            let c = try d.plan(); key = try c.must("key"); name = try c.must("name"); number = c.get("number"); exam = c.get("exam_id"); topic = c.get("topic_id")
            let m = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "member"); mySets = m?.get("exams") ?? 0; myBest = (m?.get("best") as Double?).map { Int($0.rounded()) }
        }
    }
    public struct Paper: Decodable, Identifiable, Equatable, Sendable { public let id: String, number: Int?, name: String, chapters: [Chapter]; public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); number = c.get("paper"); name = c.get("course_name") ?? ""; chapters = c.list("chapters") }
        init(_ p: Paper, _ chapters: [Chapter]) { id = p.id; number = p.number; name = p.name; self.chapters = chapters }
    }
    public let subject: String, papers: [Paper]
    public var id: String { subject }
    public var chapters: [Chapter] { papers.flatMap(\.chapters) }
    public init(from d: any Decoder) throws { let c = try d.plan(); subject = try c.must("subject"); papers = c.list("papers") }
    private init(_ subject: String, _ papers: [Paper]) { self.subject = subject; self.papers = papers }
    /// The subject with only these chapters; nil when none is left.
    public func only(_ keep: (Chapter) -> Bool) -> HscSubject? { let p = papers.compactMap { p in let c = p.chapters.filter(keep); return c.isEmpty ? nil : Paper(p, c) }; return p.isEmpty ? nil : HscSubject(subject, p) }
    public struct All: Decodable, Sendable { public let subjects: [HscSubject]; public init(from d: any Decoder) throws { subjects = try d.plan().list("subjects") } }
}
public struct HscInputs: Equatable, Sendable {
    public struct Pick: Equatable, Identifiable, Sendable { public let key: String; public var importance = 2; public var id: String { key }; public init(key: String, importance: Int = 2) { self.key = key; self.importance = importance } }
    public var chapters: [Pick] = [], bySelection = false, start: String?, days = 120, perWeek = 7, hours = 5
    /// The first day and the week the plan already has. Telling the server the same day again would move the free days.
    var known: String?, cycle: String?
    public init() {}
    /// To change a plan: what is left of it, from today.
    public init(_ p: PlanSaved, today: String) {
        chapters = p.chosen.compactMap { c in p.topics.first { $0.id == c.id }?.chapter.map { Pick(key: $0, importance: max(1, min(3, Int(c.weight)))) } }
        if let h = p.hsc { bySelection = h.bySelection; perWeek = h.perWeek; hours = h.hours; cycle = h.cycle }
        start = p.start > today ? p.start : nil; known = start; days = max(1, PlanDate.days(from: max(p.start, today), to: p.examDate))
    }
    public mutating func toggle(_ key: String) { if let i = chapters.firstIndex(where: { $0.key == key }) { chapters.remove(at: i) } else { chapters.append(Pick(key: key)) } }
    /// Rest days are counted in sevens from the day the plan's weeks began, as the server does.
    public static func studyDays(_ days: Int, perWeek: Int, start: String, cycle: String? = nil) -> Int {
        let shift = ((PlanDate.days(from: cycle ?? start, to: start) % 7) + 7) % 7; return (0..<max(0, days)).count { ($0 + shift) % 7 < perWeek }
    }
    public func hoursInAll(from today: String) -> Int { Self.studyDays(days, perWeek: perWeek, start: start ?? today, cycle: start == known ? cycle : nil) * hours }
    func body(read: String) -> [String: any Sendable] {
        var b: [String: any Sendable] = ["chapters": chapters.map { ["key": $0.key, "importance": $0.importance] as [String: any Sendable] }, "order": bySelection ? "selection" : "serial", "days": days, "per_week": perWeek, "hours": hours, "labels": ["read": read] as [String: any Sendable]]
        if let start, start != known { b["start_date"] = start }
        return b
    }
}
/// How far one chapter of the plan has come.
public struct HscChapterState: Identifiable, Equatable, Sendable { public let id: String, key: String?, name: String, subject: String, done: Int, total: Int, next: String?, isFinished: Bool, last: String? }
extension PlanSaved {
    /// In study order. What was taken out of the plan does not count.
    public var chapters: [HscChapterState] {
        chosen.compactMap { c in
            guard let t = topics.first(where: { $0.id == c.id }) else { return nil }
            let mine = tasks.filter { $0.topic == c.id }, open = mine.filter { !$0.isDone }, all = mine.reduce(0) { $0 + ($1.minutes ?? 0) }
            return HscChapterState(id: c.id, key: t.chapter, name: t.name, subject: hsc?.subjects[t.course ?? ""] ?? "", done: all - open.reduce(0) { $0 + ($1.minutes ?? 0) }, total: all, next: open.compactMap(\.due).min(), isFinished: !mine.isEmpty && open.isEmpty, last: mine.compactMap(\.due).max())
        }
    }
    public var bySubject: [(subject: String, done: Int, total: Int, finished: Int, chapters: Int)] {
        var out: [(subject: String, done: Int, total: Int, finished: Int, chapters: Int)] = []
        for c in chapters { let i = out.firstIndex { $0.subject == c.subject } ?? { out.append((c.subject, 0, 0, 0, 0)); return out.count - 1 }(); out[i].done += c.done; out[i].total += c.total; out[i].finished += c.isFinished ? 1 : 0; out[i].chapters += 1 }
        return out
    }
}

extension API {
    public static let planCards = PlanAsk<PlanRows<PlanCard>>("exam-plans"), hscChapters = PlanAsk<HscSubject.All>("hsc/chapters")
    public static func planSaved(_ id: String) -> PlanAsk<PlanSaved> { .init("exam-plans/\(id)") }
    public static func planSyllabus(exam: String?, courses: [String]) -> PlanAsk<PlanSyllabus> {
        .init("exam-plans/syllabus", exam.map { ["assessment_id": $0] } ?? Dictionary(uniqueKeysWithValues: courses.enumerated().map { ("course_ids[\($0.offset)]", $0.element) }))
    }
    public func preview(_ i: PlanInputs, token: String) async throws -> PlanPreview { try await plan("POST", "exam-plans/preview", i.body, as: PlanPreview.self, token: token) }
    /// `labels`: the student's own words for read, practice and review; they stand before each topic in the plan.
    public func save(_ i: PlanInputs, labels: [String: String], token: String) async throws -> PlanSaved { try await plan("POST", "exam-plans", i.body.merging(["confirm": true, "labels": labels]) { $1 }, as: PlanSaved.self, token: token) }
    public func rename(plan id: String, to name: String, token: String) async throws -> PlanSaved { try await plan("PATCH", "exam-plans/\(id)", ["name": name], as: PlanSaved.self, token: token) }
    public func replanPreview(_ id: String, token: String) async throws -> PlanPreview { try await plan("POST", "exam-plans/\(id)/replan", [:], as: PlanPreview.self, token: token) }
    public func replan(_ id: String, labels: [String: String], token: String) async throws -> PlanSaved { try await plan("POST", "exam-plans/\(id)/replan", ["confirm": true, "labels": labels], as: PlanSaved.self, token: token) }
    public func catchUp(_ id: String, token: String) async throws -> PlanSaved { try await plan("POST", "exam-plans/\(id)/catch-up", [:], as: PlanSaved.self, token: token) }
    public func hsc(_ i: HscInputs, plan id: String?, read: String, token: String) async throws -> PlanSaved { try await plan(id == nil ? "POST" : "PUT", id.map { "hsc/plan/\($0)" } ?? "hsc/plan", i.body(read: read), as: PlanSaved.self, token: token) }
    public func shareAgain(_ id: String, read: String, token: String) async throws -> PlanSaved { try await plan("PUT", "hsc/plan/\(id)", ["labels": ["read": read] as [String: any Sendable]], as: PlanSaved.self, token: token) }
}
