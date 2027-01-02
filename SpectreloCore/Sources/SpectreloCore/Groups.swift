import Foundation

/// A few classmates who study together. The class sees its name; what is written inside is for the people in it.
public struct StudyGroup: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, name: String, people: Int, isFull: Bool, startedBy: String?, isMine: Bool, isJoined: Bool, isInCharge: Bool, mayClose: Bool
    public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); name = try r.must("name"); mayClose = r.flag("can_close"); isMine = r.flag("mine"); people = r.may("member_count") ?? 0; isFull = r.flag("full"); startedBy = r.words("started_by"); isJoined = r.flag("joined"); isInCharge = r.flag("in_charge") }
}
public struct GroupMate: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, name: String, isMe: Bool, isInCharge: Bool
    public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); name = try r.must("display_name"); isMe = r.flag("is_me"); isInCharge = r.flag("in_charge") }
}
public struct GroupMessage: Decodable, Identifiable, Hashable, Sendable {
    /// No words: it was removed, or its writer is hidden, and then `hidden` says so.
    public let id: String, body: String?, author: String?, isMine: Bool, mayRemove: Bool, at: Date?, hidden: String?
    public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); body = r.words("body"); author = r.words("author"); isMine = r.flag("mine"); mayRemove = r.flag("can_remove"); at = r.date("created_at"); hidden = r.words("hidden_id") }
}
/// Who came and who left, so everyone knows who could read what.
public struct GroupVisit: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, name: String?, isMe: Bool, came: Date?, left: Date?
    public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); name = r.words("display_name"); isMe = r.flag("is_me"); came = r.date("joined_at"); left = r.date("left_at") }
}
public struct GroupTalk: Decodable, Equatable, Sendable {
    public var messages: [GroupMessage], visits: [GroupVisit], hasMore: Bool
    public init(from d: any Decoder) throws { let r = try RowReader(d); messages = r.list("messages"); visits = r.list("visits"); hasMore = r.flag("more") }

    public enum Line: Identifiable, Hashable, Sendable {
        case message(GroupMessage), came(GroupVisit), left(GroupVisit)
        public var id: String { switch self { case .message(let m): m.id; case .came(let v): "came-\(v.id)"; case .left(let v): "left-\(v.id)" } }
        var at: Date? { switch self { case .message(let m): m.at; case .came(let v): v.came; case .left(let v): v.left } }
    }
    /// Messages in the server's order, with the comings and goings between them. Those from before the oldest message here wait until it is loaded.
    public var lines: [Line] {
        let from = hasMore ? messages.first?.at ?? .distantPast : .distantPast
        var moves = (visits.map(Line.came) + visits.filter { $0.left != nil }.map(Line.left)).filter { ($0.at ?? .distantPast) >= from }.sorted { ($0.at ?? .distantPast) < ($1.at ?? .distantPast) }[...], all: [Line] = []
        for m in messages { while let v = moves.first, let t = v.at, let mt = m.at, t <= mt { all.append(v); moves.removeFirst() }; all.append(.message(m)) }
        return all + moves
    }
    /// An older page goes in front; the newest page replaces what it knows and keeps the older ones that were loaded.
    public mutating func add(older t: GroupTalk) { let known = Set(messages.map(\.id)); messages = t.messages.filter { !known.contains($0.id) } + messages; hasMore = t.hasMore }
    public mutating func renew(_ t: GroupTalk) {
        guard let first = t.messages.first, let i = messages.firstIndex(where: { $0.id == first.id }), i > 0 else { self = t; return }
        messages = messages[..<i] + t.messages; visits = t.visits
    }
}

extension API {
    private func at(_ space: String, _ group: String) -> String { "spaces/\(space)/groups/\(group)" }
    public func groups(in space: String, token: String) async throws -> [StudyGroup] { try await many(request("GET", "spaces/\(space)/groups", token: token)) }
    public func start(group name: String, in space: String, token: String) async throws -> StudyGroup { try await one(request("POST", "spaces/\(space)/groups", token: token, body: ["name": name])) }
    public func join(group: String, in space: String, token: String) async throws -> StudyGroup { try await one(request("POST", at(space, group) + "/membership", token: token)) }
    public func leave(group: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", at(space, group) + "/membership", token: token)) }
    public func people(inGroup group: String, in space: String, token: String) async throws -> [GroupMate] { try await many(request("GET", at(space, group) + "/people", token: token)) }
    public func talk(inGroup group: String, before: String? = nil, in space: String, token: String) async throws -> GroupTalk { try await one(request("GET", at(space, group) + "/messages", token: token, query: ["before": before])) }
    public func say(_ words: String, inGroup group: String, in space: String, token: String) async throws -> GroupMessage { try await one(request("POST", at(space, group) + "/messages", token: token, body: ["body": words])) }
    public func remove(message: String, inGroup group: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", at(space, group) + "/messages/\(message)", token: token)) }
}
