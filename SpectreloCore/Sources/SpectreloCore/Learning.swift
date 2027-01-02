import Foundation

/// Everything the student is learning from, and where they stopped: the website's "My learning", in one answer.
public struct Learning: Decodable, Equatable, Sendable {
    public struct Next: Decodable, Equatable, Sendable {
        public let id: String, title: String, resumeAt: Double
        enum Key: String, CodingKey { case id, title, resume_at }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title); resumeAt = (try? c.decode(Double.self, forKey: .resume_at)) ?? 0 }
    }
    public struct Course: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, name: String, tutor: String?, lessons: Int, done: Int, next: Next?
        enum Key: String, CodingKey { case id, name, tutor, lessons, done, next }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name); tutor = try? c.decode(String.self, forKey: .tutor)
            lessons = (try? c.decode(Int.self, forKey: .lessons)) ?? 0; done = (try? c.decode(Int.self, forKey: .done)) ?? 0; next = try? c.decode(Next.self, forKey: .next)
        }
        public var isDone: Bool { lessons > 0 && done >= lessons }
        public var part: Double { lessons > 0 ? min(1, Double(done) / Double(lessons)) : 0 }
    }
    public struct Live: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, course: String, courseName: String, title: String, starts: Date?
        enum Key: String, CodingKey { case id, space_id, course, title, starts_at }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); course = try c.decode(String.self, forKey: .space_id); courseName = (try? c.decode(String.self, forKey: .course)) ?? ""
            title = try c.decode(String.self, forKey: .title); starts = (try? c.decode(String.self, forKey: .starts_at)).flatMap(serverDate)
        }
    }
    public struct Exam: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, course: String, courseName: String, title: String, opens: Date?, isOpen: Bool
        enum Key: String, CodingKey { case id, space_id, course, title, opens_at, open }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); course = try c.decode(String.self, forKey: .space_id); courseName = (try? c.decode(String.self, forKey: .course)) ?? ""
            title = try c.decode(String.self, forKey: .title); opens = (try? c.decode(String.self, forKey: .opens_at)).flatMap(serverDate); isOpen = (try? c.decode(Bool.self, forKey: .open)) ?? false
        }
    }
    public struct Read: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, title: String, page: Int?, pages: Int?
        /// How much is read; nil: not begun.
        public var percent: Int? { guard let page, let pages, page > 0, pages > 0 else { return nil }; return min(100, Int((100 * Double(page) / Double(pages)).rounded())) }
    }

    public let courses: [Course], goOn: Course?, live: Live?, exams: [Exam], books: [Read], batches: BatchList
    enum Key: String, CodingKey { case courses, next_live, exams, books; case goOn = "continue" }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func all<T: Decodable & Sendable>(_ k: Key, _: T.Type) -> [T] { ((try? c.decode([Lenient<T>].self, forKey: k)) ?? []).compactMap(\.value) }
        courses = all(.courses, Course.self); exams = all(.exams, Exam.self); books = all(.books, Read.self)
        goOn = (try? c.decode(Course.self, forKey: .goOn)).flatMap { $0.next == nil ? nil : $0 }; live = try? c.decode(Live.self, forKey: .next_live)
        batches = try BatchList(from: d)
    }
    /// Somebody new, with nothing yet.
    public init() { courses = []; goOn = nil; live = nil; exams = []; books = []; batches = BatchList() }
    public var isEmpty: Bool { courses.isEmpty && books.isEmpty && batches.isEmpty }
}

extension API {
    public func learning(token: String) async throws -> Learning { try await read(Wrapped<Learning>.self, request("GET", "me/learning", token: token)).data }
}
