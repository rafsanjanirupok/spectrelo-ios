import Foundation
import Testing
@testable import SpectreloCore

struct PictureOrderTests {
    private func s(_ id: String, _ course: String, done: Bool = false) -> Session { Session(id: id, subject: .physics, minutes: 30, isDone: done, course: course) }

    @Test func theStudentsOrderWinsAndNewSubjectsComeAfter() {
        let day = [s("1", "Physics"), s("2", "Chemistry"), s("3", "Physics"), s("4", "Law")]
        #expect(Day.ordered(day, by: []) == day)
        #expect(Day.ordered(day, by: ["Chemistry", "Biology", "Physics"]).map(\.id) == ["2", "1", "3", "4"])
        #expect(Day.bands(Day.ordered(day, by: ["Law"])).map(\.id) == ["Law", "Physics", "Chemistry"])
    }
    @Test func oneStepAndNeverOverTheEdge() {
        let shown = ["Physics", "Chemistry", "Law"]
        #expect(Day.order([], shown: shown, moving: "Law", by: -1) == ["Physics", "Law", "Chemistry"])
        #expect(Day.order(["Biology", "Physics"], shown: shown, moving: "Physics", by: 1) == ["Chemistry", "Physics", "Law", "Biology"], "what is not here today is kept")
        #expect(Day.order(["Law"], shown: shown, moving: "Physics", by: -1) == ["Law"]); #expect(Day.order(["Law"], shown: shown, moving: "Law", by: 1) == ["Law"])
        #expect(Day.order(["Law"], shown: shown, moving: "Art", by: 1) == ["Law"])
    }
}
