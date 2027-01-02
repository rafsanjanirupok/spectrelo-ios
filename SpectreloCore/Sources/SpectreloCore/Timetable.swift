import Foundation

/// One weekly class of the student's own, as the server keeps it. Times are those of the class's own zone.
public struct WeeklyClass: Decodable, Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case lecture, lab, tutorial, period, coaching, seminar, studio, workshop, self_study, ward, other
        /// The server's order for these studies. A ward class is offered to medicine only, and shown wherever there is one.
        public static func order(for e: Enrollment?, chosen: Kind) -> [Kind] {
            let first = (e?.profile.classes ?? []).compactMap(Kind.init), all = first + allCases.filter { !first.contains($0) && $0 != .ward }
            return all.contains(chosen) ? all : all + [chosen]
        }
    }
    public let id: String, title: String, course: String?, type: String, place: String?, weekday: Int, start: String, end: String, from: String, until: String?, zone: String
    /// "Group B", for a class held in groups.
    public let group: String?
    /// 2: every other week, counted from its first day.
    public let every: Int
    public var kind: Kind { Kind(rawValue: type) ?? .other }
    public init(from d: any Decoder) throws {
        let c = try d.plan(); id = try c.must("id"); title = try c.must("title"); course = c.get("course_id"); type = c.get("kind") ?? "other"; place = c.get("location"); group = c.get("group_name"); every = max(1, c.get("every_weeks") ?? 1)
        weekday = c.get("weekday") ?? 1; start = String((c.get("start_time") as String? ?? "09:00").prefix(5)); end = String((c.get("end_time") as String? ?? "10:00").prefix(5))
        from = String((c.get("valid_from") as String? ?? "").prefix(10)); until = (c.get("valid_until") as String?).map { String($0.prefix(10)) }; zone = c.get("timezone") ?? ""
    }
}
/// One class on one day.
public struct OwnHour: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, entry: String, title: String, type: String, place: String?, date: String, day: String, start: String, end: String, isOff: Bool, isMoved: Bool
    public let group: String?
    public var kind: WeeklyClass.Kind { WeeklyClass.Kind(rawValue: type) ?? .other }
    public init(from d: any Decoder) throws {
        let c = try d.plan(); id = try c.must("key"); entry = try c.must("entry_id"); title = try c.must("title"); type = c.get("kind") ?? "other"; place = c.get("location"); group = c.get("group_name")
        day = String((try c.must("viewer_date") as String).prefix(10)); date = String((c.get("date") as String? ?? day).prefix(10)); start = String((c.get("viewer_start") as String? ?? "").prefix(5)); end = String((c.get("viewer_end") as String? ?? "").prefix(5))
        isOff = c.get("cancelled") ?? false; isMoved = c.get("moved") ?? false
    }
}
public struct TimetableWeek: Decodable, Equatable, Sendable {
    public struct Clash: Decodable, Hashable, Sendable { public let a: String, b: String }
    public let classes: [WeeklyClass], hours: [OwnHour], clashes: [Clash]
    public init(from d: any Decoder) throws { let c = try d.plan(); classes = c.list("entries"); hours = c.list("occurrences"); clashes = c.list("overlaps") }
    public func hours(on day: String) -> [OwnHour] { hours.filter { $0.day == day }.sorted { ($0.start, $0.id) < ($1.start, $1.id) } }
    public func clashes(_ h: OwnHour) -> Bool { clashes.contains { $0.a == h.id || $0.b == h.id } }
}
public struct WeeklyClassDraft: Sendable, Equatable {
    public var id: String?, title = "", course: String?, type = "lecture", place = "", weekday: Int, start = "09:00", end = "10:00", from: String, until: String?
    public var group = ""
    public var every = 1
    /// A kind this app does not know keeps its own word when it is saved.
    public var kind: WeeklyClass.Kind { get { WeeklyClass.Kind(rawValue: type) ?? .other } set { type = newValue.rawValue } }
    public init(weekday: Int, from: String) { self.weekday = weekday; self.from = from }
    public init(_ c: WeeklyClass) { id = c.id; title = c.title; course = c.course; type = c.type; group = c.group ?? ""; every = c.every; place = c.place ?? ""; weekday = c.weekday; start = c.start; end = c.end; from = c.from; until = c.until }
    private func tidy(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var endsAfterStart: Bool { end > start }
    public var canSave: Bool { !tidy(title).isEmpty && tidy(title).count <= 160 && tidy(place).count <= 160 && tidy(group).count <= 40 && endsAfterStart && until.map { $0 >= from } ?? true }
    /// The next days it falls on, for the form: an every-other-week class counts from the first one on or after its first day.
    public func next(_ count: Int, from today: String) -> [String] {
        guard PlanDate.date(from) != nil, (1...7).contains(weekday), every > 0 else { return [] }
        var d = PlanDate.adding((weekday - PlanDate.weekday(from) + 7) % 7, to: from), all: [String] = []
        if d < today { let step = every * 7, gone = PlanDate.days(from: d, to: today); d = PlanDate.adding((gone + step - 1) / step * step, to: d) }
        while all.count < count, until.map({ d <= $0 }) ?? true { all.append(d); d = PlanDate.adding(every * 7, to: d) }
        return all
    }
    var body: [String: any Sendable] { ["title": tidy(title), "course_id": course.orNull, "kind": type, "group_name": tidy(group).isEmpty ? NSNull() : tidy(group) as any Sendable, "every_weeks": every, "location": tidy(place).isEmpty ? NSNull() : tidy(place) as any Sendable, "weekday": weekday, "start_time": start, "end_time": end, "valid_from": from, "valid_until": until.orNull] }
}
/// A class the new one falls on, said after saving.
public struct ClassClash: Decodable, Sendable { public let date: String, title: String, start: String, end: String }

/// What a calendar file holds, to be looked at before anything is saved.
public struct CalendarFile: Decodable, Sendable {
    public struct Moved: Decodable, Sendable { let date: String, start_time: String, end_time: String }
    public struct Entry: Decodable, Sendable {
        public let title: String, weekday: Int, start: String, end: String, isThere: Bool
        let every: Int, kind: String, place: String?, from: String, until: String?, zone: String, off: [String], moved: [Moved], uid: String?
        public init(from d: any Decoder) throws {
            let c = try d.plan(); title = try c.must("title"); weekday = try c.must("weekday"); start = try c.must("start_time"); end = try c.must("end_time"); isThere = c.get("duplicate") ?? false
            every = c.get("every_weeks") ?? 1; kind = c.get("kind") ?? "other"; place = c.get("location"); from = try c.must("valid_from"); until = c.get("valid_until"); zone = try c.must("timezone"); off = c.get("cancelled_dates") ?? []; moved = c.list("moved"); uid = c.get("uid")
        }
        var body: [String: any Sendable] { ["title": title, "every_weeks": every, "kind": kind, "location": place.orNull, "weekday": weekday, "start_time": start, "end_time": end, "valid_from": from, "valid_until": until.orNull, "timezone": zone, "uid": uid.orNull, "cancelled_dates": off, "moved": moved.map { ["date": $0.date, "start_time": $0.start_time, "end_time": $0.end_time] }] }
    }
    public struct Single: Decodable, Sendable {
        public let title: String, due: String?; let time: String?, notes: String?
        public init(from d: any Decoder) throws { let c = try d.plan(); title = try c.must("title"); due = c.get("due_date"); time = c.get("due_time"); notes = c.get("notes") }
        var body: [String: any Sendable] { ["title": title, "due_date": due.orNull, "due_time": time.orNull, "notes": notes.orNull] }
    }
    struct Skipped: Decodable { let count: Int? }
    public let entries: [Entry], singles: [Single], skipped: Int
    public init(from d: any Decoder) throws {
        let c = try d.plan(); entries = c.list("entries"); singles = c.list("tasks")
        let s: [Skipped] = c.list("skipped"); skipped = s.reduce(0) { $0 + ($1.count ?? 1) }
    }
    public static let largest = 1_048_576
}
public struct CalendarLink: Decodable, Sendable { public let url: URL, webcal: URL }

extension API {
    public func timetable(from: String, to: String, token: String) async throws -> TimetableWeek { try await read(Wrapped<TimetableWeek>.self, request("GET", "timetable", token: token, query: ["from": from, "to": to])).data }
    /// The classes it falls on come back with it.
    public func save(class d: WeeklyClassDraft, token: String) async throws -> [ClassClash] {
        struct Answer: Decodable { let overlaps: [ClassClash]? }
        return try await read(Answer.self, request(d.id == nil ? "POST" : "PATCH", d.id.map { "timetable/\($0)" } ?? "timetable", token: token, body: d.body)).overlaps ?? []
    }
    public func delete(class id: String, token: String) async throws { try await plan("DELETE", "timetable/\(id)", token: token) }
    public func cancel(_ h: OwnHour, token: String) async throws { try await plan("PUT", "timetable/\(h.entry)/exceptions/\(h.date)", ["cancelled": true], token: token) }
    public func move(_ h: OwnHour, start: String, end: String, token: String) async throws { try await plan("PUT", "timetable/\(h.entry)/exceptions/\(h.date)", ["cancelled": false, "start_time": start, "end_time": end], token: token) }
    public func usual(_ h: OwnHour, token: String) async throws { try await plan("DELETE", "timetable/\(h.entry)/exceptions/\(h.date)", token: token) }
    public func look(calendar text: String, token: String) async throws -> CalendarFile { try await read(Wrapped<CalendarFile>.self, request("POST", "timetable/import/preview", token: token, body: ["ics": text])).data }
    public func take(calendar f: CalendarFile, token: String) async throws { try await plan("POST", "timetable/import", ["entries": f.entries.filter { !$0.isThere }.map(\.body), "tasks": f.singles.map(\.body)], token: token) }
    public func calendarLink(isNew: Bool = false, token: String) async throws -> CalendarLink { try await read(Wrapped<CalendarLink>.self, request(isNew ? "POST" : "GET", isNew ? "timetable/feed/reset" : "timetable/feed", token: token)).data }
}
