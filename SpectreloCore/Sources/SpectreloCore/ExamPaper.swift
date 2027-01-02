import Foundation

/// A chapter with multiple choice questions. Its title stays as it was written, in Bangla.
public struct ExamChapter: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, subject: Subject, paper: Int, number: Int, title: String, credit: String?
    /// How many questions, this student's best percentage, and how many are bookmarked or left wrong: where the list says so.
    public let count: Int?, best: Int?, bookmarks: Int?, wrong: Int?, skipped: Int?

    private enum Key: String, CodingKey { case id, subject, paper, number, title, credit, question_count, best, bookmark_count, wrong, skipped }
    /// An exam of the bank has chapters of its own; this only carries the subject.
    init(standInFor s: Subject) { id = ""; subject = s; paper = 0; number = 0; title = ""; credit = nil; count = nil; best = nil; bookmarks = nil; wrong = nil; skipped = nil }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        // A retry over several chapters has a stand-in here with empty fields.
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""; subject = Subject(server: try c.decodeIfPresent(String.self, forKey: .subject) ?? "")
        paper = try c.decodeIfPresent(Int.self, forKey: .paper) ?? 0; number = try c.decodeIfPresent(Int.self, forKey: .number) ?? 0
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""; credit = try c.decodeIfPresent(String.self, forKey: .credit)
        count = try c.decodeIfPresent(Int.self, forKey: .question_count); best = try c.decodeIfPresent(Int.self, forKey: .best); bookmarks = try c.decodeIfPresent(Int.self, forKey: .bookmark_count)
        wrong = try c.decodeIfPresent(Int.self, forKey: .wrong); skipped = try c.decodeIfPresent(Int.self, forKey: .skipped)
    }
}

extension Subject {
    public init(server: String) { self = switch server { case "physics": .physics; case "chemistry": .chemistry; case "higher_math": .maths; default: Subject(written: server) } }
    public var server: String { self == .maths ? "higher_math" : rawValue }
}

/// What a retry holds: the questions the latest answers leave wrong or skipped, of a chapter, a subject, or everything.
public struct ExamRetry: Decodable, Hashable, Sendable {
    public enum Which: String, Decodable, CaseIterable, Sendable { case wrong, skipped, both }
    public let which: Which, subject: Subject?, chapter: String?
    public init(_ which: Which, subject: Subject? = nil, chapter: String? = nil) { self.which = which; self.subject = subject; self.chapter = chapter }
    private enum Key: String, CodingKey { case which, subject, chapter_id }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        which = (try? c.decode(Which.self, forKey: .which)) ?? .both; subject = try c.decodeIfPresent(String.self, forKey: .subject).map(Subject.init(server:)); chapter = try c.decodeIfPresent(String.self, forKey: .chapter_id)
    }
}

/// A picture of a question. Its link lasts minutes: a fresh one comes from the server, and the picture is never kept on the phone.
/// A picture of the bank has no such link: it opens with the member's own sign-in.
public struct ExamPicture: Codable, Hashable, Sendable, Identifiable {
    public let id: String, url: String, width: Double, height: Double, alt: String?
    public internal(set) var isMembers = false
    private enum CodingKeys: String, CodingKey { case id, url, width, height, alt }
}
/// A part of a written question. `own`: the mark that was given, by the student or the teacher.
/// `marks` nil: the paper gives none, and none is made up. The student then says how the answer was: `check`.
public struct ExamPart: Decodable, Hashable, Sendable {
    public let label: String, marks: Double?, question: String, answer: String?, own: Double?, check: OwnCheck?
    /// What the student gave this part.
    public var given: GivenMark? { marks == nil ? check.map(GivenMark.word) : own.map(GivenMark.number) }
}
public enum OwnCheck: String, Decodable, CaseIterable, Hashable, Sendable { case right, partly, wrong }
public enum GivenMark: Equatable, Sendable {
    case number(Double), word(OwnCheck)
    public var number: Double? { if case .number(let n) = self { n } else { nil } }
    public var word: OwnCheck? { if case .word(let w) = self { w } else { nil } }
}

public struct ExamQuestion: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, stem: String, options: [String], source: String?
    public var isBookmarked: Bool
    public let picture: ExamPicture?, optionPictures: [ExamPicture?], solutionPicture: ExamPicture?
    /// Only after the exam was handed in. `isRight` is the server's mark: two options may say the same, and either one counts.
    public let answer: Int?, isRight: Bool?, solution: String?
    /// What the solution leaves open, said beside it.
    public let note: String?
    /// In the list of bookmarks.
    public let chapter: ExamChapter?
    /// Only in the bank: its texts hold code, pictures and bold words too, and questions with the same `group` share a passage.
    public let isRich: Bool, group: Int?, passage: String?, passagePicture: ExamPicture?, statements: [String], figures: [String: ExamPicture], parts: [ExamPart], from: BankOf?

    private enum Key: String, CodingKey { case note, id, stem, options, source_tag, bookmarked, pictures, answer, correct, solution, chapter, group, stimulus, statements, figure, figures, parts, sources }
    private struct Passage: Decodable { let text: String?, figure: String? }
    private struct Pictures: Decodable { let stem: ExamPicture?, options: [ExamPicture?]?, solution: ExamPicture? }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self), p = try c.decodeIfPresent(Pictures.self, forKey: .pictures)
        id = try c.decode(String.self, forKey: .id); stem = try c.decode(String.self, forKey: .stem); options = try c.decodeIfPresent([String].self, forKey: .options) ?? []
        isRich = c.contains(.stimulus) || c.contains(.statements) || c.contains(.parts); group = try c.decodeIfPresent(Int.self, forKey: .group)
        let me = id
        // The server writes "no pictures" as {} or as [].
        figures = ((try? c.decodeIfPresent([String: ExamPicture].self, forKey: .figures)) ?? [:]).mapValues { f in var f = ExamPicture(id: "\(f.id)/\(me)", url: f.url, width: f.width, height: f.height, alt: f.alt); f.isMembers = true; return f }
        let passage = try c.decodeIfPresent(Passage.self, forKey: .stimulus)
        self.passage = passage?.text; passagePicture = passage?.figure.flatMap { [figures] in figures[$0] }; statements = try c.decodeIfPresent([String].self, forKey: .statements) ?? []; parts = try c.decodeIfPresent([ExamPart].self, forKey: .parts) ?? []
        source = isRich ? try c.decodeIfPresent([String].self, forKey: .sources).flatMap { $0.isEmpty ? nil : $0.joined(separator: " · ") } : try c.decodeIfPresent(String.self, forKey: .source_tag).flatMap { $0.isEmpty ? nil : $0 }; isBookmarked = try c.decodeIfPresent(Bool.self, forKey: .bookmarked) ?? true
        picture = try isRich ? c.decodeIfPresent(String.self, forKey: .figure).flatMap { [figures] in figures[$0] } : p?.stem; optionPictures = p?.options ?? []; solutionPicture = p?.solution
        answer = try c.decodeIfPresent(Int.self, forKey: .answer); isRight = try c.decodeIfPresent(Bool.self, forKey: .correct); solution = try c.decodeIfPresent(String.self, forKey: .solution).flatMap { $0.isEmpty ? nil : $0 }; note = try c.decodeIfPresent(String.self, forKey: .note).flatMap { $0.isEmpty ? nil : $0 }
        from = isRich ? try c.decodeIfPresent(BankOf.self, forKey: .chapter) : nil
        chapter = isRich ? from.map { ExamChapter(standInFor: $0.subject) } : try c.decodeIfPresent(ExamChapter.self, forKey: .chapter)
    }
    /// ক to ঙ, printed on the paper in every language of the app.
    public static func letter(_ i: Int) -> String { ["ক", "খ", "গ", "ঘ", "ঙ", "চ", "ছ", "জ"].indices.contains(i) ? ["ক", "খ", "গ", "ঘ", "ঙ", "চ", "ছ", "জ"][i] : "\(i + 1)" }
}

/// One exam of this student: a line of a list, the paper while it runs, or the marked paper.
public struct Exam: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, chapter: ExamChapter, retry: ExamRetry?, count: Int
    public let startedAt: Date, deadline: Date, pausedAt: Date?, now: Date?
    public let result: Result?
    public var answers: [String: Int], questions: [ExamQuestion]
    /// Seconds by question. nil: not timed, which is not zero.
    public let times: [String: Int]?
    /// Only an exam of the bank has this.
    public let bank: InBank?
    /// `score`: a written exam has none until every part has its mark, and then it may end in a half.
    public struct Result: Equatable, Sendable { public let at: Date, isAutomatic: Bool, score: Double?, percent: Int?, points: Int, seconds: Int }
    public struct InBank: Equatable, Sendable {
        public let kind: ExamBank.Kind?, isWritten: Bool, title: String?, set: String?, chapters: [BankOf], total: Int, isOwnMarks: Bool, isForTeacher: Bool, isMarked: Bool
        /// Handed in for a teacher, and its photos are still to come.
        public let waitsForPhotos: Bool, comments: [String: String]
        /// Until when the photos are taken, by the server's clock; the pages it has, by question.
        public let photosUntil: Date?, photos: [String: [AnswerPage]]
        /// It was meant for a teacher, and no photo arrived: the student gives the marks.
        public let nothingSent: Bool
        /// The free bank: the paper it was, or nil for an exam over chapters; and what the student said of parts without marks.
        public let paper: PaperLabel?, checks: OwnChecks?
        public var isFree: Bool { kind == .free }
        /// With the teacher, and not marked yet.
        public var isWithTeacher: Bool { isForTeacher && !isMarked && !waitsForPhotos }
    }
    public var isRunning: Bool { result == nil }

    private enum Key: String, CodingKey { case paper, checks, id, status, chapter, retry, question_count, started_at, deadline_at, paused_at, server_now, submitted_at, auto_submitted, score, percentage, points, seconds_taken, answers, questions, kind, bank, title, set_id, chapters, total, own_marks, marking, marked_at, photos_until, sent_at, comments, photos, nothing_sent, seconds }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func date(_ k: Key) throws -> Date? {
            guard let s = try c.decodeIfPresent(String.self, forKey: k) else { return nil }
            guard let d = serverDate(s) else { throw DecodingError.dataCorruptedError(forKey: k, in: c, debugDescription: "no moment") }
            return d
        }
        func must(_ k: Key) throws -> Date { guard let d = try date(k) else { throw DecodingError.valueNotFound(Date.self, .init(codingPath: [k], debugDescription: "missing")) }; return d }
        id = try c.decode(String.self, forKey: .id); 
        if let kind = try c.decodeIfPresent(String.self, forKey: .kind) {
            let of = try c.decodeIfPresent([BankOf].self, forKey: .chapters) ?? []
            bank = InBank(kind: try c.decodeIfPresent(String.self, forKey: .bank).flatMap(ExamBank.Kind.init), isWritten: kind == "cq", title: try c.decodeIfPresent(String.self, forKey: .title), set: try c.decodeIfPresent(String.self, forKey: .set_id), chapters: of,
                          total: try c.decodeIfPresent(Int.self, forKey: .total) ?? 0, isOwnMarks: try c.decodeIfPresent(Bool.self, forKey: .own_marks) ?? false, isForTeacher: try c.decodeIfPresent(String.self, forKey: .marking) == "teacher", isMarked: try date(.marked_at) != nil,
                          waitsForPhotos: try date(.photos_until) != nil && date(.sent_at) == nil, comments: (try? c.decodeIfPresent([String: String].self, forKey: .comments)) ?? [:],
                          photosUntil: try date(.photos_until), photos: (try? c.decodeIfPresent([String: [AnswerPage]].self, forKey: .photos)) ?? [:], nothingSent: try c.decodeIfPresent(Bool.self, forKey: .nothing_sent) ?? false,
                          paper: try c.decodeIfPresent(PaperLabel.self, forKey: .paper), checks: try c.decodeIfPresent(OwnChecks.self, forKey: .checks))
            chapter = ExamChapter(standInFor: of.first?.subject ?? .physics)
        } else { bank = nil; chapter = try c.decode(ExamChapter.self, forKey: .chapter) }
        retry = try c.decodeIfPresent(ExamRetry.self, forKey: .retry)
        count = try c.decode(Int.self, forKey: .question_count); startedAt = try must(.started_at); deadline = try must(.deadline_at); pausedAt = try date(.paused_at); now = try date(.server_now)
        result = try c.decode(String.self, forKey: .status) == "running" ? nil : Result(at: try must(.submitted_at), isAutomatic: try c.decodeIfPresent(Bool.self, forKey: .auto_submitted) ?? false,
            score: try c.decodeIfPresent(Double.self, forKey: .score), percent: try c.decodeIfPresent(Double.self, forKey: .percentage).map { Int($0.rounded()) }, points: try c.decodeIfPresent(Int.self, forKey: .points) ?? 0, seconds: try c.decodeIfPresent(Int.self, forKey: .seconds_taken) ?? 0)
        questions = try c.decodeIfPresent([ExamQuestion].self, forKey: .questions) ?? []
        // The server writes "no answers yet" as {} or as [].
        answers = (try? c.decodeIfPresent([String: Int].self, forKey: .answers)) ?? [:]
        times = QuestionTimes.read(c, .seconds)
    }

    public var home: ExamHome { bank.map { $0.isFree ? .free : .bank } ?? .chapters }
    public enum Mark: Sendable { case right, wrong, open }
    public func mark(_ q: ExamQuestion) -> Mark { answers[q.id] == nil ? .open : q.isRight == true ? .right : .wrong }
}

/// Counts down by the server's clock: the phone's own may be wrong, and may be set to another time during an exam.
public struct ExamClock: Equatable, Sendable {
    private let left: Duration, since: ContinuousClock.Instant, stands: Bool
    /// `now` of the answer the exam came in; a paused exam stands still.
    public init(deadline: Date, now: Date, pausedAt: Date?, at instant: ContinuousClock.Instant = .now) {
        left = .seconds(max(0, deadline.timeIntervalSince(pausedAt ?? now))); since = instant; stands = pausedAt != nil
    }
    public func remaining(at instant: ContinuousClock.Instant = .now) -> Duration { stands ? left : max(.zero, left - since.duration(to: instant)) }
    public func seconds(at instant: ContinuousClock.Instant = .now) -> Int { let c = remaining(at: instant).components; return Int(c.seconds) + (c.attoseconds > 0 ? 1 : 0) }
}

public struct ExamList: Equatable, Sendable {
    public let chapters: [ExamChapter], running: Exam?, clock: ExamClock?
    public func subjects() -> [Subject] { [.physics, .chemistry, .maths].filter { s in chapters.contains { $0.subject == s } } }
    public func papers(of s: Subject) -> [Int] { Set(chapters.filter { $0.subject == s }.map(\.paper)).sorted() }
    public func chapters(of s: Subject, paper: Int) -> [ExamChapter] { chapters.filter { $0.subject == s && $0.paper == paper } }
}

public struct ExamPageOf<Row: Sendable>: Sendable { public let rows: [Row], next: Int?, chapters: [ExamChapter] }
public struct RetryCounts: Decodable, Equatable, Sendable {
    public struct InSubject: Decodable, Equatable, Sendable {
        public let subject: Subject, wrong: Int, skipped: Int, chapters: [ExamChapter]
        private enum Key: String, CodingKey { case subject, wrong, skipped, chapters }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); subject = Subject(server: try c.decode(String.self, forKey: .subject)); wrong = try c.decode(Int.self, forKey: .wrong); skipped = try c.decode(Int.self, forKey: .skipped); chapters = try c.decode([ExamChapter].self, forKey: .chapters) }
    }
    public let wrong: Int, skipped: Int, max: Int, subjects: [InSubject]
    /// How many questions a retry of this choice would hold.
    public func count(_ r: ExamRetry) -> Int {
        let s = r.subject.flatMap { s in subjects.first { $0.subject == s } }, c = r.chapter.flatMap { id in subjects.lazy.flatMap(\.chapters).first { $0.id == id } }
        let (w, k) = r.chapter != nil ? (c?.wrong ?? 0, c?.skipped ?? 0) : r.subject != nil ? (s?.wrong ?? 0, s?.skipped ?? 0) : (wrong, skipped)
        return Swift.min(self.max, r.which == .wrong ? w : r.which == .skipped ? k : w + k)
    }
}
public enum BookmarkSort: String, CaseIterable, Sendable { case newest, oldest, chapter }

/// Where an exam's addresses are. The exam bank of the batches has the same ones under its own name; the free bank only lists its own.
public struct ExamHome: Hashable, Sendable {
    public let attempts: String, questions: String, list: String
    public static let chapters = ExamHome(attempts: "chapter-exams", questions: "chapter-exams/questions", list: "chapter-exams"), bank = ExamHome(attempts: "exam-bank/exams", questions: "exam-bank/questions", list: "exam-bank"),
        free = ExamHome(attempts: "exam-bank/exams", questions: "exam-bank/questions", list: "free-bank")
}

extension API {
    private func patient(_ r: URLRequest, _ seconds: Double) -> URLRequest { var r = r; r.timeoutInterval = seconds; return r }
    struct Paged<T: Decodable>: Decodable { struct Meta: Decodable { let page: Int, has_more: Bool, chapters: [ExamChapter]? }; let data: [T], meta: Meta }

    public func examList(token: String) async throws -> ExamList {
        struct Raw: Decodable { struct Group: Decodable { let chapters: [ExamChapter] }; let groups: [Group], running: Exam?, server_now: String }
        let raw = try await read(Wrapped<Raw>.self, request("GET", "chapter-exams", token: token)).data
        return ExamList(chapters: raw.groups.flatMap(\.chapters), running: raw.running, clock: raw.running.map { ExamClock(deadline: $0.deadline, now: serverDate(raw.server_now) ?? .now, pausedAt: $0.pausedAt) })
    }
    public func exam(_ id: String, of home: ExamHome, token: String) async throws -> Exam { try await read(Wrapped<Exam>.self, patient(request("GET", "\(home.attempts)/\(id)", token: token), 15)).data }

    public enum Started: Sendable { case new(Exam), alreadyRunning(String) }
    func begin(_ r: URLRequest) async throws -> Started {
        struct Other: Decodable { let code: String?, attempt_id: String? }
        let (data, status) = try await transport(r)
        if status == 409, let o = try? JSONDecoder().decode(Other.self, from: data), o.code == "attempt_running", let id = o.attempt_id { return .alreadyRunning(id) }
        guard (200..<300).contains(status) else { throw APIError.refused(status: status, try? JSONDecoder().decode(Problem.self, from: data)) }
        do { return .new(try JSONDecoder().decode(Wrapped<Exam>.self, from: data).data) } catch { throw APIError.unreadable(status: status) }
    }
    public func startExam(chapter: String, token: String) async throws -> Started { try await begin(request("POST", "chapter-exams", token: token, body: ["chapter_id": chapter])) }
    public func startRetry(_ r: ExamRetry, token: String) async throws -> Started {
        var body: [String: any Sendable] = ["which": r.which.rawValue]
        if let c = r.chapter { body["chapter_id"] = c } else if let s = r.subject { body["subject"] = s.server }
        return try await begin(request("POST", "chapter-exams/retry", token: token, body: body))
    }
    public func retryCounts(token: String) async throws -> RetryCounts { try await read(Wrapped<RetryCounts>.self, request("GET", "chapter-exams/retry", token: token)).data }

    private static func picks(_ p: [String: Int?]) -> [String: any Sendable] { p.mapValues { v -> any Sendable in if let v { v } else { NSNull() } } }
    public func save(answer: Int?, to question: String, in exam: String, seconds: [String: Int] = [:], of home: ExamHome, token: String) async throws {
        _ = try await send(patient(request("PUT", "\(home.attempts)/\(exam)/answers/\(question)", token: token, body: QuestionTimes.add(seconds, to: Self.picks(["answer": answer]))), 15))
    }
    /// `isTimed`: the clock reached zero. The server answers with the exam still running when there is time left after all.
    public func handIn(_ exam: String, answers: [String: Int?], isTimed: Bool, seconds: [String: Int] = [:], of home: ExamHome, token: String) async throws -> Exam {
        try await read(Wrapped<Exam>.self, patient(request("POST", "\(home.attempts)/\(exam)/submit", token: token, body: QuestionTimes.add(seconds, to: ["answers": Self.picks(answers), "timed": isTimed])), 30)).data
    }
    public func pause(_ exam: String, answers: [String: Int?], seconds: [String: Int] = [:], of home: ExamHome, token: String) async throws -> Exam {
        try await read(Wrapped<Exam>.self, patient(request("POST", "\(home.attempts)/\(exam)/pause", token: token, body: QuestionTimes.add(seconds, to: ["answers": Self.picks(answers)])), 30)).data
    }
    public func resume(_ exam: String, of home: ExamHome, token: String) async throws -> Exam {
        try await read(Wrapped<Exam>.self, patient(request("POST", "\(home.attempts)/\(exam)/resume", token: token, body: [:]), 30)).data
    }

    public func examHistory(page: Int, token: String) async throws -> ExamPageOf<Exam> {
        let p = try await read(Paged<Exam>.self, request("GET", "chapter-exams/history", token: token, query: ["page": "\(page)"]))
        return .init(rows: p.data, next: p.meta.has_more ? p.meta.page + 1 : nil, chapters: [])
    }
    public func examBookmarks(_ sort: BookmarkSort, subject: Subject?, chapter: String?, page: Int, token: String) async throws -> ExamPageOf<ExamQuestion> {
        let p = try await read(Paged<ExamQuestion>.self, request("GET", "chapter-exams/bookmarks", token: token, query: ["sort": sort.rawValue, "subject": subject?.server, "chapter_id": chapter, "page": "\(page)"]))
        return .init(rows: p.data, next: p.meta.has_more ? p.meta.page + 1 : nil, chapters: p.meta.chapters ?? [])
    }
    public func bookmark(_ question: String, _ on: Bool, of home: ExamHome, token: String) async throws { _ = try await send(request(on ? "PUT" : "DELETE", "\(home.questions)/\(question)/bookmark", token: token)) }
    public func report(_ question: String, words: String, of home: ExamHome, token: String) async throws { _ = try await send(request("POST", "\(home.questions)/\(question)/reports", token: token, body: ["message": words])) }
    /// With a picture of what is meant.
    public func report(_ question: String, words: String, picture: Data, of home: ExamHome, token: String) async throws {
        let file = UploadForm.File(field: "image", name: "picture.jpg", type: "image/jpeg", source: .data(picture))
        _ = try await upload(UploadForm(fields: [("message", words)], files: [file]), to: "\(home.questions)/\(question)/reports", token: token) { _ in }
    }
    /// First word of the student's name on the leaderboards; off until they turn it on.
    public func showName(_ on: Bool, token: String) async throws { _ = try await send(request("PATCH", "me", token: token, body: ["show_name_on_leaderboard": on])) }

    /// The picture's bytes; when its link has run out, a fresh link first. The link carries its own permission, so the sign-in is never sent along.
    public func picture(_ p: ExamPicture, token: String) async throws -> Data {
        if p.isMembers { var r = try open(p.url); r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization"); return try await send(r) }
        if let d = try? await send(open(p.url)) { return d }
        // The signed link has run out. A picture of an own question has a place of its own for a new one.
        let new = try? await read(Wrapped<ExamPicture>.self, request("GET", "chapter-exams/pictures/\(p.id)", token: token))
        if let new { return try await send(open(new.data.url)) }
        return try await send(open(read(Wrapped<ExamPicture>.self, request("GET", "images/\(p.id)", token: token)).data.url))
    }
    func open(_ link: String) throws -> URLRequest {
        guard let u = URL(string: link, relativeTo: base), u.host() == base.host(), u.scheme == base.scheme else { throw APIError.unreadable(status: 200) }
        var r = URLRequest(url: u); speaks(&r); return r
    }
}
