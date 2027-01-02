import Foundation

/// The student's place among others on the same programme, without anybody's name, score or number.
public enum Comparison: Decodable, Equatable, Sendable {
    case off
    /// Better than this many of a hundred, over so many days.
    case place(Int, days: Int)
    case needsAnswers(Int, days: Int), needsStudents(Int, days: Int), needsProgramme, notYet

    private enum Key: String, CodingKey { case enabled, cohort, limits }
    private struct Cohort: Decodable { let percentile: Percentile? }
    private struct Percentile: Decodable { let state: String?, reason: String?, value: Double?, window_days: Int?, min_participants: Int? }
    private struct Limits: Decodable { let min_participants: Int?, min_answers: Int?, window_days: Int? }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self), l = c.soft(.limits, Limits.self)
        guard c.soft(.enabled) ?? false, let p = c.soft(.cohort, Cohort.self)?.percentile else { self = .off; return }
        let days = p.window_days ?? l?.window_days ?? 30
        if p.state == "ok", let v = p.value { self = .place(min(100, max(0, Int(v.rounded()))), days: days); return }
        self = switch p.reason { case "your_answers": .needsAnswers(l?.min_answers ?? 5, days: days); case "group": .needsStudents(p.min_participants ?? l?.min_participants ?? 5, days: days); case "no_cohort": .needsProgramme; default: .notYet }
    }
}
extension API {
    /// Nothing is asked of the server unless the student's own switch is on.
    public func comparison(isOn: Bool?, token: String) async throws -> Comparison {
        guard isOn == true else { return .off }
        return try await read(Wrapped<Comparison>.self, request("GET", "comparison", token: token)).data
    }
}
