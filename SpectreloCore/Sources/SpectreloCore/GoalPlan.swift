import Foundation

/// What a student wants to learn by a day, in own words. AI writes the days; nothing is kept until the student saves it.
public struct GoalWish: Hashable, Sendable {
    /// As far ahead as the server plans, and how many subjects or files may go along.
    public static let mostDays = 60, most = 10
    public var goal = "", end: String?, hours: [Int: Double] = [:], courses: [String] = [], files: [String] = []
    public init() {}
    public func isReady(today: String) -> Bool {
        guard let end, !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, hours.values.contains(where: { $0 > 0 }) else { return false }
        return (1...Self.mostDays).contains(PlanDate.days(from: today, to: end))
    }
    /// The same words, in the same order, every time: the server compares them with those the days were written for.
    var body: [String: any Sendable] {
        ["goal": String(goal.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000)), "end_date": end ?? "", "hours": planWeek(hours), "course_ids": courses, "source_ids": files]
    }
}

func planWeek(_ hours: [Int: Double]) -> [String: any Sendable] { Dictionary(uniqueKeysWithValues: (1...7).map { (String($0), hours[$0] ?? 0) }) }

/// The days AI proposes. They go back to the server exactly as they came, with the mark that belongs to them.
public struct GoalDays: Decodable, Equatable, Sendable {
    public struct Session: Codable, Equatable, Sendable { public let topic: String, ref: String?, activity: String, minutes: Int, reason: String? }
    public struct Day: Codable, Equatable, Sendable { public let date: String, sessions: [Session] }
    public let days: [Day], mark: String, shown: [PlanDayBlocks], topics: [PlanTopicRef], minutes: Int, sessions: Int, removes: Int?, adds: Int?
    public init(from d: any Decoder) throws {
        let c = try d.plan(), p = try c.nestedContainer(keyedBy: PlanKey.self, forKey: "plan"), t = try? p.nestedContainer(keyedBy: PlanKey.self, forKey: "totals")
        let r = try? c.nestedContainer(keyedBy: PlanKey.self, forKey: "replace")
        days = try c.must("days"); mark = try c.must("token"); shown = p.list("days"); topics = p.list("topics")
        minutes = t?.get("planned_minutes") ?? 0; sessions = t?.get("sessions") ?? 0; removes = r?.get("delete"); adds = r?.get("create")
    }
    var body: [String: any Sendable] {
        let all = days.map { d -> [String: any Sendable] in
            let list = d.sessions.map { s -> [String: any Sendable] in
                var b: [String: any Sendable] = ["topic": s.topic, "activity": s.activity, "minutes": s.minutes]
                if let r = s.ref { b["ref"] = r }
                if let r = s.reason { b["reason"] = r }
                return b
            }
            return ["date": d.date, "sessions": list]
        }
        return ["days": all, "token": mark, "confirm": true]
    }
    /// All of it in words, for a report.
    public var words: String { days.flatMap { d in d.sessions.map { "\(d.date) " + [$0.topic, $0.reason].compactMap { $0 }.joined(separator: ": ") } }.joined(separator: "\n") }
}

/// A new plan after AI looked over it; `isBetter` is false when its answer could not be used and the plan is the usual one.
public struct RefinedPlan: Decodable, Equatable, Sendable {
    public let preview: PlanPreview, isBetter: Bool
    public init(from d: any Decoder) throws {
        struct AI: Decodable { let status: String? }
        let c = try d.plan(), a: AI? = c.get("ai")
        preview = try PlanPreview(from: d); isBetter = a?.status == "refined"
    }
}

extension PlanDraft {
    /// The days as they go back when AI changed them.
    var given: [[String: any Sendable]] {
        days.map { d in
            let list = d.blocks.map { b -> [String: any Sendable] in
                var a: [String: any Sendable] = ["topic_id": b.topic, "minutes": b.minutes, "activity": b.activity]
                if let r = b.reasonText { a["reason"] = r }
                return a
            }
            return ["date": d.date, "allocations": list]
        }
    }
}

/// The hours a student kept for a usual week.
public struct StudyWeek: Decodable, Equatable, Sendable {
    public let hours: [Int: Double]
    /// Nothing kept yet: the daily goal on every day, in half hours, one hour at least.
    public init(from d: any Decoder) throws {
        let r = try RowReader(d), kept = r.may("study_hours", [String: Double].self) ?? [:]
        let goal = Double(r.may("daily_goal_minutes", Int.self) ?? 0), each = max(1, min(16, (goal / 30).rounded() / 2))
        let known = Dictionary(uniqueKeysWithValues: kept.compactMap { k, v in Int(k).map { ($0, v) } })
        hours = known.isEmpty ? Dictionary(uniqueKeysWithValues: (1...7).map { ($0, each) }) : known
    }
}

extension API {
    public func goalDays(_ w: GoalWish, token: String) async throws -> GoalDays { try await one(slow(request("POST", "exam-plans/goal/draft", token: token, body: w.body))) }
    public func saveGoal(_ w: GoalWish, _ d: GoalDays, labels: [String: String], token: String) async throws -> PlanSaved {
        try await one(request("POST", "exam-plans/goal", token: token, body: w.body.merging(d.body) { $1 }.merging(["labels": labels]) { $1 }))
    }
    /// The rest of a running goal plan written anew, with a word from the student. Keeps nothing yet.
    public func adjust(plan id: String, note: String, token: String) async throws -> GoalDays { try await one(slow(request("POST", "exam-plans/\(id)/adjust", token: token, body: ["note": note]))) }
    public func saveAdjusted(plan id: String, note: String, _ d: GoalDays, labels: [String: String], token: String) async throws -> PlanSaved {
        try await one(request("POST", "exam-plans/\(id)/adjust/save", token: token, body: d.body.merging(["note": note, "labels": labels]) { $1 }))
    }
    public func refine(_ i: PlanInputs, token: String) async throws -> RefinedPlan { try await one(slow(request("POST", "exam-plans/refine", token: token, body: i.body))) }
    /// What is left of a running plan, looked over by AI.
    public func refine(plan id: String, token: String) async throws -> RefinedPlan { try await one(slow(request("POST", "exam-plans/refine", token: token, body: ["exam_plan_id": id]))) }
    public func replan(_ id: String, refined: PlanDraft, labels: [String: String], token: String) async throws -> PlanSaved {
        try await one(request("POST", "exam-plans/\(id)/replan", token: token, body: ["confirm": true, "labels": labels, "days": refined.given]))
    }
    /// With the days AI changed; the server checks them again.
    public func save(_ i: PlanInputs, refined: PlanDraft, labels: [String: String], token: String) async throws -> PlanSaved {
        try await one(request("POST", "exam-plans", token: token, body: i.body.merging(["confirm": true, "labels": labels, "days": refined.given]) { $1 }))
    }
    public func studyWeek(token: String) async throws -> StudyWeek { try await one(request("GET", "me", token: token)) }
    public func keep(week hours: [Int: Double], token: String) async throws { _ = try await send(request("PATCH", "me", token: token, body: ["study_hours": planWeek(hours)])) }
}
