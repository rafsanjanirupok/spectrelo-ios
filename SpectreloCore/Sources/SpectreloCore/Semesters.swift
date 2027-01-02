import Foundation

/// What the server puts in front for this student's level. It only orders: nothing is refused, everything stays reachable.
public struct Levels: Decodable, Equatable, Sendable {
    public enum Flow: String, Sendable { case year, semester, plain }
    /// nil: everything is in front.
    public let front: [String]?
    public let behind: [String]
    public let flow: Flow
    private enum Key: String, CodingKey { case front, behind, flow }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        front = c.soft(.front); behind = c.soft(.behind) ?? []; flow = c.softWords(.flow).flatMap(Flow.init) ?? .semester
    }
}

/// How a student calls the time their subjects belong to.
public enum TermWords: Sendable, Equatable { case semester, year, block, plain }

/// A year, a semester or a block that holds subjects together.
public struct StudyTerm: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let starts: String?
    public let ends: String?
    /// Its own total, when the student typed one.
    public let gpa: Double?
    public let credits: Double?
    /// The day it was finished.
    public let finished: String?
    public let isCurrent: Bool
    public var isFinished: Bool { finished != nil }
    private enum Key: String, CodingKey { case id, name, starts_on, ends_on, gpa, credits, archived_at, is_current }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        starts = c.softWords(.starts_on).map { String($0.prefix(10)) }; ends = c.softWords(.ends_on).map { String($0.prefix(10)) }
        gpa = c.soft(.gpa); credits = c.soft(.credits)
        finished = c.softWords(.archived_at).map { String($0.prefix(10)) }; isCurrent = c.soft(.is_current) ?? false
    }
    /// "Semester 1" gives "Semester 2", in the digits it was written in; a name without a number gives nothing.
    public static func next(after name: String?) -> String {
        guard let name, let last = name.lastIndex(where: \.isWholeNumber) else { return "" }
        var first = last
        while first > name.startIndex, name[name.index(before: first)].isWholeNumber { first = name.index(before: first) }
        let digits = name[first...last], n = digits.compactMap(\.wholeNumberValue).reduce(0) { ($0 &* 10) &+ $1 } + 1
        let zero = digits.first!.unicodeScalars.first!.value - UInt32(digits.first!.wholeNumberValue!)
        let new = String(n).map { String(UnicodeScalar(zero + UInt32($0.wholeNumberValue!))!) }.joined()
        return name.replacingCharacters(in: first...last, with: new)
    }
}
extension Array where Element == StudyTerm {
    public var current: StudyTerm? { first(where: \.isCurrent) }
    /// The finished ones, and an open one that is not the current one and has no subject left in use: it would be nowhere else.
    public func past(using subjects: [OwnSubject]) -> [StudyTerm] { let used = Set(subjects.compactMap(\.term)); return filter { $0.isFinished || (!$0.isCurrent && !used.contains($0.id)) } }
    /// Those a page of subjects has headings for.
    public func open(using subjects: [OwnSubject]) -> [StudyTerm] { let gone = Set(past(using: subjects).map(\.id)); return filter { !gone.contains($0.id) } }
}

/// A semester being started, changed or added from before.
public struct TermDraft: Sendable, Equatable, Identifiable {
    public var id: String { switch kind { case .start: "start"; case .edit(let t): t; case .past: "past" } }
    public enum Kind: Sendable, Equatable { case start, edit(String), past(scale: Int, needsCredits: Bool) }
    public var kind: Kind
    public var name = ""
    public var starts: String?
    public var ends: String?
    public var gpa = ""
    public var credits = ""
    /// The subjects without a semester go into it.
    public var takesLoose = false
    public init(_ kind: Kind, name: String = "") { self.kind = kind; self.name = name }
    public init(_ t: StudyTerm) { kind = .edit(t.id); name = t.name; starts = t.starts; ends = t.ends }
    public var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if let starts, let ends, ends < starts { return false }
        guard case .past(let scale, let needs) = kind else { return true }
        guard let g = TypedNumber(gpa).value, g <= Double(scale) else { return false }
        return !needs || TypedNumber(credits).value.map { $0 > 0 && $0 <= 1000 } == true
    }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = ["name": String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)), "starts_on": starts.orNull, "ends_on": ends.orNull]
        if case .past(let scale, let needs) = kind { b["finished"] = true; b["scale"] = scale; b["gpa"] = TypedNumber(gpa).value.orNull; if needs { b["credits"] = TypedNumber(credits).value.orNull } }
        if takesLoose { b["take_loose"] = true }
        return b
    }
}

/// The page that finishes a semester, and later corrects its grades: every subject's credits and grade, or the whole at once.
public struct TermFinish: Sendable, Equatable {
    public struct Typed: Sendable, Equatable {
        public var credits: String?
        public var grade: String?
        public var labCredits: String?
        public var labGrade: String?
        public var isOut: Bool?
        public init() {}
        var isEmpty: Bool { self == Typed() }
    }
    public let term: StudyTerm
    public let book: GradeBook
    public var byTotal: Bool
    public var gpa: String
    public var credits: String
    /// Only what was typed is kept and sent: the rest may have changed on another device.
    public var typed: [String: Typed] = [:]
    public init(_ term: StudyTerm, _ book: GradeBook) {
        self.term = term; self.book = book
        byTotal = term.gpa != nil || book.all.allSatisfy { $0.term != term.id }
        gpa = TypedNumber.text(term.gpa); credits = TypedNumber.text(term.credits)
    }
    public var courses: [GradeBook.Course] { book.all.filter { $0.term == term.id } }
    public var bySubject: Bool { book.bySubject != nil }
    public func isOut(_ c: GradeBook.Course) -> Bool { typed[c.id]?.isOut ?? c.isOut }

    private func number(_ t: String?, _ known: Double?, most: Double) -> TypedNumber { guard let t else { return known.map { .number($0) } ?? .none }; return Self.fit(TypedNumber(t), most) }
    private func grade(_ t: String?, _ known: Double?) -> TypedNumber { guard let t else { return known.map { .number($0) } ?? .none }; return book.read(grade: t) }
    private static func fit(_ n: TypedNumber, _ most: Double) -> TypedNumber { if case .number(let v) = n, v > most { .wrong } else { n } }

    private var parts: [(credits: Double, grade: Double)] {
        courses.filter { !isOut($0) }.flatMap { c -> [(Double?, Double?)] in
            let t = typed[c.id] ?? Typed(), whole = (bySubject ? 1 : number(t.credits, c.credits, most: 100).value, grade(t.grade, c.grade).value)
            return c.hasLab && !bySubject ? [whole, (number(t.labCredits, c.labCredits, most: 100).value, grade(t.labGrade, c.labGrade).value)] : [whole]
        }
        .compactMap { c, g in c.flatMap { c in g.map { (c, $0) } } }.filter { $0.credits > 0 }
    }
    /// What the subjects come to as they stand on the page: the average, its credits, and how many of them there are.
    public var result: (gpa: Double, credits: Double, count: Int)? {
        let p = parts, n = p.reduce(0) { $0 + $1.credits }; guard n > 0 else { return nil }
        return ((p.reduce(0) { $0 + $1.credits * $1.grade } / n * 100).rounded() / 100, (n * 100).rounded() / 100, p.count)
    }
    /// The GPA was written and its credits were not, or the other way round.
    public var isHalf: Bool { !bySubject && (TypedNumber(gpa) == .none) != ((TypedNumber(credits).value ?? 0) == 0) }
    public var isWrong: Bool {
        if byTotal { return Self.fit(TypedNumber(gpa), Double(book.scale)) == .wrong || Self.fit(TypedNumber(credits), 1000) == .wrong || isHalf }
        return typed.values.contains { t in [t.credits, t.labCredits].contains { number($0, nil, most: 100) == .wrong } || [t.grade, t.labGrade].contains { grade($0, nil) == .wrong } }
    }
    var body: [String: any Sendable] {
        if byTotal { var b: [String: any Sendable] = ["scale": book.scale, "gpa": TypedNumber(gpa).value.orNull]; if !bySubject { b["credits"] = (TypedNumber(credits).value ?? 0) > 0 ? TypedNumber(credits).value.orNull : NSNull() }; return b }
        let rows: [[String: any Sendable]] = courses.compactMap { c in
            guard let t = typed[c.id], !t.isEmpty else { return nil }
            var r: [String: any Sendable] = ["id": c.id]
            if let v = t.credits { r["credits"] = TypedNumber(v).value.orNull }
            if let v = t.grade { r["final_grade"] = book.read(grade: v).value.orNull }
            if let v = t.labCredits { r["lab_credits"] = TypedNumber(v).value.orNull }
            if let v = t.labGrade { r["lab_grade"] = book.read(grade: v).value.orNull }
            if let v = t.isOut { r["gpa_excluded"] = v }
            return r
        }
        return ["scale": book.scale, "gpa": NSNull(), "credits": NSNull(), "courses": rows]
    }
}

/// Credits and final grade of one subject, on the marks page. Only what was typed is sent.
public struct FinalGrade: Sendable, Equatable {
    public let course: GradeBook.Course
    public var typed = TermFinish.Typed()
    public init(_ c: GradeBook.Course) { course = c }
    public var isChanged: Bool { !typed.isEmpty }
    public func isWrong(in b: GradeBook) -> Bool {
        [typed.credits, typed.labCredits].compactMap { $0 }.contains { t in switch TypedNumber(t) { case .none: false; case .wrong: true; case .number(let n): n > 100 } } || [typed.grade, typed.labGrade].compactMap { $0 }.contains { b.read(grade: $0) == .wrong }
    }
    func body(in b: GradeBook) -> [String: any Sendable] {
        var r: [String: any Sendable] = [:]
        if let v = typed.credits { r["credits"] = TypedNumber(v).value.orNull }
        if let v = typed.grade { r["final_grade"] = b.read(grade: v).value.orNull; r["scale"] = b.scale }
        if let v = typed.labCredits { r["lab_credits"] = TypedNumber(v).value.orNull }
        if let v = typed.labGrade { r["lab_grade"] = b.read(grade: v).value.orNull; r["scale"] = b.scale }
        if let v = typed.isOut { r["gpa_excluded"] = v }
        return r
    }
}

// MARK: What was studied on which day

public struct StudiedDay: Decodable, Identifiable, Equatable, Sendable {
    public struct Chapter: Decodable, Identifiable, Equatable, Sendable { public let id: String, name: String, answers: Int }
    public struct Part: Decodable, Equatable, Sendable, Identifiable {
        public struct Course: Decodable, Equatable, Sendable { public let id: String, name: String, term_id: String? }
        public let course: Course?
        public let minutes: Int
        public let answers: Int
        /// Only chapters with answers: reading and focus time know no chapter, and nothing is guessed.
        public let topics: [Chapter]
        public var id: String { course?.id ?? "none" }
        private enum Key: String, CodingKey { case course, minutes, answers, topics }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); course = c.soft(.course); minutes = c.soft(.minutes) ?? 0; answers = c.soft(.answers) ?? 0; topics = c.softList(.topics) }
    }
    public let date: String
    public private(set) var minutes: Int
    public private(set) var answers: Int
    public private(set) var parts: [Part]
    public var id: String { date }
    private enum Key: String, CodingKey { case date, minutes, answers, courses }
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); date = String(try c.decode(String.self, forKey: .date).prefix(10)); minutes = c.soft(.minutes) ?? 0; answers = c.soft(.answers) ?? 0; parts = c.softList(.courses) }
    /// The same day with only the subjects asked for; nil when none of them was studied.
    public func only(_ keep: (String) -> Bool) -> StudiedDay? {
        var d = self; d.parts = parts.filter { $0.course.map { keep($0.id) } ?? false }; guard !d.parts.isEmpty else { return nil }
        d.minutes = d.parts.reduce(0) { $0 + $1.minutes }; d.answers = d.parts.reduce(0) { $0 + $1.answers }; return d
    }
    /// 0 to 3: darker for more minutes, as on the study map.
    public var depth: Int { minutes >= 90 ? 3 : minutes >= 30 ? 2 : minutes > 0 || answers > 0 ? 1 : 0 }
}
/// A month as rows of whole weeks.
public enum MonthGrid {
    /// "2027-01" and the first day of the week (1 is Monday): whole weeks, at most 42 days.
    public static func days(of month: String, weekStart: Int) -> [String] {
        let first = PlanDate.week(of: month + "-01", from: weekStart)[0]
        var all: [String] = []
        for w in 0..<6 { let week = (0..<7).map { PlanDate.adding(w * 7 + $0, to: first) }; if w > 0, !week[0].hasPrefix(month) { break }; all += week }
        return all
    }
    public static func adding(_ n: Int, to month: String) -> String {
        let p = month.split(separator: "-").compactMap { Int($0) }; guard p.count == 2 else { return month }
        let m = p[0] * 12 + p[1] - 1 + n; return String(format: "%04d-%02d", m / 12, m % 12 + 1)
    }
    /// The month to open for a semester: a finished one on its last, one whose dates the shown month lies outside of on its own.
    public static func month(for t: StudyTerm?, shown: String) -> String {
        guard let t else { return shown }
        if let f = t.finished { return String((t.ends ?? f).prefix(7)) }
        if let e = t.ends, shown > e.prefix(7) { return String(e.prefix(7)) }
        if let s = t.starts, shown < s.prefix(7) { return String((t.ends ?? s).prefix(7)) }
        return shown
    }
}

extension API {
    public static func studiedDays(from: String, to: String) -> PlanAsk<PlanRows<StudiedDay>> { .init("study-days", ["from": from, "to": to]) }
    /// All of them, finished ones too, the current one first.
    public func terms(token: String) async throws -> [StudyTerm] { try await many(request("GET", "terms", token: token, query: ["include_archived": "1"])) }
    public func save(_ d: TermDraft, token: String) async throws -> StudyTerm {
        if case .edit(let id) = d.kind { return try await one(request("PATCH", "terms/\(id)", token: token, body: d.body)) }
        return try await one(request("POST", "terms", token: token, body: d.body))
    }
    public func makeCurrent(term id: String, token: String) async throws { _ = try await send(request("PATCH", "terms/\(id)", token: token, body: ["current": true])) }
    public func finish(_ f: TermFinish, token: String) async throws { _ = try await send(request("POST", "terms/\(f.term.id)/finish", token: token, body: f.body)) }
    public func reopen(term id: String, token: String) async throws { _ = try await send(request("POST", "terms/\(id)/reopen", token: token)) }
    public func delete(term id: String, token: String) async throws { _ = try await send(request("DELETE", "terms/\(id)", token: token)) }

    private func put(grades part: String, _ body: [String: any Sendable], _ token: String) async throws -> GradeBook { try await read(Wrapped<GradeBook>.self, request("PUT", "grades/\(part)", token: token, body: body)).data }
    /// nil clears.
    public func setTarget(_ gpa: Double?, degree: Double?, scale: Int, token: String) async throws -> GradeBook { try await put(grades: "target", ["target_gpa": gpa.orNull, "degree_credits": degree.orNull, "scale": scale], token) }
    public func setLetters(_ l: [GradeBook.Letter], scale: Int, token: String) async throws -> GradeBook { try await put(grades: "letters", ["letters": l.map { ["letter": $0.letter, "points": $0.points] as [String: any Sendable] }, "scale": scale], token) }
    /// The one question about subjects put away before such ones counted. Either answer ends it.
    public func count(archived yes: Bool, token: String) async throws -> GradeBook { try await put(grades: "archived", ["count": yes], token) }
    public func save(_ f: FinalGrade, in b: GradeBook, token: String) async throws { _ = try await send(request("PATCH", "courses/\(f.course.id)", token: token, body: f.body(in: b))) }
}
