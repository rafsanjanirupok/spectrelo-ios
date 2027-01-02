import Foundation

/// A file or a page the class shares.
public struct ClassFile: Decodable, Identifiable, Hashable, Sendable {
    public let file: Lesson.File, label: String?, by: String?, at: Date?, isMine: Bool
    /// Seen only by its owner and the class rep until the rep lets it through.
    public let isWaiting: Bool
    /// A course's file may belong to one lesson; without one it is for the whole course.
    public let lesson: LessonName?
    public struct LessonName: Decodable, Hashable, Sendable { public let id: String, title: String; public init(id: String, title: String) { self.id = id; self.title = title } }
    public var id: String { file.id }
    /// For the whole course first, then lesson by lesson, in the order they come.
    public static func byLesson(_ all: [ClassFile]) -> [(lesson: LessonName?, files: [ClassFile])] {
        var order: [LessonName?] = [nil]; for f in all where !order.contains(f.lesson) { order.append(f.lesson) }
        return order.map { l in (l, all.filter { $0.lesson == l }) }.filter { !$0.1.isEmpty }
    }
    public init(from d: any Decoder) throws { let r = try RowReader(d); file = try Lesson.File(from: d); label = r.words("label"); by = r.words("uploader"); at = r.date("created_at"); isMine = r.flag("mine"); isWaiting = r.words("status") == "pending"; lesson = r.may("lesson") }

    /// Under the label the rep typed; those without one come last.
    public static func byLabel(_ all: [ClassFile]) -> [(label: String?, files: [ClassFile])] {
        Dictionary(grouping: all, by: \.label).sorted { a, b in b.key == nil ? a.key != nil : a.key.map { $0.localizedStandardCompare(b.key!) == .orderedAscending } ?? false }.map { ($0.key, $0.value) }
    }
}

/// A picture or a short recording under a question or an answer. Its address runs out.
public struct ClassMedia: Decodable, Hashable, Sendable {
    public let isVoice: Bool, seconds: Int?; let url: String
    public init(from d: any Decoder) throws { let r = try RowReader(d); url = try r.must("url"); isVoice = r.words("kind") == "voice"; seconds = r.may("seconds") }
}

public struct ClassQuestion: Decodable, Identifiable, Hashable, Sendable {
    public struct Answer: Decodable, Identifiable, Hashable, Sendable {
        /// `body` may be empty when there is only a picture or a recording.
        public let id: String, body: String, author: String?, isMine: Bool, mayRemove: Bool, isOfficial: Bool, at: Date?, media: ClassMedia?, hidden: String?
        public init(from d: any Decoder) throws {
            let r = try RowReader(d)
            id = try r.must("id"); body = r.may("body") ?? ""; author = r.words("author"); isMine = r.flag("mine"); mayRemove = r.flag("can_remove"); isOfficial = r.flag("official"); at = r.date("created_at"); media = r.may("media"); hidden = r.words("hidden_id")
        }
    }
    public let id: String, title: String, body: String?, author: String?, isMine: Bool, mayManage: Bool, media: ClassMedia?, at: Date?, hidden: String?
    /// About one lesson of a course; no new answers are taken once it is closed.
    public let lesson: String?, isClosed: Bool
    public var count: Int, helped: String?, answers: [Answer]?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id"); title = r.may("title") ?? ""; body = r.words("body"); author = r.words("author"); isMine = r.flag("mine"); mayManage = r.flag("can_manage"); media = r.may("media"); at = r.date("created_at"); hidden = r.words("hidden_id")
        lesson = r.words("lesson_id"); isClosed = r.flag("closed"); count = r.may("answer_count") ?? 0; helped = r.words("helped_answer_id"); answers = r.may("answers", [Maybe<Answer>].self)?.compactMap(\.value)
    }
}

/// The chapters of one subject, shared so that nobody has to type them again.
public struct ChapterList: Decodable, Identifiable, Hashable, Sendable {
    public struct Check: Decodable, Hashable, Sendable { public let name: String, isTutor: Bool, at: Date?
        public init(from d: any Decoder) throws { let r = try RowReader(d); name = try r.must("name"); isTutor = r.words("role") == "tutor"; at = r.date("at") }
    }
    private struct Chapter: Decodable { let name: String }
    public let id: String, course: String, chapters: [String], note: String?, by: String?, isMine: Bool, check: Check?, toAdd: Int, isInMyCourses: Bool, programme: String?, space: String?
    /// For the student's level. What is for others waits behind one quiet line.
    public let isFront: Bool, levels: [StudyStage]
    private struct Place: Decodable { let id: String }
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        isFront = r.may("front") ?? true; levels = StudyStage.read(r.may("levels"))
        id = try r.must("id"); course = try r.must("course_name"); chapters = r.list("items", of: Chapter.self).map(\.name); note = r.words("attribution"); by = r.words("shared_by"); isMine = r.flag("is_mine"); check = r.may("check"); toAdd = r.may("to_add") ?? 0; isInMyCourses = r.words("my_course_id") != nil; programme = r.words("programme"); space = r.may("space", Place.self)?.id
    }
}
public struct AddedChapters: Decodable, Equatable, Sendable { public let course: String, added: Int; private enum CodingKeys: String, CodingKey { case course = "course_name", added } }

/// The student's own attendance. Late counts as attended; excused hours are not counted at all.
public struct OwnAttendance: Decodable, Equatable, Sendable {
    public enum Mark: String, CaseIterable, Hashable, Sendable { case present, late, absent, excused }
    public struct Row: Decodable, Identifiable, Hashable, Sendable { public let id: String, day: String, title: String, starts: String?, mark: Mark?
        public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); day = try r.must("date"); title = r.may("title") ?? ""; starts = r.words("starts_at").map(ClassHour.short); mark = r.words("status").flatMap(Mark.init) }
    }
    public let counts: [Mark: Int], attended: Int, counted: Int, percent: Double?, rows: [Row]
    public init(from d: any Decoder) throws {
        let r = try RowReader(d), c: [String: Int] = r.may("counts") ?? [:]
        counts = Dictionary(uniqueKeysWithValues: Mark.allCases.map { ($0, c[$0.rawValue] ?? 0) }); attended = r.may("attended") ?? 0; counted = r.may("counted") ?? 0; percent = r.may("percent"); rows = r.list("rows")
    }
}

extension API {
    public func files(in space: String, token: String) async throws -> [ClassFile] { try await many(request("GET", "spaces/\(space)/files", token: token)) }
    /// One's own file that still waits.
    public func remove(file: String, in space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/files/\(file)", token: token)) }

    /// The newest hundred, or those under one lesson.
    public func questions(in space: String, lesson: String? = nil, token: String) async throws -> [ClassQuestion] { try await many(request("GET", "spaces/\(space)/questions", token: token, query: ["lesson": lesson])) }
    public func question(_ id: String, in space: String, token: String) async throws -> ClassQuestion { try await one(request("GET", "spaces/\(space)/questions/\(id)", token: token)) }
    public func ask(_ title: String, more: String, lesson: String? = nil, note: PostNote? = nil, in space: String, token: String) async throws -> ClassQuestion {
        if let note {
            let fields = [("title", title)] + (more.isEmpty ? [] : [("body", more)]) + (lesson.map { [("lesson_id", $0)] } ?? [])
            return try JSONDecoder().decode(Wrapped<ClassQuestion>.self, from: await upload(note.form(fields), to: "spaces/\(space)/questions", token: token) { _ in }).data
        }
        var body: [String: any Sendable] = ["title": title]; if !more.isEmpty { body["body"] = more }; if let lesson { body["lesson_id"] = lesson }
        return try await one(request("POST", "spaces/\(space)/questions", token: token, body: body))
    }
    public func answer(_ words: String, note: PostNote? = nil, question: String, in space: String, token: String) async throws {
        if let note { _ = try await upload(note.form(words.isEmpty ? [] : [("body", words)]), to: "spaces/\(space)/questions/\(question)/answers", token: token) { _ in }; return }
        _ = try await send(request("POST", "spaces/\(space)/questions/\(question)/answers", token: token, body: ["body": words]))
    }
    public func remove(question: String, answer: String? = nil, in space: String, token: String) async throws { _ = try await send(request("DELETE", "spaces/\(space)/questions/\(question)" + (answer.map { "/answers/\($0)" } ?? ""), token: token)) }
    /// nil takes the mark off again.
    public func helped(_ answer: String?, question: String, in space: String, token: String) async throws { _ = try await send(request("PUT", "spaces/\(space)/questions/\(question)/helped", token: token, body: ["answer_id": answer.map { $0 as any Sendable } ?? NSNull()])) }
    /// The link is signed, so it is used exactly as it came, with the sign-in.
    public func bytes(of m: ClassMedia, token: String) async throws -> Data { var r = try open(m.url); r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization"); return try await send(r) }

    public func chapterLists(in space: String, token: String) async throws -> [ChapterList] { try await many(request("GET", "spaces/\(space)/syllabi", token: token)) }
    public func add(chapters list: String, in space: String, token: String) async throws -> AddedChapters { try await one(request("POST", "spaces/\(space)/syllabi/\(list)/add", token: token, body: [:])) }
    public func attendance(in space: String, token: String) async throws -> OwnAttendance {
        struct Mine: Decodable { let mine: OwnAttendance }
        return try await (one(request("GET", "spaces/\(space)/attendance", token: token)) as Mine).mine
    }
}

/// A photo or a voice note that goes with a question or an answer in a class.
public struct PostNote: Equatable, Sendable {
    public static let mostBytes = 5 * 1_048_576
    public let data: Data
    /// nil: a photo.
    public let seconds: Int?
    public init(photo: Data) { data = photo; seconds = nil }
    public init(voice: Data, seconds: Int) { data = Self.common(voice); self.seconds = seconds }
    /// The phone signs its recordings with Apple's own mark ("M4A "), which the server does not know as audio/mp4. The same sound under the plain mark of an audio book is known everywhere.
    static func common(_ d: Data) -> Data {
        var d = Data(d); if d.count > 12, d[4..<8] == Data("ftyp".utf8), d[8..<12] == Data("M4A ".utf8) { d.replaceSubrange(8..<12, with: Data("M4B ".utf8)) }
        return d
    }
    func form(_ fields: [(String, String)]) -> UploadForm {
        UploadForm(fields: fields + (seconds.map { [("media_seconds", "\($0)")] } ?? []), files: [.init(field: "media", name: seconds == nil ? "photo.jpg" : "voice.m4a", type: seconds == nil ? "image/jpeg" : "audio/mp4", source: .data(data))])
    }
}
