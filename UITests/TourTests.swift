import XCTest

/// Walks through the app as a student does, with real touches. It is filmed: the pauses are there for the eye.
final class TourTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws { continueAfterFailure = false }
    /// How the screen looked when the test ended: a failure can be understood from it.
    @MainActor override func tearDown() async throws {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-end-\(name.split(separator: " ").last?.dropLast() ?? "test")"; a.lifetime = .keepAlways; add(a)
    }

    @MainActor func open(_ arguments: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
        app.launch()
    }
    /// The bar shrinks while reading down; scrolling back up brings all of it back.
    @MainActor func tab(_ name: String) {
        let button = app.tabBars.buttons[name]
        for _ in 0..<3 where !(button.exists && button.isHittable) { app.swipeDown(); look(0.6) }
        if !button.isHittable { app.tabBars.buttons.firstMatch.tap(); look(0.8) } // the small bar opens at a touch
        XCTAssertTrue(button.isHittable, "\(name) can be reached"); button.tap(); look(1)
    }
    func look(_ seconds: TimeInterval = 1) { Thread.sleep(forTimeInterval: seconds) }

    /// The film: the light arrives, a session is studied and finished, a book opens and closes, an exam, the shop, search.
    @MainActor func test1Tour() {
        open()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 20)); look(1.6)
        app.buttons["start"].tap(); look(1.4)
        XCTAssertTrue(app.buttons["strip"].waitForExistence(timeout: 5), "the strip above the tab bar shows the timer")
        app.swipeUp(velocity: .slow); look(0.8)
        app.swipeDown(velocity: .slow); look(0.6)
        app.buttons["strip"].firstMatch.tap(); look(2.2)
        app.buttons["finish"].tap(); look(2.2)
        XCTAssertFalse(app.buttons["strip"].exists, "no strip without a timer")

        tab("Learn")
        app.buttons["book-motion"].firstMatch.tap(); look(1.4)
        XCTAssertTrue(app.staticTexts["Inside"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        app.swipeUp(velocity: .slow); look(0.8)

        tab("Exams")
        app.buttons["chapter-c1"].firstMatch.tap(); look(1.4)
        app.buttons["start-exam"].tap(); look(1.6)
        for (question, option) in [("q1", 1), ("q2", 3), ("q3", 0), ("q4", 2), ("q5", 0), ("q6", 0)] {
            let answer = app.buttons["\(question)-\(option)"]
            XCTAssertTrue(answer.waitForExistence(timeout: 5)); XCTAssertTrue(answer.isHittable)
            answer.tap(); look(0.45)
            app.buttons["next"].tap(); look(0.9)
        }
        app.sheets.buttons["Hand in"].firstMatch.exists ? app.sheets.buttons["Hand in"].firstMatch.tap() : app.buttons.matching(NSPredicate(format: "label == 'Hand in'")).allElementsBoundByIndex.last!.tap()
        XCTAssertTrue(app.staticTexts["5 of 6 right"].waitForExistence(timeout: 8)); look(2)
        app.buttons["done"].tap(); look(1.2)

        tab("Shop")
        app.buttons["item-i-batch"].firstMatch.tap(); look(1.6)
        app.swipeUp(velocity: .slow); look(1)
        XCTAssertTrue(app.buttons["get"].isHittable)
        app.navigationBars.buttons.firstMatch.tap(); look(1.2)

        tab("Search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("wave"); look(1.5)
        XCTAssertTrue(app.staticTexts["Waves and sound"].waitForExistence(timeout: 5))
    }

    /// Reading down and up again, by day and by night. Filmed.
    @MainActor private func scroll(_ theme: String) {
        open(["-theme", theme])
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 20)); look(1.2)
        app.swipeUp(); look(0.5); app.swipeUp(); look(0.8); app.swipeDown(); look(0.5); app.swipeDown(); look(0.8)
        tab("Learn"); app.swipeUp(); look(0.5); app.swipeUp(); look(0.8)
        app.swipeDown(); look(0.5); app.swipeDown(); look(1)
        XCTAssertTrue(app.tabBars.buttons["Exams"].isHittable)
    }
    @MainActor func test4ScrollLight() { scroll("light") }
    @MainActor func test5ScrollDark() { scroll("dark") }

    /// The settings: every page opens natively, and a changed goal is on Today at once.
    @MainActor func test11Settings() {
        open()
        XCTAssertTrue(app.buttons["you"].firstMatch.waitForExistence(timeout: 20)); app.buttons["you"].firstMatch.tap(); look(1.4)
        for page in ["account", "studies", "study", "home", "notifications", "appearance", "privacy", "ai"] {
            let row = app.buttons[page].firstMatch
            let foot = app.windows.firstMatch.frame.maxY - 110 // the search field floats there
            for _ in 0..<8 where !(row.exists && row.isHittable && row.frame.maxY < foot) { app.swipeUp(velocity: .slow); look(0.6) }
            XCTAssertTrue(row.isHittable, page); row.tap(); look(1.2)
            if page == "study" { app.steppers.firstMatch.buttons.element(boundBy: 1).tap(); look(0.5); XCTAssertTrue(app.staticTexts["95 min"].exists, "the goal goes up by five") }
            XCTAssertFalse(app.webViews.firstMatch.exists, "\(page) is no web page")
            app.navigationBars.buttons.firstMatch.tap(); look(0.9)
        }
        for _ in 0..<3 where !app.staticTexts["95 min"].exists { app.swipeDown(velocity: .slow); look(0.4) }
        XCTAssertTrue(app.staticTexts["95 min"].exists, "the list shows the new goal")
    }

    /// Choosing what stands on Today: hidden, moved by the handle, and back to the usual order.
    @MainActor func test12Home() {
        open()
        let door = app.buttons["edit-home"].firstMatch; XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 60))
        for _ in 0..<6 where !(door.exists && door.isHittable) { app.swipeUp(velocity: .slow); look(0.4) }
        door.tap(); look(1.4)
        let words = app.switches["part-motivation"].firstMatch, four = app.switches["part-glance"].firstMatch, today = app.switches["part-today"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5) && today.isHittable); XCTAssertLessThan(words.frame.minY, four.frame.minY)
        four.switches.firstMatch.tap(); look(1.2); XCTAssertEqual(four.value as? String, "0", "hidden")
        let w = app.windows.firstMatch, x = w.frame.width - 40
        func at(_ y: CGFloat) -> XCUICoordinate { w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-home-\(name)"; a.lifetime = .keepAlways; add(a) }
        keep("before"); print("PACE edit home: from \(words.frame) to \(today.frame)")
        // The handle as the system names it; its place differs between iOS 26 and 27.
        let handle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).firstMatch, hasHandle = handle.waitForExistence(timeout: 2)
        print("PACE edit home: handle \(hasHandle ? "\(handle.frame)" : "has no name"), the old test pressed at x \(x)")
        let hold = hasHandle ? handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) : at(words.frame.midY)
        // A busy Mac sometimes loses the drag: tried up to three times, and it says how often.
        for i in 1...3 where words.frame.minY < today.frame.minY {
            hold.press(forDuration: 0.8, thenDragTo: w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: hasHandle ? handle.frame.midX : x, dy: today.frame.maxY + 6)), withVelocity: .slow, thenHoldForDuration: 0.4); look(1.2)
            print("PACE edit home: drag \(i), moved \(words.frame.minY > today.frame.minY)")
        }
        keep("after")
        XCTAssertGreaterThan(words.frame.minY, today.frame.minY, "moved below today's list")
        let back = app.buttons["usual-order"].firstMatch; XCTAssertTrue(back.isHittable, "the way back stands above the list"); keep("way-back")
        back.tap(); look(1.2)
        XCTAssertTrue(words.waitForExistence(timeout: 3) && words.isHittable, "the list shows its beginning again, where the change is")
        if !four.waitForExistence(timeout: 3) { print(app.debugDescription) } // says what is on the screen instead
        XCTAssertEqual(four.value as? String, "1", "shown again"); XCTAssertLessThan(words.frame.minY, four.frame.minY)
    }

    /// A made-up book: opened from its cover, turned, jumped in, made larger, recoloured, marked, and closed at its place.
    @MainActor func test13Reader() {
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-reader-\(name)"; a.lifetime = .keepAlways; add(a) }
        open(); tab("Learn"); app.buttons["open-book"].firstMatch.tap()
        let number = app.buttons["page-number"], close = app.buttons["close-book"], middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        XCTAssertTrue(number.waitForExistence(timeout: 20), "the book opens"); look(1.5); keep("open")
        XCTAssertTrue(app.images["Page 41"].isHittable, "at the page it was left")
        app.swipeLeft(); look(1); XCTAssertTrue(app.images["Page 42"].isHittable); XCTAssertFalse(close.exists && close.isHittable, "the bars go away while one reads"); keep("bare")
        let banner = XCUIApplication(bundleIdentifier: "com.apple.springboard").otherElements["NotificationShortLookView"].firstMatch; if banner.exists { banner.swipeUp(); look(1) } // the simulator's own news
        middle.tap(); look(0.8); keep("bars"); XCTAssertTrue(close.isHittable, "and come back with a tap")
        number.tap(); look(0.8); app.textFields.firstMatch.typeText("60"); app.buttons["Go"].firstMatch.tap(); look(1.2)
        XCTAssertTrue(app.images["Page 60"].waitForExistence(timeout: 5)); XCTAssertTrue(app.buttons["back-to-page"].exists, "a way back"); keep("jumped")
        app.buttons["back-to-page"].tap(); look(1); XCTAssertTrue(app.images["Page 42"].isHittable)
        app.buttons["find"].tap(); look(1); let words = app.searchFields.firstMatch; XCTAssertTrue(words.waitForExistence(timeout: 5)); if !app.keyboards.firstMatch.exists { words.tap() }; words.typeText("wavelength"); look(1.5); keep("search")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Page 2'")).firstMatch.tap(); look(1.4); XCTAssertTrue(app.images["Page 2"].waitForExistence(timeout: 5) && app.images["Page 2"].isHittable, "the page with the word"); keep("found")
        app.buttons["back-to-page"].tap(); look(1); XCTAssertTrue(app.images["Page 42"].isHittable)
        app.buttons["mark"].tap(); look(0.5); app.buttons["look"].tap(); look(0.8); keep("look"); app.buttons["look-dark"].tap(); look(0.8)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap(); look(0.8); keep("dark")
        if !app.buttons["list"].isHittable { middle.tap(); look(0.8) }
        app.buttons["list"].tap(); look(1); keep("contents"); XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Worked examples'")).firstMatch.exists)
        app.buttons["Bookmarks"].firstMatch.tap(); look(1); keep("bookmarks"); XCTAssertTrue(app.staticTexts["Page 42"].exists || app.buttons.containing(NSPredicate(format: "label CONTAINS 'Page 42'")).firstMatch.exists)
        app.buttons["Pages"].firstMatch.tap(); look(1.4); keep("pages")
        app.buttons["Close"].firstMatch.tap(); look(1)
        // Turning the phone, or changing how pages run, never moves the place: it is kept on the account.
        for turn in [UIDeviceOrientation.landscapeLeft, .portrait] { XCUIDevice.shared.orientation = turn; look(2); keep(turn == .portrait ? "upright" : "turned") }
        if !close.isHittable { middle.tap(); look(0.8) }
        XCTAssertTrue((number.value as? String)?.contains("42") == true, "the page after turning: \(number.value ?? "")")
        for view in ["Continuous", "Single page"] {
            app.buttons["look"].tap(); look(0.8); app.buttons[view].firstMatch.tap(); look(0.8)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap(); look(1.2)
            if !close.isHittable { middle.tap(); look(0.8) }
            keep(view == "Continuous" ? "runs" : "single"); XCTAssertTrue((number.value as? String)?.contains("42") == true, "\(view): \(number.value ?? "")")
        }
        middle.doubleTap(); look(1.4); keep("zoomed"); middle.doubleTap(); look(1)
        if !close.isHittable { middle.tap(); look(0.8) }
        close.tap(); look(1.4); if number.exists { keep("still-open"); print("PACE the book stayed open: \(app.debugDescription)"); XCTFail("Back closes the book") }
        XCTAssertTrue(app.buttons["open-book"].firstMatch.waitForExistence(timeout: 5))
    }

    /// Folders inside folders, a search in one, and a book of which only the first pages are open.
    @MainActor func test15Folders() {
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-shelf-\(name)"; a.lifetime = .keepAlways; add(a) }
        open(["-screen", "shelf"])
        let batch = app.buttons["folder-f1"].firstMatch; XCTAssertTrue(batch.waitForExistence(timeout: 20)); look(1.5); keep("top")
        XCTAssertFalse(app.buttons["folder-f4"].exists, "an empty folder is not shown")
        for _ in 0..<3 where !batch.isHittable { app.swipeUp(velocity: .slow); look(0.5) }
        batch.tap(); look(1.2); keep("batch"); app.buttons["folder-f2"].firstMatch.tap(); look(1.2); keep("papers")
        app.swipeUp(); look(1); keep("papers-low"); app.swipeDown(); app.swipeDown(); look(0.8)
        let field = app.searchFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("paper 28"); look(1.2); keep("found")
        XCTAssertTrue(app.buttons["book-p28"].exists); XCTAssertFalse(app.buttons["book-p2"].exists)
        app.buttons["book-p28"].firstMatch.tap(); look(1.4); keep("paper")
        open(["-screen", "shelf"]); XCTAssertTrue(batch.waitForExistence(timeout: 20))
        let sample = app.buttons["book-u3"].firstMatch; for _ in 0..<5 where !(sample.exists && sample.isHittable) { app.swipeUp(velocity: .slow); look(0.5) }
        sample.tap(); look(1.4); app.buttons["Read on"].firstMatch.tap(); XCTAssertTrue(app.buttons["page-number"].waitForExistence(timeout: 20)); look(1)
        app.buttons["page-number"].tap(); look(0.8); app.textFields.firstMatch.typeText("8"); app.buttons["Go"].firstMatch.tap(); look(1.2)
        app.swipeLeft(); look(1.4); keep("preview-end"); XCTAssertTrue(app.staticTexts["This is the end of the preview"].isHittable)
    }

    /// An animated book with made-up slides: it moves on, asks, is put wider, ends; and the sample ends sooner.
    @MainActor func test16Slides() {
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-slides-\(name)"; a.lifetime = .keepAlways; add(a) }
        func at(_ n: Int, of all: Int = 7) -> Bool { let there = NSPredicate(format: "identifier == 'slide-number' AND value == %@", "Slide \(n) of \(all)"); return app.buttons.matching(there).firstMatch.waitForExistence(timeout: 8) }
        open(["-screen", "slides", "-touches"]); XCTAssertTrue(app.buttons["slide-number"].waitForExistence(timeout: 40)); XCTAssertTrue(at(2)); look(1.5); keep("open")
        let web = app.webViews.firstMatch; XCTAssertTrue(web.staticTexts["One wave"].waitForExistence(timeout: 5), "the slide itself is on the screen")
        web.swipeRight(); let there = at(1); print("PACE slides: a swipe inside a chapter turns \(there)"); if there { web.swipeLeft(); print("PACE slides: and back \(at(2))") }; if !at(2) { app.buttons["step-on"].tap() }
        app.buttons["step-on"].tap(); XCTAssertTrue(at(3)); look(0.6); app.buttons["step-on"].tap(); app.buttons["step-on"].tap(); look(0.8); keep("steps")
        app.buttons["step-on"].tap(); XCTAssertTrue(at(4)); look(0.8); web.buttons["Energy"].firstMatch.tap(); look(0.8); keep("answer")
        web.swipeLeft(); var by = "a quick swipe"; if !at(5) { by = "a slow drag"; web.swipeLeft(velocity: .slow) } // says which way of turning works
        if !at(5) { by = "the button only"; keep("no-swipe"); app.buttons["step-on"].tap() }
        XCTAssertTrue(at(5)); print("PACE slides: the next chapter came by \(by)"); if by != "a quick swipe" { XCTFail("a swipe turns to the next chapter, it came by \(by)") }; look(1.2); keep("next-chapter")
        app.buttons["look"].tap(); look(0.8); keep("look"); app.segmentedControls.buttons["Dark"].firstMatch.tap(); look(0.4); app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.7)).tap(); look(0.8); keep("dark")
        app.buttons["list"].tap(); look(1); keep("contents"); app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Waves that move'")).firstMatch.tap(); XCTAssertTrue(at(1)); look(1); keep("jumped")
        app.buttons["back-to-slide"].tap(); XCTAssertTrue(at(5))
        app.buttons["full"].tap(); look(1); keep("full"); XCTAssertFalse(app.buttons["step-on"].exists); app.buttons["leave-full"].tap(); look(0.8)
        XCUIDevice.shared.orientation = .landscapeLeft; look(2); keep("turned"); XCUIDevice.shared.orientation = .portrait; look(1.5); XCTAssertTrue(at(5))
        app.buttons["slide-number"].tap(); look(0.8); app.textFields.firstMatch.typeText("7"); app.buttons["Go"].firstMatch.tap(); XCTAssertTrue(at(7)); app.buttons["step-on"].tap(); look(1); keep("end")
        XCTAssertTrue(app.staticTexts["You have reached the end of the book"].exists); app.buttons["stay"].tap(); look(0.6)
        open(["-screen", "slides-sample", "-touches"]); XCTAssertTrue(app.buttons["slide-number"].waitForExistence(timeout: 40)); XCTAssertTrue(at(1)); XCTAssertTrue(app.webViews.firstMatch.staticTexts["Waves that move"].waitForExistence(timeout: 10)); look(1)
        app.webViews.firstMatch.swipeLeft(); XCTAssertTrue(at(2)); app.webViews.firstMatch.swipeLeft(); XCTAssertTrue(at(3)); app.webViews.firstMatch.swipeLeft(); look(1); keep("sample-end")
        XCTAssertTrue(app.staticTexts["This is the end of the sample"].exists)
    }

    /// Everything around an exam: the rules, the clock, pausing and going on, the map, a report, trying again, bookmarks, ranking.
    @MainActor func test17Exams() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-exam-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func tap(_ id: String, _ wait: TimeInterval = 1) { let b = button(id); XCTAssertTrue(b.waitForExistence(timeout: 8), "\(id) is there"); if b.exists { b.tap() }; look(wait) }
        func handIn() { let sure = app.buttons.matching(NSPredicate(format: "label == 'Hand in'")).allElementsBoundByIndex.last; XCTAssertNotNil(sure, "asked once more"); sure?.tap(); look(1.5) }
        open(["-screen", "exams"]); XCTAssertTrue(button("chapter-c1").waitForExistence(timeout: 60)); look(); keep("list")
        tap("subject-chemistry"); XCTAssertTrue(button("chapter-c2").exists); keep("list-chemistry"); tap("subject-physics")
        tap("chapter-c1", 1.4); keep("rules"); tap("start-exam", 2); keep("paper")
        let raw = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'mathrm' OR label CONTAINS 'dfrac'"))
        XCTAssertEqual(raw.count, 0, "formulas are drawn, not shown as they are written")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'How far does the body go'")).firstMatch.exists)
        app.scrollViews.containing(.button, identifier: "q1-4").allElementsBoundByIndex.last?.swipeUp(); look(0.8); keep("paper-low"); XCTAssertTrue(button("q1-4").isHittable, "the last answer can be reached")
        tap("q1-1", 0.4); tap("later", 0.4); tap("next"); keep("paper-2"); tap("map"); keep("map"); tap("to-3", 1.4)
        XCTAssertTrue(button("q3-0").isHittable, "the map goes to the question"); keep("paper-3")
        tap("pause", 1.2); XCTAssertTrue(app.staticTexts["Paused"].exists); XCTAssertFalse(button("q3-0").exists && button("q3-0").isHittable, "covered while it is paused"); keep("paused")
        tap("leave-paused", 1.6); XCTAssertTrue(button("going").exists, "the paused exam waits on top"); keep("going")
        tap("going", 1.6); tap("resume", 1.4); XCTAssertTrue(button("q2-0").isHittable, "it opens after the last answered question")
        tap("more-q2"); app.buttons["Report a problem"].firstMatch.tap(); look(); app.typeText("Two answers are right"); keep("report"); tap("send-report", 0.8); XCTAssertTrue(app.staticTexts["Thank you. We look at it."].exists || app.descendants(matching: .any)["report-sent"].exists); look(2.2)
        tap("q2-0"); tap("map"); tap("map-hand-in", 1.4); keep("hand-in"); handIn()
        XCTAssertTrue(app.staticTexts["1 of 6 right"].waitForExistence(timeout: 8)); look(1.4); keep("result")
        app.swipeUp(); look(); XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Your time'")).firstMatch.waitForExistence(timeout: 4), "the time stands at its question"); keep("result-2"); let how = button("solution-q1"); for _ in 0..<5 where how.exists && how.frame.maxY > button("done").frame.minY - 20 { app.swipeUp(velocity: .slow); look(0.4) }; if how.waitForExistence(timeout: 3), how.isHittable { how.tap(); look(); keep("solution") }
        tap("done", 1.4)
        for _ in 0..<3 where !button("again-page").isHittable { app.swipeUp(); look(0.6) }
        keep("yours"); tap("again-page", 1.4); keep("again"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        tap("saved-page", 1.4); keep("saved"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        tap("board-door", 1.4); keep("ranking"); app.switches["show-name"].firstMatch.tap(); look(); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
    }

    /// The exam bank: a ready set with a passage and a program, a mixed exam over two chapters, and a written set the student marks.
    @MainActor func test18Bank() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-bank-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func tap(_ id: String, _ wait: TimeInterval = 1) { let b = button(id); XCTAssertTrue(b.waitForExistence(timeout: 8), "\(id) is there"); if b.exists { b.tap() }; look(wait) }
        func handIn() { let sure = app.buttons.matching(NSPredicate(format: "label == 'Hand in'")).allElementsBoundByIndex.last; XCTAssertNotNil(sure, "asked once more"); sure?.tap(); look(1.5) }
        open(["-screen", "exams"]); XCTAssertTrue(button("bank").waitForExistence(timeout: 60)); keep("door"); tap("bank", 1.4); keep("papers")
        tap("paper-phy1", 1.2); keep("chapters"); tap("chapter-b1", 1.6); keep("chapter")
        tap("set-s1", 1.4); keep("rules"); tap("start-exam", 2); keep("paper")
        let raw = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'mathrm' OR label CONTAINS 'dfrac' OR label CONTAINS '**'"))
        tap("bq1-1", 0.4); tap("next", 1.4); keep("statements"); tap("next", 1.4); keep("passage"); XCTAssertEqual(raw.count, 0, "formulas are drawn")
        XCTAssertTrue(app.staticTexts["Passage"].firstMatch.exists); tap("map"); tap("map-hand-in", 1.4); handIn()
        XCTAssertTrue(app.staticTexts["1 of 4 right"].waitForExistence(timeout: 8)); look(1.4); keep("result"); XCTAssertFalse(app.staticTexts["Points earned"].exists)
        app.swipeUp(); look(); keep("result-2"); tap("done", 1.6)
        tap("set-s2", 1.4); keep("written-rules"); tap("start-exam", 2); keep("written"); tap("map"); tap("map-hand-in", 1.4); keep("written-hand-in"); handIn()
        XCTAssertTrue(app.staticTexts["Your own marks"].waitForExistence(timeout: 8)); look(1.4); keep("own")
        for _ in 0..<4 where !(button("mark-bc1-0").exists && button("mark-bc1-0").isHittable) { app.swipeUp(velocity: .slow); look(0.5) }
        tap("mark-bc1-0"); keep("own-menu"); app.buttons["0.5 of 1"].firstMatch.tap(); look(1.2); keep("own-given")
        for _ in 0..<4 where !app.staticTexts["1 of 8 parts marked"].exists { app.swipeDown(); look(0.5) }
        XCTAssertTrue(app.staticTexts["1 of 8 parts marked"].exists, "the sum follows the mark"); tap("done", 1.6)
        app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        tap("several", 0.8); tap("chapter-b1", 0.4); tap("chapter-b2", 0.6); keep("several"); tap("go-several", 1.4); keep("mixed-rules"); tap("start-exam", 2)
        for _ in 0..<4 { tap("next", 0.8) }; keep("picture"); tap("leave-exam"); app.buttons["Pause and leave"].firstMatch.tap(); look(1.8)
        app.navigationBars.buttons.firstMatch.tap(); look(1.2); XCTAssertTrue(button("going").exists, "the paused exam waits on the bank's page"); keep("going")
        for _ in 0..<2 where !button("bank-results").isHittable { app.swipeUp(); look(0.5) }
        tap("bank-results", 1.4); keep("past"); app.buttons["CQ and written"].firstMatch.tap(); look(1.2); keep("past-written"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        tap("bank-saved", 1.4); keep("saved"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
    }

    /// A course: its lessons, a video that really plays, the notes in the reader, a comment, the next lesson, and the small window.
    /// A book is saved, opens on a phone without internet, and is gone when it is removed. The files are real; the book is made up.
    @MainActor func test22Kept() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-kept-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        open(["-screen", "shelf", "-offline", "YES"]); let book = button("book-u1").exists ? button("book-u1") : button("open-book")
        XCTAssertTrue(book.waitForExistence(timeout: 60)); book.tap(); look(1.5)
        if button("close-book").exists { XCTFail("the reader opened, not the book's page"); return }
        for _ in 0..<4 where !(button("keep").exists && button("keep").isHittable) { app.swipeUp(velocity: .slow); look(0.4) }
        keep("offer"); button("keep").tap()
        let here = app.descendants(matching: .any)["kept"].firstMatch; XCTAssertTrue(here.waitForExistence(timeout: 30), "it is saved"); look(1); keep("here")
        app.buttons.matching(NSPredicate(format: "label IN {'Read on', 'Start reading'}")).firstMatch.tap()
        let number = button("page-number"); XCTAssertTrue(number.waitForExistence(timeout: 20), "it opens without internet"); look(1.5); keep("reading")
        if !button("close-book").isHittable { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); look(0.8) }
        button("close-book").tap(); look(1.4)
        button("unkeep").tap(); look(0.8); keep("remove"); app.buttons.matching(NSPredicate(format: "label == 'Remove from this phone' AND identifier != 'unkeep'")).firstMatch.tap(); look(1)
        XCTAssertTrue(button("keep").waitForExistence(timeout: 5), "and can be saved again"); keep("gone")
    }

    /// The student's own files: the list says what can be opened, one opens at its page, a name is changed, one goes and comes back.
    @MainActor func test23Files() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-files-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        open(["-screen", "files"]); XCTAssertTrue(button("file-own1").waitForExistence(timeout: 60)); look(1.2); keep("list")
        XCTAssertTrue(button("file-own3").isEnabled, "a locked file asks for its password")
        button("add-file").tap(); look(0.8); keep("ways"); app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap(); look(0.8)
        button("file-own1").tap(); let number = button("page-number"); XCTAssertTrue(number.waitForExistence(timeout: 20)); look(1.5)
        XCTAssertTrue((number.value as? String ?? "").contains("7"), "at the page where it was left: \(number.value ?? "")"); keep("reading")
        if !button("close-book").isHittable { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); look(0.8) }
        button("close-book").tap(); look(1.4)
        button("more-own1").tap(); look(0.6); app.buttons["Name and subject"].firstMatch.tap(); look(0.8)
        let title = app.textFields["file-name"].firstMatch; title.tap(); title.typeText(" 2"); keep("name"); button("file-save").tap(); look(1.5)
        XCTAssertTrue(button("file-own1").label.contains(" 2"), "the new name stands: \(button("file-own1").label)")
        button("more-own1").tap(); look(0.6); app.buttons["Save for reading without internet"].firstMatch.tap(); look(2.5); keep("kept")
        button("more-own1").tap(); look(0.6); XCTAssertTrue(app.buttons["Remove from this phone"].firstMatch.waitForExistence(timeout: 5), "it is on this phone now"); app.buttons["Remove from this phone"].firstMatch.tap(); look(0.8)
        button("more-own2").tap(); look(0.6); app.buttons["Move to the trash"].firstMatch.tap()
        XCTAssertTrue(button("undo-file").waitForExistence(timeout: 5)); look(0.6); keep("gone"); XCTAssertFalse(button("file-own2").exists)
        button("undo-file").tap(); XCTAssertTrue(button("file-own2").waitForExistence(timeout: 5), "it came back")
    }

    /// An exam of a course: every kind of question is answered, pages are added, moved and shown, it is handed in, and the marked one shows its answers.
    @MainActor func test24CourseExam() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-exam-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        open(["-screen", "course-exam", "-camera", "made-up"]); XCTAssertTrue(button("sit").waitForExistence(timeout: 60)); look(1.2); keep("before")
        button("sit").tap(); XCTAssertTrue(button("q1-b").waitForExistence(timeout: 20)); look(1); button("q1-b").tap(); look(0.5); keep("one")
        XCTAssertTrue(button("q1-b").isSelected); button("next").tap(); look(0.8); button("q2-false").tap(); look(0.4); button("next").tap(); look(0.8)
        button("q3-a").tap(); button("q3-b").tap(); look(0.4); XCTAssertTrue(button("q3-a").isSelected && button("q3-b").isSelected, "several stay chosen"); keep("several")
        button("next").tap(); look(0.8)
        button("choose-q4").tap(); look(2); XCTAssertTrue(button("page-q4-1").waitForExistence(timeout: 10)); keep("pages")
        button("page-q4-0").tap(); look(1.2); keep("page"); button("close-page").tap(); look(0.8)
        button("map").tap(); look(0.8); keep("map"); app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap(); look(0.8)
        button("next").tap(); look(0.8); keep("hand-in"); app.buttons.matching(NSPredicate(format: "label == 'Hand in'")).allElementsBoundByIndex.last { $0.isHittable && $0.identifier != "next" }?.tap()
        XCTAssertTrue(app.staticTexts["score"].waitForExistence(timeout: 20)); look(0.8); keep("handed-in"); button("close-exam").tap(); look(1.4); keep("after")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sitting-'")).firstMatch.exists, "the try stands in the list")
        app.navigationBars.buttons.firstMatch.tap(); look(1.2); if button("open-exams").exists { button("open-exams").tap(); look(1) }
        keep("in-course"); button("exam-x2").tap(); XCTAssertTrue(button("sitting-s0").waitForExistence(timeout: 10)); look(1.2); keep("ranking")
        button("sitting-s0").tap(); XCTAssertTrue(app.staticTexts["score"].waitForExistence(timeout: 10)); look(1.2); keep("marked"); app.swipeUp(); look(0.8); keep("marked-2"); app.swipeUp(); look(0.8); keep("marked-3")
    }

    /// A written set for a teacher: chosen, handed in, photographed, sent.
    @MainActor func test26TeacherPaper() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-teacher-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func tap(_ id: String, _ wait: TimeInterval = 1.4) { let b = button(id); XCTAssertTrue(b.waitForExistence(timeout: 8), "\(id) is there"); for _ in 0..<6 where !b.isHittable { app.swipeUp(velocity: .slow); look(0.4) }; if b.exists { b.tap() }; look(wait) }
        open(["-screen", "exams", "-camera", "made-up"]); XCTAssertTrue(button("bank").waitForExistence(timeout: 60)); tap("bank"); tap("paper-phy1"); tap("chapter-b1", 1.6); tap("set-s2")
        app.buttons["A teacher"].firstMatch.tap(); look(0.8); keep("rules"); tap("start-exam", 2); tap("map"); tap("map-hand-in")
        app.buttons.matching(NSPredicate(format: "label == 'Hand in'")).allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(button("send-paper").waitForExistence(timeout: 10), "the photos come next"); look(1.2); keep("add")
        tap("choose-bc1", 2.4); XCTAssertTrue(button("page-bc1-1").waitForExistence(timeout: 10)); keep("pages")
        tap("send-paper"); keep("sure"); app.buttons.matching(NSPredicate(format: "label == 'Send to the teacher'")).allElementsBoundByIndex.last { $0.isHittable && $0.identifier != "send-paper" }?.tap()
        XCTAssertTrue(app.descendants(matching: .any)["with-teacher"].firstMatch.waitForExistence(timeout: 12), "it is with the teacher"); look(1.2); keep("sent")
    }

    /// A batch: what is in it, a word in its chat, a question to the mentor.
    @MainActor func test25Batch() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-batch-\(name)"; a.lifetime = .keepAlways; add(a) }
        func reach(_ id: String) { let b = app.buttons[id].firstMatch; for _ in 0..<8 where !(b.exists && b.isHittable) { app.swipeUp(velocity: .slow); look(0.4) }; XCTAssertTrue(b.isHittable, "\(id) can be reached"); b.tap(); look(1.4) }
        func say(_ words: String) {
            let field = app.descendants(matching: .any)["write-message"].firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText(words)
            app.buttons["send-message"].firstMatch.tap(); XCTAssertTrue(app.staticTexts[words].waitForExistence(timeout: 8), "it stands in the talk"); look(0.8)
        }
        open(["-screen", "batch"]); XCTAssertTrue(app.descendants(matching: .any)["ask-mentor"].firstMatch.waitForExistence(timeout: 60)); look(1.2); keep("home")
        reach("ask-mentor"); say("How long should an answer be?"); keep("mentor"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        reach("batch-chat"); keep("chat"); say("See you in class."); keep("chat-mine"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        reach("batch-questions"); XCTAssertTrue(app.buttons["ask"].firstMatch.waitForExistence(timeout: 8), "the questions of the batch"); keep("questions"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        reach("batch-files"); XCTAssertTrue(app.staticTexts["Lecture notes, week one"].firstMatch.waitForExistence(timeout: 8), "the files of the batch"); keep("files"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        reach("batch-notices"); look(1); keep("notices"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        app.swipeUp(); look(0.8); keep("home-2")
    }

    /// The shop stands as on the website, a student of law sees nothing of science, and a closed shop is no fault.
    @MainActor func test21Shop() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-shop-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func find(_ id: String) { for _ in 0..<7 where !(button(id).exists && button(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) } }
        open(["-screen", "shop"]); XCTAssertTrue(button("group-all").waitForExistence(timeout: 60)); look(1.5); keep("top")
        XCTAssertTrue(app.staticTexts["For you"].exists); find("item-i-set"); keep("books"); find("item-i-waves"); keep("yours")
        for _ in 0..<7 where !button("group-books").isHittable { app.swipeDown(); look(0.3) }
        button("group-books").tap(); look(0.8); keep("only-books"); XCTAssertFalse(button("item-i-batch").exists, "only the books stay")
        button("item-i-law").tap(); look(1.6); keep("book"); XCTAssertTrue(app.staticTexts["Contents"].exists || app.staticTexts["Yours for life"].exists)
        button("get").tap(); look(1.2); keep("checkout"); XCTAssertTrue(button("pay").exists); button("checkout-close").tap(); look(0.8); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        button("group-all").tap(); look(0.8); button("item-i-batch").tap(); look(1.6); keep("batch"); app.swipeUp(velocity: .slow); look(0.6); keep("batch-inside"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        button("items").tap(); look(1.2); keep("mine"); XCTAssertTrue(app.staticTexts["Waves and sound"].exists)

        open(["-student", "law"]); XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 60)); look(2.5); keep("law-today")
        for word in ["Physics", "Chemistry", "Higher maths", "Biology"] { XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", word)).firstMatch.exists, "\(word) on a law student's Today") }
        tab("Learn"); look(1); keep("law-books"); XCTAssertTrue(app.staticTexts["No books yet"].exists)
        tab("Search"); look(1); keep("law-search"); for word in ["Physics", "Chemistry", "Biology"] { XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", word)).firstMatch.exists, "\(word) in a law student's search") }
        for _ in 0..<8 where !app.staticTexts["Contract law"].exists { app.swipeUp(); look(0.3) }
        XCTAssertTrue(app.staticTexts["Contract law"].exists)
        open(["-screen", "shop", "-empty", "YES"]); XCTAssertTrue(app.staticTexts["Nothing is on offer yet."].waitForExistence(timeout: 30)); keep("closed")
    }

    /// The made-up shop from the price to the receipt: its bank page leads back over the real return address. No real money anywhere.
    @MainActor func test43Paying() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-pay-\(name)"; a.lifetime = .keepAlways; add(a) }
        func thing(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func tap(_ id: String, _ wait: TimeInterval = 1) { let b = thing(id); XCTAssertTrue(b.waitForExistence(timeout: 15), "\(id) is there"); for _ in 0..<5 where b.exists && !b.isHittable { app.swipeUp(velocity: .slow); look(0.4) }; if b.exists { b.tap() }; look(wait) }
        func bank(_ words: String, _ name: String) {
            let link = app.webViews.links[words].firstMatch; XCTAssertTrue(link.waitForExistence(timeout: 30), "the made-up bank is open"); keep(name); if link.exists { link.tap() }
        }
        open(["-screen", "checkout"]); XCTAssertTrue(thing("promo").waitForExistence(timeout: 60)); look(1.2); keep("checkout")
        thing("promo").tap(); app.typeText("WRONG\n"); XCTAssertTrue(thing("promo-trouble").waitForExistence(timeout: 10)); keep("wrong-code")
        thing("promo").tap(); app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "WELCOME10\n"); XCTAssertTrue(thing("promo-applied").waitForExistence(timeout: 10)); look(0.6); keep("code")
        tap("pay", 0.2); bank("The payment fails", "bank"); XCTAssertTrue(thing("standing").waitForExistence(timeout: 30), "it says that it did not go through"); look(1); keep("failed")
        tap("pay-again"); tap("pay", 0.2); XCTAssertTrue(app.webViews.links["Pay (made up)"].firstMatch.waitForExistence(timeout: 30)); tap("bank-close", 3)
        XCTAssertTrue(thing("reopen").waitForExistence(timeout: 15), "closing the bank's page is not a failure"); keep("closed"); tap("reopen"); bank("Pay (made up)", "bank-again")
        XCTAssertTrue(thing("paid").waitForExistence(timeout: 30), "paid"); look(1); keep("paid"); tap("make-receipt", 3); XCTAssertTrue(thing("share-receipt").waitForExistence(timeout: 20), "the receipt is a PDF"); keep("receipt-file")
        open(["-screen", "cart"]); XCTAssertTrue(thing("total").waitForExistence(timeout: 60)); look(1.2); keep("cart"); tap("take-i-lines"); XCTAssertTrue(thing("undo").exists); keep("cart-less"); tap("undo", 1.5)
        tap("pay"); XCTAssertFalse(app.webViews.firstMatch.exists, "a double is asked about first"); keep("cart-double"); tap("pay", 0.2); bank("Pay (made up)", "cart-bank"); XCTAssertTrue(thing("paid").waitForExistence(timeout: 30)); keep("cart-paid")
        open(["-screen", "orders"]); XCTAssertTrue(thing("order-o-old-1").waitForExistence(timeout: 60)); look(1); keep("orders"); tap("order-o-old-1", 1.4); keep("receipt")
        open(["-screen", "item-next"]); tap("preregister", 1.2); keep("preregistered"); XCTAssertFalse(thing("preregister").exists)
    }

    @MainActor func test19Courses() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-course-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func tap(_ id: String, _ wait: TimeInterval = 1) { let b = button(id); XCTAssertTrue(b.waitForExistence(timeout: 10), "\(id) is there"); if b.exists { b.tap() }; look(wait) }
        func find(_ id: String) { for _ in 0..<6 where !(button(id).exists && button(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) } }
        open(["-screen", "courses"]); XCTAssertTrue(button("course-c1").waitForExistence(timeout: 60)); look(1.5); keep("list")
        tap("course-c3", 1.4); keep("closed"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        tap("course-c1", 1.8); keep("course"); tap("lesson-l2", 4); keep("lesson")
        let film = app.otherElements["film"].firstMatch; XCTAssertTrue(film.waitForExistence(timeout: 20), "the player is there")
        film.tap(); look(0.8); keep("controls")
        let play = app.buttons.matching(NSPredicate(format: "label == 'Play' OR label == 'Play/Pause'")).firstMatch
        if play.waitForExistence(timeout: 4) { play.tap() }; look(4); keep("plays")
        film.tap(); look(0.6); keep("plays-controls")
        tap("done", 1); XCTAssertTrue(button("done").isSelected, "marked as done"); keep("done")
        find("file-f1"); keep("files"); tap("file-f1", 3); keep("notes")
        if !button("close-book").exists { app.tap(); look(0.6) }; tap("close-book", 1.4)
        if app.buttons["page-number"].exists { keep("still-open"); print("PACE the reader stayed open: \(app.debugDescription)"); XCTFail("Back closes the PDF") }
        find("next-lesson"); keep("next"); let words = app.descendants(matching: .any)["comment"].firstMatch
        for _ in 0..<5 where !(words.exists && words.isHittable) { app.swipeUp(velocity: .slow); look(0.4) }
        XCTAssertTrue(words.exists); words.tap(); words.typeText("Now I see it."); look(0.6); keep("typing"); tap("send-comment", 1.6)
        XCTAssertTrue(app.staticTexts["Now I see it."].waitForExistence(timeout: 6), "the comment stands in the list"); keep("said")
        tap("more-k1", 0.8); keep("comment-menu"); app.buttons["Report"].firstMatch.tap(); look(1); keep("report"); app.buttons["Advertising or spam"].firstMatch.tap(); look(1); keep("reported")
        for _ in 0..<6 where !(button("next-lesson").exists && button("next-lesson").isHittable) { app.swipeDown(velocity: .slow); look(0.4) }
        tap("next-lesson", 4); XCTAssertTrue(app.descendants(matching: .any)["lesson-title"].firstMatch.label.contains("The swing"), "the next lesson"); keep("lesson-3")
        app.navigationBars.buttons.firstMatch.tap(); look(1.6); keep("course-after")
        app.navigationBars.buttons.firstMatch.tap(); look(1.4); keep("list-after")
        app.tabBars.buttons["Today"].firstMatch.tap(); look(1.2)
        for _ in 0..<6 where !(button("today-course-c2").exists && button("today-course-c2").isHittable) { app.swipeUp(); look(0.4) }
        keep("today"); tap("today-course-c2", 1.8); XCTAssertTrue(button("lesson-l5").waitForExistence(timeout: 8), "Today leads to the course"); keep("from-today")
    }

    /// The study timer outside the app: small in the island, opened there, its buttons work, and the app agrees afterwards.
    @MainActor func test14Island() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-island-\(name)"; a.lifetime = .keepAlways; add(a) }
        let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        open(); XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 20)); app.buttons["start"].tap(); look(1.4)
        app.buttons["strip"].firstMatch.tap(); look(1.6); keep("clock")
        if app.buttons["ask-knock"].exists {
            app.buttons["ask-knock"].tap()
            let yes = phone.alerts.buttons["Allow"].firstMatch; if yes.waitForExistence(timeout: 6) { yes.tap() }; look(1)
            XCTAssertFalse(app.buttons["ask-knock"].exists, "asked once")
        }
        XCUIDevice.shared.press(.home); look(2.5); keep("small"); look(3); keep("small-later")
        // The simulator needs a while to draw a card for the first time: asked up to three times, and it says how often.
        let pause = phone.buttons["Pause"].firstMatch, island = phone.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.windows.firstMatch.frame.width / 2, dy: 32))
        for i in 1...3 where !pause.exists { island.press(forDuration: 1.2); let there = pause.waitForExistence(timeout: 12); print("PACE island: opened \(i), buttons \(there)"); keep("open-\(i)") }
        XCTAssertTrue(pause.exists, "the opened island has its buttons")
        if pause.exists { let pressed = Date(); pause.tap()
            // Nobody asks the Home Screen anything for a while: asking may itself hold the press back.
            Thread.sleep(forTimeInterval: 12); keep("quiet"); print("PACE island: left alone after the press, asked \(Int(-pressed.timeIntervalSinceNow)) s later")
            let said = phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Go on' OR label CONTAINS 'Paused'")).firstMatch, went = said.waitForExistence(timeout: 20); print("PACE island: paused outside, on the open card, \(went)"); keep("paused")
            if !went { // closed and opened again: is only the open card old, or the island as well?
                phone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap(); look(3); keep("paused-small"); island.press(forDuration: 1.2)
                let later = said.waitForExistence(timeout: 60); print("PACE island: paused outside, opened again, \(later), \(Int(-pressed.timeIntervalSinceNow)) s after the press"); keep("paused-again"); XCTAssertTrue(later, "the island is paused")
            }
        }
        app.activate(); look(2); let inside = app.buttons["Go on"].firstMatch.waitForExistence(timeout: 5); print("PACE island: paused inside \(inside)"); XCTAssertTrue(inside, "the app is paused as well"); keep("back")
        // The same change made inside the app: does the card outside follow then?
        if inside { app.buttons["Go on"].firstMatch.tap(); look(2); app.buttons["Pause"].firstMatch.tap(); look(3); XCUIDevice.shared.press(.home); look(3); island.press(forDuration: 1.2)
            print("PACE island: paused in the app, the card says so \(phone.buttons["Go on"].firstMatch.waitForExistence(timeout: 15))"); keep("paused-in-app"); app.activate(); look(2) }
        if app.buttons["finish"].exists { app.buttons["finish"].tap(); look(2) } // leaves nothing behind for the next test
    }

    /// The real list: ticking, studying one task, adding one, a reminder put off, a notice read and answered.
    @MainActor func test20Today() {
        continueAfterFailure = true
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-today-\(name)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func tap(_ id: String, _ wait: TimeInterval = 1) { let b = button(id); XCTAssertTrue(b.waitForExistence(timeout: 8), "\(id) is there"); if b.exists { b.tap() }; look(wait) }
        func find(_ id: String) { for _ in 0..<6 where !(button(id).exists && button(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) } }
        open(); XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 60)); look(); keep("top")
        find("task-s3"); keep("list"); tap("task-s3", 1.4); XCTAssertTrue(button("task-s3").isSelected, "ticked")
        tap("study-s4", 1.6); XCTAssertTrue(button("strip").waitForExistence(timeout: 5), "the timer runs for that task"); keep("runs")
        tap("strip", 1.6); XCTAssertTrue(app.staticTexts["Cell division"].exists, "the timer says what is studied"); tap("finish", 1.6)
        find("add"); app.swipeUp(velocity: .slow); look(0.8); tap("add", 1.4); keep("add"); let field = app.descendants(matching: .any)["add-title"].firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("Draw the cell"); look(0.6); tap("add-save", 1.6)
        XCTAssertTrue(app.staticTexts["Draw the cell"].waitForExistence(timeout: 5), "the new task is in the list"); keep("added")
        for _ in 0..<6 where !button("notices").isHittable { app.swipeDown(); look(0.4) }
        tap("notices", 1.4); keep("notices"); tap("notice-n1", 1.4); keep("notice"); tap("answer", 1.2); keep("answered"); XCTAssertFalse(button("answer").exists, "answered once")
    }

    /// Every theme can be chosen in Settings, and the choice is marked.
    @MainActor func test6Themes() {
        open()
        XCTAssertTrue(app.buttons["you"].firstMatch.waitForExistence(timeout: 20)); app.buttons["you"].firstMatch.tap(); look(1.2)
        app.buttons["appearance"].firstMatch.tap(); look(1.2)
        for name in ["paper", "desert", "night", "vice", "rose", "plum", "light"] {
            let tile = app.buttons["theme-\(name)"]
            for _ in 0..<5 where !(tile.exists && tile.isHittable) { app.swipeUp(velocity: .slow) }; XCTAssertTrue(tile.exists, name)
            tile.tap(); look(0.9); XCTAssertTrue(tile.isSelected, name)
        }
    }

    /// The questions after a first sign-in: answered, gone back to, skipped, and out into the app.
    @MainActor func test7Setup() {
        open(["-screen", "setup"])
        XCTAssertTrue(app.buttons["level-school"].waitForExistence(timeout: 20)); look()
        app.buttons["level-school"].tap(); look(0.6); XCTAssertTrue(app.buttons["level-school"].isSelected)
        app.buttons["country"].tap(); look()
        let search = app.searchFields.firstMatch; XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText("Nepal"); look(0.6)
        app.buttons["Nepal"].firstMatch.tap(); look()
        app.buttons["continue"].tap(); look(1.2)
        XCTAssertTrue(app.staticTexts["What are you preparing for?"].exists, "a pupil is asked for the exam, not for a university")
        app.buttons["back"].tap(); look(); XCTAssertTrue(app.buttons["level-school"].isSelected, "answers are kept")
        app.buttons["continue"].tap(); look(); app.buttons["skip"].tap(); look()
        app.buttons["goal-90"].tap(); look(0.6); XCTAssertTrue(app.buttons["goal-90"].isSelected)
        app.buttons["continue"].tap()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 5)); look(1.5)
    }

    // MARK: Measured, not looked at

    /// Every card starts and ends on the page's edge, neighbours stand 12 apart, and nothing to tap is smaller than 44.
    @MainActor func test8Edges() {
        open(); continueAfterFailure = true
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 20)); look()
        let wide = app.windows.firstMatch.frame.width
        func edges(_ e: XCUIElement, _ name: String, inset: CGFloat = 0) {
            guard e.waitForExistence(timeout: 5) else { return XCTFail("\(name) is missing") }
            XCTAssertEqual(e.frame.minX, 16 + inset, accuracy: 1, "\(name), left"); XCTAssertEqual(e.frame.maxX, wide - 16 - inset, accuracy: 1, "\(name), right")
        }
        func title(_ page: String) { let t = app.descendants(matching: .any)["page-title"].firstMatch; XCTAssertTrue(t.exists, "\(page) has a title"); XCTAssertEqual(t.frame.minX, 18, accuracy: 2.5, "\(page), title") } // told as 20 on iOS 26, where the bar begins; the pictures show the words at 16
        func taps(_ page: String) {
            let parts = Set(app.segmentedControls.buttons.allElementsBoundByIndex.map(\.label)) // Apple's own control, 32 high
            for b in app.scrollViews.buttons.allElementsBoundByIndex where b.isHittable && !parts.contains(b.label) && (b.frame.height < 43.5 || b.frame.width < 43.5) { XCTFail("\(page): \(b.identifier) \(b.label) is only \(b.frame.size)") }
        }
        let day = app.otherElements["day"].firstMatch, four = app.otherElements["four"].firstMatch
        for (tab, all) in [("Today", ["you", "timer", "notices"]), ("Learn", ["you", "sort"]), ("Exams", ["you", "results"]), ("Shop", ["you", "items"]), ("Today", ["you"])] {
            self.tab(tab); for b in all { XCTAssertTrue(app.buttons[b].firstMatch.isHittable, "\(tab): \(b) stands in the bar, not behind a \"more\" button") }
        }
        title("Today"); edges(day, "the day"); edges(four, "the four boxes"); taps("Today")
        // A live class that is near stands between them, and then the boxes may lie lower.
        let near = app.descendants(matching: .any)["live-near"].firstMatch
        if near.exists { XCTAssertGreaterThan(near.frame.minY, day.frame.maxY); XCTAssertGreaterThan(four.frame.minY, near.frame.maxY) } else { XCTAssertEqual(four.frame.minY - day.frame.maxY, 12, accuracy: 1, "between the day and the boxes") }
        XCTAssertGreaterThan(day.frame.minY, 0); if !near.exists { XCTAssertLessThan(four.frame.maxY, app.tabBars.firstMatch.frame.minY, "time left, today and the four boxes are on the first screen") }
        XCTAssertTrue(app.staticTexts["verse"].exists)
        tab("Learn"); title("Books"); edges(app.buttons["open-book"], "the open book"); taps("Books")
        tab("Exams"); title("Exams"); edges(app.buttons["chapter-c1"].firstMatch, "a chapter"); taps("Exams")
        app.buttons["chapter-c1"].firstMatch.tap(); look(1.4); edges(app.buttons["start-exam"].firstMatch, "start"); app.buttons["Close"].firstMatch.tap(); look(1.2)
        tab("Shop"); title("Shop"); edges(app.buttons["item-i-batch"].firstMatch, "the first item"); taps("Shop")
        tab("Search"); look(); taps("Search")
    }

    /// The edges under the glass in the middle of a scroll: bar shrunk twice, then full again. Looked at one by one.
    @MainActor func test10Scroll() {
        func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-\(name)"; a.lifetime = .keepAlways; add(a) }
        func pull(_ from: Double, _ to: Double) {
            let w = app.windows.firstMatch
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from)).press(forDuration: 0.02, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)), withVelocity: .slow, thenHoldForDuration: 0.1); look(0.6)
        }
        for theme in ["light", "dark", "rose"] {
            for page in ["today", "books", "exams", "shop", "search"] {
                open(["-screen", page, "-theme", theme]); XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60)); look(1.2)
                pull(0.7, 0.5); keep("\(theme)-\(page)-1"); pull(0.7, 0.35); keep("\(theme)-\(page)-2"); pull(0.4, 0.5); keep("\(theme)-\(page)-3")
            }
        }
        for theme in ["light", "dark"] {
            for page in ["book", "exam-rules", "exam", "result", "item", "setup1", "you"] { open(["-screen", page, "-theme", theme]); look(3); pull(0.6, 0.42); keep("\(theme)-\(page)") }
        }
    }

    /// Pass or fail for a build: a quick start, and no stumbling while reading down and up. The phone is faster than this.
    @MainActor func test9Pace() {
        continueAfterFailure = true
        for page in ["today", "books", "shop"] {
            for round in 1...2 {
                open(["-screen", page, "-pace", "YES"])
                let pace = app.buttons["pace"]; XCTAssertTrue(pace.waitForExistence(timeout: 20)); look(2)
                pace.tap(); app.swipeUp(); app.swipeUp(); app.swipeDown(); app.swipeDown(); pace.tap(); look(0.5)
                let n = pace.label.split(separator: " ").compactMap { Int($0) }
                guard n.count == 5 else { return XCTFail("no numbers: \(pace.label)") }
                print("PACE \(page) \(round): start \(n[0]) ms, of it our own \(n[1]) ms, longest pause \(n[2]) ms, late \(n[3]) of \(n[4])")
                if round == 2 { // the first start fills the simulator's caches
                    // This Mac takes 800 to 1100 by itself, so it only tells when a build became slower. Whether a start is fast is read on a phone.
                    XCTAssertGreaterThan(n[4], 150, "\(page): all four swipes are measured")
                    XCTAssertLessThan(n[1], 1300, "\(page) starts"); XCTAssertLessThan(n[2], 120, "\(page) pauses"); XCTAssertLessThan(Double(n[3]) / Double(max(n[4], 1)), 0.05, "\(page) is even")
                }
            }
        }
        // The same numbers for the owner, at the end of Settings in a trial build.
        open(); XCTAssertTrue(app.buttons["you"].firstMatch.waitForExistence(timeout: 20)); app.swipeUp(); look(2); app.swipeDown(); look(2)
        app.buttons["you"].firstMatch.tap(); look(1.2)
        let line = app.descendants(matching: .any)["pace-line"].firstMatch
        for _ in 0..<4 where !(line.exists && line.isHittable) { app.swipeUp(); look(0.6) }
        XCTAssertTrue(line.exists && line.label.contains("Start") && line.label.contains("Today"), line.exists ? line.label : "no line"); let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-trial-line"; a.lifetime = .keepAlways; add(a)
    }

    /// The language changes at once, without starting the app again.
    @MainActor func test2LanguageChangesInTheApp() {
        open()
        XCTAssertTrue(app.buttons["you"].firstMatch.waitForExistence(timeout: 20)); app.buttons["you"].firstMatch.tap()
        XCTAssertTrue(app.buttons["language"].waitForExistence(timeout: 5)); app.buttons["language"].tap()
        app.buttons["বাংলা"].tap(); look(1)
        XCTAssertTrue(app.staticTexts["ভাষা"].waitForExistence(timeout: 5))
        app.buttons["বন্ধ করুন"].firstMatch.tap(); look(1)
        XCTAssertTrue(app.staticTexts["আজকের তালিকা"].waitForExistence(timeout: 5) || app.staticTexts["রাসায়নিক বন্ধন"].exists)
        XCTAssertTrue(app.tabBars.buttons["শেখা"].exists, "the tab bar follows")
    }

    /// Signed out: both ways in are there, the email form opens, and one can look around and come back.
    @MainActor func test3SignInScreen() {
        open(["-screen", "signin"])
        XCTAssertTrue(app.buttons["google"].waitForExistence(timeout: 20) && app.buttons["google"].isHittable)
        app.buttons["email"].tap()
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 5)); look(0.5)
        app.buttons["Close"].firstMatch.tap(); look(1)
        app.buttons["look-around"].tap()
        XCTAssertTrue(app.tabBars.buttons["Learn"].waitForExistence(timeout: 5))
        app.buttons["you"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Looking around"].waitForExistence(timeout: 5))
    }
}
