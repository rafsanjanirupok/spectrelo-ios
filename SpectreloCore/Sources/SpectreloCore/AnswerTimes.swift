import Foundation

/// Where the student's time goes: by subject, chapter and topic, counted by the server from everything that was answered. What has
/// fewer answers than `needed` has no number, and that is never shown as zero.
public struct AnswerTimes: Decodable, Equatable, Sendable {
    /// `seconds`: the usual time for one question.
    public struct Stat: Decodable, Equatable, Sendable {
        public let answers: Int, timed: Int, right: Double?, seconds: Int?, isSlow: Bool
        public var percent: Int? { right.map { Int((min(1, max(0, $0)) * 100).rounded()) } }
        private enum Key: String, CodingKey { case answers, timed, right, seconds, speed }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); answers = c.soft(.answers) ?? 0; timed = c.soft(.timed) ?? 0; right = c.soft(.right); seconds = c.soft(.seconds); isSlow = c.softWords(.speed) == "slow" }
    }
    private enum Key: String, CodingKey { case key, title, code, paper, number, exam, topics, groups, weeks, chapters, from, to, answers, timed, min, subjects }
    public struct Topic: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, title: String, stat: Stat
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .key); title = c.softWords(.title) ?? ""; stat = try Stat(from: d) }
    }
    public struct Chapter: Decodable, Identifiable, Equatable, Sendable {
        /// Without a title: answers that belong to no chapter. `isExam`: a course exam that is in none, under its own name.
        public let id: String, title: String?, paper: Int?, number: Int?, isExam: Bool, stat: Stat, topics: [Topic]
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .key); title = c.softWords(.title); paper = c.soft(.paper); number = c.soft(.number)
            isExam = c.soft(.exam) ?? false; topics = c.softList(.topics); stat = try Stat(from: d)
        }
    }
    public struct Week: Decodable, Identifiable, Equatable, Sendable {
        public let from: String, to: String, stat: Stat; public var id: String { from }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); from = try c.decode(String.self, forKey: .from); to = try c.decode(String.self, forKey: .to); stat = try Stat(from: d) }
    }
    public enum Kind: String, CaseIterable, Sendable { case quickRight = "quick_right", slowRight = "slow_right", quickWrong = "quick_wrong", slowWrong = "slow_wrong" }
    public struct Group: Identifiable, Equatable, Sendable {
        public struct Most: Decodable, Equatable, Sendable { public let key: String, answers: Int }
        public let kind: Kind, answers: Int, most: [Most]; public var id: Kind { kind }
    }
    public struct InSubject: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, title: String, code: String?, stat: Stat, groups: [Group], weeks: [Week], chapters: [Chapter]
        private struct Raw: Decodable { let answers: Int, most: [Group.Most]; private enum Key: String, CodingKey { case answers, chapters }
            init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); answers = c.soft(.answers) ?? 0; most = c.softList(.chapters) } }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .key); title = c.softWords(.title) ?? c.softWords(.code) ?? ""; code = c.softWords(.code); stat = try Stat(from: d)
            let g = c.soft(.groups, [String: Raw].self); groups = g.map { g in Kind.allCases.map { Group(kind: $0, answers: g[$0.rawValue]?.answers ?? 0, most: g[$0.rawValue]?.most ?? []) } } ?? []
            weeks = c.softList(.weeks); chapters = c.softList(.chapters)
        }
        /// One of the four HSC subjects is named in the app's language; any other stands as the student wrote it.
        public var known: Subject? { ["physics", "chemistry", "biology", "higher_math"].contains(title) ? Subject(server: title) : nil }
        public func share(_ g: Group) -> Double { stat.timed > 0 ? min(1, Double(g.answers) / Double(stat.timed)) : 0 }

        public enum Change: Equatable, Sendable { case tooFew, same, faster(Int), slower(Int) }
        /// The first and the last week that have a time; under a tenth of difference is the same.
        public var change: Change {
            let all = weeks.compactMap(\.stat.seconds); guard all.count > 1, let a = all.first, let b = all.last else { return .tooFew }
            return abs(a - b) * 10 < a || a == b ? .same : b < a ? .faster(a - b) : .slower(b - a)
        }
    }
    public let needed: Int, answers: Int, timed: Int, subjects: [InSubject]
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); needed = c.soft(.min) ?? 5; answers = c.soft(.answers) ?? 0; timed = c.soft(.timed) ?? 0; subjects = try c.decode(ReadableList<InSubject>.self, forKey: .subjects).all }
}

extension API {
    /// nil: the server does not count this yet.
    public func answerTimes(days: Int, token: String) async throws -> AnswerTimes? {
        do { return try await read(Wrapped<AnswerTimes>.self, request("GET", "performance/times", token: token, query: ["days": String(days)])).data } catch APIError.refused(404, _) { return nil }
    }
}
