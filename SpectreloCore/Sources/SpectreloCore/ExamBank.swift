import Foundation

/// The exam bank that comes with a batch: chapter by chapter, ready sets and fresh mixed exams, for the members only.
public struct ExamBank: Decodable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case hsc, engineering, free }
    public struct Paper: Decodable, Identifiable, Hashable, Sendable {
        public let id: String, title: String, titleEn: String?, chapters: [Chapter]
        private enum CodingKeys: String, CodingKey { case id = "key", title, titleEn = "title_en", chapters }
        public var subject: Subject { Subject(written: titleEn ?? title) }
    }
    public struct Chapter: Decodable, Identifiable, Hashable, Sendable {
        public let id: String, number: Int, title: String, titleEn: String?, mcq: Int, cq: Int, mcqSets: Int, cqSets: Int, best: Int?
        private enum CodingKeys: String, CodingKey { case id, number, title, titleEn = "title_en", mcq, cq, mcqSets = "mcq_sets", cqSets = "cq_sets", best }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id); number = try c.decode(Int.self, forKey: .number); title = try c.decode(String.self, forKey: .title); titleEn = try c.decodeIfPresent(String.self, forKey: .titleEn)
            mcq = try c.decode(Int.self, forKey: .mcq); cq = try c.decode(Int.self, forKey: .cq); best = try c.decodeIfPresent(Double.self, forKey: .best).map { Int($0.rounded()) }
            // The free bank has whole papers instead of ready sets.
            mcqSets = try c.decodeIfPresent(Int.self, forKey: .mcqSets) ?? 0; cqSets = try c.decodeIfPresent(Int.self, forKey: .cqSets) ?? 0
        }
    }
    public let id: String, title: String, kind: Kind, papers: [Paper]
    private enum Key: String, CodingKey { case id, title, kind, subjects }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title); papers = try c.decode([Paper].self, forKey: .subjects)
        kind = try c.decodeIfPresent(String.self, forKey: .kind).flatMap(Kind.init) ?? .hsc
    }
    /// As many chapters as the server takes for one mixed exam.
    public static let most = 25
}

/// The chapter an exam or a question comes from.
public struct BankOf: Decodable, Hashable, Sendable {
    public let id: String, title: String, titleEn: String?, paper: String, paperEn: String?
    private enum CodingKeys: String, CodingKey { case id, title, titleEn = "title_en", paper = "subject_title", paperEn = "subject_title_en" }
    public var subject: Subject { Subject(written: paperEn ?? paper) }
}

/// What a student is about to start: a ready set, or a mixed exam over some chapters.
public struct BankChoice: Equatable, Sendable {
    public let set: String?, number: Int, isWritten: Bool, kind: ExamBank.Kind?, chapters: [String], place: [BankOf], subject: Subject, count: Int, minutes: Int?
    /// A written set that may go to a teacher, and how often.
    public private(set) var teacher: TeacherRule?
    /// Only in the free bank: a whole paper as it was held.
    public private(set) var paper: PaperLabel?
    public var isFree: Bool { kind == .free }
    public init(_ s: ReadySet, in chapter: ExamBank.Chapter, of paper: ExamBank.Paper, kind: ExamBank.Kind, teacher: TeacherRule? = nil) {
        self.teacher = s.toTeacher ? teacher : nil
        set = s.id; number = s.number; isWritten = s.isWritten; self.kind = kind; chapters = [chapter.id]; place = [BankOf(chapter, of: paper)]; subject = paper.subject; count = s.questions; minutes = s.minutes
    }
    public init(mixed all: [(ExamBank.Chapter, ExamBank.Paper)], kind: ExamBank.Kind) {
        set = nil; number = 0; isWritten = false; self.kind = kind; chapters = all.map(\.0.id); place = all.map { BankOf($0.0, of: $0.1) }; subject = all.first?.1.subject ?? .physics
        count = min(25, all.reduce(0) { $0 + $1.0.mcq }); minutes = count
    }
    /// The free bank: this many questions out of these chapters. MCQ take a minute each; how long the written ones take the server says.
    public init(free all: [(ExamBank.Chapter, ExamBank.Paper)], isWritten: Bool, count: Int) {
        set = nil; number = 0; self.isWritten = isWritten; kind = .free; chapters = all.map(\.0.id); place = all.map { BankOf($0.0, of: $0.1) }; subject = all.first?.1.subject ?? .physics; self.count = count; minutes = isWritten ? nil : count
    }
    public init?(free p: FreePaper, isWritten: Bool) {
        guard let h = isWritten ? p.cq : p.mcq else { return nil }
        set = nil; number = 0; self.isWritten = isWritten; kind = .free; chapters = []; place = []; subject = Subject(free: p.label.subject); count = h.questions; minutes = h.minutes; paper = p.label
    }
    /// The same set once more, or new questions from the same chapters.
    public init?(again e: Exam) {
        guard let b = e.bank else { return nil }
        set = b.set; number = 0; isWritten = b.isWritten; kind = b.kind; chapters = b.chapters.map(\.id); place = b.chapters; subject = e.chapter.subject; count = e.count; minutes = b.set == nil && !b.isWritten ? e.count : nil; paper = b.paper
    }
}
extension BankOf {
    init(_ c: ExamBank.Chapter, of p: ExamBank.Paper) { id = c.id; title = c.title; titleEn = c.titleEn; paper = p.title; paperEn = p.titleEn }
}

public struct ReadySet: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, title: String, number: Int, questions: Int, minutes: Int, taken: Int, best: Int?, last: String?, isWritten: Bool, toTeacher: Bool
    private enum Key: String, CodingKey { case id, kind, title, number, questions, minutes, taken, best, last_id, to_teacher }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title); number = try c.decode(Int.self, forKey: .number); questions = try c.decode(Int.self, forKey: .questions); minutes = try c.decode(Int.self, forKey: .minutes)
        toTeacher = try c.decodeIfPresent(Bool.self, forKey: .to_teacher) ?? false
        taken = try c.decodeIfPresent(Int.self, forKey: .taken) ?? 0; best = try c.decodeIfPresent(Double.self, forKey: .best).map { Int($0.rounded()) }; last = try c.decodeIfPresent(String.self, forKey: .last_id); isWritten = try c.decode(String.self, forKey: .kind) == "cq"
    }
}

/// How many written sets a student may send to a teacher in how many days, and from when the next one.
public struct TeacherRule: Decodable, Equatable, Sendable {
    public let sets: Int, days: Int, minutes: Int, next: Date?
    private enum Key: String, CodingKey { case sets, days, minutes, next_at }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        sets = try c.decode(Int.self, forKey: .sets); days = try c.decode(Int.self, forKey: .days); minutes = try c.decodeIfPresent(Int.self, forKey: .minutes) ?? 15
        next = try c.decodeIfPresent(String.self, forKey: .next_at).flatMap(serverDate)
    }
}
public struct BankSets: Equatable, Sendable { public let sets: [ReadySet], teacher: TeacherRule? }

public struct BankOverview: Equatable, Sendable {
    public struct Batch: Decodable, Equatable, Sendable { public let id: String, title: String }
    /// Empty without access; `comesWith` then names the batch that holds one.
    public let banks: [ExamBank], comesWith: Batch?, running: Exam?, clock: ExamClock?
    /// Handed in for a teacher, and its photos are still to come.
    public let adding: Exam?
}

extension API {
    public func bank(token: String) async throws -> BankOverview {
        struct Raw: Decodable { let server_now: String, banks: [ExamBank], comes_with: BankOverview.Batch?, running: Exam?, adding: Exam? }
        let raw = try await read(Wrapped<Raw>.self, request("GET", "exam-bank", token: token)).data
        return BankOverview(banks: raw.banks, comesWith: raw.comes_with, running: raw.running, clock: raw.running.map { ExamClock(deadline: $0.deadline, now: serverDate(raw.server_now) ?? .now, pausedAt: $0.pausedAt) }, adding: raw.adding)
    }
    public func bankSets(chapter: String, token: String) async throws -> BankSets {
        struct Raw: Decodable { let sets: [ReadySet], teacher: TeacherRule? }
        let raw = try await read(Wrapped<Raw>.self, request("GET", "exam-bank/chapters/\(chapter)", token: token)).data
        return BankSets(sets: raw.sets, teacher: raw.teacher)
    }
    public func startBank(set: String, toTeacher: Bool = false, token: String) async throws -> Started { try await begin(request("POST", "exam-bank/exams", token: token, body: toTeacher ? ["set_id": set, "marking": "teacher"] : ["set_id": set])) }
    public static func bankPath(_ exam: String) -> String { "exam-bank/exams/\(exam)" }
    /// The photos are all there, or their time is over: to the teacher with it.
    public func sendPaper(_ exam: String, isTimed: Bool, token: String) async throws -> Exam { try await read(Wrapped<Exam>.self, request("POST", Self.bankPath(exam) + "/send", token: token, body: ["timed": isTimed])).data }
    /// Up to 25 new questions out of these chapters, one minute each.
    public func startBank(chapters: [String], token: String) async throws -> Started { try await begin(request("POST", "exam-bank/exams", token: token, body: ["chapter_ids": chapters])) }
    public func bankHistory(written: Bool, page: Int, of home: ExamHome = .bank, token: String) async throws -> ExamPageOf<Exam> {
        let p = try await read(Paged<Exam>.self, request("GET", "\(home.list)/exams", token: token, query: ["kind": written ? "cq" : "mcq", "page": "\(page)"]))
        return .init(rows: p.data, next: p.meta.has_more ? p.meta.page + 1 : nil, chapters: [])
    }
    public func bankBookmarks(page: Int, of home: ExamHome = .bank, token: String) async throws -> ExamPageOf<ExamQuestion> {
        let p = try await read(Paged<ExamQuestion>.self, request("GET", "\(home.list)/bookmarks", token: token, query: ["page": "\(page)"]))
        return .init(rows: p.data, next: p.meta.has_more ? p.meta.page + 1 : nil, chapters: [])
    }
    /// The student's own marks of a written exam, one for each part of these questions.
    public func mark(_ exam: String, _ marks: [String: [Double?]], token: String) async throws -> Exam {
        try await mark(exam, body: ["marks": marks.mapValues { $0.map(Self.orNull) } as [String: any Sendable]], token: token)
    }
    /// One question: a number for a part with marks, a word for a part without.
    public func mark(_ exam: String, _ q: ExamQuestion, _ given: [GivenMark?], token: String) async throws -> Exam {
        var body: [String: any Sendable] = [:]
        if q.parts.contains(where: { $0.marks != nil }) { body["marks"] = [q.id: given.map { if case .number(let n) = $0 { n as any Sendable } else { NSNull() } }] as [String: any Sendable] }
        if q.parts.contains(where: { $0.marks == nil }) { body["checks"] = [q.id: given.map { if case .word(let w) = $0 { w.rawValue as any Sendable } else { NSNull() } }] as [String: any Sendable] }
        return try await mark(exam, body: body, token: token)
    }
    private static func orNull(_ m: Double?) -> any Sendable { if let m { m } else { NSNull() } }
    private func mark(_ exam: String, body: [String: any Sendable], token: String) async throws -> Exam { try await read(Wrapped<Exam>.self, request("PUT", "exam-bank/exams/\(exam)/marks", token: token, body: body)).data }
}
