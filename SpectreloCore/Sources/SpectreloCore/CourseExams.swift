import Foundation

/// A photographed page of a handwritten answer.
public struct AnswerPage: Decodable, Equatable, Sendable, Identifiable {
    public let id: String, clientID: String, width: Double, height: Double, isRemoved: Bool, url: String
    enum CodingKeys: String, CodingKey { case id, width, height, url; case clientID = "client_id", isRemoved = "removed" }
}

/// An exam a tutor or Spectrelo set for one course or batch.
public struct CourseExam: Decodable, Identifiable, Equatable, Sendable {
    public enum Status: Equatable, Sendable { case draft, scheduled, open, closed, withdrawn, takenDown, other }
    public struct Best: Decodable, Equatable, Sendable { public let score: Double?, provisional: Bool }
    public let id: String, course: String, title: String, instructions: String?, status: Status, isOpen: Bool, isKeyOut: Bool
    public let opensAt: Date?, closesAt: Date?, minutes: Int?, photoMinutes: Int, hasWritten: Bool, hasBoard: Bool
    public let count: Int, marks: Double, tries: Int, used: Int, left: Int, running: String?, best: Best?, sittings: [CoursePaper]
    enum Key: String, CodingKey {
        case id, title, instructions, status, open, leaderboard, best
        case space_id, key_visible, opens_at, closes_at, time_limit_minutes, photo_minutes, has_written, question_count, max_marks, max_attempts, attempts_used, attempts_left, running_attempt_id, my_attempts
    }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func date(_ k: Key) -> Date? { (try? c.decode(String.self, forKey: k)).flatMap(serverDate) }
        id = try c.decode(String.self, forKey: .id); course = try c.decode(String.self, forKey: .space_id); title = try c.decode(String.self, forKey: .title)
        instructions = try? c.decode(String.self, forKey: .instructions)
        status = switch try c.decode(String.self, forKey: .status) { case "draft": .draft; case "scheduled": .scheduled; case "open": .open; case "closed": .closed; case "withdrawn": .withdrawn; case "taken_down": .takenDown; default: .other }
        isOpen = (try? c.decode(Bool.self, forKey: .open)) ?? false; isKeyOut = (try? c.decode(Bool.self, forKey: .key_visible)) ?? false
        opensAt = date(.opens_at); closesAt = date(.closes_at); minutes = try? c.decode(Int.self, forKey: .time_limit_minutes)
        photoMinutes = (try? c.decode(Int.self, forKey: .photo_minutes)) ?? 0; hasWritten = (try? c.decode(Bool.self, forKey: .has_written)) ?? false; hasBoard = (try? c.decode(Bool.self, forKey: .leaderboard)) ?? false
        count = (try? c.decode(Int.self, forKey: .question_count)) ?? 0; marks = (try? c.decode(Double.self, forKey: .max_marks)) ?? 0
        tries = (try? c.decode(Int.self, forKey: .max_attempts)) ?? 1; used = (try? c.decode(Int.self, forKey: .attempts_used)) ?? 0; left = (try? c.decode(Int.self, forKey: .attempts_left)) ?? 0
        running = try? c.decode(String.self, forKey: .running_attempt_id); best = try? c.decode(Best.self, forKey: .best)
        sittings = ((try? c.decode([Lenient<CoursePaper>].self, forKey: .my_attempts)) ?? []).compactMap(\.value)
    }
}

public struct CourseQuestion: Decodable, Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case one, several, trueFalse, written }
    public struct Option: Decodable, Identifiable, Equatable, Sendable { public let id: String, text: String }
    private struct Pictures: Decodable { let stem: ExamPicture?, options: [String: ExamPicture]?, explanation: ExamPicture?
        enum CodingKeys: String, CodingKey { case stem, options, explanation }
        init(from d: any Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); stem = try? c.decode(ExamPicture.self, forKey: .stem); options = try? c.decode([String: ExamPicture].self, forKey: .options); explanation = try? c.decode(ExamPicture.self, forKey: .explanation) }
    }
    public let id: String, kind: Kind, stem: String, options: [Option], marks: Double
    /// Only once the answers are out.
    public let right: Set<String>, model: String?, why: String?
    public let picture: ExamPicture?, optionPictures: [String: ExamPicture], whyPicture: ExamPicture?
    enum Key: String, CodingKey { case key, type, stem, options, marks, correct_option_ids, model_answer, explanation, pictures }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .key); stem = try c.decode(String.self, forKey: .stem); options = (try? c.decode([Option].self, forKey: .options)) ?? []; marks = (try? c.decode(Double.self, forKey: .marks)) ?? 0
        kind = switch try c.decode(String.self, forKey: .type) { case "multiple_correct": .several; case "true_false": .trueFalse; case "short_answer": .written; default: options.isEmpty ? .written : .one }
        right = Set((try? c.decode([String].self, forKey: .correct_option_ids)) ?? []); model = try? c.decode(String.self, forKey: .model_answer); why = try? c.decode(String.self, forKey: .explanation)
        let p = try? c.decode(Pictures.self, forKey: .pictures); picture = p?.stem; optionPictures = p?.options ?? [:]; whyPicture = p?.explanation
    }
}
public struct CourseAnswer: Decodable, Equatable, Sendable {
    public var selected: [String], text: String
    public init(selected: [String] = [], text: String = "") { self.selected = selected; self.text = text }
    enum CodingKeys: String, CodingKey { case selected, text }
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); selected = (try? c.decode([String].self, forKey: .selected)) ?? []; text = (try? c.decode(String.self, forKey: .text)) ?? "" }
    public var isEmpty: Bool { selected.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
public struct CourseMark: Decodable, Equatable, Sendable { public let result: String?, score: Double? }

/// One sitting: while it runs the questions, afterwards what became of it. In a list only its numbers.
public struct CoursePaper: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, number: Int, isRunning: Bool, isMarked: Bool, score: Double?, marks: Double, isProvisional: Bool, deadline: Date?, now: Date?, photosUntil: Date?
    public let handedIn: Date?, isAuto: Bool, isTakenDown: Bool, isKeyOut: Bool
    public let answers: [String: CourseAnswer], comments: [String: String], photos: [String: [AnswerPage]], questions: [CourseQuestion], given: [String: CourseMark]
    /// Seconds by question. nil: not timed, which is not zero.
    public let times: [String: Int]?
    enum Key: String, CodingKey { case id, number, status, score, provisional, answers, comments, photos, questions, marks, max_marks, deadline_at, server_now, photo_until, submitted_at, auto_submitted, taken_down, key_visible, seconds }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self), status = try c.decode(String.self, forKey: .status)
        func date(_ k: Key) -> Date? { (try? c.decode(String.self, forKey: k)).flatMap(serverDate) }
        func on(_ k: Key) -> Bool { (try? c.decode(Bool.self, forKey: k)) ?? false }
        id = try c.decode(String.self, forKey: .id); number = (try? c.decode(Int.self, forKey: .number)) ?? 1; isRunning = status == "running"; isMarked = status == "marked"
        score = try? c.decode(Double.self, forKey: .score); marks = (try? c.decode(Double.self, forKey: .max_marks)) ?? 0; isProvisional = on(.provisional)
        deadline = date(.deadline_at); now = date(.server_now); photosUntil = date(.photo_until); handedIn = date(.submitted_at); isAuto = on(.auto_submitted); isTakenDown = on(.taken_down); isKeyOut = on(.key_visible)
        answers = (try? c.decode([String: CourseAnswer].self, forKey: .answers)) ?? [:]; comments = (try? c.decode([String: String].self, forKey: .comments)) ?? [:]
        photos = (try? c.decode([String: [AnswerPage]].self, forKey: .photos)) ?? [:]; given = (try? c.decode([String: CourseMark].self, forKey: .marks)) ?? [:]
        times = QuestionTimes.read(c, .seconds)
        // A question that cannot be read must not vanish without a word: the exam is then not shown at all.
        questions = try c.decodeIfPresent([CourseQuestion].self, forKey: .questions) ?? []
    }
}
public struct CourseBoard: Decodable, Equatable, Sendable {
    public struct Row: Decodable, Equatable, Sendable { public let place: Int, name: String?, score: Double, me: Bool }
    public struct Me: Decodable, Equatable, Sendable { public let place: Int, score: Double }
    public let rows: [Row], me: Me?, marks: Double
    enum CodingKeys: String, CodingKey { case rows, me; case marks = "max_marks" }
}

extension API {
    private func at(_ course: String, _ exam: String) -> String { "spaces/\(course)/exams/\(exam)" }
    public static func sittingPath(_ e: CourseExam, _ paper: String) -> String { "spaces/\(e.course)/exams/\(e.id)/attempts/\(paper)" }
    public func courseExams(of course: String, token: String) async throws -> [CourseExam] { try await read(Wrapped<[Lenient<CourseExam>]>.self, request("GET", "spaces/\(course)/exams", token: token)).data.compactMap(\.value).filter { $0.status != .draft } }
    public func courseExam(_ id: String, of course: String, token: String) async throws -> CourseExam { try await read(Wrapped<CourseExam>.self, request("GET", at(course, id), token: token)).data }
    public func sit(_ e: CourseExam, token: String) async throws -> CoursePaper { try await read(Wrapped<CoursePaper>.self, request("POST", at(e.course, e.id) + "/attempts", token: token, body: [:])).data }
    public func coursePaper(_ id: String, of e: CourseExam, token: String) async throws -> CoursePaper { try await read(Wrapped<CoursePaper>.self, request("GET", Self.sittingPath(e, id), token: token)).data }
    public func save(_ a: CourseAnswer, to q: CourseQuestion, in paper: String, seconds: [String: Int] = [:], of e: CourseExam, token: String) async throws {
        _ = try await send(request("PUT", Self.sittingPath(e, paper) + "/answers/\(q.id)", token: token, body: q.kind == .written ? ["text": a.text] : QuestionTimes.add(seconds, to: ["selected": a.selected])))
    }
    public func handIn(_ paper: String, seconds: [String: Int] = [:], of e: CourseExam, token: String) async throws -> CoursePaper { try await read(Wrapped<CoursePaper>.self, request("POST", Self.sittingPath(e, paper) + "/submit", token: token, body: QuestionTimes.add(seconds, to: [:]))).data }
    public func courseBoard(of e: CourseExam, token: String) async throws -> CourseBoard { try await read(Wrapped<CourseBoard>.self, request("GET", at(e.course, e.id) + "/leaderboard", token: token)).data }

    // MARK: Photographed pages, the same for a course exam and for a written set sent to a teacher

    private struct Photos: Decodable { let photos: [String: [AnswerPage]]
        enum CodingKeys: String, CodingKey { case photos }
        init(from d: any Decoder) throws { photos = (try? d.container(keyedBy: CodingKeys.self).decode([String: [AnswerPage]].self, forKey: .photos)) ?? [:] } // none is an empty list
    }
    public func pages(at sitting: String, token: String) async throws -> [String: [AnswerPage]] { try await read(Wrapped<Photos>.self, request("GET", sitting, token: token)).data.photos }
    public func add(page jpeg: Data, named client: String, to question: String, at sitting: String, token: String) async throws -> AnswerPage {
        let form = UploadForm(fields: [("client_id", client)], files: [.init(field: "photo", name: "page.jpg", type: "image/jpeg", source: .data(jpeg))])
        let d = try await upload(form, to: "\(sitting)/answers/\(question)/photos", token: token) { _ in }
        do { return try JSONDecoder().decode(Wrapped<AnswerPage>.self, from: d).data } catch { throw APIError.unreadable(status: 201) }
    }
    public func order(pages ids: [String], of question: String, at sitting: String, token: String) async throws { _ = try await send(request("PUT", "\(sitting)/answers/\(question)/photos", token: token, body: ["ids": ids])) }
    public func remove(_ p: AnswerPage, token: String) async throws { var r = try page(p, token); r.httpMethod = "DELETE"; do { _ = try await send(r) } catch APIError.refused(404, _) {} }
    public func bytes(of p: AnswerPage, token: String) async throws -> Data { try await send(page(p, token)) }
    private func page(_ p: AnswerPage, _ token: String) throws -> URLRequest { var r = try open(p.url); r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization"); r.setValue("application/json", forHTTPHeaderField: "Accept"); return r }
}
