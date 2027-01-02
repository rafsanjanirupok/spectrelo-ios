import Foundation

/// The leaderboards. The server says which are open to this student, over which times, and who sees them; the app keeps no list of its own.
public enum BoardPeriod: String, Codable, Hashable, Sendable, CaseIterable { case hour, day, week, month, all }

/// Points and the time of the exams that earned them. The time changes nobody's place.
public struct BoardStanding: Decodable, Hashable, Sendable {
    public let place: Int?, points: Int, seconds: Int?
    private enum Key: String, CodingKey { case place, points, seconds }
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); place = c.soft(.place); points = c.soft(.points) ?? 0; seconds = c.soft(.seconds) }
    public init(place: Int?, points: Int, seconds: Int?) { self.place = place; self.points = points; self.seconds = seconds }
}

/// One board as the list names it.
public struct BoardLine: Decodable, Hashable, Sendable, Identifiable {
    public struct Part: Decodable, Hashable, Sendable, Identifiable {
        public let id: String, title: String, english: String?
        private enum Key: String, CodingKey { case key, title, title_en }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .key); title = c.softWords(.title) ?? id; english = c.softWords(.title_en) }
        public func name(in language: String) -> String { language == "bn" ? title : english ?? title }
    }
    /// The chapter exams' own board; every other key is a bank's.
    public static let chapters = "engineering-mcq"
    public let id: String
    /// What the server calls its sort. Never shown, and a sort from next year is a board like any other.
    public let kind: String
    public let names: [String: String], parts: [Part], hasChapters: Bool, periods: [BoardPeriod], opensWith: BoardPeriod
    /// False: only who took part may look, and this student has not.
    public let isSeen: Bool
    public let me: BoardStanding
    private enum Key: String, CodingKey { case key, kind, name, subjects, chapters, periods, opens_with, sees, me }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .key); kind = c.softWords(.kind) ?? ""; names = c.soft(.name) ?? [:]; parts = c.softList(.subjects); hasChapters = c.soft(.chapters) ?? false
        let all: [BoardPeriod] = c.softList(.periods), first: BoardPeriod? = c.soft(.opens_with)
        periods = all.isEmpty ? [first ?? .week] : all; opensWith = first ?? periods[0]; isSeen = c.soft(.sees) ?? true; me = c.soft(.me) ?? .init(place: nil, points: 0, seconds: nil)
    }
    public func name(in language: String) -> String { names[language] ?? names["en"] ?? names.values.first ?? "" }
}
public struct BoardList: Decodable, Hashable, Sendable {
    public let boards: [BoardLine], isAdmin: Bool
    private enum Key: String, CodingKey { case data, meta }
    private struct Meta: Decodable { let admin: Bool? }
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); boards = try c.decode(ReadableList<BoardLine>.self, forKey: .data).all; isAdmin = c.soft(.meta, Meta.self)?.admin ?? false }
    /// The one to open first: where the student has a place already, else the first.
    public var first: BoardLine? { boards.first { $0.me.place != nil } ?? boards.first }
}

/// One board with its rows.
public struct Leaderboard: Decodable, Equatable, Sendable {
    public struct Row: Decodable, Equatable, Sendable {
        /// Nil: the student shows no name.
        public let place: Int, name: String?, points: Int, seconds: Int?, isMe: Bool
        private enum Key: String, CodingKey { case place, name, points, seconds, me }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); place = try c.decode(Int.self, forKey: .place); name = c.softWords(.name); points = c.soft(.points) ?? 0; seconds = c.soft(.seconds); isMe = c.soft(.me) ?? false }
    }
    public let line: BoardLine
    /// The period of the ANSWER: one that is not open any more is answered with another.
    public let period: BoardPeriod
    public let until: Date?, now: Date?, isAdmin: Bool, showsName: Bool, rows: [Row], me: BoardStanding
    private enum Key: String, CodingKey { case period, until, now, admin, show_name, rows, me }
    public init(from d: any Decoder) throws {
        line = try BoardLine(from: d); let c = try d.container(keyedBy: Key.self)
        period = c.soft(.period) ?? line.opensWith; until = c.softWords(.until).flatMap(serverDate); now = c.softWords(.now).flatMap(serverDate)
        isAdmin = c.soft(.admin) ?? false; showsName = c.soft(.show_name) ?? false; rows = c.softList(.rows); me = c.soft(.me) ?? .init(place: nil, points: 0, seconds: nil)
    }
    /// How long until it starts again, by the server's clock: a phone's own may be wrong. Nil: not within a day, so nobody waits for it.
    public var startsAgainIn: TimeInterval? {
        guard let until, let now else { return nil }
        let left = until.timeIntervalSince(now); return left < 86_400 ? max(left + 1, 5) : nil
    }
}

extension API {
    public func leaderboards(token: String) async throws -> BoardList { try await read(BoardList.self, request("GET", "leaderboards", token: token)) }
    public func leaderboard(_ key: String, period: BoardPeriod, part: String? = nil, chapter: String? = nil, token: String) async throws -> Leaderboard {
        try await read(Wrapped<Leaderboard>.self, request("GET", "leaderboards/\(key)", token: token, query: ["period": period.rawValue, "subject": chapter == nil ? part : nil, "chapter_id": chapter])).data
    }
}
