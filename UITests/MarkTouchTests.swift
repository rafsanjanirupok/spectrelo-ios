import XCTest

/// The mark lies over an exam and takes no touch: a finger and a screen reader both reach the answer under it, and the mark is not read aloud.
extension TourTests {
    @MainActor func test101MarkLetsTouchesThrough() {
        continueAfterFailure = true
        for way in ["layers"] {
            open(["-screen", "exams", "-mark", way, "-heard", "YES"]); let chapter = app.buttons["chapter-c1"].firstMatch
            guard chapter.waitForExistence(timeout: 60) else { XCTFail("\(way): no exams"); continue }
            look(1); chapter.tap(); look(1.4); app.buttons["start-exam"].tap(); look(5)
            let answer = app.buttons["q1-1"].firstMatch; guard answer.waitForExistence(timeout: 8) else { XCTFail("\(way): no answer"); continue }
            let reached = answer.isHittable, heard = app.staticTexts["heard"].firstMatch.label
            answer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); look(0.8)
            let chosen = answer.isSelected
            print("PACE mark \(way) reached \(reached) chosen \(chosen) heard \(heard)")
            XCTAssertTrue(heard.hasPrefix("mark 0 "), "the mark is not read aloud: \(heard)"); XCTAssertFalse(heard.hasSuffix("all 0"), "the rest is read: \(heard)")
            XCTAssertTrue(reached, "a screen reader finds the answer under the mark"); XCTAssertTrue(chosen, "a finger reaches the answer under the mark")
            app.terminate()
        }
    }
}
