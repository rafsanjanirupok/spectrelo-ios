import XCTest

/// The options of the website that were missing in the app: reminders, own lines, timer, all notes, archive, links, words in every book.
extension TourTests {
    @MainActor func test56Options() {
        continueAfterFailure = true
        func keep(_ what: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-options-\(what)"; a.lifetime = .keepAlways; add(a) }
        func thing(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func press(_ id: String, _ wait: TimeInterval = 1) {
            for _ in 0..<8 where !(button(id).exists && button(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) }
            XCTAssertTrue(button(id).isHittable, "\(id) can be reached"); if button(id).isHittable { button(id).tap() }; look(wait)
        }
        func choose(_ words: String, _ wait: TimeInterval = 1) { let b = app.buttons[words].firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 5), words); if b.exists { b.tap() }; look(wait) }
        func write(_ id: String, _ words: String) { let f = thing(id); XCTAssertTrue(f.waitForExistence(timeout: 6), id); if f.exists { f.tap(); look(0.6); if f.value(forKey: "hasKeyboardFocus") as? Bool != true { f.tap(); look(0.6) }; f.typeText(words) }; look(0.4) }
        func says(_ words: String) -> Bool { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 6) }

        // Reminders: one is written, stands in the list, and quiet hours are beside it.
        open(["-screen", "search"]); XCTAssertTrue(button("place-reminders").waitForExistence(timeout: 60) || app.searchFields.firstMatch.exists); press("place-reminders", 1.4); keep("reminders")
        press("bell-add"); XCTAssertFalse(button("bell-save").isEnabled, "nothing to save without words"); write("bell-title", "Bring the lab coat"); keep("reminder-new"); app.swipeUp(velocity: .slow); look(0.6); press("bell-save", 1.6)
        XCTAssertTrue(says("Bring the lab coat"), "the new reminder stands in the list"); keep("reminder-added")

        // Lines: write one, pin it, and it counts.
        open(["-screen", "search"]); look(2); press("place-lines", 1.4); XCTAssertTrue(thing("line-r1").waitForExistence(timeout: 10)); keep("lines")
        press("write-line"); write("line-text", "One more page."); press("line-save", 1.6); XCTAssertTrue(says("One more page."), "my line stands there")
        press("pin-r2", 1.4); XCTAssertTrue(says("2 of 3"), "two are pinned"); keep("lines-pinned")

        // Every note and every doubt; a note goes to the archive and comes back.
        open(["-screen", "subjects"]); XCTAssertTrue(button("all-notes").waitForExistence(timeout: 60)); press("all-notes", 1.4); XCTAssertTrue(thing("note-n1").waitForExistence(timeout: 8)); keep("all-notes")
        app.navigationBars.buttons.firstMatch.tap(); look(); press("all-doubts", 1.4); XCTAssertTrue(thing("doubt-d1").waitForExistence(timeout: 8)); keep("all-doubts")

        // A planned session leads to its questions and files, and can be put away.
        open(["-screen", "planner"]); XCTAssertTrue(button("plan-more-s4").waitForExistence(timeout: 60)); press("plan-more-s4", 0.8); keep("plan-menu"); choose("Put away in the archive", 0.6)
        XCTAssertTrue(button("plan-undo").waitForExistence(timeout: 5), "it can be taken back")

        // A link to an online book, and the words of every ebook.
        open(["-screen", "files"]); XCTAssertTrue(button("add-file").waitForExistence(timeout: 60)); press("add-file", 0.8); keep("file-ways"); press("add-link"); keep("link")
        write("link-address", "https://example.org/book.pdf"); write("file-name", "Open book"); press("file-save", 1.6); XCTAssertTrue(says("Open book"), "the link stands among the files")

        // The timer: a length, the stopwatch.
        open(["-free-day", "YES"]); XCTAssertTrue(button("start").waitForExistence(timeout: 60)); look(1.5); keep("today"); button("timer").tap(); look(1.6)
        XCTAssertTrue(button("length-40").waitForExistence(timeout: 6), "the length is chosen here"); button("length-40").tap(); look(0.6); XCTAssertTrue(says("40") || app.buttons["Start 40 minutes"].exists); keep("timer")
    }
}
