import Foundation

/// How many first answers were right. The server gives a number only when there are enough of them.
public struct FirstTries: Decodable, Equatable, Sendable {
    public let value: Double?, count: Int, right: Int, partly: Int, wrong: Int
    private enum Key: String, CodingKey { case value, n, correct, partial, incorrect, state }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        count = c.soft(.n) ?? 0; right = c.soft(.correct) ?? 0; partly = c.soft(.partial) ?? 0; wrong = c.soft(.incorrect) ?? 0
        value = c.softWords(.state) == "ok" ? c.soft(.value, Double.self).map { min(1, max(0, $0)) } : nil
    }
}

/// The student's results over some days, counted by the server.
public struct ResultsOverview: Decodable, Equatable, Sendable {
    public struct SelfMarked: Decodable, Equatable, Sendable {
        public let value: Double?, count: Int
        private enum Key: String, CodingKey { case value, n, state }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); count = c.soft(.n) ?? 0; value = c.softWords(.state) == "ok" ? c.soft(.value) : nil }
    }
    public struct Chapter: Identifiable, Equatable, Sendable { public let id: String, name: String, course: String?, tries: Int, right: Double, value: Double? }
    public struct Course: Identifiable, Equatable, Sendable { public let id: String, name: String, colour: String?, first: FirstTries, practised: Int, chapters: Int }
    public struct Day: Decodable, Equatable, Sendable {
        public let date: String, answers: Int, first: Int, right: Int
        private enum Key: String, CodingKey { case date, answers, fresh, fresh_correct }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); date = try c.decode(String.self, forKey: .date); answers = c.soft(.answers) ?? 0; first = c.soft(.fresh) ?? 0; right = c.soft(.fresh_correct) ?? 0 }
    }
    public let days: Int, needed: Int, first: FirstTries, lastWeek: FirstTries?, selfMarked: SelfMarked?, later: FirstTries?, laterHours: Int
    public let due: Int, repeated: Int, minutes: Int, readingMinutes: Int, answers: Int, questions: Int, activeDays: Int, shownFirst: Int, practised: Int, chapters: Int, openDoubts: Int
    public let weak: [Chapter], tooFew: [Chapter], courses: [Course], byChapter: [Chapter]?, daily: [Day]

    private struct Named: Decodable { let id: String, name: String, course_id: String?, colour: String? }
    private struct WeakRow: Decodable { let topic: Named, n: Int?, correct: Double?, accuracy: Double?
        var chapter: Chapter { Chapter(id: topic.id, name: topic.name, course: topic.course_id, tries: n ?? 0, right: correct ?? 0, value: accuracy) } }
    private struct ChapterRow: Decodable { let topic: Named, fresh_accuracy: FirstTries
        var chapter: Chapter { Chapter(id: topic.id, name: topic.name, course: nil, tries: fresh_accuracy.count, right: Double(fresh_accuracy.right), value: fresh_accuracy.value) } }
    private struct Covered: Decodable { let practised: Int?, covered: Int?, total: Int? }
    private struct CourseRow: Decodable { let course: Named, fresh_accuracy: FirstTries, coverage: Covered? }
    private struct Pair: Decodable { let weak: [Chapter], few: [Chapter]; private enum Key: String, CodingKey { case weak, too_few }
        init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); weak = c.softList(.weak, WeakRow.self).map(\.chapter); few = c.softList(.too_few, WeakRow.self).map(\.chapter) } }
    private enum Key: String, CodingKey { case window, min_sample, fresh_accuracy, fresh_accuracy_7, self_rated_recall, delayed_recall, review, recurring_mistakes, weak_topics, study_time, totals, coverage, open_doubts, by_course, by_topic, daily }
    private enum Inner: String, CodingKey { case days, due, minutes, reading_minutes, answers, questions, active_days, revealed, total, delay_hours }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func number(_ k: Key, _ i: Inner) -> Int { (try? c.nestedContainer(keyedBy: Inner.self, forKey: k)).flatMap { $0.soft(i) } ?? 0 }
        first = try c.decode(FirstTries.self, forKey: .fresh_accuracy); lastWeek = c.soft(.fresh_accuracy_7); selfMarked = c.soft(.self_rated_recall); later = c.soft(.delayed_recall); laterHours = number(.delayed_recall, .delay_hours)
        days = number(.window, .days); needed = c.soft(.min_sample) ?? 5; due = number(.review, .due); repeated = c.soft(.recurring_mistakes) ?? 0
        minutes = number(.study_time, .minutes); readingMinutes = number(.study_time, .reading_minutes)
        answers = number(.totals, .answers); questions = number(.totals, .questions); activeDays = number(.totals, .active_days); shownFirst = number(.totals, .revealed); openDoubts = number(.open_doubts, .total)
        let covered = c.soft(.coverage, Covered.self); practised = covered?.covered ?? covered?.practised ?? 0; chapters = covered?.total ?? 0
        let w = c.soft(.weak_topics, Pair.self); weak = w?.weak ?? []; tooFew = w?.few ?? []
        courses = c.softList(.by_course, CourseRow.self).map { Course(id: $0.course.id, name: $0.course.name, colour: $0.course.colour, first: $0.fresh_accuracy, practised: $0.coverage?.covered ?? $0.coverage?.practised ?? 0, chapters: $0.coverage?.total ?? 0) }
        byChapter = c.soft(.by_topic, ReadableList<ChapterRow>.self)?.all.map(\.chapter); daily = c.softList(.daily)
    }

    /// The one sentence above the numbers. `about` is how many of ten new questions were right at the first try.
    public enum Meaning: Equatable, Sendable {
        case nothing(needed: Int), few(more: Int)
        case about(Int, Trend)
        public enum Trend: Sendable { case none, better, lower, same }
    }
    public var meaning: Meaning {
        guard let v = first.value else { return first.count == 0 ? .nothing(needed: needed) : .few(more: max(1, needed - first.count)) }
        // The last week says something about the way only beside a longer time, and only when it has enough answers itself.
        let trend: Meaning.Trend = if days > 7, let w = lastWeek?.value, let c = lastWeek?.count, c < first.count { w - v >= 0.05 ? .better : v - w >= 0.05 ? .lower : .same } else { .none }
        return .about(Int((v * 10).rounded()), trend)
    }

    /// Some days together: with only a few first tries there is no share to show.
    public struct Stretch: Identifiable, Equatable, Sendable { public let from: String, to: String, answers: Int, first: Int, right: Int, share: Double?; public var id: String { from } }
    /// Single days for a week, weeks for longer; the last one ends today.
    public var stretches: [Stretch] {
        let long = daily.count <= 7 ? 1 : 7; var all: [Stretch] = [], end = daily.count
        while end > 0 {
            var start = max(0, end - long); if start < long / 2 { start = 0 } // two or three days left over are no week of their own
            let d = daily[start..<end], n = d.reduce(0) { $0 + $1.first }, r = d.reduce(0) { $0 + $1.right }
            all.insert(Stretch(from: d.first!.date, to: d.last!.date, answers: d.reduce(0) { $0 + $1.answers }, first: n, right: r, share: n >= needed ? Double(r) / Double(n) : nil), at: 0); end = start
        }
        return all
    }
}

/// The days that were studied, week by week.
public struct StudyCalendar: Decodable, Equatable, Sendable {
    public struct Day: Decodable, Identifiable, Equatable, Sendable {
        public let date: String, minutes: Int, answers: Int, isActive: Bool
        public var id: String { date }
        private enum Key: String, CodingKey { case date, minutes, answers, active }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); date = try c.decode(String.self, forKey: .date); minutes = c.soft(.minutes) ?? 0; answers = c.soft(.answers) ?? 0; isActive = c.soft(.active) ?? false }
        /// From nothing to four, as on the website.
        public var level: Int { !isActive ? 0 : minutes >= 60 ? 4 : minutes >= 30 ? 3 : minutes >= 15 ? 2 : 1 }
    }
    public let days: [Day], activeDays: Int, minutes: Int, answers: Int, streak: Int, restDays: Int, isTodayDone: Bool
    private enum Key: String, CodingKey { case days, totals, streak }
    private struct Totals: Decodable { let active_days: Int?, minutes: Int?, answers: Int? }
    private struct Streak: Decodable { let current: Int?, rest_days: Int?, today_active: Bool? }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self), t = c.soft(.totals, Totals.self), s = c.soft(.streak, Streak.self)
        days = try c.decode(ReadableList<Day>.self, forKey: .days).all; activeDays = t?.active_days ?? days.count(where: \.isActive); minutes = t?.minutes ?? 0; answers = t?.answers ?? 0
        streak = s?.current ?? 0; restDays = s?.rest_days ?? 0; isTodayDone = s?.today_active ?? false
    }
    /// The first day the server gives is the first of a week, so seven at a time are one column.
    public var weeks: [[Day]] { stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) } }
}

/// A day as the server writes it, at its noon in the student's own zone: never the day before or after.
public func studyDate(_ s: String, in zone: TimeZone) -> Date? {
    let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }; guard p.count == 3 else { return nil }
    var c = Calendar(identifier: .gregorian); c.timeZone = zone
    return c.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
}

extension API {
    public func results(days: Int, course: String? = nil, token: String) async throws -> ResultsOverview { try await read(Wrapped<ResultsOverview>.self, request("GET", "performance/overview", token: token, query: ["days": String(days), "course_id": course])).data }
    public func studyCalendar(weeks: Int = 26, token: String) async throws -> StudyCalendar { try await read(Wrapped<StudyCalendar>.self, request("GET", "performance/activity", token: token, query: ["weeks": String(weeks)])).data }
}
