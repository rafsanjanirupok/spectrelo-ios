import Foundation

/// The student's batches, as their list shows them.
public struct BatchRow: Decodable, Identifiable, Hashable, Sendable {
    public enum State: Hashable, Sendable { case running, later, over }
    public let id: String, title: String, state: State, starts: Date?, ends: Date?, endLabel: String?
    /// Pre-registered: when enrolling opens.
    public let enrolls: Date?
    enum Key: String, CodingKey { case enroll_opens_at, id, title, starts_at, ends_at, end_label, upcoming, archived }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func date(_ k: Key) -> Date? { (try? c.decode(String.self, forKey: k)).flatMap(serverDate) }
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title); starts = date(.starts_at); ends = date(.ends_at); endLabel = try? c.decode(String.self, forKey: .end_label); enrolls = date(.enroll_opens_at)
        state = (try? c.decode(Bool.self, forKey: .upcoming)) == true ? .later : (try? c.decode(Bool.self, forKey: .archived)) == true ? .over : .running
    }
}
/// `mentoring`: the batches this person is the mentor of.
public struct BatchList: Decodable, Equatable, Sendable {
    public let mine: [BatchRow], waiting: [BatchRow], mentoring: [BatchRow]
    enum Key: String, CodingKey { case batches, preregistered, mentoring }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func rows(_ k: Key) -> [BatchRow] { ((try? c.decode([Lenient<BatchRow>].self, forKey: k)) ?? []).compactMap(\.value) }
        mine = rows(.batches); waiting = rows(.preregistered); mentoring = rows(.mentoring)
    }
    public init() { mine = []; waiting = []; mentoring = [] }
    public var isEmpty: Bool { mine.isEmpty && waiting.isEmpty && mentoring.isEmpty }
}

/// A batch's own home: what is inside, who the mentor is, the plan of the week, and how far the student is.
public struct Batch: Decodable, Identifiable, Equatable, Sendable {
    public enum Stage: String, Sendable { case prereg, enrolling, running, ended }
    public struct Bank: Decodable, Equatable, Sendable, Identifiable { public struct Counts: Decodable, Equatable, Sendable { public let mcq: Int, cq: Int }; public let id: String, kind: String?, counts: Counts }
    public struct Books: Decodable, Equatable, Sendable { public let count: Int, folder: String?; enum CodingKeys: String, CodingKey { case count; case folder = "folder_id" } }
    public struct Plan: Decodable, Equatable, Sendable { public let id: String, title: String, body: String }
    public struct Next: Decodable, Equatable, Sendable { public let id: String, title: String }
    public struct Live: Decodable, Equatable, Sendable {
        public let id: String, title: String, starts: Date, ends: Date, opens: Date?, isRoom: Bool
        enum Key: String, CodingKey { case id, title, starts_at, ends_at, join_opens_at, provider }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title)
            func date(_ k: Key) throws -> Date { guard let t = serverDate(try c.decode(String.self, forKey: k)) else { throw DecodingError.dataCorruptedError(forKey: k, in: c, debugDescription: "no date") }; return t }
            starts = try date(.starts_at); ends = try date(.ends_at); opens = try? date(.join_opens_at); isRoom = (try? c.decode(String.self, forKey: .provider)) == "room"
        }
    }
    public struct Recording: Decodable, Equatable, Sendable, Identifiable {
        public let id: String, title: String, held: Date?
        enum Key: String, CodingKey { case lesson_id, title, held_at }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .lesson_id); title = try c.decode(String.self, forKey: .title); held = (try? c.decode(String.self, forKey: .held_at)).flatMap(serverDate) }
    }
    /// The course the batch's lessons are in.
    public struct Home: Decodable, Equatable, Sendable {
        public let id: String, name: String, lessons: Int, done: Int, next: Next?, plan: Plan?, live: Live?, recordings: [Recording]
        /// What the course has beside its lessons: a part that is off or empty is not shown.
        public let hasQuestions: Bool, hasFiles: Bool, hasNotices: Bool
        private struct Has: Decodable { let questions: Bool?, files: Bool?, notices: Bool? }
        enum Key: String, CodingKey { case id, name, lessons, done, next_lesson, plan, next_live, recordings, has }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
            lessons = (try? c.decode(Int.self, forKey: .lessons)) ?? 0; done = (try? c.decode(Int.self, forKey: .done)) ?? 0
            next = try? c.decode(Next.self, forKey: .next_lesson); plan = try? c.decode(Plan.self, forKey: .plan); live = try? c.decode(Live.self, forKey: .next_live)
            recordings = ((try? c.decode([Lenient<Recording>].self, forKey: .recordings)) ?? []).compactMap(\.value)
            let has = try? c.decode(Has.self, forKey: .has); hasQuestions = has?.questions ?? false; hasFiles = has?.files ?? false; hasNotices = has?.notices ?? false
        }
    }
    /// What the batch gives, group by group, in the server's order. `isOpen`: what the gate of that thing answers this student now.
    public struct Inside: Decodable, Equatable, Sendable, Identifiable {
        public struct Thing: Decodable, Equatable, Sendable, Identifiable {
            public let id: String, title: String, isOpen: Bool, bank: String?, type: String?, subject: String?, questions: Int?, mcq: Int, cq: Int, lessons: Int, done: Int
            private enum Key: String, CodingKey { case id, title, name, open, bank, type, subject, questions, counts, lessons, done }
            private struct Counts: Decodable { let mcq: Int?, cq: Int? }
            public init(from d: any Decoder) throws {
                let c = try d.container(keyedBy: Key.self)
                id = try c.decode(String.self, forKey: .id); title = c.softWords(.title) ?? c.softWords(.name) ?? ""; isOpen = c.soft(.open) ?? false; bank = c.softWords(.bank); type = c.softWords(.type); subject = c.softWords(.subject); questions = c.soft(.questions)
                let n = c.soft(.counts, Counts.self); mcq = n?.mcq ?? 0; cq = n?.cq ?? 0; lessons = c.soft(.lessons) ?? 0; done = c.soft(.done) ?? 0
            }
        }
        /// "ebooks", "exams", "questions", "courses"; one from next year shows the names of its things.
        public let id: String
        public let books: [String], things: [Thing], count: Int, open: Int
        private enum Key: String, CodingKey { case kind, count, open, ids, items }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .kind); things = c.softList(.items)
            var seen = Set<String>(); books = c.softList(.ids, String.self).filter { seen.insert($0).inserted }
            count = c.soft(.count) ?? max(books.count, things.count); open = c.soft(.open) ?? things.count(where: \.isOpen)
        }
    }
    private struct Paid: Decodable { let state: String, can_pay: Bool?, due_at: String?, pauses_at: String?, released_at: String? }

    public let id: String, title: String, stage: Stage?, isAdmin: Bool, starts: Date?, ends: Date?, endLabel: String?, readableUntil: Date?, paidUntil: Date?
    public let mentor: String?, about: String?, cover: String?, books: Books?, banks: [Bank], home: Home?, month: Product.Month?
    /// Switched on for this batch, or with something in it to read. A server that says nothing of it has both.
    public let hasChat: Bool, hasMentorTalk: Bool
    /// Nil: an older server, which names only the books and the banks.
    public let inside: [Inside]?
    enum Key: String, CodingKey { case id, title, stage, as_admin, starts_at, ends_at, end_label, archive_until, paid_until, mentor, mentor_bio, cover_url, ebooks, exam_bank, exam_banks, home, month, chat, messages, inside }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        inside = c.soft(.inside, ReadableList<Inside>.self)?.all
        func date(_ k: Key) -> Date? { (try? c.decode(String.self, forKey: k)).flatMap(serverDate) }
        func words(_ k: Key) -> String? { (try? c.decode(String.self, forKey: k)).flatMap { $0.isEmpty ? nil : $0 } }
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title); stage = words(.stage).flatMap(Stage.init); isAdmin = (try? c.decode(Bool.self, forKey: .as_admin)) ?? false
        starts = date(.starts_at); ends = date(.ends_at); endLabel = words(.end_label); readableUntil = date(.archive_until); paidUntil = date(.paid_until)
        mentor = words(.mentor); about = words(.mentor_bio); cover = words(.cover_url); books = try? c.decode(Books.self, forKey: .ebooks); home = try? c.decode(Home.self, forKey: .home)
        let all = ((try? c.decode([Lenient<Bank>].self, forKey: .exam_banks)) ?? []).compactMap(\.value); banks = all.isEmpty ? (try? c.decode(Bank.self, forKey: .exam_bank)).map { [$0] } ?? [] : all
        hasChat = (try? c.decode(Bool.self, forKey: .chat)) ?? true; hasMentorTalk = (try? c.decode(Bool.self, forKey: .messages)) ?? true
        month = (try? c.decode(Paid.self, forKey: .month)).flatMap { m in Product.Month.State(rawValue: m.state).map { .init(state: $0, canPay: m.can_pay ?? false, due: m.due_at.flatMap(serverDate), pauses: m.pauses_at.flatMap(serverDate), released: m.released_at.flatMap(serverDate)) } }
    }
}

/// What is said in a batch: to everybody in it, or between one student and the mentor.
public struct BatchTalk: Decodable, Equatable, Sendable {
    public struct Message: Decodable, Identifiable, Equatable, Sendable {
        /// nil body: it was removed.
        public let id: String, body: String?, author: String?, isMine: Bool, isMentor: Bool, mayRemove: Bool, at: Date?
        enum Key: String, CodingKey { case id, body, author, mine, mentor, can_remove, created_at }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); body = try? c.decode(String.self, forKey: .body); author = try? c.decode(String.self, forKey: .author)
            func on(_ k: Key) -> Bool { (try? c.decode(Bool.self, forKey: k)) ?? false }
            isMine = on(.mine); isMentor = on(.mentor); mayRemove = on(.can_remove); at = (try? c.decode(String.self, forKey: .created_at)).flatMap(serverDate)
        }
    }
    public var messages: [Message], hasOlder: Bool, mayPost: Bool, isMentor: Bool
    /// The batch names a mentor. When it does not, not a word is said about one.
    public let isNamed: Bool
    enum Key: String, CodingKey { case messages, more, can_post, moderator, named }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self); messages = try c.decode([Message].self, forKey: .messages)
        hasOlder = (try? c.decode(Bool.self, forKey: .more)) ?? false; mayPost = (try? c.decode(Bool.self, forKey: .can_post)) ?? false; isMentor = (try? c.decode(Bool.self, forKey: .moderator)) ?? false; isNamed = (try? c.decode(Bool.self, forKey: .named)) ?? true
    }
}
public struct MentorThread: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, student: String?, last: String?, isLastMine: Bool, at: Date?
    enum Key: String, CodingKey { case id, student, last, last_mine, at }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); student = try? c.decode(String.self, forKey: .student); last = try? c.decode(String.self, forKey: .last)
        isLastMine = (try? c.decode(Bool.self, forKey: .last_mine)) ?? false; at = (try? c.decode(String.self, forKey: .at)).flatMap(serverDate)
    }
}
/// Which conversation of a batch: everybody's, the student's own with the mentor, or one student's as the mentor sees it.
public enum BatchRoom: Hashable, Sendable {
    case all, mentor, student(String)
    var path: String { switch self { case .all: "chat"; case .mentor: "mentor"; case .student(let id): "threads/\(id)" } }
}

extension API {
    public func batch(_ id: String, token: String) async throws -> Batch { try await read(Wrapped<Batch>.self, request("GET", "me/batches/\(id)", token: token)).data }
    public func talk(_ r: BatchRoom, of batch: String, before: String? = nil, token: String) async throws -> BatchTalk { try await read(Wrapped<BatchTalk>.self, request("GET", "me/batches/\(batch)/\(r.path)" + (before.map { "?before=\($0)" } ?? ""), token: token)).data }
    public func say(_ words: String, in r: BatchRoom, of batch: String, token: String) async throws { _ = try await send(request("POST", "me/batches/\(batch)/\(r.path)", token: token, body: ["body": words])) }
    public func threads(of batch: String, token: String) async throws -> [MentorThread] { try await read(Wrapped<[MentorThread]>.self, request("GET", "me/batches/\(batch)/threads", token: token)).data }
    public func removeMessage(_ id: String, of batch: String, token: String) async throws { _ = try await send(request("DELETE", "me/batches/\(batch)/messages/\(id)", token: token)) }
    public func reportMessage(_ id: String, of batch: String, _ why: ReportReason, token: String) async throws { _ = try await send(request("POST", "me/batches/\(batch)/messages/\(id)/report", token: token, body: ["reason": why.rawValue])) }
    /// The mentor: the author of this message cannot write in the batch for three months.
    public func quiet(_ id: String, of batch: String, token: String) async throws { _ = try await send(request("PUT", "me/batches/\(batch)/messages/\(id)/mute", token: token, body: ["on": true])) }
}
