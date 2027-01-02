import XCTest

/// Classes, as a student meets them: the list, joining, one class with its notices and its talk, study groups, live classes.
extension TourTests {
    @MainActor private func keep(_ what: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-classes-\(what)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    /// Down the page until it can be touched.
    @MainActor private func reach(_ e: XCUIElement, _ what: String) {
        for _ in 0..<8 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow); look(0.5) }
        XCTAssertTrue(e.isHittable, "\(what) can be reached")
    }

    /// The list, a class by its code, the welcome, a notice that asks for an answer, a poll, the routine, the people.
    @MainActor func test30Classes() {
        open(["-screen", "classes"])
        XCTAssertTrue(app.buttons["class-k1"].firstMatch.waitForExistence(timeout: 20), "my classes are listed"); look(1); keep("list")
        reach(app.buttons["join-class"].firstMatch, "Join a class"); app.buttons["join-class"].firstMatch.tap()
        let code = any("code"); XCTAssertTrue(code.waitForExistence(timeout: 5)); XCTAssertFalse(app.buttons["join"].isEnabled, "nothing to join without a code")
        code.tap(); code.typeText("NOPE2345"); app.buttons["join"].tap()
        XCTAssertTrue(any("trouble").waitForExistence(timeout: 5)); XCTAssertTrue(any("trouble").label.contains("No class has that code"), "the server's own words"); XCTAssertEqual(code.value as? String, "NOPE2345", "what was typed stays")
        code.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "WAVE-2345"); app.buttons["join"].tap()
        XCTAssertTrue(app.staticTexts["Welcome, you are in"].waitForExistence(timeout: 8), "a new classmate is welcomed"); look(1); keep("welcome")
        app.navigationBars.buttons.firstMatch.tap(); look(1)
        XCTAssertTrue(app.buttons["class-k2"].firstMatch.exists, "the new class stands in the list")
        app.buttons["class-k1"].firstMatch.tap()

        XCTAssertTrue(app.buttons["notice-n1"].firstMatch.waitForExistence(timeout: 8)); look(1); keep("class")
        app.buttons["notice-n1"].firstMatch.tap()
        XCTAssertTrue(app.buttons["answer"].waitForExistence(timeout: 5), "the notice asks for an answer"); app.buttons["answer"].tap()
        XCTAssertTrue(any("answered").waitForExistence(timeout: 5)); app.navigationBars.buttons.firstMatch.tap(); look(1)
        let option = app.buttons["option-v1-0"].firstMatch; reach(option, "the poll"); XCTAssertFalse(app.staticTexts["Votes in all: 5"].exists, "no votes before the choice")
        option.tap(); XCTAssertTrue(app.staticTexts["Votes in all: 5"].waitForExistence(timeout: 5), "the votes come after the choice"); keep("poll")

        reach(app.buttons["open-routine"].firstMatch, "the routine"); app.buttons["open-routine"].firstMatch.tap()
        XCTAssertTrue(any("hour-0-09:00").waitForExistence(timeout: 5), "today stands first"); look(1); keep("routine"); app.navigationBars.buttons.firstMatch.tap(); look(1)
        reach(app.buttons["open-people"].firstMatch, "the people"); app.buttons["open-people"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Class rep"].waitForExistence(timeout: 5)); look(0.6)
        any("person-p3").buttons["more"].firstMatch.tap(); app.buttons["Hide this person"].firstMatch.tap(); look(0.6); app.buttons["Hide"].firstMatch.tap()
        XCTAssertTrue(any("person-p3").buttons["unhide"].waitForExistence(timeout: 8), "a hidden person can be shown again")
        // The same person stands in Settings, and comes back from there.
        for _ in 0..<3 where !app.buttons["you"].firstMatch.exists { app.navigationBars.buttons.firstMatch.tap(); look(1) }
        app.buttons["you"].firstMatch.tap(); look(1.4); reach(app.buttons["currency"].firstMatch, "the currency of prices"); keep("settings-currency")
        let hidden = app.buttons["hidden"].firstMatch, foot = app.windows.firstMatch.frame.maxY - 110 // the search field floats there
        for _ in 0..<6 where !(hidden.exists && hidden.frame.maxY < foot) { app.swipeUp(velocity: .slow); look(0.6) }
        reach(hidden, "the hidden people"); app.buttons["hidden"].firstMatch.tap()
        let back = app.buttons["unhide-h-p3"].firstMatch; XCTAssertTrue(back.waitForExistence(timeout: 8), "the hidden person is listed"); look(0.6); keep("hidden"); back.tap()
        XCTAssertTrue(app.staticTexts["You have not hidden anyone."].waitForExistence(timeout: 8), "and is back"); keep("hidden-none")
    }

    /// My learning: always on Today, one tap to the batch, every row opens in place and Back returns here; also from You and Search.
    @MainActor func test52Learning() {
        continueAfterFailure = true
        func keep(_ what: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-learning-\(what)"; a.lifetime = .keepAlways; add(a) }
        func back() { app.navigationBars.buttons.firstMatch.tap(); look(1.2) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        open(); XCTAssertTrue(button("start").waitForExistence(timeout: 60)); look(1.6); keep("today-top")
        let batch = button("today-batch-b1"); reach(batch, "the student's batch on Today"); look(0.6); keep("today"); batch.tap()
        XCTAssertTrue(any("ask-mentor").waitForExistence(timeout: 10), "one tap to the batch's home"); look(0.8); keep("batch"); back()
        XCTAssertTrue(batch.exists, "Back is Today again")
        reach(button("my-learning"), "My learning"); button("my-learning").tap()
        XCTAssertTrue(button("resume").waitForExistence(timeout: 10), "where one stopped"); look(1); keep("page")
        button("resume").tap(); XCTAssertTrue(any("lesson-title").waitForExistence(timeout: 15), "the lesson opens"); look(1); back(); XCTAssertTrue(button("resume").waitForExistence(timeout: 5), "back from the lesson")
        for (row, sign, what) in [("next-live", "open-live", "the course of the live class"), ("next-exam-x1", "sit", "the exam"), ("batch-b1", "ask-mentor", "the batch"), ("my-course-c2", "lesson-l5", "the course")] {
            reach(button(row), what); look(0.4); button(row).tap(); XCTAssertTrue(any(sign).waitForExistence(timeout: 10), "\(what) opens"); look(0.6); back()
            XCTAssertTrue(button(row).waitForExistence(timeout: 5), "back from \(what)")
        }
        keep("lower"); reach(button("my-book-waves"), "a book"); look(0.6); keep("books"); button("my-book-waves").tap(); look(1.6); keep("book"); back(); XCTAssertTrue(button("my-book-waves").waitForExistence(timeout: 5), "back from the book")
        back(); XCTAssertTrue(button("my-learning").waitForExistence(timeout: 5))
        for _ in 0..<6 where !button("you").isHittable { app.swipeDown(); look(0.4) }
        button("you").tap(); look(1.4); reach(button("open-learning"), "My learning in You"); keep("you"); button("open-learning").tap(); XCTAssertTrue(button("resume").waitForExistence(timeout: 8), "You leads there"); back()
        tab("Search"); look(1); keep("search-places"); reach(button("place-learning"), "My learning in Search"); button("place-learning").tap(); XCTAssertTrue(button("resume").waitForExistence(timeout: 8), "Search leads there")
        reach(button("batch-b1"), "the batch"); button("batch-b1").tap(); XCTAssertTrue(any("ask-mentor").waitForExistence(timeout: 10)); back(); XCTAssertTrue(button("batch-b1").waitForExistence(timeout: 5), "Back stays in Search"); back()
        let field = app.searchFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("gpa"); XCTAssertTrue(button("place-subjects").waitForExistence(timeout: 5), "an everyday word finds the page"); look(0.6); keep("search-gpa")
    }

    /// A YouTube lesson plays under our controls, and what stands above and below the film never shows.
    @MainActor func test53YouTube() {
        continueAfterFailure = true
        func keep(_ what: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-youtube-\(what)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func arrive(_ more: [String] = []) { open(["-screen", "courses"] + more); XCTAssertTrue(button("course-c2").waitForExistence(timeout: 60)); button("course-c2").tap(); XCTAssertTrue(button("lesson-l6").waitForExistence(timeout: 10)); look(0.6); button("lesson-l6").tap(); XCTAssertTrue(button("film-play").waitForExistence(timeout: 20)) }
        var time: String { let t = any("film-time"); return t.exists ? t.label : "" } // faded with the controls
        arrive(); look(0.5); keep("before"); XCTAssertFalse(app.staticTexts["YouTube"].exists)
        // The first web view of a fresh simulator takes its time.
        button("film-play").tap(); for _ in 0..<40 where time.hasPrefix("0:00") { look(0.5) }
        look(1.4); keep("plays"); XCTAssertFalse(time.hasPrefix("0:00"), "it goes on from where one stopped: \(time)")
        // A touch on the film brings the controls or, when they stand there, pauses. Faded ones may still be named by the system.
        let middle = any("youtube").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        for _ in 0..<3 where button("film-press").exists && button("film-press").label == "Pause" || !button("film-press").exists { middle.tap(); look(0.9) }
        keep("pause"); XCTAssertEqual(button("film-press").label, "Play", "a touch pauses"); let stood = time; look(1.5); XCTAssertEqual(time, stood, "it stands"); XCTAssertTrue(button("film-play").exists)
        button("film-back").tap(); look(0.6); XCTAssertNotEqual(time, stood, "ten seconds back")
        button("film-play").tap(); look(1.2); keep("controls"); button("film-press").tap(); look(0.8); XCTAssertEqual(button("film-press").label, "Play", "the button pauses")
        button("film-full").tap(); look(3); keep("whole"); let wide = XCUIScreen.main.screenshot().image.size, room = app.windows.firstMatch.frame; print("PACE whole screen: \(room.width) x \(room.height), picture \(wide.width) x \(wide.height)"); XCTAssertGreaterThan(room.width, room.height, "it lies on its side")
        button("film-full").tap(); look(2.5); keep("back"); XCTAssertLessThan(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height, "it stands again")
        button("film-speed").tap(); look(0.8); app.buttons["2×"].firstMatch.tap(); look(0.6)
        for _ in 0..<10 { button("film-on").tap() }; look(0.6); button("film-play").tap() // close to the end
        XCTAssertTrue(any("lesson-title").exists, "the lesson is still there")
        XCTAssertTrue(app.buttons["Play now"].firstMatch.waitForExistence(timeout: 30), "the next lesson is offered at the end"); keep("over"); app.buttons["Cancel"].firstMatch.tap(); look(0.6); XCTAssertEqual(button("film-play").label, "Play again"); keep("again")
        // YouTube itself, with its makers' own sample film. It may refuse a machine in a data centre, so this only tells; no picture is kept.
        arrive(["-tube", "M7lc1UVf-VE"]); look(4); button("film-play").tap(); look(10); print("PACE YouTube says \(time), failed \(app.staticTexts["This video could not load. Check your connection and try again."].exists), code \(any("film-code").exists ? any("film-code").label : "none")")
        // The same film in YouTube's own player: does it refuse this machine there too, and in what words?
        open(["-screen", "courses", "-tube", "M7lc1UVf-VE", "-tubeBare", "YES"]); XCTAssertTrue(button("course-c2").waitForExistence(timeout: 60)); button("course-c2").tap(); XCTAssertTrue(button("lesson-l6").waitForExistence(timeout: 10)); look(0.6); button("lesson-l6").tap(); look(14)
        app.webViews.firstMatch.tap(); look(10); print("PACE YouTube's own player says: \(app.webViews.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label).joined(separator: " | ")) / \(app.webViews.buttons.allElementsBoundByIndex.prefix(8).map(\.label).joined(separator: " | "))")
    }

    /// The refund policy as it opens from the checkout: every point keeps its number.
    @MainActor func test51Refund() {
        open(["-screen", "checkout"]); let door = app.buttons["Refund Policy"].firstMatch; XCTAssertTrue(door.waitForExistence(timeout: 60)); reach(door, "the policy"); door.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1. First point.'")).firstMatch.waitForExistence(timeout: 8), "the number stays"); look(0.6); keep("refund")
    }

    /// Files, a question and its answers, chapters, attendance.
    @MainActor func test31ClassTalk() {
        open(["-screen", "class-files"])
        XCTAssertTrue(app.buttons["file-f1"].firstMatch.waitForExistence(timeout: 20)); look(1); keep("files")
        app.buttons["file-f2"].firstMatch.tap(); XCTAssertTrue(app.buttons["close-picture"].waitForExistence(timeout: 8), "a picture opens on its own page"); app.buttons["close-picture"].tap(); look(1)
        XCTAssertTrue(app.buttons["save-f1"].firstMatch.exists, "a class file can be kept"); app.buttons["file-f3"].firstMatch.tap(); look(3); keep("other-file"); let shut = app.buttons.matching(NSPredicate(format: "label IN {'Done', 'Close', 'close'}")).firstMatch; if shut.waitForExistence(timeout: 6) { shut.tap() } else { XCTFail("a text opens on the system's own page") }

        open(["-screen", "class-question"])
        let field = any("your-answer"); XCTAssertTrue(app.staticTexts["Answers"].waitForExistence(timeout: 20)); reach(field, "the answer field")
        field.tap(); field.typeText("It swings around one place."); let post = app.buttons["post-answer"]; reach(post, "Post answer"); post.tap()
        XCTAssertTrue(app.staticTexts["It swings around one place."].waitForExistence(timeout: 8), "my answer stands there"); look(1); keep("question")

        open(["-screen", "class-chapters"])
        let add = app.buttons["add-s1"].firstMatch; XCTAssertTrue(add.waitForExistence(timeout: 20)); reach(add, "Add to my courses"); add.tap()
        XCTAssertTrue(any("added-s1").waitForExistence(timeout: 5), "the chapters are mine now")
        open(["-screen", "class-attendance"])
        XCTAssertTrue(app.staticTexts["You attended 6 of 7 classes."].waitForExistence(timeout: 20)); look(1); keep("attendance")
    }

    /// Inside a study group, joining another, the full one, and the live classes.
    @MainActor func test32StudyGroups() {
        open(["-screen", "class-group"])
        let field = any("message"); XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap(); field.typeText("I can come too."); app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["I can come too."].waitForExistence(timeout: 5)); look(1); keep("group")
        open(["-screen", "class-groups"])
        XCTAssertTrue(app.buttons["group-g3"].firstMatch.waitForExistence(timeout: 20)); app.buttons["group-g3"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["This group is full. You can join when someone leaves."].waitForExistence(timeout: 5)); XCTAssertFalse(app.buttons["join-group"].exists)
        app.navigationBars.buttons.firstMatch.tap(); look(1); app.buttons["group-g2"].firstMatch.tap()
        XCTAssertTrue(app.buttons["join-group"].waitForExistence(timeout: 5)); app.buttons["join-group"].tap(); XCTAssertTrue(any("message").waitForExistence(timeout: 8), "inside after joining")
        open(["-screen", "classes"])
        XCTAssertTrue(app.buttons["class-k1"].firstMatch.waitForExistence(timeout: 20)); let live = any("live-w1"); reach(live, "the live class"); XCTAssertTrue(live.label.contains("Live now")); keep("live")
        let join = app.buttons["join-w4"].firstMatch; reach(join, "Join on the tutor's own meeting"); for _ in 0..<4 where join.frame.maxY > app.frame.height - 170 { app.swipeUp(velocity: .slow); look(0.6) }; join.tap()
        XCTAssertTrue(app.alerts.staticTexts["Join the live class"].waitForExistence(timeout: 6), "it says where it leads before the student leaves"); XCTAssertTrue(app.alerts.buttons["Open the meeting"].exists); keep("live-join"); app.alerts.buttons["Cancel"].tap()
    }

    /// Everything of a course: its files, questions, notices, chapter lists, exams and live classes, and finding one lesson among many.
    @MainActor func test54CourseParts() {
        continueAfterFailure = true
        func keep(_ what: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-parts-\(what)"; a.lifetime = .keepAlways; add(a) }
        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func back() { app.navigationBars.buttons.firstMatch.tap(); look(1) }
        open(["-screen", "courses", "-long", "YES"]); XCTAssertTrue(button("course-c1").waitForExistence(timeout: 60)); button("course-c1").tap()
        XCTAssertTrue(button("open-files").waitForExistence(timeout: 10)); look(1.2); keep("course")
        for (p, sign) in [("files", "file-f1"), ("exams", "exam-x1"), ("live", "live-w1"), ("notices", "notice-n1"), ("questions", "ask"), ("chapters", "add-s1")] {
            button("open-\(p)").tap(); XCTAssertTrue(any(sign).waitForExistence(timeout: 10), "\(p) opens"); look(0.8); keep(p); back(); XCTAssertTrue(button("open-files").waitForExistence(timeout: 5), "back from \(p)")
        }
        button("open-files").tap(); XCTAssertTrue(button("file-f1").waitForExistence(timeout: 10)); XCTAssertFalse(button("save-f1").exists, "no copy where the tutor does not allow it")
        button("file-f3").tap(); XCTAssertTrue(app.staticTexts["This kind of file cannot be shown in the app, and the tutor has not allowed saving files in this course."].waitForExistence(timeout: 6), "said plainly")
        button("file-f1").tap(); look(3); keep("paper"); if !button("close-book").exists { app.tap(); look(0.6) }; button("close-book").tap(); look(1.4); back()
        let find = any("find"); reach(find, "the search for a lesson"); keep("sections"); find.tap(); find.typeText("Exercise 24"); XCTAssertTrue(button("lesson-m24").waitForExistence(timeout: 5), "found among many"); look(0.6); keep("found")
        app.keyboards.buttons["done"].firstMatch.tap(); look(0.6); button("tick-m24").tap(); XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == YES"), object: button("tick-m24"))], timeout: 8), .completed, "done without opening it"); button("lesson-m24").tap()
        XCTAssertTrue(any("lesson-title").waitForExistence(timeout: 15)); let ask = button("ask-lesson"); reach(ask, "Ask about this lesson"); look(0.6); keep("lesson"); ask.tap()
        XCTAssertTrue(button("ask").waitForExistence(timeout: 8)); look(0.8); keep("lesson-questions"); button("ask").tap(); let title = any("ask-title"); XCTAssertTrue(title.waitForExistence(timeout: 6)); title.tap(); title.typeText("Why twice?"); look(0.4); keep("ask"); button("post-question").tap()
        XCTAssertTrue(app.staticTexts["Why twice?"].waitForExistence(timeout: 8), "the question stands open")
        open(["-screen", "courses"]); XCTAssertTrue(button("course-c2").waitForExistence(timeout: 60)); button("course-c2").tap(); XCTAssertTrue(button("course-more").waitForExistence(timeout: 10))
        button("lesson-l5").tap(); let save = button("save-video"); XCTAssertTrue(save.waitForExistence(timeout: 15), "this tutor allows saving"); reach(save, "Save the video"); save.tap(); look(4); keep("save-video")
        open(["-screen", "courses"]); XCTAssertTrue(button("course-c2").waitForExistence(timeout: 60)); button("course-c2").tap(); button("course-more").tap(); look(0.6); keep("more"); app.buttons["Leave course"].firstMatch.tap(); look(0.8); keep("leave")
        open(["-screen", "search"]); let field = app.searchFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 30)); field.tap(); field.typeText("swing"); XCTAssertTrue(any("hit-lesson-l3").waitForExistence(timeout: 8), "a lesson is found by its name"); look(0.8); keep("search")
    }

    /// A day with nothing planned stands still while it arrives, and every waiting page keeps its shape.
    @MainActor func test55FreeDay() {
        continueAfterFailure = true
        func keep(_ what: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-calm-\(what)"; a.lifetime = .keepAlways; add(a) }
        open(["-free-day", "YES", "-slow", "3"])
        let day = any("day"), add_ = app.buttons["add"].firstMatch; XCTAssertTrue(day.waitForExistence(timeout: 60)); let first = day.frame; keep("day-waiting")
        XCTAssertTrue(app.staticTexts["Free study"].firstMatch.waitForExistence(timeout: 12) || app.buttons["start"].firstMatch.waitForExistence(timeout: 2)); look(1.5); keep("day-here")
        XCTAssertEqual(day.frame.height, first.height, accuracy: 1, "the light keeps its height"); XCTAssertEqual(day.frame.minY, first.minY, accuracy: 1, "and its place")
        reach(any("free-day"), "the free day"); for _ in 0..<3 where !add_.isHittable { app.swipeUp(velocity: .slow); look(0.5) }; look(1); keep("free-day")
        XCTAssertGreaterThan(add_.frame.minY - any("free-day").frame.maxY, 8, "room between the card and the button")
        var seen: [CGFloat] = []; for _ in 0..<8 { seen.append(add_.frame.minY); look(0.5) }; XCTAssertLessThanOrEqual(seen.max()! - seen.min()!, 1, "nothing moves by itself: \(seen)")
        open(["-screen", "courses", "-slow", "2.5"]); look(1); keep("courses-waiting"); let c = app.buttons["course-c1"].firstMatch; XCTAssertTrue(c.waitForExistence(timeout: 60)); c.tap(); look(0.9); keep("course-waiting")
        let door = app.buttons["open-files"].firstMatch; XCTAssertTrue(door.waitForExistence(timeout: 5), "the parts stand before the lessons are here"); let at = door.frame.minY
        XCTAssertTrue(app.buttons["lesson-l2"].firstMatch.waitForExistence(timeout: 15)); look(3); XCTAssertEqual(door.frame.minY, at, accuracy: 1, "nothing above jumped"); keep("course-here")
        app.buttons["lesson-l2"].firstMatch.tap(); look(1); keep("lesson-waiting"); XCTAssertTrue(app.buttons["done"].firstMatch.waitForExistence(timeout: 25)); keep("lesson-here")
    }
}
