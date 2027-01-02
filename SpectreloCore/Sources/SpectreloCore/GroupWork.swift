import Foundation

/// Something a study group has to do. Everyone in the group may add, change and tick.
public struct GroupTask: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, title: String, author: String?, hidden: String?, due: String?, isDone: Bool, isMine: Bool, mayRemove: Bool, owner: GroupMate?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d); id = try r.must("id"); title = r.words("title") ?? ""; author = r.words("author"); hidden = r.words("hidden_id"); due = r.words("due_on")
        isDone = r.flag("done"); isMine = r.flag("mine"); mayRemove = r.flag("can_remove"); owner = r.may("owner")
    }
}
public struct GroupTaskDraft: Hashable, Sendable {
    public var id: String?, title = "", owner: String?, due: String?
    /// The words of somebody hidden are not shown, so they cannot be changed either.
    public var keepsWords = false
    public init() {}
    public init(_ t: GroupTask) { id = t.id; title = t.title; owner = t.owner?.id; due = t.due; keepsWords = t.hidden != nil }
    private var words: String { String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)) }
    public var canSave: Bool { keepsWords || words.count >= 2 }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = ["owner_id": owner.map { $0 as any Sendable } ?? NSNull(), "due_on": due.map { $0 as any Sendable } ?? NSNull()]
        if !keepsWords { b["title"] = words }
        return b
    }
}

/// A group looking for a time to meet: everyone ticks what suits them, and one time is settled on.
public struct GroupMeeting: Decodable, Identifiable, Hashable, Sendable {
    public struct Time: Decodable, Identifiable, Hashable, Sendable {
        public let id: String, at: Date?, isMine: Bool, names: [String]
        public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); at = r.date("starts_at"); isMine = r.flag("mine"); names = r.list("names") }
    }
    public let id: String, title: String, author: String?, hidden: String?, isMine: Bool, mayManage: Bool, chosen: String?, times: [Time]
    public init(from d: any Decoder) throws {
        let r = try RowReader(d); id = try r.must("id"); title = r.words("title") ?? ""; author = r.words("author"); hidden = r.words("hidden_id"); isMine = r.flag("mine"); mayManage = r.flag("can_manage"); chosen = r.words("chosen_time_id"); times = r.list("times")
    }
    public var settled: Time? { times.first { $0.id == chosen } }
    public var mine: Set<String> { Set(times.filter(\.isMine).map(\.id)) }
}

extension API {
    private func place(_ space: String, _ group: String) -> String { "spaces/\(space)/groups/\(group)" }
    public func close(group: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", place(space, group), token: token)) }
    public func tasks(inGroup group: String, in space: String, token: String) async throws -> [GroupTask] { try await many(request("GET", place(space, group) + "/tasks", token: token)) }
    public func save(task d: GroupTaskDraft, inGroup group: String, in space: String, token: String) async throws -> GroupTask {
        try await one(request(d.id == nil ? "POST" : "PATCH", place(space, group) + "/tasks" + (d.id.map { "/\($0)" } ?? ""), token: token, body: d.body))
    }
    public func tick(task: String, done: Bool, inGroup group: String, in space: String, token: String) async throws -> GroupTask { try await one(request("PATCH", place(space, group) + "/tasks/\(task)", token: token, body: ["done": done])) }
    public func remove(task: String, inGroup group: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", place(space, group) + "/tasks/\(task)", token: token)) }
    public func meetings(inGroup group: String, in space: String, token: String) async throws -> [GroupMeeting] { try await many(request("GET", place(space, group) + "/meetings", token: token)) }
    public func ask(meeting title: String, times: [Date], inGroup group: String, in space: String, token: String) async throws -> GroupMeeting {
        let all = Array(Set(times)).sorted().map { $0.formatted(.iso8601) }
        return try await one(request("POST", place(space, group) + "/meetings", token: token, body: ["title": title, "times": all]))
    }
    /// The whole answer each time, so sending it twice counts once.
    public func tick(times: Set<String>, meeting: String, inGroup group: String, in space: String, token: String) async throws -> GroupMeeting { try await one(request("PUT", place(space, group) + "/meetings/\(meeting)/ticks", token: token, body: ["time_ids": times.sorted()])) }
    public func settle(time: String?, meeting: String, inGroup group: String, in space: String, token: String) async throws -> GroupMeeting { try await one(request("PUT", place(space, group) + "/meetings/\(meeting)/chosen", token: token, body: ["time_id": time.map { $0 as any Sendable } ?? NSNull()])) }
    public func remove(meeting: String, inGroup group: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", place(space, group) + "/meetings/\(meeting)", token: token)) }
}
