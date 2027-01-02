import XCTest

/// Every page under "Find a feature" is opened once: with a full account, and with a server that has nothing to say. None may close the app or stay empty.
extension TourTests {
    @MainActor private func everyPlace(_ round: String, _ arguments: [String], asDemo: Bool) {
        func begin() {
            if asDemo { open(["-screen", "search"] + arguments) } else { app = XCUIApplication(); app.launchArguments = arguments; app.launch() }
            _ = app.wait(for: .runningForeground, timeout: 30)
            let bar = app.tabBars.buttons["Search"].firstMatch; if bar.waitForExistence(timeout: 60) { bar.tap() }; _ = app.buttons["place-learning"].firstMatch.waitForExistence(timeout: 20); look(1.5)
        }
        let places = ["learning", "planner", "timetable", "reminders", "practice", "questions", "pictures", "mocks", "classes", "subjects", "notes", "doubts", "lines", "terms", "links", "references", "worksheets", "recordings", "packet", "left", "analysis", "words", "assistant", "freeBooks", "oral", "purchases", "compare", "engineering", "courses", "focus", "settings", "help", "feedback", "trash", "leaderboard", "ask", "marks"]
        var opened: [String] = [], absent: [String] = []
        begin()
        for p in places {
            let row = app.buttons["place-\(p)"].firstMatch
            for _ in 0..<10 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow); look(0.3) }
            guard row.exists, row.isHittable else { absent.append(p); begin(); continue }
            row.tap(); look(2)
            if app.state != .runningForeground { XCTFail("\(round): \(p) closed the app"); begin(); continue }
            XCTAssertGreaterThan(app.staticTexts.count, 0, "\(round): \(p) shows something"); opened.append(p)
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-place-\(round)-\(p)"; a.lifetime = .keepAlways; add(a)
            let back = app.navigationBars.buttons.firstMatch
            if ["engineering", "courses", "focus", "settings"].contains(p) || !back.exists || !back.isHittable { begin(); continue }
            back.tap(); look(0.8)
            if app.state != .runningForeground { XCTFail("\(round): the way back from \(p) closed the app"); begin(); continue }
            if !app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'place-'")).firstMatch.exists { begin() } else { app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast) }
        }
        print("PACE places \(round) opened \(opened.count) of \(places.count), not listed: \(absent)")
        XCTAssertTrue(Set(absent).isSubset(of: ["purchases", "assistant", "compare", "freeBooks", "oral", "feedback", "trash", "leaderboard", "ask"]), "\(round): not listed \(absent)") // these need an account or a shop
        // The app remembers which half of Learn was open; the next test wants its books.
        begin(); let learn = app.tabBars.buttons["Learn"].firstMatch
        if !learn.exists { app.terminate(); app.launchArguments = app.launchArguments.filter { $0 != "-screen" && $0 != "search" }; app.launch(); _ = learn.waitForExistence(timeout: 60) }
        if learn.exists { learn.tap() }; look(1); let books = app.buttons["Books"].firstMatch; if books.exists { books.tap(); look(0.6) }
        app.terminate()
    }
    @MainActor func test99EveryPlace() { continueAfterFailure = true; everyPlace("full", [], asDemo: true) }
    @MainActor func test100EveryPlaceQuietServer() { continueAfterFailure = true; everyPlace("quiet", ["-rehearsal", "new", "-net", "on"], asDemo: false) }
}
