import Foundation

/// After a study session: a few questions on what was just studied, and thoughts that were put aside meanwhile.
public enum Recall {
    /// Fewer than this is no quiz.
    public static let least = 3, longest = 20000
    public struct Ready: Decodable, Sendable { public let count: Int; public init(from d: any Decoder) throws { count = try d.plan().must("count") } }
    public struct Started: Decodable, Sendable { public let id: String; public init(from d: any Decoder) throws { id = try d.plan().must("id") } }
    public static func offers(_ count: Int, isOn: Bool) -> Bool { isOn && count >= least }
}
extension API {
    public func recallReady(course: String?, token: String) async throws -> Int { try await read(Wrapped<Recall.Ready>.self, request("GET", "practice-sessions/available", token: token, query: ["focus": "due_or_new", "course_id": course])).data.count }
    public func startRecall(course: String?, token: String) async throws -> String { try await plan("POST", "practice-sessions", ["course_id": orNull(course), "count": Recall.least, "focus": "due_or_new"], as: Recall.Started.self, token: token).id }
    public func thoughts(_ text: String, of focus: String, token: String) async throws { try await plan("PATCH", "focus/\(focus)", ["thought_pad": String(text.prefix(Recall.longest))], token: token) }
    public func note(_ title: String, body: String, course: String?, token: String) async throws { try await plan("POST", "notes", ["id": UUID().uuidString.lowercased(), "title": title, "body": body, "course_id": orNull(course)], token: token) }
}
