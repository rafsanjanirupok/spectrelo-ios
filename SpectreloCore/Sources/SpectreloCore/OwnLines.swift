import Foundation

/// A line the student wrote for themselves. Up to three can be pinned; one of them stands on Today, another each day.
public struct OwnLine: Decodable, Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case reflection, motivation }
    public static let most = 3, longest = 500
    public let id: String, text: String, kind: Kind, isPinned: Bool, pinned: Date?, made: Date?
    private enum Key: String, CodingKey { case id, text, kind, pinned, pinned_at, created_at }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); text = try c.decode(String.self, forKey: .text); kind = c.softWords(.kind).flatMap(Kind.init) ?? .reflection
        isPinned = c.soft(.pinned) ?? false; pinned = c.softWords(.pinned_at).flatMap(serverDate); made = c.softWords(.created_at).flatMap(serverDate)
    }
    /// The same line as on the website: the oldest pin first, one step further each day.
    public static func today(of all: [OwnLine], day: String) -> OwnLine? {
        let p = all.filter(\.isPinned).sorted { a, b in let x = a.pinned ?? a.made ?? .distantPast, y = b.pinned ?? b.made ?? .distantPast; return x == y ? a.id < b.id : x < y }
        guard !p.isEmpty, let d = PlanDate.date(day) else { return p.first }
        return p[Int(d.timeIntervalSince1970 / 86_400) * 7 % p.count]
    }
}

extension API {
    public func lines(token: String) async throws -> [OwnLine] { try await read(Wrapped<ReadableList<OwnLine>>.self, request("GET", "reflections", token: token)).data.all }
    public func save(line id: String?, text: String, kind: OwnLine.Kind, isPinned: Bool, token: String) async throws {
        _ = try await send(request(id == nil ? "POST" : "PATCH", id.map { "reflections/\($0)" } ?? "reflections", token: token, body: ["text": String(text.prefix(OwnLine.longest)), "kind": kind.rawValue, "pinned": isPinned]))
    }
    public func pin(line id: String, _ on: Bool, token: String) async throws { _ = try await send(request("PATCH", "reflections/\(id)", token: token, body: ["pinned": on])) }
    public func put(line id: String, away: Bool, token: String) async throws { _ = try await send(request("POST", "reflections/\(id)/\(away ? "archive" : "unarchive")", token: token)) }
    public func delete(line id: String, token: String) async throws { _ = try await send(request("DELETE", "reflections/\(id)", token: token)) }
    public func restore(line id: String, token: String) async throws { _ = try await send(request("POST", "reflections/\(id)/restore", token: token)) }
    public func awayLines(token: String) async throws -> [AwayThing] { try await read(Wrapped<ReadableList<AwayThing>>.self, request("GET", "reflections", token: token, query: ["include_archived": "1"])).data.all.filter(\.isAway) }
}
