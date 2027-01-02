import XCTest

/// The owner saw text left standing under the round buttons: at the end of a page its last words must stand clear above them.
extension TourTests {
    @MainActor private func endStandsClear(_ page: String, _ what: String) {
        for _ in 0..<14 {
            let before = lowest(); app.swipeUp(velocity: .fast); look(0.5); if abs(lowest() - before) < 1 { break }
        }
        look(1); let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-last-\(page)"; a.lifetime = .keepAlways; add(a)
        let bar = app.tabBars.firstMatch; XCTAssertTrue(bar.exists, "\(page) has the bar")
        // The buttons themselves, not the clear room round them.
        let top = bar.buttons.allElementsBoundByIndex.map(\.frame).filter { $0.height > 0 }.map(\.minY).min() ?? bar.frame.minY, low = lowest()
        XCTAssertGreaterThan(low, app.frame.height * 0.3, "\(page): the end was found"); XCTAssertLessThanOrEqual(low, top, "\(page), \(what): the last words end at \(low), the buttons begin at \(top)")
    }
    /// Where the last words of the page end: one picture of the whole tree, whatever order the page is built in.
    @MainActor private func lowest() -> CGFloat {
        guard let all = try? app.snapshot() else { return 0 }
        func words(_ e: any XCUIElementSnapshot, _ isIn: Bool) -> CGFloat {
            let inside = isIn || e.elementType == .scrollView
            return e.children.reduce(inside && e.elementType == .staticText && e.frame.height > 0 ? e.frame.maxY : 0) { max($0, words($1, inside)) }
        }
        return words(all, false)
    }

    @MainActor func test89LastRow() {
        continueAfterFailure = true
        for page in ["today", "books", "exams", "shop", "courses", "subjects", "progress"] {
            open(["-screen", page]); XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60)); look(1.5); endStandsClear(page, "as usual")
        }
        open(); XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 60)); app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["strip"].waitForExistence(timeout: 8)); let strip = app.buttons["strip"].firstMatch
        endStandsClear("today-timer", "while the timer runs"); XCTAssertLessThanOrEqual(lowest(), strip.frame.minY, "clear of the timer's strip too")
        // A timer left running lets the system start the app again by itself, without the test's settings, in the middle of the next test.
        strip.tap(); look(2); if app.buttons["finish"].waitForExistence(timeout: 5) { app.buttons["finish"].tap(); look(2) }
    }
}
