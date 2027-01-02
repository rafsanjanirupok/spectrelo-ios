import Foundation

/// A live class of a course: when it is and how it stands. The tutor's own meeting and Spectrelo's room both open from here.
public struct LiveClass: Decodable, Identifiable, Hashable, Sendable {
    public enum State: String, Hashable, Sendable { case scheduled, open, live, ended, cancelled, host_gone, taken_down, unknown }
    public let id: String, course: String?, courseName: String?, title: String, note: String?, starts: Date, ends: Date, joinOpens: Date?, minutes: Int, host: String?, isOurRoom: Bool, recording: String?
    let said: State
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        guard let s = r.date("starts_at") else { throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: "no start")) }
        id = try r.must("id"); title = try r.must("title"); course = r.words("space_id"); courseName = r.words("space_name"); note = r.words("note"); starts = s; minutes = r.may("duration_minutes") ?? 60; ends = r.date("ends_at") ?? s + Double(minutes) * 60
        joinOpens = r.date("join_opens_at"); host = r.words("meeting_host"); isOurRoom = r.words("provider") == "room"; said = r.words("status").flatMap(State.init) ?? .unknown
        struct Film: Decodable { let title: String }; recording = r.may("recording", Film.self)?.title
    }
    /// The server's word, moved on by the clock while the list stays open.
    public func state(at now: Date) -> State {
        switch said { case .cancelled, .host_gone, .taken_down, .ended: said; default: now >= ends ? .ended : now >= starts ? .live : joinOpens.map { now >= $0 } == true ? .open : said == .live || said == .open ? .scheduled : said }
    }
}

/// The way into Spectrelo's own room. Made at the door for this student and this class, and kept nowhere.
public struct LiveRoomPass: Decodable, Equatable, Hashable, Sendable {
    public let domain: String, room: String, title: String, name: String, ends: Date, isHost: Bool, isMuted: Bool, isPractice: Bool
    let ticket: String?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        domain = try r.must("domain"); room = try r.must("room"); title = r.words("title") ?? ""; name = r.words("name") ?? ""; ends = r.date("ends_at") ?? .now.addingTimeInterval(3600)
        isHost = r.may("moderator") ?? false; isMuted = r.may("muted") ?? true; isPractice = r.words("driver") == "public"; ticket = r.words("jwt")
        guard domain.contains("."), domain.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { throw APIError.unreadable(status: 200) }
    }
    /// A class that runs over keeps a quarter of an hour.
    public var shuts: Date { ends.addingTimeInterval(900) }
    /// What the meeting service is told: no more than the website tells it.
    public var wish: Data {
        var o: [String: any Sendable] = ["roomName": room, "width": "100%", "height": "100%", "userInfo": ["displayName": name],
            "configOverwrite": ["prejoinConfig": ["enabled": false], "startWithAudioMuted": isMuted, "startWithVideoMuted": isMuted, "disableDeepLinking": true, "subject": title] as [String: any Sendable],
            "interfaceConfigOverwrite": ["SHOW_JITSI_WATERMARK": false, "MOBILE_APP_PROMO": false]]
        if let ticket { o["jwt"] = ticket }
        return (try? JSONSerialization.data(withJSONObject: o)) ?? Data()
    }
}
/// What the server hands out at the door: the tutor's own meeting, or Spectrelo's room.
public enum LiveDoor: Equatable, Sendable { case meeting(URL), room(LiveRoomPass) }

extension API {
    /// Only from ten minutes before the start until the end. The link is asked for each time and kept nowhere.
    public func join(live id: String, in course: String, token: String) async throws -> LiveDoor {
        struct Pass: Decodable { let kind: String, url: String? }
        struct Door: Decodable { let way: LiveDoor?; init(from d: any Decoder) throws {
            let p = try Pass(from: d)
            if p.kind == "room" { way = .room(try LiveRoomPass(from: d)) } else { way = p.url.flatMap(URL.init).map(LiveDoor.meeting) }
        } }
        let way = try await read(Wrapped<Door>.self, request("POST", "spaces/\(course)/live/\(id)/join", token: token)).data.way
        guard case .meeting(let u)? = way else { if let way { return way }; throw APIError.unreadable(status: 200) }
        guard u.scheme?.lowercased() == "https", u.host()?.isEmpty == false else { throw APIError.unreadable(status: 200) }
        return .meeting(u)
    }
    /// Of all the student's courses, for the next seven days.
    public func liveSoon(token: String) async throws -> [LiveClass] { try await many(request("GET", "live/upcoming", token: token)) }
    /// Of one course: what comes, and the last month.
    public func live(in course: String, token: String) async throws -> [LiveClass] { try await many(request("GET", "spaces/\(course)/live", token: token)) }
}
