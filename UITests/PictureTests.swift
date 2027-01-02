import XCTest

/// The subjects in the picture of today: held, moved, taken off, and brought back.
extension TourTests {
    @MainActor private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-picture-\(name)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func subject(_ name: String) -> XCUIElement { app.otherElements["day"].firstMatch.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", name, name)).firstMatch }
    @MainActor private func hold(_ name: String) { let s = subject(name); XCTAssertTrue(s.waitForExistence(timeout: 10), "\(name) is in the picture"); s.press(forDuration: 1.1); look(1) }
    @MainActor private func choose(_ words: String) { let e = app.buttons[words].firstMatch; XCTAssertTrue(e.waitForExistence(timeout: 5), "\(words) is offered"); if e.exists { e.tap() }; look(1.4) }

    @MainActor func test95PictureSubjects() {
        continueAfterFailure = true
        open(); XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 60)); look(2); shot("before")
        XCTAssertLessThan(subject("Chemistry").frame.midY, subject("Maths").frame.midY)
        hold("Maths"); shot("menu"); choose("Move up"); shot("moved-up")
        XCTAssertLessThan(subject("Maths").frame.midY, subject("Chemistry").frame.midY, "it stands higher now")
        XCTAssertEqual(app.buttons["start"].firstMatch.value as? String, "Maths", "and is the next to start")
        hold("Biology"); XCTAssertFalse(app.buttons["Move down"].exists, "the last one has no lower place"); choose("Remove from today"); shot("removed")
        XCTAssertFalse(subject("Biology").exists, "it left the picture"); XCTAssertFalse(app.buttons["task-s4"].exists, "and the list")
        app.buttons["plan-undo"].firstMatch.tap(); look(1.4); XCTAssertTrue(subject("Biology").exists, "Undo brings it back"); shot("undone")
        hold("Chemistry"); choose("Move to another day"); shot("days")
        app.buttons.matching(NSPredicate(format: "label MATCHES '.*day.*[0-9].*'")).firstMatch.tap(); look(1.4); XCTAssertFalse(subject("Chemistry").exists, "it went to another day"); shot("another-day")
        hold("Physics"); XCTAssertFalse(app.buttons["Remove from today"].exists, "what is done stays"); shot("done-menu"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap(); look()
        app.buttons["start"].firstMatch.tap(); look(1.6); XCTAssertTrue(app.buttons["row-done"].firstMatch.waitForExistence(timeout: 5), "a tap still starts"); shot("runs")
        hold("Maths"); XCTAssertFalse(app.buttons["Remove from today"].exists, "what runs is not taken away"); shot("running-menu"); app.terminate()
    }
    @MainActor func test96PictureLanguages() {
        continueAfterFailure = true
        for (l, name) in [("bn", "গণিত"), ("ar", "الرياضيات")] {
            open(["-language", l]); XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 60)); look(2); shot("\(l)-before"); hold(name); shot("\(l)-menu")
            choose(l == "bn" ? "আজকের তালিকা থেকে বাদ দিন" : "إزالة من قائمة اليوم"); shot("\(l)-removed"); app.terminate()
        }
    }
}
