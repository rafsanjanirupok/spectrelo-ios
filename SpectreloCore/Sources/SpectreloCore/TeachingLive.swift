import Foundation

/// A live class as whoever runs the course sees it: with the way in, and what became of it.
public struct TaughtLive: Decodable, Identifiable, Hashable, Sendable {
    public struct Film: Decodable, Hashable, Sendable { public let lesson: String, title: String; enum CodingKeys: String, CodingKey { case lesson = "lesson_id", title } }
    public let live: LiveClass, link: String?, reason: String?, recording: Film?
    /// A recording that is not out yet.
    public let draft: Film?
    public var id: String { live.id }
    public init(from d: any Decoder) throws {
        let r = try RowReader(d); live = try LiveClass(from: d)
        link = r.words("meeting_url"); reason = r.words("taken_down_reason"); recording = r.may("recording"); draft = r.may("recording_draft")
    }
    /// Still to come or running: only then can it be changed or cancelled.
    public func isOpenToChange(at now: Date) -> Bool { switch live.state(at: now) { case .scheduled, .open, .live: true; default: false } }
}

public struct LiveDraft: Equatable, Sendable {
    public static let lengths = [30, 45, 60, 90, 120], most = 480
    public var title = "", starts: Date, minutes = 60, isRoom = true, link = "", note = ""
    public init(starts: Date) { self.starts = starts }
    public init(_ l: TaughtLive) { title = l.live.title; starts = l.live.starts; minutes = l.live.minutes; isRoom = l.live.isOurRoom; link = l.link ?? ""; note = l.live.note ?? "" }
    private static func cut(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isReady: Bool { !Self.cut(title).isEmpty && (5...Self.most).contains(minutes) && (isRoom || Self.cut(link).lowercased().hasPrefix("https://") && Self.cut(link).count > 10) }
    /// The start goes only when it was moved: sent back untouched it would tell the course of a change that is none.
    func sent(from old: LiveDraft?) -> [String: any Sendable] {
        var b: [String: any Sendable] = [:]
        if title != old?.title { b["title"] = Self.cut(title) }
        if starts != old?.starts { b["starts_at"] = starts.ISO8601Format() }
        if minutes != old?.minutes { b["duration_minutes"] = minutes }
        if isRoom != old?.isRoom || !isRoom && link != old?.link { b["provider"] = isRoom ? "room" : "link"; if !isRoom { b["meeting_url"] = Self.cut(link) } }
        if note != old?.note ?? "" { let n = Self.cut(note); b["note"] = orNull(n.isEmpty ? nil : n) }
        return b
    }
}

extension API {
    private func path(_ course: String, _ live: String) -> String { "spaces/\(course)/live/\(live)" }
    public func taughtLive(of course: String, token: String) async throws -> [TaughtLive] { try await many(request("GET", "spaces/\(course)/live", token: token)) }
    /// The course is told of it.
    public func add(live d: LiveDraft, to course: String, token: String) async throws -> TaughtLive { try await one(request("POST", "spaces/\(course)/live", token: token, body: d.sent(from: nil))) }
    public func change(live id: String, from old: LiveDraft, to new: LiveDraft, of course: String, token: String) async throws -> TaughtLive { try await one(request("PATCH", path(course, id), token: token, body: new.sent(from: old))) }
    /// It cannot be taken back, and the course is told of it.
    public func cancel(live id: String, of course: String, token: String) async throws -> TaughtLive { try await one(request("POST", path(course, id) + "/cancel", token: token)) }
    /// The lesson that holds the recording; only once the class is over.
    public func set(recording lesson: String?, ofLive id: String, of course: String, token: String) async throws -> TaughtLive {
        try await one(request("PUT", path(course, id) + "/recording", token: token, body: ["lesson_id": orNull(lesson)]))
    }
}
