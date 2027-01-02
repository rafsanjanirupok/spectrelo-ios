import Foundation

/// One item that this app cannot read is left out; the others still come.
struct Maybe<T: Decodable>: Decodable { let value: T?; init(from d: any Decoder) throws { value = try? T(from: d) } }

/// A small reader for the server's rows: an empty word is no word, and what is missing has its plain meaning.
struct RowReader {
    struct Name: CodingKey { let stringValue: String; var intValue: Int? { nil }; init(stringValue: String) { self.stringValue = stringValue }; init?(intValue: Int) { nil } }
    let c: KeyedDecodingContainer<Name>
    init(_ d: any Decoder) throws { c = try d.container(keyedBy: Name.self) }
    func must<T: Decodable>(_ k: String) throws -> T { try c.decode(T.self, forKey: Name(stringValue: k)) }
    func may<T: Decodable>(_ k: String, _ t: T.Type = T.self) -> T? { (try? c.decodeIfPresent(T.self, forKey: Name(stringValue: k))) ?? nil }
    func words(_ k: String) -> String? { may(k, String.self).flatMap { $0.isEmpty ? nil : $0 } }
    func flag(_ k: String) -> Bool { may(k) ?? false }
    func date(_ k: String) -> Date? { may(k, String.self).flatMap(serverDate) }
    func list<T: Decodable>(_ k: String, of t: T.Type = T.self) -> [T] { may(k, [Maybe<T>].self)?.compactMap(\.value) ?? [] }
}

/// A class of classmates, run by its class rep.
public struct ClassRoom: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, name: String, department: String?, term: String?, university: String?, about: String?, people: Int?
    public let hasTalk: Bool, hasAttendance: Bool, hasGroups: Bool
    /// The class rep, or the tutor who runs a course now: some things a member can do are not for them. A course is run only
    /// on the server's word, for a suspended tutor stays its rep and may change nothing.
    public let isRep: Bool
    /// A course's assistant: posts notices and adds files and links, and changes only their own.
    public let helps: Bool
    /// What only whoever runs a course is told of it.
    public var taught: TaughtCourse?
    /// A teacher's course: only the tutor adds files, and saving them needs the tutor's word.
    public let isCourse: Bool, maySave: Bool
    /// Questions can be asked and answered. Off: what was asked is only read.
    public let asks: Bool
    /// Only the class rep is told these: the code to join with, files that wait, and what was reported.
    public var code: String?
    public var waiting = 0
    public var reports = 0
    /// Every member may add files; the class rep lets each one through.
    public var takesFiles = false
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id"); name = try r.must("name"); department = r.words("department"); term = r.words("term_label"); university = r.words("university"); about = r.words("description"); people = r.may("member_count")
        hasTalk = r.flag("talk"); hasAttendance = r.flag("attendance"); hasGroups = r.flag("groups"); let course = r.words("type") == "course", role = r.words("my_role"), runs = course ? r.words("access_state") == "runs" : role == "rep"
        isRep = runs; isCourse = course; helps = course && r.flag("helps"); maySave = !course || role != "member" || r.flag("video_downloads"); taught = course && runs ? TaughtCourse(r) : nil; asks = r.may("questions_on") ?? true
        code = r.words("join_code"); waiting = r.may("pending_files") ?? 0; reports = r.may("open_reports") ?? 0; takesFiles = r.flag("member_uploads")
    }
    /// The course behind a batch, whose questions, files and notices open as those of a class do.
    public init(course id: String, name: String) { self.id = id; self.name = name; department = nil; term = nil; university = nil; about = nil; people = nil; hasTalk = true; hasAttendance = false; hasGroups = false; isRep = false; helps = false; isCourse = true; maySave = false; asks = true }
    public init(_ c: Course) { id = c.id; name = c.title; department = c.subject; term = nil; university = nil; about = c.about; people = nil; hasTalk = c.hasTalk; hasAttendance = false; hasGroups = false; isRep = c.teaches; helps = c.helps; isCourse = true; maySave = c.maySave; asks = c.asksQuestions }
    public var line: String { [department, term, university].compactMap { $0 }.joined(separator: " · ") }
}
/// A code from a class rep or from a tutor: both work at the same place.
public enum Joined: Equatable, Sendable { case room(ClassRoom), course(id: String, title: String) }

public enum InviteCode {
    /// Out of a pasted link or a whole message, or as it was typed. The server does not mind capitals, spaces and dashes.
    public static func find(in text: String) -> String {
        if let m = text.firstMatch(of: /[?&]code=([A-Za-z0-9-]+)/) { return String(m.1) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct ClassNotice: Decodable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable, CaseIterable { case `class`, exam, assignment, fee, event, other }
    public enum Level: String, Hashable, Sendable, CaseIterable { case normal, pinned, urgent }
    public struct Version: Decodable, Hashable, Sendable { public let title: String, body: String, at: Date?
        public init(from d: any Decoder) throws { let r = try RowReader(d); title = try r.must("title"); body = r.may("body") ?? ""; at = r.date("replaced_at") }
    }
    public let id: String, title: String, kind: Kind, level: Level, author: String?, isMine: Bool, excerpt: String?, body: String?
    public let at: Date?, edited: Date?, deadline: Date?, liveAt: Date?, isLiveOff: Bool, versions: [Version]
    /// The rep asked everyone to say that they have seen it.
    public let asksAnswer: Bool
    public var isRead: Bool, isAnswered: Bool
    /// For the class rep: how many it is for, how many opened it, how many answered.
    public let audience: Int?, reads: Int?, answers: Int?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        audience = r.may("audience"); reads = r.may("read_count"); answers = r.may("ack_count")
        id = try r.must("id"); title = try r.must("title"); kind = r.words("category").flatMap(Kind.init) ?? .other; level = r.words("level").flatMap(Level.init) ?? .normal
        author = r.words("author"); isMine = r.flag("mine"); excerpt = r.words("excerpt"); body = r.words("body"); at = r.date("created_at"); edited = r.date("edited_at"); deadline = r.date("deadline_at")
        liveAt = r.date("live_starts_at"); isLiveOff = r.flag("live_cancelled"); versions = r.list("versions"); asksAnswer = r.flag("ack_required"); isRead = r.flag("read"); isAnswered = r.flag("acknowledged")
    }
}

public struct Poll: Decodable, Identifiable, Hashable, Sendable {
    /// `votes` is unknown until the student has chosen or the poll is closed: that is not the same as nobody.
    public struct Option: Decodable, Identifiable, Hashable, Sendable { public let id: String, label: String, votes: Int?
        public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); label = try r.must("label"); votes = r.may("votes") }
    }
    public let id: String, question: String, author: String?, isMine: Bool, closes: Date?, isClosed: Bool, at: Date?, options: [Option], total: Int?, mine: String?, mayManage: Bool
    /// Written by someone this student hid: no words come, only the way back.
    public let hidden: String?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id"); question = r.may("question") ?? ""; author = r.words("author"); isMine = r.flag("mine"); closes = r.date("closes_at"); isClosed = r.flag("closed"); at = r.date("created_at")
        options = r.list("options"); total = r.may("total"); mine = r.words("my_option_id"); hidden = r.words("hidden_id"); mayManage = r.flag("can_manage")
    }
    public func part(_ o: Option) -> Double? { o.votes.flatMap { v in total.map { $0 > 0 ? Double(v) / Double($0) : 0 } } }
}

/// One hour of the routine on one day. Times are the class's own wall clock, as the rep wrote them.
public struct ClassHour: Decodable, Identifiable, Hashable, Sendable {
    public enum State: String, Hashable, Sendable { case normal, cancelled, moved_away, moved_here, extra }
    public struct Spot: Decodable, Hashable, Sendable { public let day: String, starts: String?
        public init(from d: any Decoder) throws { let r = try RowReader(d); day = try r.must("date"); starts = r.words("starts_at").map(ClassHour.short) }
    }
    public let id: String, day: String, starts: String?, ends: String?, title: String, teacher: String?, room: String?, link: URL?, note: String?, state: State, to: Spot?, from: Spot?
    /// The weekly hour it comes from, and the change that touches it. The class rep needs both.
    public let slot: String?, change: String?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("key"); day = try r.must("date"); title = try r.must("title"); starts = r.words("starts_at").map(Self.short); ends = r.words("ends_at").map(Self.short)
        teacher = r.words("teacher"); room = r.words("room"); note = r.words("note"); state = r.words("status").flatMap(State.init) ?? .normal; to = r.may("moved_to"); from = r.may("moved_from"); slot = r.words("slot_id"); change = r.words("change_id")
        link = r.words("link").flatMap(URL.init(string:)).flatMap { ["https", "http"].contains($0.scheme?.lowercased()) && $0.host() != nil ? $0 : nil }
    }
    /// It does not take place then: shown and struck through, so nobody turns up.
    public var isOff: Bool { state == .cancelled || state == .moved_away }
    /// "09:00:00" and "09:00" are the same time.
    static func short(_ t: String) -> String { t.split(separator: ":").prefix(2).joined(separator: ":") }

    public static func byDay(_ all: [ClassHour]) -> [(day: String, hours: [ClassHour])] {
        Dictionary(grouping: all, by: \.day).sorted { $0.key < $1.key }.map { ($0.key, $0.value.sorted { ($0.starts ?? "") < ($1.starts ?? "") }) }
    }
    /// What comes now or next, by the student's own clock. `today` and `now` as the routine writes them.
    public static func next(in all: [ClassHour], today: String, now: String) -> ClassHour? {
        all.filter { !$0.isOff && ($0.day > today || $0.day == today && ($0.ends ?? $0.starts ?? "99") > now) }.min { ($0.day, $0.starts ?? "") < ($1.day, $1.starts ?? "") }
    }
}

public struct ClassMate: Decodable, Identifiable, Hashable, Sendable {
    public enum Role: String, Hashable, Sendable { case member, assistant, rep }
    public let id: String, name: String, role: Role, isMe: Bool, hidden: String?
    /// For whoever runs a course: may this person open it, does this person run it too, and since when they are in.
    public let hasAccess: Bool?, runs: Bool, joined: Date?
    public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); name = try r.must("display_name"); role = r.words("role").flatMap(Role.init) ?? .member; isMe = r.flag("is_me"); hidden = r.words("hidden_id"); hasAccess = r.may("has_access"); runs = r.flag("runs"); joined = r.date("joined_at") }
}

public struct HiddenPerson: Decodable, Identifiable, Hashable, Sendable { public let id: String, name: String }

/// What can be reported, or whose writer can be hidden.
public enum ClassThing: Hashable, Sendable {
    case room, person(String), notice(String), poll(String), file(String), question(String), answer(String, in: String), group(String), message(String, in: String), groupTask(String, in: String), meeting(String, in: String)
    var path: String {
        switch self {
        case .room: ""; case .person(let i): "/members/\(i)"; case .notice(let i): "/notices/\(i)"; case .poll(let i): "/polls/\(i)"; case .file(let i): "/files/\(i)"; case .question(let i): "/questions/\(i)"
        case .answer(let i, let q): "/questions/\(q)/answers/\(i)"; case .group(let i): "/groups/\(i)"; case .message(let i, let g): "/groups/\(g)/messages/\(i)"
        case .groupTask(let i, let g): "/groups/\(g)/tasks/\(i)"; case .meeting(let i, let g): "/groups/\(g)/meetings/\(i)"
        }
    }
    /// The server hides people by what they wrote, or by their name in the list.
    public var canHide: Bool { switch self { case .person, .poll, .question, .answer, .message, .groupTask, .meeting: true; default: false } }
}

extension API {
    func one<T: Decodable>(_ r: URLRequest) async throws -> T { try await read(Wrapped<T>.self, r).data }
    func many<T: Decodable>(_ r: URLRequest) async throws -> [T] { try await read(Wrapped<[Maybe<T>]>.self, r).data.compactMap(\.value) }

    private struct SpaceRow: Decodable { let joined: Joined
        init(from d: any Decoder) throws {
            let r = try RowReader(d)
            joined = switch r.words("type") { case "class": .room(try ClassRoom(from: d)); case "course": .course(id: try r.must("id"), title: try r.must("name")); default: throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "")) }
        }
    }
    /// Courses come in the same answer and stand in the Books tab.
    public func classes(token: String) async throws -> [ClassRoom] { try await (many(request("GET", "spaces", token: token)) as [SpaceRow]).compactMap { if case .room(let c) = $0.joined { c } else { nil } } }
    public func join(code: String, token: String) async throws -> Joined { try await (one(request("POST", "spaces/join", token: token, body: ["code": code])) as SpaceRow).joined }
    /// A new class, with its founder as class rep; `ClassDetails` is sent for a change too.
    public func start(class d: ClassDetails, token: String) async throws -> ClassRoom { try await one(request("POST", "spaces", token: token, body: ["name": d.name, "department": d.department, "term_label": d.term])) }
    public func leave(space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/membership", token: token)) }
    public func people(in space: String, token: String) async throws -> [ClassMate] { try await many(request("GET", "spaces/\(space)/members", token: token)) }

    public func notices(in space: String, token: String) async throws -> [ClassNotice] { try await many(request("GET", "spaces/\(space)/notices", token: token)) }
    public func notice(_ id: String, in space: String, token: String) async throws -> ClassNotice { try await one(request("GET", "spaces/\(space)/notices/\(id)", token: token)) }
    /// Both answers bring the whole notice back.
    public func read(notice id: String, in space: String, token: String) async throws -> ClassNotice { try await one(request("POST", "spaces/\(space)/notices/\(id)/read", token: token)) }
    public func answer(notice id: String, in space: String, token: String) async throws -> ClassNotice { try await one(request("POST", "spaces/\(space)/notices/\(id)/acknowledge", token: token)) }

    public func polls(in space: String, token: String) async throws -> [Poll] { try await many(request("GET", "spaces/\(space)/polls", token: token)) }
    public func vote(_ option: String, poll: String, in space: String, token: String) async throws -> Poll { try await one(request("POST", "spaces/\(space)/polls/\(poll)/vote", token: token, body: ["option_id": option])) }

    /// Two weeks from today, as the server counts them.
    public func routine(of space: String, token: String) async throws -> [ClassHour] {
        struct Weeks: Decodable { let hours: [ClassHour]; init(from d: any Decoder) throws { hours = try RowReader(d).list("occurrences") } }
        return try await (one(request("GET", "spaces/\(space)/routine", token: token)) as Weeks).hours
    }

    public func report(_ t: ClassThing, in space: String, _ why: ReportReason, note: String?, token: String) async throws {
        var body: [String: any Sendable] = ["reason": why.rawValue]; if let note, !note.isEmpty { body["note"] = String(note.prefix(300)) }
        _ = try await send(request("POST", "spaces/\(space)\(t.path)/report", token: token, body: body))
    }
    /// Whatever they wrote in classes comes without words from now on. They are not told.
    public func hide(_ t: ClassThing, in space: String, token: String) async throws -> HiddenPerson { try await one(request("POST", "spaces/\(space)\(t.path)/hide", token: token)) }
    public func hiddenPeople(token: String) async throws -> [HiddenPerson] { try await many(request("GET", "hidden-people", token: token)) }
    public func unhide(_ id: String, token: String) async throws {
        do { _ = try await send(request("DELETE", "hidden-people/\(id)", token: token)) } catch APIError.refused(404, _) {} // undone before, on another device
    }
}
