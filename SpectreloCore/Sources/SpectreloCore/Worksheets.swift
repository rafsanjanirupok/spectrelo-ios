import Foundation

/// A sheet for a chapter: its aims, own questions, space to write and a picture. It is filled in here or on paper.
public struct Worksheet: Decodable, Identifiable, Equatable, Sendable {
    public struct Block: Codable, Identifiable, Equatable, Sendable {
        public enum Kind: String, Codable, CaseIterable, Sendable { case aims = "objectives", question, lines, box, picture = "image" }
        public enum Room: String, Codable, CaseIterable, Sendable {
            case s, m, l
            public var rows: Int { switch self { case .s: 3; case .m: 6; case .l: 11 } }
            /// On paper, in millimetres.
            public var height: Double { switch self { case .s: 30; case .m: 60; case .l: 110 } }
        }
        public var id: String
        public var kind: Kind
        public var question: String?
        public var lines = 5
        public var room = Room.m
        public var label = ""
        public init(_ kind: Kind, question: String? = nil, id: String = UUID().uuidString.lowercased()) { self.id = id; self.kind = kind; self.question = question }
        public init(from d: any Decoder) throws {
            let c = try d.plan()
            id = try c.must("id"); kind = try c.must("type"); question = c.get("question_id"); lines = c.get("lines") ?? 5; room = c.get("size") ?? .m; label = c.get("label") ?? ""
        }
        public var takesAnswer: Bool { kind == .question || kind == .lines || kind == .box }
        var body: [String: any Sendable] {
            var b: [String: any Sendable] = ["id": id, "type": kind.rawValue]
            let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
            switch kind {
            case .question: b["question_id"] = orNull(question)
            case .lines: b["lines"] = min(30, max(1, lines)); if !l.isEmpty { b["label"] = l }
            case .box: b["size"] = room.rawValue; if !l.isEmpty { b["label"] = l }
            case .aims, .picture: break
            }
            return b
        }
    }
    /// The words, or the options: "a:t" and "a:f" for true and false statements.
    public struct Answer: Codable, Equatable, Sendable {
        public var text = "", options: [String] = []
        public static let most = 5000
        public init(text: String = "", options: [String] = []) { self.text = text; self.options = options }
        public init(from d: any Decoder) throws { let c = try d.plan(); text = c.get("text") ?? ""; options = c.list("option_ids") }
        public func encode(to e: any Encoder) throws { var c = e.container(keyedBy: PlanKey.self); try c.encode(text, forKey: "text"); try c.encode(options, forKey: "option_ids") }
        var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        public var isEmpty: Bool { words.isEmpty && options.isEmpty }
        func same(as o: Answer) -> Bool { words == o.words && options.sorted() == o.options.sorted() }
        var body: [String: any Sendable] { var b: [String: any Sendable] = [:]; if !words.isEmpty { b["text"] = String(text.prefix(Self.most)) }; if !options.isEmpty { b["option_ids"] = options }; return b }
    }
    public typealias Answers = [String: Answer]
    public struct Goal: Decodable, Identifiable, Equatable, Sendable { public let id: String, text: String }

    public let id: String, title: String, instructions: String, course: PlanCourse?, courseID: String?, topic: PlanTask.Topic?, topicID: String?
    public let blocks: [Block], asked: Int, done: Int, toAnswer: Int, isShown: Bool, isAway: Bool
    public let version: Int, answers: Answers, goals: [Goal], questions: [String: OwnQuestion], picture: OwnPicture?
    /// A picture from before sources were asked for. It can only be replaced.
    public let hasOldPicture: Bool, changed: Date?
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); title = c.get("title") ?? ""; instructions = c.get("instructions") ?? ""; course = c.get("course"); courseID = c.get("course_id"); topic = c.get("topic"); topicID = c.get("topic_id")
        blocks = c.list("blocks"); asked = c.get("questions_count") ?? 0; done = c.get("answered_count") ?? 0; toAnswer = c.get("answerable_count") ?? 0
        isShown = c.get("revealed") ?? false; isAway = (c.get("archived_at") as String?) != nil; version = c.get("version") ?? 1
        answers = c.map("answers"); goals = c.list("objectives"); questions = c.map("questions"); picture = c.get("image"); hasOldPicture = (c.get("image_url") as String?) != nil; changed = (c.get("updated_at") as String?).flatMap(serverDate)
    }
    /// 1, 2, 3 … in the order of the sheet.
    public var numbers: [String: Int] { Dictionary(blocks.filter { $0.kind == .question }.enumerated().map { ($1.id, $0 + 1) }) { a, _ in a } }
    public func question(_ b: Block) -> OwnQuestion? { b.question.flatMap { questions[$0] } }

    public enum Mark: Sendable { case right, wrong, empty }
    /// For the student alone, after the answers are shown. nil: nobody can mark it but the student.
    public static func mark(_ q: OwnQuestion, _ a: Answer?) -> Mark? {
        if q.kind == .sum {
            guard let key = q.key.sum, let right = key.answer else { return nil }
            guard let words = a?.words, !words.isEmpty else { return .empty }
            guard let v = OwnNumber.read(words, unit: q.sum?.unit) else { return .wrong }
            let room = max(0, key.isPercent ? abs(right) * key.tolerance / 100 : key.tolerance)
            return abs(v - right) <= room + 1e-9 * max(1, abs(right)) ? .right : .wrong
        }
        guard let key = q.key.right, !q.options.isEmpty, q.kind == .statements || !key.isEmpty else { return nil }
        guard let given = a?.options, !given.isEmpty else { return .empty }
        if q.kind == .statements { return PracticeStatementMarks(q, PracticeResponse(selected: given)).right == q.options.count ? .right : .wrong }
        return Set(given) == Set(key) ? .right : .wrong
    }
    public func score(_ all: Answers) -> (right: Int, of: Int) {
        let marks = blocks.compactMap { b in question(b).flatMap { Self.mark($0, all[b.id]) } }
        return (marks.count { $0 == .right }, marks.count)
    }
    /// Without empty ones, and without parts that are no longer on the sheet.
    public func clean(_ all: Answers) -> Answers { let there = Set(blocks.filter(\.takesAnswer).map(\.id)); return all.filter { there.contains($0.key) && !$0.value.isEmpty } }
    public static func same(_ a: Answers, _ b: Answers) -> Bool { a.count == b.count && a.allSatisfy { k, v in b[k].map { v.same(as: $0) } ?? false } }

    /// Two devices wrote. `base` is what this phone last saw of the server. Written answers keep both; a choice is the other device's.
    public static func merge(base: Answers, mine: Answers, theirs: Answers) -> (answers: Answers, both: [String]) {
        var all: Answers = [:], both: [String] = []
        for id in Set(base.keys).union(mine.keys).union(theirs.keys) {
            let b = base[id] ?? Answer(), m = mine[id] ?? Answer(), t = theirs[id] ?? Answer()
            var out = m
            if m.same(as: b) || m.same(as: t) { out = t } else if !t.same(as: b) {
                both.append(id)
                if m.words.isEmpty || t.words.contains(m.words) { out.text = t.text } else if !t.words.isEmpty, !m.words.contains(t.words) { out.text = String((t.words + "\n\n" + m.words).prefix(Answer.most)) }
                if !t.options.isEmpty { out.options = t.options }
            }
            if !out.isEmpty { all[id] = out }
        }
        return (all, both.sorted())
    }
}

public struct WorksheetDraft: Equatable, Sendable {
    public let id: String?
    public var title = "", instructions = "", course: String?, topic: String?, blocks: [Worksheet.Block] = [Worksheet.Block(.aims, id: "aims")]
    public init(course: String? = nil, topic: String? = nil) { id = nil; self.course = course; self.topic = topic }
    public init(_ w: Worksheet) { id = w.id; title = w.title; instructions = w.instructions; course = w.courseID; topic = w.topicID; blocks = w.blocks }
    public static let most = 60
    public var isReady: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public var chosen: Set<String> { Set(blocks.compactMap(\.question)) }
    /// A new question stands after the last one, or at the end.
    public mutating func toggle(question q: String) {
        if chosen.contains(q) { blocks.removeAll { $0.question == q }; return }
        let at = blocks.lastIndex { $0.kind == .question }.map { $0 + 1 } ?? blocks.count; blocks.insert(Worksheet.Block(.question, question: q), at: at)
    }
    public mutating func move(_ i: Int, by n: Int) { let to = i + n; if blocks.indices.contains(i), blocks.indices.contains(to) { blocks.swapAt(i, to) } }
    var body: [String: any Sendable] {
        let i = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["title": title.trimmingCharacters(in: .whitespacesAndNewlines), "instructions": orNull(i.isEmpty ? nil : i), "course_id": orNull(course), "topic_id": orNull(topic), "blocks": blocks.map(\.body)]
    }
}

/// Answers the server does not have yet, with what they were written against.
public struct WorksheetWaiting: Codable, Equatable, Sendable {
    public let base: Worksheet.Answers, answers: Worksheet.Answers
    public init(base: Worksheet.Answers, answers: Worksheet.Answers) { self.base = base; self.answers = answers }
}

extension AwayThing { public init(_ w: Worksheet) { self.init(id: w.id, name: w.title, isAway: w.isAway) } }

extension API {
    /// The ones that were put away are with them.
    public func worksheets(token: String) async throws -> [Worksheet] { try await read(Wrapped<PlanRows<Worksheet>>.self, request("GET", "worksheets", token: token, query: ["include_archived": "1"])).data.rows }
    public func worksheet(_ id: String, token: String) async throws -> Worksheet { try await read(Wrapped<Worksheet>.self, request("GET", "worksheets/\(id)", token: token)).data }
    public func save(worksheet d: WorksheetDraft, token: String) async throws -> Worksheet { try await plan(d.id == nil ? "POST" : "PATCH", d.id.map { "worksheets/\($0)" } ?? "worksheets", d.body, as: Worksheet.self, token: token) }
    public struct WorksheetKept: Decodable, Sendable {
        public let answers: Worksheet.Answers, version: Int
        public init(from d: any Decoder) throws { let c = try d.plan(); answers = c.map("answers"); version = c.get("version") ?? 1 }
    }
    /// Refused with "version_conflict" when another device was first.
    public func answer(worksheet id: String, _ a: Worksheet.Answers, version: Int, token: String) async throws -> WorksheetKept {
        let all: [String: any Sendable] = a.mapValues(\.body)
        return try await plan("PUT", "worksheets/\(id)/answers", ["version": version, "answers": all], as: WorksheetKept.self, token: token)
    }
    public func show(worksheet id: String, _ on: Bool, token: String) async throws -> Worksheet { try await plan("POST", "worksheets/\(id)/reveal", ["revealed": on], as: Worksheet.self, token: token) }
    /// nil takes the picture off the sheet. It stays among the student's pictures.
    public func put(picture: String?, on id: String, token: String) async throws -> Worksheet {
        guard let picture else { try await plan("DELETE", "worksheets/\(id)/image", token: token); return try await worksheet(id, token: token) }
        return try await plan("PATCH", "worksheets/\(id)", ["image_id": picture], as: Worksheet.self, token: token)
    }
}
