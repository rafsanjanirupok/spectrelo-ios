import Foundation

// A course's lessons as whoever runs the course sees them: drafts too, what stands behind the video, and who has finished what.

public struct TaughtLesson: Decodable, Identifiable, Hashable, Sendable {
    /// An upload that stopped half way: the same file goes on from there.
    public struct Upload: Decodable, Hashable, Sendable { public let size: Int, received: Int }
    public let lesson: Lesson, kind: LessonDraft.Kind, address: String?, isPreview: Bool, upload: Upload?
    public var id: String { lesson.id }
    public init(from d: any Decoder) throws {
        lesson = try Lesson(from: d); let r = try RowReader(d)
        kind = r.words("video_kind").flatMap(LessonDraft.Kind.init) ?? .nothing; address = r.words("video_url"); isPreview = r.flag("free_preview"); upload = r.may("upload")
    }
}
/// All of them. A row that cannot be read stops the whole answer: the order is sent back complete, so nothing may be missing from it.
public struct CourseLessons: Equatable, Sendable {
    public var rows: [TaughtLesson]
    public var sections: [Course.Section]
    /// In MB: one video, and all videos of the course.
    public let videoLimit: Int, courseLimit: Int, used: Int
    /// Every heading, also one with nothing under it yet. The lessons without a heading come first.
    public var groups: [(section: Course.Section?, lessons: [TaughtLesson])] {
        let known = Set(sections.map(\.id)), free = rows.filter { !known.contains($0.lesson.section ?? "") }
        return (free.isEmpty ? [] : [(nil, free)]) + sections.map { s in (s, rows.filter { $0.lesson.section == s.id }) }
    }
    /// The lessons named in `part` change places among themselves; every other lesson keeps its own.
    public static func arranged(_ all: [String], _ part: [String]) -> [String] {
        let mine = part.filter(all.contains), set = Set(mine); var next = mine.makeIterator()
        return all.map { set.contains($0) ? next.next() ?? $0 : $0 }
    }
}

/// A lesson being written. When one is changed only what is different is sent.
public struct LessonDraft: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case nothing = "none", upload, embed, file }
    public var title = ""
    public var text = ""
    public var kind = Kind.nothing
    public var address = ""
    /// For a link to a video file: they may show it to their students.
    public var hasRight = false
    public var minutes = ""
    public var section: String?
    public var isPreview = false
    public var publishes = true
    /// The length read from a video on the phone.
    public var seconds: Int?
    public init() {}
    /// Only from a lesson that was opened: the list does not bring its text.
    public init(_ l: TaughtLesson, sections: [Course.Section]) {
        title = l.lesson.title; text = l.lesson.body ?? ""; kind = l.kind; address = l.address ?? ""; isPreview = l.isPreview; publishes = !l.lesson.isDraft
        minutes = l.lesson.seconds.map { String(max(1, Int((Double($0) / 60).rounded()))) } ?? ""; section = sections.contains { $0.id == l.lesson.section } ? l.lesson.section : nil
    }
    private static func cut(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    var link: String { let l = Self.cut(address); return l.isEmpty || l.contains("://") ? l : "https://" + l }
    /// Any digits; nothing written is no length. nil: it cannot be read.
    var length: Int?? {
        let t = Self.cut(minutes); guard !t.isEmpty else { return .some(nil) }
        let d = t.map { $0.wholeNumberValue ?? -1 }; guard t.count <= 4, d.allSatisfy({ (0...9).contains($0) }) else { return nil }
        let n = d.reduce(0) { $0 * 10 + $1 }; return (1...1440).contains(n) ? .some(n * 60) : nil
    }
    private var isLinked: Bool { kind == .embed || kind == .file }
    private func hasNewVideo(_ old: LessonDraft?) -> Bool { guard let old else { return kind != .nothing }; return kind != old.kind || isLinked && link != old.link }
    /// The right to show a file is asked for when that file is new, and each time it is replaced.
    /// An uploaded video needs its file, unless the lesson has one already.
    public func isReady(from old: LessonDraft?, hasVideo: Bool = false) -> Bool {
        guard !Self.cut(title).isEmpty else { return false }
        if kind == .upload { return hasVideo || old?.kind == .upload }
        guard isLinked else { return true }
        return link.lowercased().hasPrefix("https://") && link.count > 10 && length != nil && (kind != .file || hasRight || !hasNewVideo(old))
    }
    /// The video that was uploaded is deleted by this change.
    public func dropsVideo(from old: LessonDraft?) -> Bool { old?.kind == .upload && kind != .upload }
    func sent(from old: LessonDraft?) -> [String: any Sendable] {
        var b: [String: any Sendable] = [:]
        if title != old?.title { b["title"] = Self.cut(title) }
        if text != old?.text ?? "" { let t = Self.cut(text); b["body"] = orNull(t.isEmpty ? nil : t) }
        if hasNewVideo(old), kind != .upload {
            b["video_kind"] = kind.rawValue; b["video_url"] = orNull(isLinked ? link : nil); if kind == .file { b["rights"] = true }
        }
        if let s = seconds, kind == .upload { if s != old?.seconds { b["duration_seconds"] = s } }
        else if minutes != old?.minutes ?? "" || kind == .nothing && old?.kind != .nothing && old != nil, let l = length { b["duration_seconds"] = orNull(kind == .nothing ? nil : l) }
        if section != old?.section { b["section_id"] = orNull(section) }
        if isPreview != old?.isPreview ?? false { b["free_preview"] = isPreview }
        // A lesson that is out stays out: the server knows no way back but archiving.
        if let old { if publishes, !old.publishes { b["published"] = true } } else { b["published"] = publishes }
        return b
    }
}
/// A heading being named or moved. One that is left out is gone, and its lessons stand at the start.
public struct SectionDraft: Identifiable, Equatable, Sendable {
    public let id = UUID()
    let server: String?
    public var title: String
    public init(_ title: String = "") { server = nil; self.title = title }
    public init(_ s: Course.Section) { server = s.id; title = s.title }
    public var isReady: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public static func == (a: Self, b: Self) -> Bool { a.server == b.server && a.title == b.title }
    var sent: [String: any Sendable] { var b: [String: any Sendable] = ["title": title.trimmingCharacters(in: .whitespacesAndNewlines)]; if let server { b["id"] = server }; return b }
}

/// How far one student is with one lesson.
public struct LessonWatcher: Decodable, Equatable, Sendable {
    public let name: String?, isDone: Bool, percent: Int?
    public init(from d: any Decoder) throws { let r = try RowReader(d); name = r.words("name"); isDone = r.flag("done"); percent = r.may("percent", Double.self).map { min(100, max(0, Int($0.rounded()))) } }
}
/// How far one student is with the course.
public struct StudentProgress: Decodable, Equatable, Sendable {
    public let name: String?, lessons: Int, exams: Int, last: Date?
    public init(from d: any Decoder) throws { let r = try RowReader(d); name = r.words("name"); lessons = r.may("lessons_done") ?? 0; exams = r.may("exams_done") ?? 0; last = r.date("last_active") }
}
public struct CourseProgress: Equatable, Sendable { public let students: [StudentProgress], lessons: Int }

extension API {
    private struct Meta: Decodable { let max_video_mb: Int?, course_video_mb: Int?, used_video_bytes: Int? }
    private struct All: Decodable { let data: [TaughtLesson], meta: Meta? }
    private struct Headed: Decodable { let lesson_sections: [Course.Section]? }
    private func path(_ course: String, _ lesson: String) -> String { "spaces/\(course)/lessons/\(lesson)" }

    /// The lessons and their headings, both complete or not at all.
    public func taughtLessons(of course: String, token: String) async throws -> CourseLessons {
        async let a: All = read(All.self, request("GET", "spaces/\(course)/lessons", token: token)), b: Headed = one(request("GET", "spaces/\(course)", token: token))
        let (l, h) = try await (a, b)
        return CourseLessons(rows: l.data, sections: h.lesson_sections ?? [], videoLimit: l.meta?.max_video_mb ?? 300, courseLimit: l.meta?.course_video_mb ?? 2048, used: l.meta?.used_video_bytes ?? 0)
    }
    public func taughtLesson(_ id: String, of course: String, token: String) async throws -> TaughtLesson { try await one(request("GET", path(course, id), token: token)) }
    public func add(lesson d: LessonDraft, to course: String, token: String) async throws -> TaughtLesson { try await one(request("POST", "spaces/\(course)/lessons", token: token, body: d.sent(from: nil))) }
    public func change(lesson id: String, from old: LessonDraft, to new: LessonDraft, of course: String, token: String) async throws -> TaughtLesson { try await one(request("PATCH", path(course, id), token: token, body: new.sent(from: old))) }
    /// The course is told of it once.
    public func publish(lesson id: String, of course: String, token: String) async throws -> TaughtLesson { try await one(request("PATCH", path(course, id), token: token, body: ["published": true])) }
    /// It cannot come back: its video, files and links are deleted with it.
    public func archive(lesson id: String, of course: String, token: String) async throws { _ = try await send(request("DELETE", path(course, id), token: token)) }
    /// These lessons stand in this order now. The full list is read again first, so a lesson added elsewhere keeps its place.
    public func arrange(_ part: [String], in course: String, token: String) async throws {
        let all = try await read(All.self, request("GET", "spaces/\(course)/lessons", token: token)).data.map(\.id)
        _ = try await send(request("PUT", "spaces/\(course)/lessons/order", token: token, body: ["ids": CourseLessons.arranged(all, part)]))
    }
    public func save(sections all: [SectionDraft], of course: String, token: String) async throws -> [Course.Section] { try await one(request("PUT", "spaces/\(course)/lessons/sections", token: token, body: ["sections": all.map(\.sent)])) }
    /// A JPEG of at most 600 KB.
    public func set(picture: Data, lesson id: String, of course: String, token: String) async throws {
        _ = try await upload(UploadForm(files: [.init(field: "image", name: "lesson.jpg", type: "image/jpeg", source: .data(picture))]), to: path(course, id) + "/thumbnail", token: token) { _ in }
    }
    public func removePicture(ofLesson id: String, of course: String, token: String) async throws { _ = try await send(request("DELETE", path(course, id) + "/thumbnail", token: token)) }
    public func watchers(ofLesson id: String, of course: String, token: String) async throws -> [LessonWatcher] { try await many(request("GET", path(course, id) + "/finished", token: token)) }
    public func progress(in course: String, token: String) async throws -> CourseProgress {
        struct Count: Decodable { let lessons: Int? }
        struct Answer: Decodable { let data: [Maybe<StudentProgress>], meta: Count? }
        let a = try await read(Answer.self, request("GET", "spaces/\(course)/students", token: token))
        return CourseProgress(students: a.data.compactMap(\.value), lessons: a.meta?.lessons ?? 0)
    }
}
