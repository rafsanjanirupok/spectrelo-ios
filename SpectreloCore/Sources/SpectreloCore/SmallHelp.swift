import Foundation

// The smaller things AI drafts for a student. Each goes through our own server, which holds the yes, the daily limit and the budget; nothing here is kept until the student says so.

/// "Plan my day": up to three pieces of study for what is left of today. Only a draft.
public struct DayDraft: Decodable, Sendable {
    public enum Activity: String, Sendable { case review, practice, read }
    public struct Block: Decodable, Sendable, Identifiable {
        /// Made here and the same through every try, so a lost answer never makes two tasks.
        public let id = UUID().uuidString.lowercased()
        public var title: String
        public var minutes: Int
        public var start: String?
        public var isChosen = true
        public let activity: Activity?, topic: String?, course: String?
        public init(from d: any Decoder) throws {
            let r = try RowReader(d)
            title = try r.must("title"); minutes = r.may("minutes") ?? 25; start = r.words("start").map { String($0.prefix(5)) }
            activity = r.words("activity").flatMap(Activity.init); topic = r.words("topic_id"); course = r.words("course_id")
        }
        public var isReady: Bool { isChosen && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    public struct Slot: Decodable, Sendable, Hashable { public let start: String, end: String }
    public var blocks: [Block]
    public let date: String, slots: [Slot], topics: [String: String], made: String?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        blocks = r.list("blocks"); date = try r.must("date"); slots = r.list("slots"); topics = r.may("topics") ?? [:]; made = r.words("generated_at")
    }
    public var words: String { blocks.map(\.title).joined(separator: "\n") }
}

/// This week next to the last one: a short note, one thing to look at, and the numbers behind them.
public struct WeekNote: Decodable, Sendable {
    public struct Number: Decodable, Sendable {
        public let label: String, isShare: Bool, now: Double?, before: Double?, value: Double?
        public init(from d: any Decoder) throws {
            struct Part: Decodable { let value: Double? }
            let r = try RowReader(d)
            label = try r.must("label"); isShare = r.words("kind") == "accuracy"; value = r.may("value")
            now = r.may("this_week", Double.self) ?? r.may("this_week", Part.self)?.value
            before = r.may("last_week", Double.self) ?? r.may("last_week", Part.self)?.value
        }
    }
    public let isTooEarly: Bool, note: String?, focus: String?, behind: [String], numbers: [String: Number], made: String?, wasSaved: Bool
    public init(from d: any Decoder) throws {
        struct Focus: Decodable { let text: String, metric_ids: [String]? }
        let r = try RowReader(d), f = r.may("focus", Focus.self)
        isTooEarly = r.words("status") == "too_little_data"; note = r.words("note"); focus = f?.text; behind = f?.metric_ids ?? []
        numbers = (r.may("metrics", [String: Maybe<Number>].self) ?? [:]).compactMapValues(\.value); made = r.words("generated_at"); wasSaved = r.flag("cached")
    }
    public var words: String { [note, focus].compactMap { $0 }.joined(separator: "\n") }
}

/// The debrief of a practice exam in words. `key` and `questions` say which line of numbers it belongs to.
public struct MockWord: Decodable, Sendable, Hashable {
    public let key: String, text: String, questions: [String]
    public init(from d: any Decoder) throws { let r = try RowReader(d); key = try r.must("key"); text = try r.must("text"); questions = r.list("question_ids") }
}

/// What the student wrote for one part next to the marking points. No marks: those stay the student's own.
public struct ComparedPart: Decodable, Sendable, Identifiable {
    public let id: String, isAnswered: Bool, has: [String], misses: [String], unsure: [String]
    public init(from d: any Decoder) throws {
        struct Point: Decodable { let text: String }
        let r = try RowReader(d); func texts(_ k: String) -> [String] { r.list(k, of: Point.self).map(\.text) }
        id = try r.must("id"); isAnswered = r.flag("answered"); has = texts("covered"); misses = texts("missed"); unsure = texts("unsure")
    }
}

/// Tags, how hard, and the chapter that fits a question the student wrote.
public struct QuestionHints: Decodable, Sendable {
    public let tags: [String], difficulty: Int?, chapter: String?, chapterName: String?
    public init(from d: any Decoder) throws {
        struct Topic: Decodable { let id: String, name: String }
        let r = try RowReader(d), t = r.may("topic", Topic.self); tags = r.list("tags"); difficulty = r.may("difficulty"); chapter = t?.id; chapterName = t?.name
    }
}

/// A word of the dictionary in simple words. Written by AI, checked by nobody.
public struct WordExplained: Decodable, Sendable {
    public let term: String, language: String, text: String
}

/// What the student's own files say about a doubt. It is a proposal until they take it as their answer.
public struct DoubtAnswer: Decodable, Sendable {
    public enum Missing: String, Sendable { case nothing = "no_match", notAnswered = "not_in_passages", notReadable = "nothing_indexed" }
    public let answer: CitedAnswer?, missing: Missing?, asked: String?
    public init(from d: any Decoder) throws {
        struct Meta: Decodable { let found: Bool, reason: String? }
        struct Row: Decodable { let ai_proposal: Proposal? }
        let r = try RowReader(d), m: Meta = try r.must("meta"), p = r.may("data", Row.self)?.ai_proposal
        answer = m.found ? p?.answer : nil; asked = p?.asked; missing = answer != nil ? nil : m.reason.flatMap(Missing.init) ?? .nothing
    }
    private struct Proposal: Decodable {
        let answer: CitedAnswer, asked: String?
        init(from d: any Decoder) throws { answer = try CitedAnswer(from: d); asked = try RowReader(d).words("question_text") }
    }
}
extension CitedAnswer {
    /// As words the student can change: the numbers in brackets lead to the files named below.
    public var draft: String {
        let said = claims.map { c in ([c.text] + (c.cites.isEmpty ? [] : [c.cites.map { "[\($0)]" }.joined()])).joined(separator: " ") }.joined(separator: "\n")
        let from = citations.map { c in
            if case .page(_, let page, _) = c.place { return "[\(c.n)] \(c.title), \(page)" }
            return "[\(c.n)] \(c.title)"
        }
        return from.isEmpty ? said : said + "\n\n" + from.joined(separator: "\n")
    }
}

extension API {
    public func draftDay(token: String) async throws -> DayDraft { try await read(Wrapped<DayDraft>.self, slow(request("POST", "insights/morning-plan", token: token))).data }
    /// The same week asked twice gives the same note without using a request; `fresh` asks anew.
    public func weekNote(fresh: Bool = false, token: String) async throws -> WeekNote {
        try await read(Wrapped<WeekNote>.self, slow(request("POST", "insights/weekly-note", token: token, body: ["refresh": fresh]))).data
    }
    public func word(mock id: String, token: String) async throws -> [MockWord] {
        struct Lines: Decodable { let lines: [MockWord] }
        return try await read(Wrapped<Lines>.self, slow(request("POST", "ai/mock-debrief/\(id)", token: token))).data.lines
    }
    public func compare(_ question: String, answers: [String: String], token: String) async throws -> [ComparedPart] {
        struct Parts: Decodable { let parts: [ComparedPart] }
        return try await read(Wrapped<Parts>.self, slow(request("POST", "ai/structured/compare", token: token, body: ["question_id": question, "answers": answers]))).data.parts
    }
    public func hints(for words: String, answer: String?, course: String, token: String) async throws -> QuestionHints {
        try await read(Wrapped<QuestionHints>.self, slow(request("POST", "ai/question-meta", token: token, body: ["course_id": course, "stem": String(words.prefix(5000)), "answer": orNull(answer.map { String($0.prefix(5000)) })]))).data
    }
    public func explain(word slug: String, language: String, token: String) async throws -> WordExplained {
        try await read(Wrapped<WordExplained>.self, slow(request("POST", "ai/dictionary/\(slug)/explain", token: token, body: ["language": language]))).data
    }
    /// Into the student's own glossary, marked as written by AI.
    public func keep(word slug: String, _ w: WordExplained, token: String) async throws {
        _ = try await send(request("POST", "ai/dictionary/\(slug)/glossary", token: token, body: ["text": w.text, "language": w.language]))
    }
    public func askBooks(about doubt: String, token: String) async throws -> DoubtAnswer { try await read(DoubtAnswer.self, slow(request("POST", "doubts/\(doubt)/ask-books", token: token))) }
    /// The student's own words, or the proposal as they changed it: the doubt is solved with it.
    public func take(answer: String, to doubt: String, token: String) async throws { _ = try await send(request("POST", "doubts/\(doubt)/ask-books/confirm", token: token, body: ["resolution": String(answer.prefix(10_000))])) }
    public func dropAnswer(to doubt: String, token: String) async throws { _ = try await send(request("DELETE", "doubts/\(doubt)/ask-books", token: token)) }
    /// A help to remember, beside a question of one's own: no new version of it.
    public func keep(memory words: String, with question: String, token: String) async throws {
        _ = try await send(request("PUT", "questions/\(question)/mnemonic", token: token, body: ["mnemonic": String(words.prefix(1000))]))
    }
}
