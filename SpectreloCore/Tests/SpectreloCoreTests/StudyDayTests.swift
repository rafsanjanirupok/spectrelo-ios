import Foundation
import Testing
@testable import SpectreloCore

@Suite struct StudyDayTests {
    let today = #"{"data":{"date":"2026-12-29","timezone":"Asia/Dhaka","goal":{"goal_minutes":90,"minutes":30,"focus_minutes":30,"reading_minutes":0,"answers":4},"streak":{"current":6,"rest_days":1,"today_active":true,"pending":false,"at_risk":false,"last_active":"2026-12-29"},"next_exam":null,"next_deadline":null,"plan":{"id":"p","name":"HSC 2027","hsc":true,"study":null,"days_left":120},"due_today":[]}}"#
    let tasks = #"{"data":[{"id":"a","title":"Motion","due_date":"2026-12-29","estimate_minutes":45,"done_at":null,"course":{"id":"c","name":"Physics","colour":"amber"},"topic":null},{"id":"b","title":"Undated","due_date":null,"estimate_minutes":null,"done_at":null,"course":null,"topic":null}]}"#
    func day() async throws -> StudyDay { try await API { r in (Data((r.url!.path().hasSuffix("/today") ? today : tasks).utf8), 200) }.day(token: "t") }

    @Test func readsTheServersDay() async throws {
        let d = try await day()
        #expect(d.goal.minutes == 30 && d.streak.current == 6 && d.ahead == .init(name: "HSC 2027", daysLeft: 120))
        #expect(d.tasks.map(\.id) == ["a"] && d.tasks[0].course?.name == "Physics" && !d.tasks[0].isDone) // a task without a day is not today's
        #expect(try JSONDecoder().decode(StudyDay.self, from: JSONEncoder().encode(d)) == d) // kept on the phone and shown at the next start
    }
    @Test func studyWithoutInternetCountsAtOnceAndGoesOutOnce() async throws {
        let d = try await day(), end = try Date("2026-12-29T06:00:00Z", strategy: .iso8601)
        var s = Studied(); s.tick("a", true); s.add(.init(course: "c", planned: 45, start: end.addingTimeInterval(-3000), end: end, paused: 300))
        let zone = TimeZone(identifier: "Asia/Dhaka")!
        #expect(s.shown(on: d, in: zone).goal.minutes == 75 && s.shown(on: d, in: zone).tasks[0].isDone) // 50 minutes less a pause of 5
        #expect(s.shown(on: d, in: zone).goal.focus == 75 && s.shown(on: d, in: zone).goal.reading == 0)
        await #expect(throws: APIError.offline) { try await API { _ in throw APIError.offline }.send(s, token: "t") }

        final class Seen: @unchecked Sendable { var paths: [String] = [] }
        let seen = Seen()
        let left = try await API { r in seen.paths.append(r.httpMethod! + " " + r.url!.lastPathComponent); return (Data("{}".utf8), 200) }.send(s, token: "t")
        #expect(left.isEmpty && seen.paths == ["POST focus", "PATCH a"])
    }
    @Test func aTickTakenBackMeanwhileIsNotLost() {
        var s = Studied(); s.tick("a", true); s.tick("a", false); s.forget(tick: "a", true)
        #expect(s.ticks == ["a": false])
    }
    @Test func aRefusalForGoodIsDroppedABusyServerIsNot() async throws {
        var s = Studied(); s.tick("a", true)
        #expect(try await API { _ in (Data(), 404) }.send(s, token: "t").isEmpty)
        await #expect(throws: APIError.self) { try await API { _ in (Data(), 503) }.send(s, token: "t") }
    }
}
