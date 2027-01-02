import Foundation

/// Questions of the own bank that belong together: several about one story, or several that share one list of answers.
public struct QuestionSet: Decodable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case story = "case", matching = "emq"
        public var most: Int { self == .story ? 8 : 10 }
        public static let fewest = 2
    }
    public let id: String, kind: Kind, title: String, stem: String, courseID: String?, course: PlanCourse?, count: Int
    public let options: [OwnQuestion.Option]
    /// Only when one set is asked for.
    public let questions: [OwnQuestion]
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); kind = Kind(rawValue: try c.must("kind")) ?? .story; title = try c.must("title"); stem = c.get("stem") ?? ""; course = c.get("course"); courseID = c.get("course_id") ?? course?.id
        options = c.list("options"); questions = c.list("questions"); count = c.get("questions_count") ?? questions.count
    }
}

/// A set as it is being written. It is saved whole, with all of its questions.
public struct QuestionSetDraft: Equatable, Sendable {
    public struct Item: Equatable, Identifiable, Sendable {
        public let id: Int
        public var question: OwnQuestionDraft
    }
    public enum Fault: Equatable, Sendable { case noTitle, noStory, noCourse, fewQuestions, fewOptions, noRight, noWords }
    public static let kinds: [OwnQuestion.Kind] = [.choice, .several, .trueFalse], letters = (97...122).map { String(UnicodeScalar($0)) }, fewestOptions = 3
    public let kind: QuestionSet.Kind, id: String?
    public var title = "", stem = "", course: String?, topic: String?, options: [OwnQuestion.Option] = [], items: [Item] = []
    public var corrects = false
    private var next = 0

    public init(_ kind: QuestionSet.Kind, course: String?) {
        self.kind = kind; id = nil; self.course = course
        if kind == .matching { options = Self.letters.prefix(3).map { .init(id: $0, text: "") } }
        add(); add()
    }
    public init(_ s: QuestionSet) {
        kind = s.kind; id = s.id; title = s.title; stem = s.stem; course = s.courseID; topic = s.questions.lazy.compactMap { $0.topic?.id }.first; options = s.options
        for q in s.questions { items.append(.init(id: next, question: OwnQuestionDraft(q))); next += 1 }
    }
    public var canAdd: Bool { items.count < kind.most }
    public mutating func add() { guard canAdd else { return }; items.append(.init(id: next, question: OwnQuestionDraft(course: course))); next += 1 }
    public mutating func remove(_ item: Int) { items.removeAll { $0.id == item } }
    public mutating func addOption() { let used = Set(options.map(\.id)); if let l = Self.letters.first(where: { !used.contains($0) }) { options.append(.init(id: l, text: "")) } }
    public mutating func removeOption(_ id: String) { options.removeAll { $0.id == id }; for i in items.indices { items[i].question.right.removeAll { $0 == id } } }

    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    private static func filled(_ all: [OwnQuestion.Option]) -> [OwnQuestion.Option] { all.compactMap { let t = trim($0.text); return t.isEmpty ? nil : .init(id: $0.id, text: t) } }
    /// The shared answers one can choose from now.
    public var choices: [OwnQuestion.Option] { Self.filled(options) }

    public var fault: Fault? {
        if Self.trim(title).isEmpty { return .noTitle }
        if Self.trim(stem).isEmpty { return .noStory }
        if course == nil { return .noCourse }
        if items.count < QuestionSet.Kind.fewest { return .fewQuestions }
        if kind == .matching, choices.count < Self.fewestOptions { return .fewOptions }
        if items.contains(where: { $0.question.cleanStem.isEmpty }) { return .noWords }
        if kind == .matching {
            let ids = Set(choices.map(\.id))
            if items.contains(where: { $0.question.right.first.map(ids.contains) != true }) { return .noRight }
        } else {
            for i in items where i.question.kind != .trueFalse {
                let all = Self.filled(i.question.options), ids = Set(all.map(\.id))
                if all.count < 2 { return .fewOptions }
                if !i.question.right.contains(where: ids.contains) { return .noRight }
            }
            if items.contains(where: { $0.question.right.isEmpty }) { return .noRight }
        }
        return nil
    }
    /// The right answer of a question that is there already was changed.
    public func changesKey(of s: QuestionSet) -> Bool { items.contains { i in s.questions.contains { $0.id == i.question.id && Set($0.key.right ?? []) != Set(i.question.right) } } }

    var body: [String: any Sendable] {
        func pack(_ o: [OwnQuestion.Option]) -> [[String: any Sendable]] { o.map { ["id": $0.id, "text": $0.text] } }
        var b: [String: any Sendable] = ["kind": kind.rawValue, "title": Self.trim(title), "stem": Self.trim(stem), "course_id": orNull(course), "topic_id": orNull(topic)]
        if kind == .matching { b["options"] = pack(choices) }
        if id != nil, corrects { b["key_correction"] = true }
        let all: [[String: any Sendable]] = items.map { i in
            let q = i.question, why = Self.trim(q.explanation)
            var x: [String: any Sendable] = ["stem": q.cleanStem, "explanation": orNull(why.isEmpty ? nil : why)]
            if let id = q.id { x["id"] = id }
            if kind == .matching { x["correct_option_id"] = orNull(q.right.first); return x }
            x["type"] = q.kind.rawValue
            if q.kind == .trueFalse { x["correct_option_ids"] = q.right; return x }
            let o = Self.filled(q.options), ids = Set(o.map(\.id))
            x["options"] = pack(o); x["correct_option_ids"] = q.right.filter(ids.contains)
            return x
        }
        b["questions"] = all
        return b
    }
}

extension API {
    public func questionSets(token: String) async throws -> [QuestionSet] { try await read(Wrapped<PlanRows<QuestionSet>>.self, request("GET", "case-sets", token: token)).data.rows }
    public func questionSet(_ id: String, token: String) async throws -> QuestionSet { try await read(Wrapped<QuestionSet>.self, request("GET", "case-sets/\(id)", token: token)).data }
    public func save(set d: QuestionSetDraft, token: String) async throws -> QuestionSet { try await plan(d.id == nil ? "POST" : "PUT", d.id.map { "case-sets/\($0)" } ?? "case-sets", d.body, as: QuestionSet.self, token: token) }
    /// Its questions go to the trash with it.
    public func delete(set id: String, token: String) async throws { try await plan("DELETE", "case-sets/\(id)", token: token) }
    public func restore(set id: String, token: String) async throws { try await plan("POST", "case-sets/\(id)/restore", token: token) }
}
