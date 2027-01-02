import Foundation

/// How long the student was at each question of an exam that shows one at a time: whole seconds, the total so far. The time is the
/// shown question's; it runs only while something is shown, and at most five minutes after the last touch.
public struct QuestionTimes: Sendable {
    public static let longest: Duration = .seconds(300)
    private var spent: [String: Duration] = [:]
    private var shown: String?
    private var isOn = true
    private var since: ContinuousClock.Instant, touched: ContinuousClock.Instant

    public init(_ known: [String: Int]?, at now: ContinuousClock.Instant = .now) { since = now; touched = now; keep(known) }

    /// nil: nothing to answer is in front, or the app is not.
    public mutating func show(_ question: String?, at now: ContinuousClock.Instant = .now) { guard question != shown else { return }; close(now); shown = question; touched = now }
    public mutating func touch(at now: ContinuousClock.Instant = .now) { close(now); touched = now }
    /// Off in a pause and while the paper is handed in.
    public mutating func run(_ on: Bool, at now: ContinuousClock.Instant = .now) { guard on != isOn else { return }; close(now); isOn = on; touched = now }
    /// What another phone or an earlier start of the app has counted: the higher one stays.
    public mutating func keep(_ known: [String: Int]?) { for (q, s) in known ?? [:] { spent[q] = max(spent[q] ?? .zero, .seconds(s)) } }
    /// A question without a whole second is left out: never a zero.
    public mutating func totals(at now: ContinuousClock.Instant = .now) -> [String: Int] {
        close(now)
        return spent.compactMapValues { d in let s = Int(d.components.seconds); return s > 0 ? s : nil }
    }
    private mutating func close(_ now: ContinuousClock.Instant) {
        if isOn, let shown { let end = min(now, touched + Self.longest); if end > since { spent[shown, default: .zero] += since.duration(to: end) } }
        since = now
    }

    /// The three that took longest, by their number on the paper; none when fewer than five were timed.
    public static func slowest(_ seconds: [String: Int]?, of questions: [String]) -> [(number: Int, seconds: Int)] {
        let all = questions.enumerated().compactMap { i, q in seconds?[q].map { (number: i + 1, seconds: $0) } }
        return all.count < 5 ? [] : Array(all.sorted { ($1.seconds, $0.number) < ($0.seconds, $1.number) }.prefix(3))
    }
    /// The body of a request with the times in it, when there are any.
    static func add(_ seconds: [String: Int], to body: [String: any Sendable]) -> [String: any Sendable] { var b = body; if !seconds.isEmpty { b["seconds"] = seconds }; return b }
    /// Missing, null, an empty list or anything odd: not timed.
    static func read<K>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [String: Int]? { ((try? c.decode([String: Int].self, forKey: key)) ?? [:]).filter { $0.value > 0 }.nonEmpty }
}
private extension Dictionary { var nonEmpty: Self? { isEmpty ? nil : self } }
