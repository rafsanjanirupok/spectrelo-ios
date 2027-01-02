import Foundation

/// A subject the student made for themselves.
public struct OwnSubject: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, name: String, code: String?, colour: String?, credits: Double?, grade: Double?, chapters: Int, notes: Int, doubts: Int, questions: Int, term: String?
    /// A lab part, with experiments of its own.
    public let hasLab: Bool
    public let isAway: Bool
    private enum Key: String, CodingKey { case id, name, code, colour, credits, final_grade, topics_count, notes_count, open_doubts_count, questions_count, term_id, has_lab, archived_at }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name); code = c.softWords(.code); colour = c.softWords(.colour); credits = c.soft(.credits); grade = c.soft(.final_grade)
        chapters = c.soft(.topics_count) ?? 0; notes = c.soft(.notes_count) ?? 0; doubts = c.soft(.open_doubts_count) ?? 0; questions = c.soft(.questions_count) ?? 0; term = c.softWords(.term_id); hasLab = c.soft(.has_lab) ?? false; isAway = c.softWords(.archived_at) != nil
    }
}
public struct SubjectChapter: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, name: String
    /// How often it was asked in past papers the student tagged, and how often it was read through.
    public let asked: Int, rounds: Int, roundOn: String?, covered: Covered?, coveredOn: String?
    /// A unit is a heading over chapters: never counted, practised, planned or marked. `unit`: the one this chapter stands under.
    public let isUnit: Bool, unit: String?
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name); asked = c.soft(.asked_count) ?? 0; rounds = c.soft(.study_rounds) ?? 0; roundOn = c.softWords(.study_round_on); covered = c.softWords(.coverage).flatMap(Covered.init); coveredOn = c.softWords(.coverage_on); isUnit = c.soft(.is_unit) ?? false; unit = c.softWords(.parent_topic_id) }
    private enum Key: String, CodingKey { case id, name, asked_count, study_rounds, study_round_on, coverage, coverage_on, is_unit, parent_topic_id }
}
public struct SubjectNote: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, course: String?, chapter: SubjectChapter?, title: String?, body: String, quote: String?, page: Int?, changed: Date?
    private enum Key: String, CodingKey { case id, course_id, topic, title, body, quote, page, updated_at }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); course = c.softWords(.course_id); chapter = c.soft(.topic); title = c.softWords(.title); body = c.soft(.body) ?? ""; quote = c.softWords(.quote); page = c.soft(.page); changed = c.softWords(.updated_at).flatMap(serverDate)
    }
    /// Its first line stands for a title it does not have.
    public var name: String { title ?? body.split(whereSeparator: \.isNewline).first.map { String(NoteForm.plain(String($0)).prefix(80)) } ?? "" }
}
public struct SubjectDoubt: Decodable, Identifiable, Hashable, Sendable {
    public enum Priority: String, CaseIterable, Codable, Sendable { case high, medium, low }
    public let id: String, course: String?, chapter: SubjectChapter?, question: String, thoughts: String?, sureness: Int?, priority: Priority, next: String?, person: String?, answer: String?, isSolved: Bool, isBack: Bool
    /// The student's own questions it is about, by id.
    public let questions: [String]
    private struct Linked: Decodable { let id: String }
    private enum Key: String, CodingKey { case id, course_id, topic, question_text, my_explanation, confidence, priority, next_action, person_to_ask, resolution, status, questions }
    /// Right after it was made the answer has no importance and no state yet: those are "medium" and "open".
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); question = try c.decode(String.self, forKey: .question_text); course = c.softWords(.course_id); chapter = c.soft(.topic); thoughts = c.softWords(.my_explanation); sureness = c.soft(.confidence)
        questions = (c.softList(.questions) as [Linked]).map(\.id)
        priority = c.soft(.priority) ?? .medium; next = c.softWords(.next_action); person = c.softWords(.person_to_ask); answer = c.softWords(.resolution); isSolved = c.softWords(.status) == "resolved"; isBack = c.softWords(.status) == "reopened"
    }
}
/// An exam, a quiz or work that was handed in, with its mark once there is one.
public struct SubjectMark: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, course: String?, name: String, type: String, date: String, weight: Double?, got: Double?, of: Double?, note: String?
    private enum Key: String, CodingKey { case id, course_id, name, type, date, weight, grade_value, grade_max, grade_note }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name); date = try c.decode(String.self, forKey: .date); course = c.softWords(.course_id); type = c.softWords(.type) ?? "other"
        weight = c.soft(.weight); got = c.soft(.grade_value); of = c.soft(.grade_max); note = c.softWords(.grade_note)
    }
    public var share: Double? { if let got, let of, of > 0 { got / of } else { nil } }
}

public struct GradeBook: Decodable, Equatable, Sendable {
    public struct Marked: Decodable, Equatable, Sendable {
        /// `points`: of a hundred, what the marked work has brought in so far; `weight`: how much of the subject is marked.
        public let count: Int, counted: Int, percent: Double?, weight: Double?, points: Double?
        private enum Key: String, CodingKey { case count, counted, percent, weight, points }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); count = c.soft(.count) ?? 0; counted = c.soft(.counted) ?? 0; percent = c.soft(.percent); weight = c.soft(.weight); points = c.soft(.points) }
    }
    public struct Course: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, name: String, credits: Double?, grade: Double?, marked: Marked?
        /// "Do not count", as for a subject taken again.
        public let isOut: Bool
        public let isAway: Bool
        public let term: String?
        /// A lab with its own credits and grade.
        public let hasLab: Bool
        public let labCredits: Double?
        public let labGrade: Double?
        public let labMarked: Marked?
        private struct Ref: Decodable { let id: String }
        private enum Key: String, CodingKey { case id, name, credits, final_grade, marked, gpa_excluded, archived, term, has_lab, lab_credits, lab_grade, lab_marked }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name); credits = c.soft(.credits); grade = c.soft(.final_grade); marked = c.soft(.marked)
            isOut = c.soft(.gpa_excluded) ?? false; isAway = c.soft(.archived) ?? false; term = c.soft(.term, Ref.self)?.id
            hasLab = c.soft(.has_lab) ?? false; labCredits = c.soft(.lab_credits); labGrade = c.soft(.lab_grade); labMarked = c.soft(.lab_marked)
        }
    }
    public struct Term: Decodable, Identifiable, Equatable, Sendable {
        /// nil: the subjects without a semester.
        public let term: String?, name: String?, gpa: Double?, credits: Double?
        public let isFinished: Bool
        public var id: String { term ?? "none" }
        private enum Key: String, CodingKey { case id, name, gpa, credits, finished }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); term = c.softWords(.id); name = c.softWords(.name); gpa = c.soft(.gpa); credits = c.soft(.credits); isFinished = c.soft(.finished) ?? false }
    }
    /// School and college: every subject counts the same, and each year stands for itself.
    public struct BySubject: Decodable, Equatable, Sendable {
        public struct Year: Decodable, Identifiable, Equatable, Sendable {
            public let term: String?, name: String?, gpa: Double?, subjects: Int?
            public var id: String { term ?? "none" }
            private enum Key: String, CodingKey { case id, name, gpa, subjects }
            public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); term = c.softWords(.id); name = c.softWords(.name); gpa = c.soft(.gpa); subjects = c.soft(.subjects) }
        }
        public let gpa: Double?, subjects: Int, years: [Year]
        private enum Key: String, CodingKey { case gpa, subjects, years }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); gpa = c.soft(.gpa); subjects = c.soft(.subjects) ?? 0; years = c.softList(.years) }
    }
    public struct Letter: Codable, Equatable, Sendable { public var letter: String, points: Double; public init(letter: String, points: Double) { self.letter = letter; self.points = points } }
    private struct Target: Decodable { let gpa: Double?, degree_credits: Double? }

    public static let scales = [4, 5, 10, 100]
    public let scale: Int, gpa: Double?, credits: Double
    /// Grade times credits, exact. Every sum goes by this, never by the rounded GPA.
    public let points: Double
    public let terms: [Term], courses: [Course], archived: [Course]
    public let target: Double?
    public let degree: Double?
    public let letters: [Letter]
    public let bySubject: BySubject?
    /// Subjects put away before such ones counted: left out until the student says.
    public let keptOut: Int
    public var all: [Course] { courses + archived }
    public var isEmpty: Bool { all.isEmpty && terms.isEmpty && bySubject?.years.isEmpty != false }
    private enum Key: String, CodingKey { case scale, gpa, credits, points, terms, courses, archived_courses, target, letters, by_subject, kept_out }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self); scale = try c.decode(Int.self, forKey: .scale); gpa = c.soft(.gpa); credits = c.soft(.credits) ?? 0; points = c.soft(.points) ?? (gpa ?? 0) * credits
        terms = c.softList(.terms); courses = c.softList(.courses); archived = c.softList(.archived_courses)
        let t = c.soft(.target, Target.self); target = t?.gpa; degree = t?.degree_credits
        letters = c.softList(.letters); bySubject = c.soft(.by_subject); keptOut = c.soft(.kept_out) ?? 0
    }
    /// A final grade as typed: a letter from the student's own table, or a number that fits the scale.
    public func read(grade text: String) -> TypedNumber {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let l = letters.first(where: { $0.letter.lowercased() == t }) { return .number(l.points) }
        let n = TypedNumber(text); if case .number(let v) = n, v > Double(scale) { return .wrong }; return n
    }

    /// What the next credits, or all that are left, have to bring for the target.
    public enum Aim: Equatable, Sendable { case reached, average(Double), out(best: Double) }
    public func aim(over n: Double) -> Aim? {
        guard let target, n > 0 else { return nil }
        let need = ((target * (credits + n) - points) / n * 100 - 1e-6).rounded(.up) / 100 // a hundredth more, never too few
        if need <= 0 { return .reached }
        return need <= Double(scale) ? .average(need) : .out(best: ((points + Double(scale) * n) / (credits + n) * 100 + 1e-6).rounded(.down) / 100)
    }
    /// Credits still to take in the whole degree; nil when it is not known how many it has.
    public var left: Double? { degree.map { (($0 - credits) * 100).rounded() / 100 } }
    /// What the next credits start as: what is being taken now, else as many as last time, never more than are left.
    public var ahead: Double? {
        var n = courses.filter { !$0.isOut }.reduce(0.0) { $0 + ($1.grade == nil ? $1.credits ?? 0 : 0) + ($1.hasLab && $1.labGrade == nil ? $1.labCredits ?? 0 : 0) }
        if n == 0 { n = terms.first(where: \.isFinished)?.credits ?? 0 }
        if let left { n = min(n, max(left, 0)) }
        return n > 0 ? n : nil
    }
    /// What is needed in the rest of a subject to end at `target` of a hundred.
    public enum Needed: Equatable, Sendable { case noWeights, allMarked, reached, percent(Double), impossible }
    public static func needed(_ target: Double, _ m: Marked) -> Needed {
        guard let done = m.weight, let points = m.points, done > 0, done <= 100 else { return .noWeights }
        let left = 100 - done; if left < 0.005 { return .allMarked }
        let n = ((target - points) / left * 100 * 10 - 1e-6).rounded(.up) / 10 // a tenth more, never a tenth too few
        return n <= 0 ? .reached : n > 100 ? .impossible : .percent(n)
    }
}

/// Numbers as people type them: Bangla and Arabic digits, and a comma for the point.
public enum TypedNumber: Equatable, Sendable {
    case none, number(Double), wrong
    public init(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { self = .none; return }
        let plain = t.map { c in c.wholeNumberValue.flatMap { (0...9).contains($0) ? String($0) : nil } ?? (",٫.".contains(c) ? "." : String(c)) }.joined()
        self = plain.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") } ? Double(plain).map { .number($0) } ?? .wrong : .wrong
    }
    public var value: Double? { if case .number(let n) = self { n } else { nil } }
    /// Written back into a field: 3.5 and 4, never 4.0.
    public static func text(_ n: Double?) -> String { n.map { $0 == $0.rounded() && abs($0) < 1e9 ? String(Int($0)) : String($0) } ?? "" }
}

/// What is being written. It is kept on the phone until the server has it; its own id makes sending it twice harmless.
public struct SubjectDraft: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case subject, chapter, note, doubt, mark }
    public static let colours = ["teal", "blue", "violet", "pink", "orange", "amber", "green", "slate"], markTypes = ["exam", "quiz", "assignment", "practical", "viva", "homework", "mock_test", "admission_test", "board_exam", "project", "essay", "lab_report", "presentation", "thesis", "other"]
    public let kind: Kind, id: String, isNew: Bool, course: String?
    public var name = "", words = "", chapter: String?
    public var code = "", colour = "blue", credits = "", grade = "", scale: Int?, term: String?
    /// Set once it was shown: only then it is sent.
    public var hasLab: Bool?
    /// How sure one is of one's own explanation, 1 to 5.
    public var sureness: Int?
    public var thoughts = "", next = "", person = "", priority = SubjectDoubt.Priority.medium
    public var type = "exam", date = "", weight = "", got = "", of = "", remark = ""
    /// The place in a book the note was made at: shown, never changed here.
    public private(set) var quote: String?, page: Int?
    public init(new kind: Kind, course: String?, date: String = "") { self.kind = kind; id = UUID().uuidString.lowercased(); isNew = true; self.course = course; self.date = date }
    public init(_ s: OwnSubject, scale: Int?) { kind = .subject; id = s.id; isNew = false; course = nil; name = s.name; code = s.code ?? ""; colour = s.colour ?? "blue"; credits = TypedNumber.text(s.credits); grade = TypedNumber.text(s.grade); term = s.term; hasLab = s.hasLab ? true : nil; self.scale = scale }
    public init(_ c: SubjectChapter, course: String) { kind = .chapter; id = c.id; isNew = false; self.course = course; name = c.name }
    public init(_ n: SubjectNote) { kind = .note; id = n.id; isNew = false; course = n.course; name = n.title ?? ""; words = n.body; chapter = n.chapter?.id; quote = n.quote; page = n.page }
    public init(_ d: SubjectDoubt) { kind = .doubt; id = d.id; isNew = false; course = d.course; words = d.question; chapter = d.chapter?.id; thoughts = d.thoughts ?? ""; next = d.next ?? ""; person = d.person ?? ""; priority = d.priority; sureness = d.sureness }
    public init(_ m: SubjectMark) { kind = .mark; id = m.id; isNew = false; course = m.course; name = m.name; type = m.type; date = m.date; weight = TypedNumber.text(m.weight); got = TypedNumber.text(m.got); of = TypedNumber.text(m.of); remark = m.note ?? "" }

    /// Where it waits on the phone: one new thing of a kind for each subject, and every change by its own name.
    public var place: String { isNew ? "new-\(kind.rawValue)-\(course ?? "")" : "\(kind.rawValue)-\(id)" }
    /// Two drafts that say the same, whatever their ids.
    public func says(sameAs o: SubjectDraft) -> Bool { var a = self, b = o; a.scale = nil; b.scale = nil; return a.isNew == b.isNew && a.kind == b.kind && a.withID("") == b.withID("") }
    private func withID(_ id: String) -> Data? { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; guard let d = try? e.encode(self), var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }; o["id"] = id; return try? JSONSerialization.data(withJSONObject: o, options: .sortedKeys) }

    public enum Fault: Equatable, Sendable { case empty, notANumber, tooHigh(Double), needsWhole }
    /// What stops it from being sent, told beside the field and before the server is asked.
    public var fault: Fault? {
        func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        func check(_ s: String, most: Double) -> Fault? { switch TypedNumber(s) { case .none: nil; case .wrong: .notANumber; case .number(let n): n > most ? .tooHigh(most) : nil } }
        switch kind {
        case .subject: return blank(name) ? .empty : check(credits, most: 100) ?? check(grade, most: Double(scale ?? 100))
        case .chapter: return blank(name) ? .empty : nil
        case .note, .doubt: return blank(words) ? .empty : nil
        case .mark:
            if blank(name) || date.isEmpty { return .empty }
            if let f = check(weight, most: 100) ?? check(got, most: 999_999) ?? check(of, most: 999_999) { return f }
            return TypedNumber(got).value != nil && (TypedNumber(of).value ?? 0) <= 0 ? .needsWhole : nil
        }
    }
    var body: [String: any Sendable] {
        func words(_ s: String) -> any Sendable { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? NSNull() : t }
        func number(_ s: String) -> any Sendable { TypedNumber(s).value.map { ($0 * 100).rounded() / 100 } ?? NSNull() as any Sendable }
        var b: [String: any Sendable]
        switch kind {
        case .subject: b = ["name": words(name), "code": words(code), "colour": colour, "credits": number(credits), "final_grade": number(grade), "term_id": term ?? NSNull() as any Sendable]; if let scale, TypedNumber(grade).value != nil { b["scale"] = scale }; if let hasLab { b["has_lab"] = hasLab }
        case .chapter: b = ["name": words(name)]
        case .note: b = ["title": words(name), "body": self.words, "course_id": course ?? NSNull() as any Sendable, "topic_id": chapter ?? NSNull() as any Sendable]; if isNew { b["id"] = id }
        case .doubt: b = ["question_text": words(self.words), "my_explanation": words(thoughts), "next_action": words(next), "person_to_ask": words(person), "priority": priority.rawValue, "confidence": sureness ?? NSNull() as any Sendable, "course_id": course ?? NSNull() as any Sendable, "topic_id": chapter ?? NSNull() as any Sendable]; if isNew { b["id"] = id }
        case .mark: b = ["name": words(name), "type": type, "date": date, "course_id": course ?? NSNull() as any Sendable, "weight": number(weight), "grade_value": number(got), "grade_max": number(of), "grade_note": words(remark)]
        }
        return b
    }
    /// Subjects, chapters and marks have no id of their own to be known by: sent twice, they stand there twice.
    public var isSafeToRepeat: Bool { !isNew || kind == .note || kind == .doubt }
}

/// Something out of the lists, by its name only.
public struct AwayThing: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, name: String, isAway: Bool
    init(id: String, name: String, isAway: Bool) { self.id = id; self.name = name; self.isAway = isAway }
    private enum Key: String, CodingKey { case id, name, title, question_text, body, text, term, archived_at }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); isAway = c.softWords(.archived_at) != nil
        let words = c.softWords(.name) ?? c.softWords(.title) ?? c.softWords(.question_text) ?? c.softWords(.body) ?? c.softWords(.text) ?? c.softWords(.term) ?? ""
        name = String((words.split(whereSeparator: \.isNewline).first ?? "").prefix(80))
    }
}
extension SubjectDraft.Kind { var path: String { switch self { case .subject: "courses"; case .chapter: "topics"; case .note: "notes"; case .doubt: "doubts"; case .mark: "assessments" } } }

extension API {
    public func ownSubjects(token: String) async throws -> [OwnSubject] { try await read(Wrapped<ReadableList<OwnSubject>>.self, request("GET", "courses", token: token)).data.all }
    public func chapters(of course: String, token: String) async throws -> [SubjectChapter] { try await read(Wrapped<ReadableList<SubjectChapter>>.self, request("GET", "courses/\(course)/topics", token: token)).data.all }
    public func notes(of course: String, token: String) async throws -> [SubjectNote] { try await read(Wrapped<ReadableList<SubjectNote>>.self, request("GET", "notes", token: token, query: ["course_id": course])).data.all }
    public func doubts(of course: String, token: String) async throws -> [SubjectDoubt] { try await read(Wrapped<ReadableList<SubjectDoubt>>.self, request("GET", "doubts", token: token, query: ["course_id": course])).data.all }
    public func marks(of course: String, token: String) async throws -> [SubjectMark] { try await read(Wrapped<ReadableList<SubjectMark>>.self, request("GET", "assessments", token: token, query: ["course_id": course])).data.all }
    /// All notes of all subjects, or those with these words in them.
    public func allNotes(_ words: String, token: String) async throws -> [SubjectNote] { try await read(Wrapped<ReadableList<SubjectNote>>.self, request("GET", "notes", token: token, query: ["q": words.isEmpty ? nil : words])).data.all }
    public func allDoubts(token: String) async throws -> [SubjectDoubt] { try await read(Wrapped<ReadableList<SubjectDoubt>>.self, request("GET", "doubts", token: token)).data.all }
    /// What was put away, of all subjects or of one.
    public func away(_ kind: SubjectDraft.Kind, course: String?, token: String) async throws -> [AwayThing] {
        let path = kind == .chapter ? "courses/\(course ?? "")/topics" : kind.path
        return try await read(Wrapped<ReadableList<AwayThing>>.self, request("GET", path, token: token, query: ["include_archived": "1", "include_units": kind == .chapter ? "1" : nil, "course_id": kind == .chapter ? nil : course])).data.all.filter(\.isAway)
    }
    /// Out of the lists, nothing is lost; or back again.
    public func put(_ kind: SubjectDraft.Kind, _ id: String, away: Bool, token: String) async throws { _ = try await send(request("POST", "\(kind.path)/\(id)/\(away ? "archive" : "unarchive")", token: token)) }
    /// A list of chapters at once. The server leaves out empty lines and what stands there twice.
    public func add(chapters: [String], to course: String, token: String) async throws { _ = try await send(request("POST", "courses/\(course)/topics/bulk", token: token, body: ["names": Array(chapters.prefix(200)).map { String($0.prefix(160)) }])) }
    public func gradeBook(token: String) async throws -> GradeBook { try await read(Wrapped<GradeBook>.self, request("GET", "grades", token: token)).data }
    /// `clear`: how many final grades above the new scale the student agreed to lose.
    public func setScale(_ scale: Int, clear: Int? = nil, token: String) async throws -> GradeBook { var b: [String: any Sendable] = ["scale": scale]; b["clear"] = clear; return try await read(Wrapped<GradeBook>.self, request("PUT", "grades/scale", token: token, body: b)).data }
    public func save(_ d: SubjectDraft, token: String) async throws {
        let path = d.kind == .chapter && d.isNew ? "courses/\(d.course ?? "")/topics" : d.isNew ? d.kind.path : "\(d.kind.path)/\(d.id)"
        _ = try await send(request(d.isNew ? "POST" : "PATCH", path, token: token, body: d.body))
    }
    /// It lies in the trash for thirty days; `restore` takes it out again.
    public func delete(_ kind: SubjectDraft.Kind, _ id: String, token: String) async throws { _ = try await send(request("DELETE", "\(kind.path)/\(id)", token: token)) }
    public func restore(_ kind: SubjectDraft.Kind, _ id: String, token: String) async throws { _ = try await send(request("POST", "\(kind.path)/\(id)/restore", token: token)) }
    /// Solved needs what was found out; nil opens it again.
    public func solve(doubt id: String, _ answer: String?, token: String) async throws { _ = try await send(request("PATCH", "doubts/\(id)", token: token, body: answer.map { ["status": "resolved", "resolution": $0] } ?? ["status": "reopened"])) }
}

/// What goes along when a subject is deleted.
public struct SubjectLoss: Decodable, Equatable, Sendable {
    public let chapters: Int, questions: Int, answers: Int, notes: Int, doubts: Int
    public init(from d: any Decoder) throws { let r = try RowReader(d); chapters = r.may("topics") ?? 0; questions = r.may("questions") ?? 0; answers = r.may("attempts") ?? 0; notes = r.may("notes") ?? 0; doubts = r.may("doubts") ?? 0 }
    public var isNothing: Bool { chapters + questions + answers + notes + doubts == 0 }
}
extension Array where Element == SubjectChapter {
    /// The reading round under way, and how many chapters it still has.
    public var round: (number: Int, left: Int)? { let all = studied; guard let least = all.map(\.rounds).min(), all.contains(where: { $0.rounds > 0 }) else { return nil }; return (least + 1, all.count { $0.rounds == least }) }
}
extension API {
    public func add(term name: String, token: String) async throws -> StudyTerm { try await one(request("POST", "terms", token: token, body: ["name": String(name.prefix(80))])) }
    public func loss(of subject: String, token: String) async throws -> SubjectLoss { try await one(request("GET", "courses/\(subject)/impact", token: token)) }
    /// How often a chapter was read through: the whole number each time, so sending it twice does no harm.
    public func read(chapter id: String, rounds: Int, token: String) async throws { _ = try await send(request("PUT", "topics/\(id)/rounds", token: token, body: ["rounds": rounds])) }
    /// Chapter lists that were checked, for the student's programme and from their classes.
    public func readyChapters(token: String) async throws -> [ChapterList] { try await many(request("GET", "syllabi/offers", token: token)) }
    /// How many chapters were new. A list of a class is taken from the class it belongs to.
    public func take(_ lists: [ChapterList], into subject: String?, token: String) async throws -> Int {
        var added = 0; let own = lists.filter { $0.space == nil }
        if !own.isEmpty { let a: [AddedChapters] = try await many(request("POST", "syllabi/add", token: token, body: ["ids": own.map(\.id), "course_id": subject.map { $0 as any Sendable } ?? NSNull()])); added += a.reduce(0) { $0 + $1.added } }
        for l in lists { if let s = l.space { added += try await add(chapters: l.id, in: s, token: token).added } }
        return added
    }
}
