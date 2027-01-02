import Foundation

/// Something with a time today that is not ticked: a class, a live class, a deadline, an exam.
public struct DayEvent: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case lecture, live, deadline, exam }
    public var id: String, kind: Kind, title: String
    /// "09:30" on the student's own clock. nil: some time today.
    public var start: String?, end: String?
    /// The room, the class or the course it belongs to.
    public var place: String?, isOff: Bool
    public init(id: String, kind: Kind, title: String, start: String?, end: String? = nil, place: String? = nil, isOff: Bool = false) { self.id = id; self.kind = kind; self.title = title; self.start = start; self.end = end; self.place = place; self.isOff = isOff }
}

public struct Reminder: Codable, Identifiable, Equatable, Sendable {
    public var id: String, title: String, body: String?
    /// The moment it is due, moved by the server past the student's quiet hours.
    public var due: Date, about: String?
    /// "task" or "assessment": it rings this many minutes before that.
    public var kind: String?, before: Int?
    public var doneAt: Date?
    /// Quiet hours moved it.
    public var isMoved: Bool?
    private enum Key: String, CodingKey { case id, title, body, due_at, related_id, related_type, relative_minutes, done_at, delayed_by_quiet_hours }
    public init(id: String, title: String, body: String? = nil, due: Date, about: String? = nil) { self.id = id; self.title = title; self.body = body; self.due = due; self.about = about }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title); body = try c.decodeIfPresent(String.self, forKey: .body).flatMap { $0.isEmpty ? nil : $0 }
        guard let at = serverDate(try c.decode(String.self, forKey: .due_at)) else { throw DecodingError.dataCorruptedError(forKey: .due_at, in: c, debugDescription: "no moment") }
        due = at; about = try c.decodeIfPresent(String.self, forKey: .related_id)
        kind = try? c.decodeIfPresent(String.self, forKey: .related_type); before = try? c.decodeIfPresent(Int.self, forKey: .relative_minutes)
        doneAt = (try? c.decodeIfPresent(String.self, forKey: .done_at)).flatMap { serverDate($0) }; isMoved = try? c.decodeIfPresent(Bool.self, forKey: .delayed_by_quiet_hours)
    }
    public func encode(to e: any Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        try c.encode(id, forKey: .id); try c.encode(title, forKey: .title); try c.encodeIfPresent(body, forKey: .body); try c.encode(due.formatted(.iso8601), forKey: .due_at); try c.encodeIfPresent(about, forKey: .related_id)
        try c.encodeIfPresent(kind, forKey: .related_type); try c.encodeIfPresent(before, forKey: .relative_minutes); try c.encodeIfPresent(doneAt?.formatted(.iso8601), forKey: .done_at); try c.encodeIfPresent(isMoved, forKey: .delayed_by_quiet_hours)
    }
}

/// What a reminder can ring before.
public struct ComingThing: Identifiable, Equatable, Hashable, Sendable {
    public let id: String, kind: String, title: String, date: String
    public init(id: String, kind: String, title: String, date: String) { self.id = id; self.kind = kind; self.title = title; self.date = date }
}

/// A reminder being written or changed.
public struct ReminderDraft: Equatable, Sendable {
    /// The website's choices.
    public static let befores = [10, 60, 1440, 2880, 10080, 43200]
    public var id: String?, title = "", details = "", at: Date
    /// It rings before something instead of at a time.
    public var isBefore = false, thing: String?, kind: String?, minutes = 60
    public init(at: Date) { self.at = at }
    public init(_ r: Reminder) { id = r.id; title = r.title; details = r.body ?? ""; at = r.due; thing = r.about; kind = r.kind; if let b = r.before { isBefore = true; minutes = b } }
    public var canSave: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!isBefore || thing != nil) }
    var body: [String: any Sendable] {
        let none = NSNull() as any Sendable, words = details.trimmingCharacters(in: .whitespacesAndNewlines), name = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        var b: [String: any Sendable] = ["title": name, "body": words.isEmpty ? none : String(words.prefix(2000))]
        b["related_type"] = isBefore ? kind ?? none : none; b["related_id"] = isBefore ? thing ?? none : none; b["relative_minutes"] = isBefore ? minutes : none; b["remind_at"] = isBefore ? none : at.formatted(.iso8601)
        return b
    }
}

/// All that Today shows. Kept on the phone, so the page is there at once and without internet.
public struct DayBook: Codable, Equatable, Sendable {
    public var day: StudyDay, overdue: [StudyTask] = [], events: [DayEvent] = [], reminders: [Reminder] = []
    /// Right answers of the last seven days; nil until there are enough to say.
    public var accuracy: Double?
    /// Parts the server did not give, or gave in a shape we do not know: said on the page, never hidden.
    public var missing: [String] = []

    public enum Row: Identifiable, Equatable, Sendable {
        case task(StudyTask, isLate: Bool), event(DayEvent), reminder(Reminder, isLate: Bool), more(Int)
        public var id: String { switch self { case .task(let t, _): t.id; case .event(let e): e.id; case .reminder(let r, _): r.id; case .more: "more" } }
    }
    /// The website's list: what is late first, three at most; then the day by the clock; then what has no time.
    public func rows(in zone: TimeZone, allLate: Bool = false) -> [Row] {
        let today = day.date, clock = DayClock(zone)
        // A plan that is over has nothing left to catch up with.
        let late = overdue.filter { ($0.plan?.exam_date.prefix(10)).map { $0 > today } ?? true }.sorted { ($0.dueDate ?? "") < ($1.dueDate ?? "") }
        let shown = allLate ? late : Array(late.suffix(3)), listed = Set((day.tasks + overdue).map(\.id) + events.map(\.id))
        let bells = reminders.filter { !listed.contains($0.about ?? "") && clock.date($0.due) <= today }
        var timed: [(at: String, order: Int, row: Row)] = [], free: [(order: Int, row: Row)] = []
        func put(_ at: String?, _ order: Int, _ r: Row) { if let at { timed.append((String(at.prefix(5)), order, r)) } else { free.append((order, r)) } }
        for e in events { put(e.start, e.kind == .exam || e.kind == .deadline ? 0 : 1, .event(e)) }
        for t in day.tasks { put(t.dueTime, 2, .task(t, isLate: false)) }
        for r in bells where clock.date(r.due) == today { put(clock.time(r.due), 2, .reminder(r, isLate: false)) }
        func steady<T>(_ a: [T], _ less: (T, T) -> Bool) -> [T] { a.enumerated().sorted { less($0.element, $1.element) || (!less($1.element, $0.element) && $0.offset < $1.offset) }.map(\.element) }
        var all: [Row] = shown.map { .task($0, isLate: true) }
        if late.count > shown.count { all.append(.more(late.count - shown.count)) }
        for r in bells where clock.date(r.due) < today { all.append(.reminder(r, isLate: true)) }
        all += steady(timed) { $0.at < $1.at }.map(\.row)
        all += steady(free) { $0.order < $1.order }.map(\.row)
        return all
    }

    /// What the phone should say by itself, soonest first. The system keeps 64 at most for an app.
    public struct Knock: Equatable, Sendable { public let id: String, title: String, body: String?, at: Date }
    public func knocks(after now: Date, most: Int = 48) -> [Knock] {
        let over = Set((day.tasks + overdue).filter(\.isDone).map(\.id)) // what is done needs no word any more
        let all = reminders.filter { !over.contains($0.about ?? "") }.map { Knock(id: "reminder-\($0.id)", title: $0.title, body: $0.body, at: $0.due) }
        return Array(all.filter { $0.at > now }.sorted { $0.at < $1.at }.prefix(most))
    }
}

/// Days and hours as the student's own clock says them.
public struct DayClock: Sendable {
    private let c: Calendar
    public init(_ zone: TimeZone) { var c = Calendar(identifier: .gregorian); c.timeZone = zone; self.c = c }
    public func date(_ d: Date) -> String { let p = c.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!) }
    public func time(_ d: Date) -> String { let p = c.dateComponents([.hour, .minute], from: d); return String(format: "%02d:%02d", p.hour!, p.minute!) }
    /// "09:30" of that day as a moment, to be written in the student's language.
    public func moment(_ time: String, on day: String) -> Date? {
        let n = (day.split(separator: "-") + time.split(separator: ":")).compactMap { Int($0) }; guard n.count >= 5 else { return nil }
        return c.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4]))
    }
    public func before(_ day: String) -> String { moment("12:00", on: day).flatMap { c.date(byAdding: .day, value: -1, to: $0) }.map(date) ?? day }
}

public struct Notice: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, space: String, title: String, home: String, isUrgent: Bool, author: String?, excerpt: String?, body: String?, at: Date?, deadline: Date?, asksAnswer: Bool
    public var isRead: Bool, isAnswered: Bool
    public init(id: String, home: String, title: String, body: String, at: Date, isUrgent: Bool = false, asksAnswer: Bool = false, isRead: Bool = false) { self.id = id; space = ""; self.home = home; self.title = title; self.body = body; excerpt = body; self.at = at; self.isUrgent = isUrgent; self.asksAnswer = asksAnswer; self.isRead = isRead; isAnswered = false; author = nil; deadline = nil }
    private enum Key: String, CodingKey { case id, space_id, title, space_name, level, author, excerpt, body, created_at, deadline_at, ack_required, read, acknowledged }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); space = try c.decode(String.self, forKey: .space_id); title = try c.decode(String.self, forKey: .title); home = try c.decodeIfPresent(String.self, forKey: .space_name) ?? ""
        isUrgent = try c.decodeIfPresent(String.self, forKey: .level) == "urgent"; author = try c.decodeIfPresent(String.self, forKey: .author)
        excerpt = try c.decodeIfPresent(String.self, forKey: .excerpt); body = try c.decodeIfPresent(String.self, forKey: .body)
        at = try c.decodeIfPresent(String.self, forKey: .created_at).flatMap(serverDate); deadline = try c.decodeIfPresent(String.self, forKey: .deadline_at).flatMap(serverDate)
        asksAnswer = try c.decodeIfPresent(Bool.self, forKey: .ack_required) ?? false; isRead = try c.decodeIfPresent(Bool.self, forKey: .read) ?? false; isAnswered = try c.decodeIfPresent(Bool.self, forKey: .acknowledged) ?? false
    }
}

extension API {
    private func some<T: Decodable & Sendable>(_ t: T.Type, _ path: String, _ token: String, _ q: [String: String] = [:]) async -> T? { try? await read(Wrapped<T>.self, request("GET", path, token: token, query: q)).data }
    /// The day and its tasks must arrive. A part beside them that does not keeps what was known before.
    public func dayBook(token: String, before old: DayBook?) async throws -> DayBook {
        let day = try await day(token: token), clock = DayClock(TimeZone(identifier: day.zone ?? "") ?? .current), today = day.date
        struct Bits: Decodable { struct Due: Decodable { let id: String, name: String, time: String?, course: StudyTask.Course? }; let due_today: [Due]? }
        struct Own: Decodable { struct O: Decodable { let key: String, title: String, location: String?, viewer_date: String, viewer_start: String, viewer_end: String?, cancelled: Bool }; let occurrences: [O] }
        struct Shared: Decodable { struct O: Decodable { let key: String, title: String, space_name: String, room: String?, starts_at: String?, ends_at: String?, status: String, date: String }; let occurrences: [O] }
        struct Due: Decodable { let id: String, title: String, space_name: String, deadline_at: String }
        struct Live: Decodable { let id: String, title: String, space_name: String, starts_at: String, status: String }
        struct Score: Decodable { struct A: Decodable { let value: Double?, state: String }; let fresh_accuracy_7: A }
        async let late = some([StudyTask].self, "tasks", token, ["to": clock.before(today), "status": "open"])
        async let bits = some(Bits.self, "today", token)
        async let own = some(Own.self, "timetable", token, ["from": today, "to": today])
        async let shared = some(Shared.self, "routine/today", token)
        async let dues = some([Due].self, "notices/deadlines", token)
        async let bells = some([Reminder].self, "reminders", token, ["status": "open"])
        async let live = some([Live].self, "live/upcoming", token)
        async let score = some(Score.self, "performance/overview", token, ["days": "30"])

        var b = DayBook(day: day); let known = old?.day.date == today ? old!.events : []
        if let l = await late { b.overdue = l.filter { t in t.dueDate.map { $0 < today } ?? false } } else { b.overdue = old?.overdue.filter { !$0.isDone } ?? [] }
        b.reminders = await bells ?? old?.reminders ?? []
        if let s = await score { b.accuracy = s.fresh_accuracy_7.state == "ok" ? s.fresh_accuracy_7.value : nil } else { b.accuracy = old?.accuracy }
        // A class of their own that is off is left out; one the class was told about is shown as off.
        if let o = await own {
            for c in o.occurrences where c.viewer_date == today && !c.cancelled { b.events.append(DayEvent(id: "own-" + c.key, kind: .lecture, title: c.title, start: c.viewer_start, end: c.viewer_end, place: c.location)) }
        } else { b.events += known.filter { $0.id.hasPrefix("own-") } }
        if let o = await shared {
            for c in o.occurrences where c.date == today {
                let place = [c.room, c.space_name].compactMap { $0 }.joined(separator: " · ")
                b.events.append(DayEvent(id: "class-" + c.key, kind: .lecture, title: c.title, start: c.starts_at, end: c.ends_at, place: place, isOff: c.status == "cancelled" || c.status == "moved_away"))
            }
        } else { b.events += known.filter { $0.id.hasPrefix("class-") } }
        if let o = await live {
            for l in o where ["scheduled", "open", "live"].contains(l.status) { if let at = serverDate(l.starts_at), clock.date(at) == today { b.events.append(DayEvent(id: "live-" + l.id, kind: .live, title: l.title, start: clock.time(at), place: l.space_name)) } }
        } else { b.events += known.filter { $0.id.hasPrefix("live-") } }
        if let o = await dues {
            for d in o { if let at = serverDate(d.deadline_at), clock.date(at) == today { b.events.append(DayEvent(id: "due-" + d.id, kind: .deadline, title: d.title, start: clock.time(at), place: d.space_name)) } }
        } else { b.events += known.filter { $0.id.hasPrefix("due-") } }
        // Its own id, so a reminder for it is not shown a second time.
        if let o = await bits { for x in o.due_today ?? [] { b.events.append(DayEvent(id: x.id, kind: .exam, title: x.name, start: x.time, place: x.course?.name)) } } else { b.events += known.filter { $0.kind == .exam } }
        for (name, came) in [("tasks", await late != nil), ("exams", await bits != nil), ("timetable", await own != nil), ("classes", await shared != nil), ("deadlines", await dues != nil), ("reminders", await bells != nil), ("live", await live != nil), ("accuracy", await score != nil)] where !came { b.missing.append(name) }
        return b
    }
    /// The id is made on the phone: asked again after a lost answer, the server gives back the same task.
    public func add(task t: StudyTask, token: String) async throws -> StudyTask {
        var b: [String: any Sendable] = ["id": t.id, "title": t.title]; b["estimate_minutes"] = t.minutes; b["due_date"] = t.dueDate; b["course_id"] = t.course?.id; b["topic_id"] = t.topic?.id; b["due_time"] = t.dueTime
        return try await read(Wrapped<StudyTask>.self, request("POST", "tasks", token: token, body: b)).data
    }
    /// The student's own subjects of study, not the courses of teachers.
    public func subjects(token: String) async throws -> [StudyTask.Course] { try await read(Wrapped<[StudyTask.Course]>.self, request("GET", "courses", token: token)).data }

    public enum Snooze: String, CaseIterable, Sendable { case ten = "10m", hour = "1h", tomorrow }
    public func done(reminder: String, token: String) async throws { _ = try await send(request("POST", "reminders/\(reminder)/done", token: token)) }
    public func snooze(reminder: String, _ s: Snooze, token: String) async throws -> Reminder { try await read(Wrapped<Reminder>.self, request("POST", "reminders/\(reminder)/snooze", token: token, body: ["for": s.rawValue])).data }
    /// Every reminder: due ones first, then coming, then done.
    public func reminders(token: String) async throws -> [Reminder] { try await read(Wrapped<[Reminder]>.self, request("GET", "reminders", token: token, query: ["status": "all"])).data }
    /// A new one without an id, or this one changed.
    public func save(_ d: ReminderDraft, token: String) async throws -> Reminder { try await read(Wrapped<Reminder>.self, request(d.id == nil ? "POST" : "PATCH", d.id.map { "reminders/\($0)" } ?? "reminders", token: token, body: d.body)).data }
    public func delete(reminder: String, token: String) async throws { _ = try await send(request("DELETE", "reminders/\(reminder)", token: token)) }
    public func again(reminder: String, token: String) async throws -> Reminder { try await read(Wrapped<Reminder>.self, request("PATCH", "reminders/\(reminder)", token: token, body: ["done": false])).data }
    /// Open tasks and exams with a date in the next ninety days, soonest first: what a reminder can ring before.
    public func comingThings(from: String, to: String, token: String) async throws -> [ComingThing] {
        struct Task: Decodable { let id: String, title: String, due_date: String?, done_at: String? }; struct Exam: Decodable { let id: String, name: String, date: String }
        async let tasks = read(Wrapped<[Task]>.self, request("GET", "tasks", token: token, query: ["from": from, "to": to])).data
        async let exams = read(Wrapped<[Exam]>.self, request("GET", "assessments", token: token, query: ["from": from])).data
        let a = try await exams.map { ComingThing(id: $0.id, kind: "assessment", title: $0.name, date: String($0.date.prefix(10))) }, b = try await tasks.compactMap { t in t.done_at == nil ? t.due_date.map { ComingThing(id: t.id, kind: "task", title: t.title, date: String($0.prefix(10))) } : nil }
        return (a + b).sorted { $0.date < $1.date }
    }
    public func remind(_ title: String, at: Date, token: String) async throws -> Reminder { try await read(Wrapped<Reminder>.self, request("POST", "reminders", token: token, body: ["title": title, "remind_at": at.formatted(.iso8601)])).data }

    public func notices(token: String) async throws -> [Notice] { try await read(Wrapped<[Notice]>.self, request("GET", "notices/recent", token: token)).data }
    public func notice(_ n: Notice, token: String) async throws -> Notice { try await read(Wrapped<Notice>.self, request("GET", "spaces/\(n.space)/notices/\(n.id)", token: token)).data }
    public func read(notice n: Notice, token: String) async throws { _ = try await send(request("POST", "spaces/\(n.space)/notices/\(n.id)/read", token: token)) }
    public func answer(notice n: Notice, token: String) async throws { _ = try await send(request("POST", "spaces/\(n.space)/notices/\(n.id)/acknowledge", token: token)) }
}

extension DayBook {
    /// A made-up day for a guest and for pictures: a class, four tasks, one thing left from yesterday, a reminder.
    public static func madeUp(language: String, isLaw: Bool = false, isEmpty: Bool = false, now: Date = .now, zone: TimeZone) -> DayBook {
        let l = ["en", "bn", "ar"].firstIndex(of: language) ?? 0, clock = DayClock(zone), today = clock.date(now)
        func w(_ t: String...) -> String { t[l] }
        func task(_ id: String, _ title: String, _ course: String, _ minutes: Int?, done: Bool = false, due: String? = nil) -> StudyTask { StudyTask(id: id, title: title, course: .init(id: "k-\(id)", name: course, colour: nil), minutes: minutes, dueDate: due ?? today, doneAt: done ? today : nil) }
        var b = DayBook(day: StudyDay(date: today, goal: .init(goal: 90, minutes: 45, focus: 30, reading: 15), streak: .init(current: 6, atRisk: false), exam: .init(name: w("Physics test", "পদার্থবিজ্ঞান পরীক্ষা", "اختبار الفيزياء"), daysLeft: 23), tasks: [
            task("s1", w("Motion and force", "গতি ও বল", "الحركة والقوة"), w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), 45, done: true),
            task("s2", w("Chemical bonding", "রাসায়নিক বন্ধন", "الروابط الكيميائية"), w("Chemistry", "রসায়ন", "الكيمياء"), 40),
            task("s3", w("Straight lines", "সরলরেখা", "الخطوط المستقيمة"), w("Maths", "গণিত", "الرياضيات"), 35),
            task("s4", w("Cell division", "কোষ বিভাজন", "انقسام الخلية"), w("Biology", "জীববিজ্ঞান", "الأحياء"), 30),
        ]))
        if isEmpty { b.day = StudyDay(date: today, goal: .init(goal: 90, minutes: 0), streak: .init(current: 0, atRisk: false), exam: nil, tasks: []); return b }
        if isLaw { // a student of something our seven lights have no name for
            b.day.exam = .init(name: w("Contract law exam", "চুক্তি আইন পরীক্ষা", "اختبار قانون العقود"), daysLeft: 12)
            b.day.tasks = [task("s1", w("Offer and acceptance", "প্রস্তাব ও গ্রহণ", "العرض والقبول"), w("Contract law", "চুক্তি আইন", "قانون العقود"), 45, done: true),
                           task("s2", w("Fundamental rights", "মৌলিক অধিকার", "الحقوق الأساسية"), w("Constitutional law", "সাংবিধানিক আইন", "القانون الدستوري"), 40),
                           task("s3", w("Negligence, two cases", "অবহেলা, দুটি মামলা", "الإهمال، قضيتان"), w("Law of torts", "টর্ট আইন", "قانون الأضرار"), 30)]
            return b
        }
        b.accuracy = 0.82
        b.overdue = [task("s0", w("Read two pages again", "দুই পৃষ্ঠা আবার পড়া", "أعد قراءة صفحتين"), w("Bangla", "বাংলা", "البنغالية"), nil, due: clock.before(today))]
        b.events = [DayEvent(id: "class-1", kind: .lecture, title: w("Physics class", "পদার্থবিজ্ঞান ক্লাস", "حصة الفيزياء"), start: "10:00", end: "11:00", place: w("Room 12", "কক্ষ ১২", "القاعة 12"))]
        if let at = clock.moment("20:30", on: today) { b.reminders = [Reminder(id: "r1", title: w("Pack the lab notebook", "ল্যাবের খাতা গুছিয়ে রাখা", "جهّز دفتر المختبر"), due: at)] }
        return b
    }
}
