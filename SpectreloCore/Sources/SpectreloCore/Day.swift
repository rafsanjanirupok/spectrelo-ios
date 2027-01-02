import Foundation
import Synchronization

/// One thing planned for today.
public struct Session: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    /// Its colour. The words beside it are the student's own course, when there is one.
    public var subject: Subject
    public var minutes: Int
    public var isDone: Bool
    public var title: String?, course: String?, courseID: String?
    /// Nobody said how long it takes: it gets a place in the light, and no number is shown.
    public var isGuess: Bool
    /// What is grouped into one band.
    public var band: String { course ?? subject.rawValue }
    public init(id: String, subject: Subject, minutes: Int, isDone: Bool = false, title: String? = nil, course: String? = nil, courseID: String? = nil, isGuess: Bool = false) {
        self.id = id; self.subject = subject; self.minutes = minutes; self.isDone = isDone; self.title = title; self.course = course; self.courseID = courseID; self.isGuess = isGuess
    }
}

public enum Subject: String, CaseIterable, Codable, Sendable {
    case physics, chemistry, maths, biology, ict, bangla, english

    /// The colours the student chose for their own subjects, by the subject's name.
    static let chosen = Mutex<[String: Subject]>([:])
    public static func choose(_ colours: [String: Subject]) { chosen.withLock { $0 = colours } }
    /// The website's colour names; what it has and the app's light has not becomes the nearest.
    public static let byColour: [(name: String, subject: Subject)] = [("teal", .maths), ("blue", .ict), ("violet", .english), ("pink", .chemistry), ("orange", .bangla), ("amber", .physics), ("green", .biology)]
    public init?(colour: String?) { guard let s = Self.byColour.first(where: { $0.name == (colour == "slate" ? "blue" : colour) })?.subject else { return nil }; self = s }

    /// The colour for a subject written by a person, in any of the three languages. One we do not know gets a colour that
    /// stays the same.
    public init(written name: String) {
        if let mine = Self.chosen.withLock({ $0[name] }) { self = mine; return }
        let n = name.lowercased(), known: [(Subject, [String])] = [
            (.physics, ["physic", "পদার্থ", "فيزياء"]), (.chemistry, ["chemis", "রসায়ন", "রসায়ন", "كيمياء"]), (.maths, ["math", "গণিত", "رياضيات"]),
            (.biology, ["biolog", "botany", "zoolog", "জীব", "উদ্ভিদ", "প্রাণি", "أحياء"]), (.ict, ["ict", "computer", "programming", "তথ্য", "حاسوب"]),
            (.bangla, ["bangla", "bengali", "বাংলা"]), (.english, ["english", "ইংরেজি", "إنجليزي"]),
        ]
        self = known.first { $0.1.contains { n.contains($0) } }?.0 ?? Self.allCases[Int(n.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value } % UInt32(Self.allCases.count))]
    }
}

/// A subject's share of the day, as one band of light behind the prism.
public struct Band: Identifiable, Equatable, Sendable {
    public var id: String { name ?? subject.rawValue }
    public let subject: Subject
    /// The student's own course; without it the subject's name is shown.
    public let name: String?
    /// 0: no task in it says how long it takes.
    public let minutes: Int
    /// 0 to 1: how far the light has come.
    public let lit: Double
    /// Where the band starts and ends, 0 at the top to 1 at the bottom.
    public let start: Double, end: Double
    public init(subject: Subject, name: String? = nil, minutes: Int, lit: Double, start: Double, end: Double) { self.subject = subject; self.name = name; self.minutes = minutes; self.lit = lit; self.start = start; self.end = end }
}

public enum Day {
    public static func minutesLeft(_ sessions: [Session]) -> Int { sessions.reduce(0) { $0 + ($1.isDone || $1.isGuess ? 0 : $1.minutes) } }

    /// The student's own order of the subjects; one that is not in it comes after, as the day had it.
    public static func ordered(_ sessions: [Session], by order: [String]) -> [Session] {
        func place(_ s: Session) -> Int { order.firstIndex(of: s.band) ?? order.count }
        return sessions.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }
    /// The order after one subject changed places with its neighbour. Subjects that are not here today keep what they had, after these.
    public static func order(_ order: [String], shown: [String], moving band: String, by step: Int) -> [String] {
        guard let i = shown.firstIndex(of: band), shown.indices.contains(i + step) else { return order }
        var new = shown; new.swapAt(i, i + step)
        return new + order.filter { !shown.contains($0) }
    }

    /// `running` is the session being studied now and how much of it is over (0 to 1).
    /// Every band keeps a readable height: a short subject takes a little from the long ones.
    public static func bands(_ sessions: [Session], running: (id: String, part: Double)? = nil, least: Double = 0.16) -> [Band] {
        var order: [Session] = [], total: [String: Int] = [:], known: [String: Int] = [:], done: [String: Double] = [:]
        for s in sessions where s.minutes > 0 {
            if total[s.band] == nil { order.append(s) }
            total[s.band, default: 0] += s.minutes; known[s.band, default: 0] += s.isGuess ? 0 : s.minutes
            let part = s.isDone ? 1 : (running?.id == s.id ? min(max(running!.part, 0), 1) : 0)
            done[s.band, default: 0] += Double(s.minutes) * part
        }
        let sum = Double(total.values.reduce(0, +))
        guard sum > 0 else { return [] }
        let floor = min(least, 1 / Double(order.count))
        let raw = order.map { max(Double(total[$0.band]!) / sum, floor) }
        let scale = raw.reduce(0, +)
        var y = 0.0
        return zip(order, raw).map { first, share in
            let from = y; y += share / scale
            return Band(subject: first.subject, name: first.course, minutes: known[first.band]!, lit: done[first.band, default: 0] / Double(total[first.band]!), start: from, end: min(y, 1))
        }
    }
}

/// The study timer: kept as moments, not ticks, so it is right after the phone slept.
public struct StudyClock: Equatable, Codable, Sendable {
    /// What is studied, kept with the clock: the island asks for it also when no list is loaded.
    public let session: Session
    public let begun: Date
    public private(set) var length: TimeInterval
    public var sessionID: String { session.id }
    public private(set) var startedAt: Date?
    private var before: TimeInterval = 0
    /// A session of no minutes counts upwards; it ends by itself after twelve hours, the most the server counts.
    public static let longest = 12 * 60
    public var isOpen: Bool { session.minutes == 0 }

    public init(_ session: Session, now: Date) { self.session = session; begun = now; length = TimeInterval((session.minutes == 0 ? Self.longest : session.minutes) * 60); startedAt = now }
    /// What was really studied, for the account; nil under a minute. When the time was over long ago, it ended then.
    public func studied(at now: Date) -> Studied.Focus? {
        let done = elapsed(at: now); guard done >= 60 else { return nil }
        let end = startedAt.map { min(now, $0.addingTimeInterval(length - before)) } ?? now
        return .init(course: session.courseID, planned: isOpen ? 0 : Int((length / 60).rounded(.up)), start: begun, end: end, paused: max(0, Int((end.timeIntervalSince(begun) - done).rounded())))
    }

    public var isRunning: Bool { startedAt != nil }
    public func elapsed(at now: Date) -> TimeInterval { min(length, before + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)) }
    /// The light of a session without an end fills in an hour.
    public func part(at now: Date) -> Double { isOpen ? min(1, elapsed(at: now) / 3600) : length > 0 ? elapsed(at: now) / length : 1 }
    public func isOver(at now: Date) -> Bool { elapsed(at: now) >= length }
    /// When it will be over if it keeps running.
    public func end(at now: Date) -> Date { now.addingTimeInterval(length - elapsed(at: now)) }
    public mutating func pause(at now: Date) { before = elapsed(at: now); startedAt = nil }
    /// More time, from now when it was over already: the minutes it stood there were not studied.
    public mutating func extend(minutes: Int, at now: Date) {
        guard !isOpen else { return }
        if isOver(at: now) { before = length; if isRunning { startedAt = now } }
        length += TimeInterval(minutes * 60)
    }
    public mutating func resume(at now: Date) { if startedAt == nil { startedAt = now } }
}
