import Foundation

// What only a class rep does: the class itself, its people, notices, polls, routine, attendance, files and reports.

/// What the class is called. Empty words are sent as nothing.
public struct ClassDetails: Equatable, Sendable {
    public var name = ""
    public var department = ""
    public var term = ""
    public var university = ""
    public var takesFiles = false
    public init() {}
    public init(_ r: ClassRoom) { name = r.name; department = r.department ?? ""; term = r.term ?? ""; university = r.university ?? ""; takesFiles = r.takesFiles }
    public var isReady: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 }
}

public enum ClassInvite {
    /// The same address the website gives out.
    public static func link(_ code: String) -> URL { URL(string: "https://spectrelo.com/invite")!.appending(queryItems: [URLQueryItem(name: "code", value: code)]) }
}

/// A notice being written. The times are moments, sent with their zone.
public struct NoticeDraft: Equatable, Sendable {
    public var title = ""
    public var body = ""
    public var kind = ClassNotice.Kind.class
    public var level = ClassNotice.Level.normal
    public var asksAnswer = false
    public var deadline: Date?
    public init() {}
    public init(_ n: ClassNotice) { title = n.title; body = n.body ?? n.excerpt ?? ""; kind = n.kind; level = n.level; asksAnswer = n.asksAnswer; deadline = n.deadline }
    public var isReady: Bool { title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var sent: [String: any Sendable] {
        ["title": title.trimmingCharacters(in: .whitespacesAndNewlines), "body": body, "category": kind.rawValue, "level": level.rawValue, "ack_required": asksAnswer, "deadline_at": orNull(deadline?.formatted(.iso8601))]
    }
}
/// Who has read a notice, and who has answered. Names only.
public struct NoticeReader: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, name: String, read: Date?, answered: Date?
    public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); name = try r.must("display_name"); read = r.date("read_at"); answered = r.date("acknowledged_at") }
}
/// How many had not read it, and how many of them have a device that could be told.
public struct NoticeNudge: Decodable, Equatable, Sendable { public let unread: Int, alerted: Int }

public struct PollDraft: Equatable, Sendable {
    public static let most = 8
    public var question = ""
    public var options = ["", ""]
    public var closes: Date?
    public init() {}
    public var given: [String] { options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
    public var hasTwins: Bool { Set(given.map { $0.lowercased() }).count < given.count }
    public var isReady: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && given.count >= 2 && !hasTwins }
}

/// One weekly hour. Monday is 1 and Sunday is 7; times are the class's own wall clock.
public struct RoutineSlot: Decodable, Identifiable, Hashable, Sendable {
    public var id: String?
    public var weekday = 1
    public var starts = "09:00"
    public var ends = "10:00"
    public var title = ""
    public var teacher = ""
    public var room = ""
    public var link = ""
    public var note = ""
    public init(weekday: Int = 1) { self.weekday = weekday }
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id") as String; weekday = try r.must("weekday"); starts = ClassHour.short(try r.must("starts_at")); ends = ClassHour.short(try r.must("ends_at")); title = try r.must("title")
        teacher = r.words("teacher") ?? ""; room = r.words("room") ?? ""; link = r.words("link") ?? ""; note = r.words("note") ?? ""
    }
    /// "https://" is put in front when it was left out; anything else that is not a safe address is refused by the server.
    public var address: String { let l = link.trimmingCharacters(in: .whitespacesAndNewlines); return l.isEmpty || l.contains("://") ? l : "https://" + l }
    public var isReady: Bool { title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && ends > starts }
    var sent: [String: any Sendable] {
        func n(_ s: String) -> any Sendable { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? NSNull() : t }
        return ["weekday": weekday, "starts_at": starts, "ends_at": ends, "title": title.trimmingCharacters(in: .whitespacesAndNewlines), "teacher": n(teacher), "room": n(room), "link": n(address), "note": n(note)]
    }
}
/// One day that differs from the week.
public struct RoutineChange: Equatable, Sendable {
    public enum Kind: String, Hashable, Sendable { case cancelled, moved, extra }
    public var kind: Kind
    public var slot: String?
    /// The day it was to take place on, or the day of an extra hour.
    public var day: String
    public var newDay: String
    public var starts: String
    public var ends: String
    public var title = ""
    public var room = ""
    public var note = ""
    public init(_ kind: Kind, of h: ClassHour) { self.kind = kind; slot = h.slot; day = h.day; newDay = h.day; starts = h.starts ?? "09:00"; ends = h.ends ?? "10:00"; room = h.room ?? "" }
    public init(extra day: String) { kind = .extra; self.day = day; newDay = day; starts = "09:00"; ends = "10:00" }
    public var isReady: Bool { kind == .cancelled || ends > starts && (kind == .moved || title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2) }
    var sent: [String: any Sendable] {
        var b: [String: any Sendable] = ["kind": kind.rawValue, "date": day]
        if kind != .extra { b["slot_id"] = orNull(slot) }
        if kind == .moved { b["new_date"] = newDay }
        if kind != .cancelled { b["starts_at"] = starts; b["ends_at"] = ends; if !room.isEmpty { b["room"] = room } }
        if kind == .extra { b["title"] = title.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !note.isEmpty { b["note"] = note }
        return b
    }
}

/// One class at which attendance was taken.
public struct RollSheet: Decodable, Identifiable, Hashable, Sendable {
    public typealias Mark = OwnAttendance.Mark
    public let id: String
    public var day: String
    public var title: String
    public var starts: String?
    public let counts: [Mark: Int]
    /// By the row of the person in the class. Someone who joined later has none. Only an opened sheet brings them.
    public var marks: [String: Mark]
    private struct Row: Decodable { let member_id: String, status: String }
    public init(from d: any Decoder) throws {
        let r = try RowReader(d), c: [String: Int] = r.may("counts") ?? [:]
        id = try r.must("id"); day = try r.must("date"); title = r.may("title") ?? ""; starts = r.words("starts_at").map(ClassHour.short)
        counts = Dictionary(uniqueKeysWithValues: Mark.allCases.map { ($0, c[$0.rawValue] ?? 0) })
        marks = r.list("marks", of: Row.self).reduce(into: [:]) { m, x in m[x.member_id] = Mark(rawValue: x.status) }
    }
}
public struct RollSheets: Decodable, Equatable, Sendable {
    public let sheets: [RollSheet], hasMore: Bool
    public init(from d: any Decoder) throws { let r = try RowReader(d); sheets = r.list("sheets"); hasMore = r.flag("more") }
}
/// Attendance being taken. The first mark of everyone is "present": only the others are touched.
public struct RollDraft: Equatable, Sendable {
    public var id: String?
    public var day: String
    public var title = ""
    public var starts: String?
    public var marks: [String: RollSheet.Mark]
    public init(day: String, people: [ClassMate]) { self.day = day; marks = Dictionary(uniqueKeysWithValues: people.map { ($0.id, .present) }) }
    public init(_ s: RollSheet) { id = s.id; day = s.day; title = s.title; starts = s.starts; marks = s.marks }
    public var isReady: Bool { title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && !marks.isEmpty }
    public func count(_ m: RollSheet.Mark) -> Int { marks.values.count { $0 == m } }
    var sent: [String: any Sendable] {
        ["date": day, "title": title.trimmingCharacters(in: .whitespacesAndNewlines), "starts_at": orNull(starts), "marks": marks.sorted { $0.key < $1.key }.map { ["member_id": $0.key, "status": $0.value.rawValue] as [String: any Sendable] }]
    }
}

/// Something in the class that was reported. Never by whom.
public struct ClassReport: Decodable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case file, question, answer }
    public let id: String, kind: Kind, title: String, body: String, author: String?, count: Int, reasons: [ReportReason], file: String?, question: String?, at: Date?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id"); kind = r.words("type").flatMap(Kind.init) ?? .question; title = r.may("title") ?? ""; body = r.may("body") ?? ""; author = r.words("author"); count = r.may("count") ?? 1
        reasons = (r.may("reasons", [String].self) ?? []).compactMap(ReportReason.init); file = r.words("file_id"); question = r.words("question_id"); at = r.date("created_at")
    }
}

extension API {
    // MARK: The class and its people
    public func room(_ id: String, token: String) async throws -> ClassRoom { try await one(request("GET", "spaces/\(id)", token: token)) }
    public func change(class id: String, to d: ClassDetails, token: String) async throws -> ClassRoom {
        var b: [String: any Sendable] = ["name": d.name, "department": orNull(d.department.isEmpty ? nil : d.department), "term_label": orNull(d.term.isEmpty ? nil : d.term), "member_uploads": d.takesFiles]
        if d.university.count >= 2 { b["university_name"] = d.university } // it cannot be emptied, only changed
        return try await one(request("PATCH", "spaces/\(id)", token: token, body: b))
    }
    /// The old code and its link stop working at once.
    public func newCode(of id: String, token: String) async throws -> ClassRoom { try await one(request("POST", "spaces/\(id)/code", token: token)) }
    public func close(class id: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(id)", token: token)) }
    public func set(rep on: Bool, person: String, in space: String, token: String) async throws { _ = try await send(request("PATCH", "spaces/\(space)/members/\(person)", token: token, body: ["role": on ? "rep" : "member"])) }
    public func remove(person: String, from space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/members/\(person)", token: token)) }

    // MARK: Notices and polls
    public func post(_ d: NoticeDraft, in space: String, token: String) async throws -> ClassNotice { try await one(request("POST", "spaces/\(space)/notices", token: token, body: d.sent)) }
    public func change(notice id: String, to d: NoticeDraft, in space: String, token: String) async throws -> ClassNotice { try await one(request("PATCH", "spaces/\(space)/notices/\(id)", token: token, body: d.sent)) }
    public func remove(notice id: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/notices/\(id)", token: token)) }
    public func readers(of notice: String, in space: String, token: String) async throws -> [NoticeReader] { try await many(request("GET", "spaces/\(space)/notices/\(notice)/receipts", token: token)) }
    /// The last ten notices: how many of the class have read each. For the class rep.
    public func reach(in space: String, token: String) async throws -> [NoticeReach] { try await many(request("GET", "spaces/\(space)/notices/read-summary", token: token)) }
    public func nudge(notice id: String, in space: String, token: String) async throws -> NoticeNudge { try await one(request("POST", "spaces/\(space)/notices/\(id)/nudge", token: token)) }
    public func start(poll d: PollDraft, in space: String, token: String) async throws -> Poll {
        var b: [String: any Sendable] = ["question": d.question.trimmingCharacters(in: .whitespacesAndNewlines), "options": d.given]; if let c = d.closes { b["closes_at"] = c.formatted(.iso8601) }
        return try await one(request("POST", "spaces/\(space)/polls", token: token, body: b))
    }
    public func close(poll id: String, in space: String, token: String) async throws -> Poll { try await one(request("POST", "spaces/\(space)/polls/\(id)/close", token: token)) }
    public func remove(poll id: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/polls/\(id)", token: token)) }

    // MARK: Routine
    public func slots(of space: String, token: String) async throws -> [RoutineSlot] {
        struct Week: Decodable { let slots: [RoutineSlot]; init(from d: any Decoder) throws { slots = try RowReader(d).list("slots") } }
        return try await (one(request("GET", "spaces/\(space)/routine", token: token)) as Week).slots
    }
    public func save(slot s: RoutineSlot, in space: String, token: String) async throws -> RoutineSlot {
        try await one(request(s.id == nil ? "POST" : "PATCH", "spaces/\(space)/routine/slots" + (s.id.map { "/\($0)" } ?? ""), token: token, body: s.sent))
    }
    public func remove(slot id: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/routine/slots/\(id)", token: token)) }
    public func save(change c: RoutineChange, in space: String, token: String) async throws { _ = try await send(request("POST", "spaces/\(space)/routine/changes", token: token, body: c.sent)) }
    public func undo(change id: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/routine/changes/\(id)", token: token)) }

    // MARK: Attendance
    public func rollSheets(in space: String, most: Int = 30, token: String) async throws -> RollSheets { try await one(request("GET", "spaces/\(space)/attendance", token: token, query: ["sheets": String(most)])) }
    public func rollSheet(_ id: String, in space: String, token: String) async throws -> RollSheet { try await one(request("GET", "spaces/\(space)/attendance/\(id)", token: token)) }
    public func save(roll d: RollDraft, in space: String, token: String) async throws -> RollSheet {
        try await one(request(d.id == nil ? "POST" : "PUT", "spaces/\(space)/attendance" + (d.id.map { "/\($0)" } ?? ""), token: token, body: d.sent))
    }
    public func remove(roll id: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/attendance/\(id)", token: token)) }
    /// A table for a spreadsheet app, with every person and every class.
    public func rollTable(of space: String, token: String) async throws -> Data { try await send(request("GET", "spaces/\(space)/attendance/export", token: token)) }

    // MARK: Files, reports and chapter lists
    /// A class rep's file is there at once; a member's waits until a class rep lets it through.
    public func share(_ f: UploadForm.File, title: String, label: String, lesson: String? = nil, in space: String, token: String, progress: @escaping @Sendable (Double) -> Void) async throws -> ClassFile {
        let fields = [("title", title), ("label", label), ("lesson_id", lesson ?? "")].filter { !$0.1.isEmpty }
        let data = try await upload(UploadForm(fields: fields, files: [f]), to: "spaces/\(space)/files", token: token, progress: progress)
        do { return try JSONDecoder().decode(Wrapped<ClassFile>.self, from: data).data } catch { throw APIError.unreadable(status: 201) }
    }
    public func approve(file id: String, in space: String, token: String) async throws { _ = try await send(request("POST", "spaces/\(space)/files/\(id)/approve", token: token)) }
    public func reports(in space: String, token: String) async throws -> [ClassReport] { try await many(request("GET", "spaces/\(space)/reports", token: token)) }
    public func settle(report id: String, removes: Bool, in space: String, token: String) async throws { _ = try await send(request("POST", "spaces/\(space)/reports/\(id)/resolve", token: token, body: ["action": removes ? "remove" : "dismiss"])) }
    /// Only the names of the subject and its chapters are shared.
    public func share(chaptersOf course: String, in space: String, token: String) async throws { _ = try await send(request("POST", "spaces/\(space)/syllabi", token: token, body: ["course_id": course])) }
    public func remove(chapters list: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/syllabi/\(list)", token: token)) }
    /// The class rep stands for it with name and date.
    public func set(checked on: Bool, chapters list: String, in space: String, token: String) async throws { _ = try await send(request(on ? "PUT" : "DELETE", "spaces/\(space)/syllabi/\(list)/check", token: token)) }
}

/// How far a notice has come.
public struct NoticeReach: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, reads: Int, people: Int
    public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); reads = c.get("read_count") ?? 0; people = c.get("member_count") ?? 0 }
}
