import Foundation

/// The whole time of one reading so far. Told again it counts once: the server knows it by its id, and its total never goes down.
public struct ReadingSoFar: Equatable, Sendable {
    public let id: String, file: String, began: Date
    public var seconds: Int
}

/// One reading of a file of the student's own: from opening it to leaving it. A second counts only while the pages are on the screen,
/// the app is in front, and the last touch or page turn is at most five minutes ago, as on the website.
@MainActor public final class ReadingTime {
    public static let idle: Duration = .seconds(300)
    /// How often the total is told while one reads.
    public static let pace = 60
    public let id = UUID().uuidString.lowercased(), file: String, began: Date
    private var active: Duration = .zero
    private var ticked: ContinuousClock.Instant
    private var touched: ContinuousClock.Instant
    private var isSeen = true
    private let tell: (ReadingSoFar) -> Void

    public init(file: String, began: Date = .now, at now: ContinuousClock.Instant = .now, tell: @escaping (ReadingSoFar) -> Void) {
        self.file = file; self.began = began; self.tell = tell; ticked = now; touched = now
    }
    public var seconds: Int { Int(active.components.seconds) }

    public func touch(at now: ContinuousClock.Instant = .now) { touched = now }
    /// Asked every second. A long gap means the phone slept: that was no reading.
    public func tick(at now: ContinuousClock.Instant = .now) {
        let gap = max(.zero, ticked.duration(to: now)); ticked = now
        if isSeen, touched.duration(to: now) <= Self.idle { active += gap > .seconds(5) ? .seconds(1) : gap }
    }
    /// The app went away, or came back.
    public func seen(_ now: Bool, at t: ContinuousClock.Instant = .now) {
        guard now != isSeen else { return }
        tick(at: t); isSeen = now
        if now { touch(at: t) } else { say() }
    }
    public func leave(at now: ContinuousClock.Instant = .now) { tick(at: now); isSeen = false; say() }
    public func say() { if seconds > 0 { tell(ReadingSoFar(id: id, file: file, began: began, seconds: seconds)) } }
}

/// Totals the account does not have yet. Without internet they wait here and go with the next ones.
public struct ReadingTotals: Sendable {
    public private(set) var waiting: [String: ReadingSoFar] = [:]
    private var sent: [String: Int] = [:]
    public init() {}
    public mutating func put(_ r: ReadingSoFar) { if r.seconds > max(sent[r.id] ?? 0, waiting[r.id]?.seconds ?? 0) { waiting[r.id] = r } }
    /// The account has this total; one that grew meanwhile still waits.
    public mutating func arrived(_ r: ReadingSoFar) {
        sent[r.id] = max(sent[r.id] ?? 0, r.seconds)
        if let w = waiting[r.id], w.seconds <= r.seconds { waiting[r.id] = nil }
    }
}

extension API {
    public func keep(reading r: ReadingSoFar, token: String) async throws {
        _ = try await send(request("PUT", "reading-sessions/\(r.id)", token: token, body: ["source_id": r.file, "started_at": r.began.formatted(.iso8601), "active_seconds": min(86_400, r.seconds)]))
    }
    /// Tells every total that waits. What the server refuses for good, such as a file taken out meanwhile, is not told again.
    public func send(_ t: ReadingTotals, token: String) async -> [ReadingSoFar] {
        var done: [ReadingSoFar] = []
        for r in t.waiting.values {
            do { try await keep(reading: r, token: token); done.append(r) }
            catch let e as APIError { if let n = e.status, [403, 404, 409, 410, 422].contains(n) { done.append(r) } } catch {}
        }
        return done
    }
}
