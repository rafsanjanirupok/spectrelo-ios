import XCTest

/// The free question bank with made-up questions: closed, from chapters, a whole paper, and written parts without marks.
extension TourTests {
    @MainActor private func b(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    @MainActor private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-free-\(name)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func press(_ id: String, _ wait: TimeInterval = 1) { let e = b(id); XCTAssertTrue(e.waitForExistence(timeout: 10), "\(id) is there"); for _ in 0..<4 where !e.isHittable { app.swipeUp(velocity: .slow); look(0.5) }; if e.exists { e.tap() }; look(wait) }
    /// It may wait under another level than the student's own.
    @MainActor private func unfold() { _ = b("bank").waitForExistence(timeout: 60); look(1.5); if !b("free-bank").exists, b("other-levels").exists { press("other-levels", 1) } }
    @MainActor private var door: String { b("free-bank").exists ? "free-bank" : "door-free_bank" }
    @MainActor private func handIn() { press("map"); press("map-hand-in", 1.4); app.buttons.matching(NSPredicate(format: "label == 'Hand in'")).allElementsBoundByIndex.last?.tap(); look(1.8) }

    @MainActor func test93FreeBank() {
        continueAfterFailure = true
        open(["-screen", "exams"]); XCTAssertTrue(b("bank").waitForExistence(timeout: 60)); look(2); XCTAssertFalse(b(door).exists, "closed: nothing of it is shown"); app.terminate()
        open(["-screen", "exams", "-free", "YES"]); unfold(); XCTAssertTrue(b(door).waitForExistence(timeout: 20)); shot("door"); press(door, 1.4); shot("home")
        app.buttons["Bangla version"].firstMatch.tap(); look(); press("free-phy", 1.4); shot("chapters"); XCTAssertFalse(b("free-go").exists, "nothing is ticked yet")
        press("free-whole", 0.6); shot("ticked"); press("free-go", 1.4); shot("rules"); press("start-exam", 2); look(1)
        let raw = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'mathrm' OR label CONTAINS '---'"))
        shot("table"); XCTAssertEqual(raw.count, 0, "the table and its formulas are drawn"); press("fq1-1", 0.6); handIn()
        XCTAssertTrue(app.staticTexts["1 of 4 right"].waitForExistence(timeout: 8)); shot("result"); press("solution-fq1", 1); app.swipeUp(velocity: .slow); look(); shot("note"); press("done", 1.6)

        // A whole paper: its written half has a question without marks and one with a mark for one part.
        app.buttons["Question papers"].firstMatch.tap(); look(1.4); shot("papers"); press("free-paper-fp1", 0.8); shot("paper-open")
        press("take-fp1-cq", 1.4); shot("paper-rules"); press("start-exam", 2); shot("written"); handIn(); shot("own")
        press("check-fc1-0-partly", 1); shot("own-word"); press("check-fc1-1-right", 1)
        for _ in 0..<6 where !(app.staticTexts["own-checks"].exists && app.staticTexts["own-checks"].isHittable) { app.swipeDown(); look(0.5) }
        XCTAssertEqual(app.staticTexts["own-checks"].firstMatch.label, "Right: 1, partly: 1, wrong: 0"); shot("own-sum"); press("done", 1.6)
        XCTAssertTrue(b("last-fp1-cq").waitForExistence(timeout: 8), "the paper knows its last result"); shot("paper-last")
        app.navigationBars.buttons.firstMatch.tap(); look(1.2); press("free-results", 1.4); shot("past"); app.buttons["CQ and written"].firstMatch.tap(); look(1.2); shot("past-written"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        press("free-saved", 1.4); shot("saved")
    }

    /// The same pages in Bangla and Arabic, for the eyes of a reader.
    @MainActor func test94FreeBankLanguages() {
        continueAfterFailure = true
        for l in ["bn", "ar"] {
            open(["-screen", "exams", "-free", "YES", "-language", l, "-AppleLanguages", "(\(l))", "-AppleLocale", l]); unfold(); XCTAssertTrue(b(door).waitForExistence(timeout: 20)); look(1.5); shot("\(l)-door"); press(door, 1.4); shot("\(l)-home"); let version = app.buttons[l == "bn" ? "বাংলা ভার্সন" : "النسخة البنغالية"].firstMatch; version.tap(); look(); XCTAssertTrue(version.isSelected, "the other version is chosen")
            press("free-phy", 1.4); if b("free-whole").exists { press("free-whole", 0.6) } else { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'free-half-'")).firstMatch.tap(); look(0.6) }; shot("\(l)-ticked")
            press("free-cq", 0.8); shot("\(l)-written-chapters"); press("free-go", 1.4); shot("\(l)-rules"); app.terminate()
        }
    }
}
