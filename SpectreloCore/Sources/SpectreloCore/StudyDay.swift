import Foundation

/// A thing to do from the student's own plan, as the server keeps it.
public struct StudyTask: Codable, Identifiable, Equatable, Sendable {
    public struct Course: Codable, Equatable, Sendable { public var id: String, name: String, colour: String? }
    public struct Topic: Codable, Equatable, Sendable { public var id: String, name: String; public init(id: String, name: String) { self.id = id; self.name = name } }
    public var id: String, title: String
    public var course: Course?, topic: Topic?
    public var minutes: Int?, dueDate: String?, doneAt: String?, dueTime: String?
    /// Made by a study plan; the plan ends that day.
    public struct Plan: Codable, Equatable, Sendable { public var id: String, exam_date: String }
    public var plan: Plan?
    /// A step of a ready plan, and what it is about.
    public struct Step: Codable, Equatable, Sendable { public var kind: String? }
    public var stepID: String?
    public var step: Step?
    public var isDone: Bool { doneAt != nil }
    /// It opens a book, an exam, a class or a lesson.
    public var leadsSomewhere: Bool { stepID != nil && step != nil && step?.kind != "note" && !isDone }
    enum CodingKeys: String, CodingKey { case id, title, course, topic, minutes = "estimate_minutes", dueDate = "due_date", doneAt = "done_at", dueTime = "due_time", plan = "exam_plan", stepID = "study_item_id", step = "study_item" }
    public init(id: String, title: String, course: Course? = nil, minutes: Int? = nil, dueDate: String? = nil, doneAt: String? = nil) { self.id = id; self.title = title; self.course = course; self.minutes = minutes; self.dueDate = dueDate; self.doneAt = doneAt }
    /// As a place in the light, and what the timer needs.
    /// `other`: what stands for all tasks without a course, so that ten of them are one band and not ten.
    public func session(other: String) -> Session { Session(id: id, subject: Subject(written: course?.name ?? other), minutes: minutes ?? 25, isDone: isDone, title: title, course: course?.name ?? other, courseID: course?.id, isGuess: minutes == nil) }
}

/// What Today shows: the same numbers as the website, counted by the server.
public struct StudyDay: Codable, Equatable, Sendable {
    public struct Goal: Codable, Equatable, Sendable { public var goal: Int, minutes: Int
        /// What the minutes are made of: the study timer, and reading in one's own files.
        public var focus: Int? = nil, reading: Int? = nil
        enum CodingKeys: String, CodingKey { case goal = "goal_minutes", minutes, focus = "focus_minutes", reading = "reading_minutes" }
    }
    public struct Streak: Codable, Equatable, Sendable { public var current: Int, atRisk: Bool?; enum CodingKeys: String, CodingKey { case current, atRisk = "at_risk" } }
    /// The next exam, or the running plan's end.
    public struct Ahead: Codable, Equatable, Sendable { public var name: String, daysLeft: Int; enum CodingKeys: String, CodingKey { case name, daysLeft = "days_left" } }
    public var date: String, goal: Goal, streak: Streak, zone: String?
    var exam: Ahead?, deadline: Ahead?, plan: Ahead?
    public var tasks: [StudyTask] = []
    public var ahead: Ahead? { exam ?? deadline ?? plan }

    enum CodingKeys: String, CodingKey { case date, goal, streak, zone = "timezone", exam = "next_exam", deadline = "next_deadline", plan, tasks }
    public init(date: String, goal: Goal, streak: Streak, exam: Ahead?, tasks: [StudyTask]) { self.date = date; self.goal = goal; self.streak = streak; self.exam = exam; self.tasks = tasks }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date); goal = try c.decode(Goal.self, forKey: .goal); streak = try c.decode(Streak.self, forKey: .streak)
        zone = try c.decodeIfPresent(String.self, forKey: .zone)
        exam = try? c.decodeIfPresent(Ahead.self, forKey: .exam); deadline = try? c.decodeIfPresent(Ahead.self, forKey: .deadline); plan = try? c.decodeIfPresent(Ahead.self, forKey: .plan)
        tasks = try c.decodeIfPresent([StudyTask].self, forKey: .tasks) ?? []
    }
}

/// Study done and ticks made on this phone that the server has not got yet. Both can be sent twice without harm.
public struct Studied: Codable, Equatable, Sendable {
    public struct Focus: Codable, Equatable, Sendable, Identifiable {
        /// Made on the phone: the server knows a repeat by it.
        public var id = UUID().uuidString.lowercased()
        public var course: String?, planned: Int, start: Date, end: Date, paused: Int
        public init(course: String?, planned: Int, start: Date, end: Date, paused: Int) { self.course = course; self.planned = planned; self.start = start; self.end = end; self.paused = paused }
        /// Never more than was planned, as the server counts it. 0 planned: counted upwards, without an end.
        public var minutes: Int { min(planned == 0 ? StudyClock.longest : planned, max(0, Int(end.timeIntervalSince(start)) - paused) / 60) }
        var body: [String: any Sendable] {
            var b: [String: any Sendable] = ["id": id, "minutes": planned == 0 ? NSNull() : planned as any Sendable, "started_at": start.formatted(.iso8601), "ended_at": end.formatted(.iso8601), "paused_seconds": paused]
            b["course_id"] = course; return b
        }
    }
    public private(set) var ticks: [String: Bool] = [:], focus: [Focus] = []
    public init() {}
    public var isEmpty: Bool { ticks.isEmpty && focus.isEmpty }
    public mutating func tick(_ id: String, _ done: Bool) { ticks[id] = done }
    public mutating func add(_ f: Focus) { if f.end > f.start { focus.append(f) } }
    /// The last choice stays when it changed while the earlier one was on its way.
    public mutating func forget(tick id: String, _ done: Bool) { if ticks[id] == done { ticks[id] = nil } }
    public mutating func forget(focus id: String) { focus.removeAll { $0.id == id } }

    /// The day with what waits here already counted in.
    public func shown(on day: StudyDay, in zone: TimeZone) -> StudyDay {
        var d = day, c = Calendar(identifier: .gregorian); c.timeZone = zone
        for i in d.tasks.indices { if let done = ticks[d.tasks[i].id] { d.tasks[i].doneAt = done ? d.tasks[i].doneAt ?? day.date : nil } }
        let more = focus.filter { f in let p = c.dateComponents([.year, .month, .day], from: f.end); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!) == day.date }.reduce(0) { $0 + $1.minutes }
        d.goal.minutes += more; d.goal.focus = d.goal.focus.map { $0 + more }
        return d
    }
}

extension API {
    /// Today's numbers, then the tasks of the day the server says it is there.
    public func day(token: String) async throws -> StudyDay {
        var d = try await read(Wrapped<StudyDay>.self, request("GET", "today", token: token)).data
        d.tasks = try await read(Wrapped<[StudyTask]>.self, request("GET", "tasks", token: token, query: ["from": d.date, "to": d.date])).data.filter { $0.dueDate == d.date }
        return d
    }

    /// A reminder's tick waits among the tasks' ticks, under this name.
    public static let bell = "reminder-"
    /// Sends what waits, one after the other, and gives back what is left. What the server refuses for good is dropped.
    public func send(_ s: Studied, token: String) async throws -> Studied {
        var left = s
        func gone(_ work: () async throws -> Void) async throws {
            do { try await work() } catch let e as APIError { if let n = e.status, [403, 404, 409, 410, 422].contains(n) { return }; throw e }
        }
        for f in s.focus { try await gone { _ = try await send(request("POST", "focus", token: token, body: f.body)) }; left.forget(focus: f.id) }
        for (id, done) in s.ticks.sorted(by: { $0.key < $1.key }) { try await gone { _ = try await send(request("PATCH", id.hasPrefix(Self.bell) ? "reminders/\(id.dropFirst(Self.bell.count))" : "tasks/\(id)", token: token, body: ["done": done])) }; left.forget(tick: id, done) }
        return left
    }
}
