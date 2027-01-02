import Foundation
@testable import SpectreloCore
import Testing

@Suite struct DayBookTests {
    let dhaka = TimeZone(identifier: "Asia/Dhaka")!
    func server(_ off: Set<String> = []) -> API {
        API { r in
            let p = r.url!.path().replacingOccurrences(of: "/api/v1/", with: ""), late = r.url!.query()?.contains("status=open") == true
            guard !off.contains(where: { p.hasSuffix($0) }) else { return (Data(), 500) }
            func d(_ s: String) -> (Data, Int) { (Data(#"{"data":\#(s)}"#.utf8), 200) }
            switch true {
            case p.hasSuffix("/today") && !p.contains("routine"), p == "today": return d(#"{"date":"2026-12-29","timezone":"Asia/Dhaka","goal":{"goal_minutes":90,"minutes":30},"streak":{"current":6,"at_risk":true},"next_exam":null,"next_deadline":{"id":"z","name":"Essay","days_left":2},"plan":{"name":"Plan","days_left":90},"due_today":[{"id":"x1","name":"Quiz","time":"14:00:00","course":null}]}"#)
            case p.hasSuffix("tasks") && late: return d(#"[{"id":"o1","title":"A","due_date":"2026-12-20"},{"id":"o2","title":"B","due_date":"2026-12-21"},{"id":"o3","title":"C","due_date":"2026-12-22"},{"id":"o4","title":"D","due_date":"2026-12-28"},{"id":"o5","title":"Spent","due_date":"2026-12-28","exam_plan":{"id":"p","exam_date":"2026-12-29T00:00:00.000000Z"}},{"id":"o6","title":"No day","due_date":null}]"#)
            case p.hasSuffix("tasks"): return d(#"[{"id":"t1","title":"Untimed","due_date":"2026-12-29","estimate_minutes":null,"course":{"id":"c","name":"Law of Contract","colour":null}},{"id":"t2","title":"Early","due_date":"2026-12-29","due_time":"08:00:00","estimate_minutes":20}]"#)
            case p.hasSuffix("timetable"): return d(#"{"occurrences":[{"key":"a","title":"Lecture","location":"R1","viewer_date":"2026-12-29","viewer_start":"09:00","viewer_end":"10:00","cancelled":false},{"key":"b","title":"Off","location":null,"viewer_date":"2026-12-29","viewer_start":"11:00","viewer_end":"12:00","cancelled":true}]}"#)
            case p.hasSuffix("routine/today"): return d(#"{"occurrences":[{"key":"s","title":"Shared","space_name":"Law 1","room":null,"starts_at":"12:00","ends_at":"13:00","status":"cancelled","date":"2026-12-29"}]}"#)
            case p.hasSuffix("notices/deadlines"): return d(#"[{"id":"n","title":"Fees","space_name":"Law 1","deadline_at":"2026-12-29T12:00:00.000000Z"},{"id":"m","title":"Next week","space_name":"Law 1","deadline_at":"2027-01-05T12:00:00.000000Z"}]"#)
            case p.hasSuffix("reminders"): return d(#"[{"id":"r1","title":"Bell","body":"","due_at":"2026-12-29T15:00:00Z","related_id":null},{"id":"r2","title":"For the quiz","body":null,"due_at":"2026-12-29T07:00:00Z","related_id":"x1"},{"id":"r3","title":"Old","body":null,"due_at":"2026-12-27T07:00:00Z","related_id":null},{"id":"r4","title":"Tomorrow","body":null,"due_at":"2026-12-30T07:00:00Z","related_id":null}]"#)
            case p.hasSuffix("live/upcoming"): return d(#"[{"id":"l","title":"Live","space_name":"Law","starts_at":"2026-12-29T16:00:00+00:00","status":"open"},{"id":"g","title":"Gone","space_name":"Law","starts_at":"2026-12-29T17:00:00+00:00","status":"host_gone"}]"#)
            case p.hasSuffix("performance/overview"): return d(#"{"fresh_accuracy_7":{"value":null,"n":3,"state":"insufficient"}}"#)
            default: return (Data(), 404)
            }
        }
    }

    @Test func theListIsTheWebsites() async throws {
        let b = try await server().dayBook(token: "t", before: nil), ids = b.rows(in: dhaka).map(\.id)
        // Three late ones, how many more, a late reminder; then by the clock; then what has no time. The spent plan, the
        // class that is off, tomorrow's reminder and the reminder for the quiz are not in it.
        #expect(ids == ["o2", "o3", "o4", "more", "r3", "t2", "own-a", "class-s", "x1", "due-n", "r1", "live-l", "t1"])
        #expect(b.rows(in: dhaka, allLate: true).prefix(4).map(\.id) == ["o1", "o2", "o3", "o4"])
        #expect(b.events.first { $0.id == "class-s" }?.isOff == true && b.accuracy == nil && b.day.ahead?.name == "Essay" && b.day.streak.atRisk == true)
        #expect(try JSONDecoder().decode(DayBook.self, from: JSONEncoder().encode(b)) == b)
    }
    @Test func aPartThatDoesNotAnswerKeepsWhatWasKnown() async throws {
        let b = try await server().dayBook(token: "t", before: nil)
        #expect(b.missing.isEmpty)
        var c = try await server(["reminders", "timetable", "routine/today", "live/upcoming", "notices/deadlines"]).dayBook(token: "t", before: b)
        #expect(c.missing == ["timetable", "classes", "deadlines", "reminders", "live"]); c.missing = []; #expect(c == b)
        await #expect(throws: APIError.self) { try await server(["tasks"]).dayBook(token: "t", before: b) }
    }
    @Test func aCourseWeDoNotKnowKeepsItsOwnName() async throws {
        let s = try await server().dayBook(token: "t", before: nil).day.tasks.map { $0.session(other: "Other tasks") }, bands = Day.bands(s)
        #expect(bands.map(\.name) == ["Law of Contract", "Other tasks"] && bands.map(\.minutes) == [0, 20]) // no number where nobody gave one
        #expect(Day.minutesLeft(s) == 20 && bands.allSatisfy { $0.end > $0.start })
    }
    @Test func thePhoneKnocksInOrderAndNeverForThePast() async throws {
        let b = try await server().dayBook(token: "t", before: nil), now = try Date("2026-12-29T14:00:00Z", strategy: .iso8601)
        #expect(b.knocks(after: now).map(\.id) == ["reminder-r1", "reminder-r4"])
        #expect(b.knocks(after: now, most: 1).count == 1)
        var c = b; c.reminders[0].about = "t1"; #expect(c.knocks(after: now).count == 2)
        c.day.tasks[0].doneAt = "2026-12-29"; #expect(c.knocks(after: now).map(\.id) == ["reminder-r4"]) // its task is done: silence
    }
    @Test func hoursAreTheStudentsOwn() throws {
        let c = DayClock(dhaka), t = try Date("2026-12-29T20:30:00Z", strategy: .iso8601)
        #expect(c.date(t) == "2026-12-30" && c.time(t) == "02:30" && c.before("2027-01-01") == "2026-12-31" && c.moment("02:30", on: "2026-12-30") == t)
        #expect(c.moment("later", on: "2026-12-30") == nil)
    }
    @Test func theMadeUpDayHasTheSamplesTasks() { #expect(DayBook.madeUp(language: "bn", zone: dhaka).day.tasks.map(\.id) == ["s1", "s2", "s3", "s4"]) }
}
