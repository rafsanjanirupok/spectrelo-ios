import Foundation

/// Calendar days as the server writes them, "2026-12-29": counted without a clock, so no time zone can move them.
public enum PlanDate {
    static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }()
    /// The day at noon, Greenwich: to be written with a style in the same zone.
    public static func date(_ s: String) -> Date? {
        let n = s.prefix(10).split(separator: "-").compactMap { Int($0) }; guard n.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: 12))
    }
    public static func text(_ d: Date) -> String { let p = calendar.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!) }
    public static func adding(_ days: Int, to s: String) -> String { date(s).map { text($0.addingTimeInterval(Double(days) * 86400)) } ?? s }
    public static func days(from a: String, to b: String) -> Int { guard let a = date(a), let b = date(b) else { return 0 }; return Int((b.timeIntervalSince(a) / 86400).rounded()) }
    /// 1 is Monday, 7 is Sunday.
    public static func weekday(_ s: String) -> Int { date(s).map { (calendar.component(.weekday, from: $0) + 5) % 7 + 1 } ?? 1 }
    /// The seven days of the week this day is in; a week begins on the student's own first day.
    public static func week(of s: String, from start: Int) -> [String] { let first = adding(-((weekday(s) - start + 7) % 7), to: s); return (0..<7).map { adding($0, to: first) } }
}

// MARK: Reading what the server sends

/// One bad or new kind of thing is left out; the rest of the list stays.
struct PlanSome<T: Decodable>: Decodable { let value: T?; init(from d: any Decoder) throws { value = try? T(from: d) } }
struct PlanKey: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String; var intValue: Int? { nil }
    init(stringLiteral s: String) { stringValue = s }; init?(stringValue s: String) { stringValue = s }; init?(intValue: Int) { nil }
}
extension Decoder { func plan() throws -> KeyedDecodingContainer<PlanKey> { try container(keyedBy: PlanKey.self) } }
extension KeyedDecodingContainer where Key == PlanKey {
    func must<T: Decodable>(_ k: PlanKey) throws -> T { try decode(T.self, forKey: k) }
    func get<T: Decodable>(_ k: PlanKey) -> T? { (try? decodeIfPresent(T.self, forKey: k)) ?? nil }
    func list<T: Decodable>(_ k: PlanKey) -> [T] { let l: [PlanSome<T>]? = get(k); return l?.compactMap(\.value) ?? [] }
    /// An empty map arrives as an empty list.
    func map<T: Decodable>(_ k: PlanKey) -> [String: T] { let m: [String: PlanSome<T>]? = get(k); return m?.compactMapValues(\.value) ?? [:] }
}
/// The rows of an answer, without the ones that cannot be read.
public struct PlanRows<T: Decodable & Sendable>: Decodable, Sendable { public let rows: [T]; public init(from d: any Decoder) throws { rows = try d.singleValueContainer().decode([PlanSome<T>].self).compactMap(\.value) } }

/// Something to ask the server for. Its answer is kept on the phone, so the page opens without internet too.
public struct PlanAsk<T: Decodable & Sendable>: Sendable {
    let path: String, query: [String: String], isBare: Bool
    /// `isBare`: the answer has more beside its "data".
    public init(_ path: String, _ query: [String: String] = [:], isBare: Bool = false) { self.path = path; self.query = query; self.isBare = isBare }
    public var name: String { ([path] + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }).joined(separator: "&").map { $0.isLetter || $0.isNumber || "-=&.".contains($0) ? String($0) : "_" }.joined() }
    public func read(_ d: Data) throws -> T { do { return try isBare ? JSONDecoder().decode(T.self, from: d) : JSONDecoder().decode(Wrapped<T>.self, from: d).data } catch { throw APIError.unreadable(status: 200) } }
}
extension API {
    public func plan<T>(_ a: PlanAsk<T>, token: String) async throws -> Data { try await send(request("GET", a.path, token: token, query: a.query)) }
    /// Changes something, and gives back what the server says it is now.
    public func plan<T: Decodable & Sendable>(_ method: String, _ path: String, _ body: [String: any Sendable]? = nil, as t: T.Type, token: String) async throws -> T { try await read(Wrapped<T>.self, request(method, path, token: token, body: body)).data }
    public func plan(_ method: String, _ path: String, _ body: [String: any Sendable]? = nil, token: String) async throws { _ = try await send(request(method, path, token: token, body: body)) }
}
func orNull(_ v: (any Sendable)?) -> any Sendable { v ?? NSNull() }

/// A mark or a share as people write it: any digits, a point or a comma.
public enum PlanNumber {
    public static func read(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).map { $0.wholeNumberValue.map(String.init) ?? (",٫".contains($0) ? "." : String($0)) }.joined(), p = t.split(separator: ".", omittingEmptySubsequences: false)
        guard p.count <= 2, !p[0].isEmpty, t.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." }), p.count == 1 || (1...2).contains(p[1].count) else { return nil }
        return Double(t)
    }
    public static func text(_ d: Double?) -> String { d.map { $0 == $0.rounded() ? String(Int($0)) : String($0) } ?? "" }
}

// MARK: Tasks, exams and classes

public enum PlanPriority: String, Codable, CaseIterable, Sendable { case high, medium, low }

public struct PlanTask: Decodable, Identifiable, Hashable, Sendable {
    public struct Topic: Decodable, Hashable, Sendable { public let id: String, name: String, chapter_key: String? }
    /// The plan that made it, and the day that plan ends.
    public struct Plan: Decodable, Hashable, Sendable { public let id: String, exam_date: String }
    public var id: String, title: String, notes: String?, course: PlanCourse?, topic: Topic?, minutes: Int?, due: String?, time: String?, priority: PlanPriority, isDone: Bool, plan: Plan?
    /// A step of a ready plan: it opens a book, an exam or a class.
    public var stepKind: String?, isStep: Bool
    public init(id: String = UUID().uuidString.lowercased(), title: String = "", due: String? = nil) { self.id = id; self.title = title; self.due = due; priority = .medium; isDone = false; isStep = false }
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); title = try c.must("title"); notes = c.get("notes"); course = c.get("course"); topic = c.get("topic"); minutes = c.get("estimate_minutes")
        due = (c.get("due_date") as String?).map { String($0.prefix(10)) }; time = (c.get("due_time") as String?).map { String($0.prefix(5)) }
        priority = c.get("priority") ?? .medium; isDone = (c.get("done_at") as String?) != nil; plan = c.get("exam_plan")
        struct Step: Decodable { let kind: String? }; stepKind = (c.get("study_item") as Step?)?.kind; isStep = (c.get("study_item_id") as String?) != nil
    }
    /// Everything the form shows: an emptied field is told as empty.
    var body: [String: any Sendable] {
        ["title": title.trimmingCharacters(in: .whitespacesAndNewlines), "notes": orNull(notes?.isEmpty == true ? nil : notes), "course_id": orNull(course?.id), "topic_id": orNull(topic?.id), "estimate_minutes": orNull(minutes), "due_date": orNull(due), "due_time": orNull(due == nil ? nil : time), "priority": priority.rawValue]
    }
    /// For the timer: the same place in the light as on Today.
    public func session(other: String) -> Session { Session(id: id, subject: Subject(written: course?.name ?? other), minutes: minutes ?? 25, isDone: isDone, title: title, course: course?.name ?? other, courseID: course?.id, isGuess: minutes == nil) }
}

/// A subject of the student's own, not a teacher's course.
public struct PlanCourse: Decodable, Identifiable, Hashable, Sendable {
    public private(set) var term: String?
    public let id: String, name: String, topics: Int, questions: Int, isArchived: Bool
    public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); name = try c.must("name"); topics = c.get("topics_count") ?? 0; questions = c.get("questions_count") ?? 0; isArchived = (c.get("archived_at") as String?) != nil; term = c.get("term_id") }
    public init(id: String, name: String, topics: Int = 0, questions: Int = 0, isArchived: Bool = false) { self.id = id; self.name = name; self.topics = topics; self.questions = questions; self.isArchived = isArchived }
    public struct Whole: Decodable, Sendable { public let topics: [PlanTask.Topic]; public init(from d: any Decoder) throws { let all: [Row] = try d.plan().list("topics"); topics = all.filter { !$0.isUnit }.map(\.topic) }
        /// A unit is a heading over topics: nothing to plan or practise.
        private struct Row: Decodable { let topic: PlanTask.Topic, isUnit: Bool; init(from d: any Decoder) throws { topic = try PlanTask.Topic(from: d); isUnit = try d.plan().get("is_unit") ?? false } }
    }
}

/// An exam, a class test, homework: something with a day of its own.
public struct PlanExam: Decodable, Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case exam, quiz, assignment, practical, viva, other, project, essay, lab_report, presentation, thesis, homework, mock_test, admission_test, board_exam
        /// Sat on a day; the others are handed in by one.
        public var isSat: Bool { [.exam, .quiz, .practical, .viva, .mock_test, .admission_test, .board_exam].contains(self) }
        /// In the order the server gives for these studies. School and college have no thesis, unless this is one.
        public static func order(for e: Enrollment?, chosen: Kind? = nil) -> [Kind] {
            let first = (e?.profile.exams ?? []).compactMap(Kind.init), all = first.isEmpty ? order(for: e?.type) : first + allCases.filter { !first.contains($0) }
            return e?.levels?.flow == .year && chosen != .thesis ? all.filter { $0 != .thesis } : all
        }
        /// What stands first for this kind of student. Everything stays there for everyone.
        public static func order(for t: StudyType?) -> [Kind] {
            let first: [Kind] = switch t {
            case .school: [.quiz, .homework, .exam, .board_exam, .assignment, .project]
            case .college: [.quiz, .exam, .board_exam, .assignment, .practical, .lab_report]
            case .admission: [.mock_test, .admission_test, .quiz, .exam, .homework]
            case .professional: [.mock_test, .board_exam, .exam, .quiz]
            case .own: [.mock_test, .quiz, .exam, .project, .essay]
            default: [.exam, .quiz, .assignment, .lab_report, .presentation, .project]
            }
            return first + allCases.filter { !first.contains($0) }
        }
    }
    public var id: String, name: String, type: String, date: String, time: String?, course: PlanCourse?, courseID: String?, weight: Double?, topics: [String], mark: Double?, full: Double?, markNote: String?
    /// A kind this app does not know yet keeps its own word when it is saved.
    public var kind: Kind { get { Kind(rawValue: type) ?? .other } set { type = newValue.rawValue } }
    public init(name: String = "", kind: Kind = .exam, date: String) { id = ""; self.name = name; type = kind.rawValue; self.date = date; topics = [] }
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); name = try c.must("name"); type = c.get("type") ?? "other"; date = String((try c.must("date") as String).prefix(10)); time = (c.get("time") as String?).map { String($0.prefix(5)) }
        course = c.get("course"); courseID = c.get("course_id") ?? course?.id; weight = c.get("weight"); topics = c.list("topic_ids"); mark = c.get("grade_value"); full = c.get("grade_max"); markNote = c.get("grade_note")
    }
    var body: [String: any Sendable] {
        ["name": name.trimmingCharacters(in: .whitespacesAndNewlines), "type": type, "date": date, "time": orNull(time), "course_id": orNull(courseID), "weight": orNull(weight), "topic_ids": orNull(topics.isEmpty ? nil : topics), "grade_value": orNull(mark), "grade_max": orNull(full), "grade_note": orNull(markNote?.isEmpty == true ? nil : markNote)]
    }
    /// How many minutes before it to remind, as the website offers. One that is over already is left out.
    public func rungs(for t: StudyType?, now: Date, zone: TimeZone) -> [Int] {
        guard let at = DayClock(zone).moment(time ?? "09:00", on: date) else { return [] }
        let clock = (time ?? "09:00").split(separator: ":").compactMap { Int($0) }
        let all = switch kind {
        case .admission_test, .board_exam: [43200, 10080, 1440]
        case .homework: [300 + (clock.count == 2 ? clock[0] * 60 + clock[1] : 540)] // seven in the evening before
        default: t == .admission || t == .professional ? [43200, 10080, 1440] : [10080, 1440, 120]
        }
        return all.filter { at.addingTimeInterval(Double(-$0) * 60) > now }
    }
}

/// A class of the student's own timetable. Seen here, changed in the timetable.
public struct PlanClass: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, title: String, place: String?, date: String, start: String?, end: String?, isOff: Bool
    /// The subject it was filed under.
    public let courseID: String?
    public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("key"); courseID = c.get("course_id") ?? (c.get("course") as PlanCourse?)?.id; title = try c.must("title"); place = c.get("location"); date = try c.must("viewer_date"); start = (c.get("viewer_start") as String?).map { String($0.prefix(5)) }; end = (c.get("viewer_end") as String?).map { String($0.prefix(5)) }; isOff = c.get("cancelled") ?? false }
    public struct Table: Decodable, Sendable { public let all: [PlanClass]; public init(from d: any Decoder) throws { all = try d.plan().list("occurrences") } }
}

/// From a class group: an hour of its routine, or the deadline of a notice. It stands in the plan and is changed only in the class.
public struct SharedItem: Identifiable, Hashable, Sendable {
    public let id: String, space: String, home: String, title: String, date: String, start: String?, end: String?, room: String?
    /// Nil: an hour. Otherwise the notice whose deadline this is.
    public let notice: String?
    public let isOff: Bool, isCourse: Bool

    public struct Space: Decodable, Sendable {
        let id: String, name: String, isCourse: Bool
        /// A paid course someone waits for answers nothing yet.
        public let isOpen: Bool
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); name = c.get("name") ?? ""; isCourse = c.get("type") == "course"; isOpen = (c.get("has_access") as Bool?) != false }
        public func hours(from: String, to: String) -> PlanAsk<Hours> { .init("spaces/\(id)/routine", ["from": from, "to": to]) }
        public func items(_ h: Hours) -> [SharedItem] {
            h.all.map { SharedItem(id: "\(id):\($0.id)", space: id, home: name, title: $0.title, date: $0.day, start: $0.starts, end: $0.ends, room: $0.room, notice: nil, isOff: $0.isOff, isCourse: isCourse) }
        }
    }
    public struct Hours: Decodable, Sendable { let all: [ClassHour]; public init(from d: any Decoder) throws { all = try d.plan().list("occurrences") } }
    public struct Due: Decodable, Sendable {
        let id: String, space: String, home: String, title: String, at: Date
        public init(from d: any Decoder) throws {
            let c = try d.plan()
            id = try c.must("id"); space = try c.must("space_id"); home = c.get("space_name") ?? ""; title = try c.must("title")
            guard let t = (c.get("deadline_at") as String?).flatMap(serverDate) else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "")) }
            at = t
        }
        /// On the student's own day, by their own clock.
        public func item(_ clock: DayClock, isCourse: Bool) -> SharedItem { SharedItem(id: "due:\(id)", space: space, home: home, title: title, date: clock.date(at), start: clock.time(at), end: nil, room: nil, notice: id, isOff: false, isCourse: isCourse) }
        public static func items(_ all: [Due], spaces: [Space], clock: DayClock) -> [SharedItem] { let courses = Set(spaces.filter(\.isCourse).map(\.id)); return all.map { $0.item(clock, isCourse: courses.contains($0.space)) } }
    }
}

/// A week of the plan.
public struct PlanWeek: Equatable, Sendable {
    public var tasks: [PlanTask], exams: [PlanExam], classes: [PlanClass], shared: [SharedItem]
    public init(tasks: [PlanTask] = [], exams: [PlanExam] = [], classes: [PlanClass] = [], shared: [SharedItem] = []) { self.tasks = tasks; self.exams = exams; self.classes = classes; self.shared = shared }
    public enum Row: Identifiable, Equatable, Sendable {
        case exam(PlanExam), lesson(PlanClass), shared(SharedItem), task(PlanTask)
        public var id: String { switch self { case .exam(let e): "exam-" + e.id; case .lesson(let c): "class-" + c.id; case .shared(let s): "shared-" + s.id; case .task(let t): "task-" + t.id } }
        var time: String { let t: String? = switch self { case .exam(let e): e.time; case .lesson(let c): c.start; case .shared(let s): s.start; case .task(let t): t.time }; return t ?? "99" }
    }
    /// A day by the clock; what has no time stands last.
    public func rows(on day: String) -> [Row] {
        let all = exams.filter { $0.date == day }.map(Row.exam) + classes.filter { $0.date == day }.map(Row.lesson) + shared.filter { $0.date == day }.map(Row.shared) + tasks.filter { $0.due == day }.map(Row.task)
        return all.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
    }
    public func isOpen(on day: String) -> Bool { exams.contains { $0.date == day } || tasks.contains { $0.due == day && !$0.isDone } }
    public var undated: [PlanTask] { tasks.filter { $0.due == nil && !$0.isDone } }
    public mutating func put(_ t: PlanTask) { tasks.removeAll { $0.id == t.id }; tasks.append(t) }
    public mutating func put(_ e: PlanExam) { exams.removeAll { $0.id == e.id }; exams.append(e) }
}

extension API {
    public static func planTasks(from: String, to: String) -> PlanAsk<PlanRows<PlanTask>> { .init("tasks", ["from": from, "to": to, "status": "all"]) }
    public static func planExams(from: String, to: String? = nil) -> PlanAsk<PlanRows<PlanExam>> { var q = ["from": from]; q["to"] = to; return .init("assessments", q) }
    public static func planClasses(from: String, to: String) -> PlanAsk<PlanClass.Table> { .init("timetable", ["from": from, "to": to]) }
    public static let planSpaces = PlanAsk<PlanRows<SharedItem.Space>>("spaces")
    /// The server sends those of the next two weeks.
    public static let planDues = PlanAsk<PlanRows<SharedItem.Due>>("notices/deadlines")
    public static let planCourses = PlanAsk<PlanRows<PlanCourse>>("courses")
    public static let allPlanCourses = PlanAsk<PlanRows<PlanCourse>>("courses", ["include_archived": "1"])
    public static func planTopics(of course: String) -> PlanAsk<PlanCourse.Whole> { .init("courses/\(course)") }

    /// The id is made on the phone: asked again after a lost answer, the server gives back the same task.
    public func add(_ t: PlanTask, token: String) async throws -> PlanTask { var b = t.body; b["id"] = t.id; return try await plan("POST", "tasks", b, as: PlanTask.self, token: token) }
    public func change(_ t: PlanTask, token: String) async throws -> PlanTask { try await plan("PATCH", "tasks/\(t.id)", t.body, as: PlanTask.self, token: token) }
    /// `time`: given when a task goes back to where it was; without it the server keeps the hour, and no day has none.
    public func move(task id: String, to day: String?, time: String? = nil, token: String) async throws -> PlanTask {
        var b: [String: any Sendable] = ["due_date": orNull(day)]
        if day == nil { b["due_time"] = NSNull() } else if let time { b["due_time"] = String(time.prefix(5)) }
        return try await plan("PATCH", "tasks/\(id)", b, as: PlanTask.self, token: token)
    }
    public func add(_ e: PlanExam, token: String) async throws -> PlanExam { try await plan("POST", "assessments", e.body, as: PlanExam.self, token: token) }
    public func change(_ e: PlanExam, token: String) async throws -> PlanExam { try await plan("PATCH", "assessments/\(e.id)", e.body, as: PlanExam.self, token: token) }
    public func remind(of e: PlanExam, minutes: Int, token: String) async throws { try await plan("POST", "reminders", ["title": e.name, "related_type": "assessment", "related_id": e.id, "relative_minutes": minutes], token: token) }
}
