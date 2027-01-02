import XCTest

/// The pages that came with the website's version of 2 January 2027: semesters and marks, the month, levels, the lab, the syllabus, the leaderboard, the whole of a batch, a word of the ordinary dictionary, and Ask AI.
extension TourTests {
    @MainActor private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    @MainActor private func key(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    @MainActor private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-new-\(name)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func reach(_ e: XCUIElement) { for _ in 0..<12 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow); look(0.3) }; for _ in 0..<12 where !(e.exists && e.isHittable) { app.swipeDown(velocity: .slow); look(0.3) } }
    @MainActor private func push(_ id: String, _ wait: TimeInterval = 1.2) { let e = key(id); reach(e); XCTAssertTrue(e.exists && e.isHittable, "\(id) can be reached"); if e.exists, e.isHittable { e.tap() }; look(wait) }
    @MainActor private func says(_ words: String) -> Bool { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 8) }
    @MainActor private func back() { app.navigationBars.buttons.firstMatch.tap(); look(1.2) }
    /// A page of the list under Search.
    @MainActor private func place(_ name: String) { open(["-screen", "search"]); XCTAssertTrue(key("place-learning").waitForExistence(timeout: 60)); look(1); push("place-\(name)", 1.8) }

    @MainActor func test104Semesters() {
        continueAfterFailure = true
        open(["-screen", "subjects"]); XCTAssertTrue(key("subject-o1").waitForExistence(timeout: 60)); look(1.2); shot("semesters")
        push("gpa", 1.6); XCTAssertTrue(any("gpa-figure").exists, "the GPA stands on top"); shot("marks"); reach(any("goal")); shot("marks-target"); reach(any("letters")); shot("marks-letters"); app.terminate()
        open(["-screen", "subjects"]); XCTAssertTrue(key("subject-o1").waitForExistence(timeout: 60)); push("finish-s1", 1.6); shot("finish"); reach(key("finish-send")); shot("finish-foot"); app.terminate()
        open(["-screen", "subjects"]); XCTAssertTrue(key("subject-o1").waitForExistence(timeout: 60)); push("past-terms", 1.4); reach(any("past-subject-o8")); XCTAssertTrue(any("past-subject-o8").waitForExistence(timeout: 8), "a finished semester keeps its subjects"); shot("past-semester")
    }

    @MainActor func test105Month() {
        continueAfterFailure = true
        open(["-screen", "planner"]); XCTAssertTrue(key("plan-add").waitForExistence(timeout: 60)); look(1.5); shot("week")
        push("open-month", 2); XCTAssertTrue(any("month-sum").waitForExistence(timeout: 8)); shot("month")
        reach(any("month-day")); shot("month-day"); push("month-after", 1.6); shot("month-next"); push("month-now", 1.2)
    }

    @MainActor func test106Levels() {
        continueAfterFailure = true
        open(["-screen", "studies"]); XCTAssertTrue(key("level-university").waitForExistence(timeout: 60)); look(1); push("level-university", 0.8); reach(key("field-law")); shot("level-university")
        reach(key("level-school")); push("level-school", 0.8); XCTAssertTrue(any("class-year").exists, "a school class is asked for"); shot("level-school"); push("level-finished", 0.8); shot("level-finished"); app.terminate()
        open(["-screen", "exams"]); XCTAssertTrue(key("bank").waitForExistence(timeout: 60)); look(1.6); shot("exams-own-level")
        if key("other-levels").exists { push("other-levels", 1); shot("exams-other-levels") }
    }

    @MainActor func test107Lab() {
        continueAfterFailure = true
        open(["-screen", "subjects"]); XCTAssertTrue(key("subject-o2").waitForExistence(timeout: 60)); push("subject-o2", 1.4); push("subject-lab", 1.6)
        XCTAssertTrue(says("Speed of sound in air"), "an experiment stands in its lab"); shot("lab"); push("add-lab-class", 1.2); reach(any("class-every")); shot("lab-class")
    }

    @MainActor func test108Syllabus() {
        continueAfterFailure = true
        open(["-screen", "subjects"]); XCTAssertTrue(key("subject-o2").waitForExistence(timeout: 60)); push("subject-o2", 1.4)
        app.segmentedControls["part"].buttons.element(boundBy: 3).tap(); look(1.4); XCTAssertTrue(key("syllabus-file").waitForExistence(timeout: 8)); shot("syllabus")
        push("syllabus-find", 3); XCTAssertTrue(any("syl-found").waitForExistence(timeout: 10), "topics were found"); shot("syllabus-found")
        reach(key("syl-tick-1-1")); XCTAssertFalse(key("syl-tick-1-1").isSelected, "a doubtful one is not ticked"); shot("syllabus-doubt"); push("syl-tick-1-1", 0.6); XCTAssertTrue(key("syl-tick-1-1").isSelected)
        push("syl-page-1-1", 2.5); shot("syllabus-page"); if key("close-reader").exists { key("close-reader").tap() } else { app.buttons.matching(NSPredicate(format: "label == 'Close'")).firstMatch.tap() }; look(1.2)
        push("syl-add", 2); XCTAssertTrue(key("syllabus-undo").waitForExistence(timeout: 8), "they can be taken back"); shot("syllabus-added")
        let unit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'unit-' AND NOT identifier BEGINSWITH 'unit-more-'")).firstMatch; reach(unit); XCTAssertTrue(unit.exists, "a unit stands over its chapters"); shot("units"); if unit.exists { unit.tap(); look(0.8); shot("unit-closed") }
        push("syllabus-undo", 1.8); XCTAssertFalse(unit.exists, "nothing of it is left")
    }

    @MainActor func test109Leaderboard() {
        continueAfterFailure = true
        place("leaderboard"); XCTAssertTrue(any("board-period").waitForExistence(timeout: 10)); shot("leaderboard")
        let boards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'board-' AND NOT identifier IN {'board-period', 'board-part', 'board-me', 'board-exam', 'board-join', 'board-admin'}"))
        if boards.count > 1 { boards.element(boundBy: 1).tap(); look(1.4); shot("leaderboard-other") }
    }

    @MainActor func test110BatchInside() {
        continueAfterFailure = true
        open(["-screen", "batch"]); XCTAssertTrue(any("ask-mentor").waitForExistence(timeout: 60)); look(1.4)
        let inside = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'inside-'")).firstMatch; reach(inside); XCTAssertTrue(inside.exists, "what the batch gives stands on its page"); shot("batch-inside"); app.swipeUp(velocity: .slow); look(1); shot("batch-inside-2")
    }

    @MainActor func test111PlainWordAndAsk() {
        continueAfterFailure = true
        open(["-screen", "words"]); let find = app.searchFields.firstMatch; XCTAssertTrue(find.waitForExistence(timeout: 60)); find.tap(); find.typeText("table"); look(2.4)
        XCTAssertTrue(any("plain-meaning").waitForExistence(timeout: 8), "an everyday word has a short meaning"); shot("plain-word"); app.terminate()
        open(["-screen", "words"]); XCTAssertTrue(find.waitForExistence(timeout: 60)); find.tap(); find.typeText("balance"); look(2.4)
        XCTAssertTrue(any("plain-meaning").waitForExistence(timeout: 8) && key("word-equilibrium").exists, "the ordinary meaning, then related words")
        XCTAssertLessThan(any("plain-meaning").frame.minY, key("word-equilibrium").frame.minY, "the ordinary meaning stands first"); shot("plain-first"); app.terminate()
        open(["-screen", "words"]); XCTAssertTrue(find.waitForExistence(timeout: 60)); find.tap(); find.typeText("tangent"); look(2.4)
        XCTAssertTrue(any("plain-ordinary").waitForExistence(timeout: 8) && key("word-tangent").exists, "our word and its ordinary meaning")
        XCTAssertLessThan(key("word-tangent").frame.minY, any("plain-ordinary").frame.minY, "our word stands first"); shot("plain-beside"); app.terminate()
        place("ask"); let field = any("ask-field"); XCTAssertTrue(field.waitForExistence(timeout: 10)); shot("ask"); field.tap(); look(0.6); app.typeText("How do I change my password?"); push("ask-send", 2.4)
        XCTAssertTrue(any("ask-place-0").waitForExistence(timeout: 8), "a place in the app is shown"); shot("ask-answer"); push("ask-place-0", 1.8); shot("ask-there")
    }

    /// The new pages in Bangla and Arabic, for the eyes of a reader.
    @MainActor func test112NewPagesLanguages() {
        continueAfterFailure = true
        for l in ["bn", "ar"] {
            let tongue = ["-language", l, "-AppleLanguages", "(\(l))", "-AppleLocale", l]
            open(["-screen", "subjects"] + tongue); XCTAssertTrue(key("subject-o2").waitForExistence(timeout: 60)); look(1.2); shot("\(l)-semesters")
            push("gpa", 1.4); shot("\(l)-marks"); back(); push("finish-s1", 1.4); shot("\(l)-finish"); app.terminate()
            open(["-screen", "subjects"] + tongue); XCTAssertTrue(key("subject-o2").waitForExistence(timeout: 60)); push("subject-o2", 1.4); for n in [3, 0] where !key("syllabus-find").exists { app.segmentedControls["part"].buttons.element(boundBy: n).tap(); look(1.4) }; shot("\(l)-syllabus"); push("syllabus-find", 3); shot("\(l)-syllabus-found"); app.terminate()
            open(["-screen", "planner"] + tongue); XCTAssertTrue(key("plan-add").waitForExistence(timeout: 60)); push("open-month", 2); shot("\(l)-month"); app.terminate()
            open(["-screen", "search"] + tongue); XCTAssertTrue(key("place-learning").waitForExistence(timeout: 60)); push("place-leaderboard", 1.8); shot("\(l)-leaderboard"); XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'সূরা' OR label CONTAINS 'سورة'")).count, 0, "\(l): a word of the daily verse has no place here"); back(); push("place-ask", 1.6); shot("\(l)-ask"); app.terminate()
            open(["-screen", "batch"] + tongue); XCTAssertTrue(any("ask-mentor").waitForExistence(timeout: 60)); app.swipeUp(); look(1); shot("\(l)-batch"); app.terminate()
        }
    }
}

/// A level only orders: what is made for another one is named, marked and found.
extension TourTests {
    @MainActor func test113OtherLevels() {
        continueAfterFailure = true
        func b(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-new-\(name)"; a.lifetime = .keepAlways; add(a) }
        for l in ["en", "bn", "ar"] {
            let tongue = ["-free", "YES", "-student", "law", "-language", l, "-AppleLanguages", "(\(l))", "-AppleLocale", l]
            open(["-screen", "exams"] + tongue); XCTAssertTrue(b("subject-physics").waitForExistence(timeout: 60)); look(1.5)
            for _ in 0..<12 where !(b("change-level").exists && b("change-level").isHittable) { app.swipeUp(velocity: .slow); look(0.3) }
            XCTAssertTrue(b("change-level").exists, "\(l): their level can be changed from here"); shot("\(l)-others"); b("other-levels").tap(); look(1); XCTAssertTrue(b("door-free_bank").exists && b("door-hsc_planner").exists, l); shot("\(l)-others-open")
            b("change-level").tap(); look(1.5); XCTAssertTrue(b("level-university").waitForExistence(timeout: 8), "\(l): the page of their studies opens"); app.terminate()
            open(["-screen", "search"] + tongue); XCTAssertTrue(b("place-learning").waitForExistence(timeout: 60)); look(1)
            for _ in 0..<16 where !(b("door-hsc_planner").exists && b("door-hsc_planner").isHittable) { app.swipeUp(velocity: .slow); look(0.3) }
            XCTAssertTrue(b("door-hsc_planner").exists && b("door-free_bank").exists, "\(l): both stand among all pages"); shot("\(l)-places"); app.terminate()
        }
        open(["-screen", "search", "-free", "YES", "-student", "law"]); let find = app.searchFields.firstMatch; XCTAssertTrue(find.waitForExistence(timeout: 60)); find.tap(); find.typeText("question bank"); look(1.5)
        XCTAssertTrue(b("door-free_bank").waitForExistence(timeout: 8), "the search finds it"); XCTAssertTrue(b("change-level").exists, "a wrong level is put right from here"); shot("found-bank"); b("door-free_bank").tap(); look(2); XCTAssertFalse(find.exists && find.isHittable, "it opens on the exam tab"); shot("opened-bank")
    }
}

/// What is found by its name stands first; what only holds the word in its text comes after, and says so.
extension TourTests {
    @MainActor func test116NamesFirst() {
        continueAfterFailure = true
        for l in ["en", "bn", "ar"] {
            open(["-screen", "search", "-free", "YES", "-student", "law", "-language", l, "-AppleLanguages", "(\(l))", "-AppleLocale", l]); let find = app.searchFields.firstMatch
            XCTAssertTrue(find.waitForExistence(timeout: 60)); find.tap(); find.typeText("bank"); look(2)
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-new-\(l)-names-first"; a.lifetime = .keepAlways; add(a)
            let door = app.buttons["door-free_bank"].firstMatch, inside = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'own-'")).firstMatch
            XCTAssertTrue(door.waitForExistence(timeout: 8), "\(l): found by its name"); let top = door.frame.minY
            app.swipeUp(velocity: .slow); look(0.6); let b = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); b.name = "scroll-new-\(l)-also-found"; b.lifetime = .keepAlways; add(b)
            XCTAssertTrue(inside.waitForExistence(timeout: 5), "\(l): found inside a text"); if door.exists { XCTAssertLessThan(door.frame.minY, inside.frame.minY, l) } else { XCTAssertGreaterThan(top, 0) }; app.terminate()
        }
    }
}

/// A book saved out of a folder stands in that folder again, in the books and in the settings.
extension TourTests {
    @MainActor func test114SavedFolders() {
        continueAfterFailure = true
        func b(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-new-\(name)"; a.lifetime = .keepAlways; add(a) }
        func back() { app.navigationBars.buttons.firstMatch.tap(); look(1.2) }
        func press(_ id: String) { let e = b(id); XCTAssertTrue(e.waitForExistence(timeout: 10), id); for _ in 0..<8 where !e.isHittable { app.swipeUp(velocity: .slow); look(0.3) }; e.tap(); look(1.2) }
        open(["-screen", "shelf"]); XCTAssertTrue(b("folder-f1").waitForExistence(timeout: 60)); look(1); press("folder-f1"); press("folder-f2"); shot("folder-offer")
        // A whole folder: it says how far it is, and stops when told.
        press("save-folder"); XCTAssertTrue(app.descendants(matching: .any)["folder-saving"].firstMatch.waitForExistence(timeout: 5) || app.descendants(matching: .any)["folder-saved"].firstMatch.exists, "on its way"); shot("folder-saving"); if b("stop-folder").exists { b("stop-folder").tap(); look(1) }
        press("book-p2")
        if b("keep").waitForExistence(timeout: 4) { press("keep") }; XCTAssertTrue(app.descendants(matching: .any)["kept"].firstMatch.waitForExistence(timeout: 60), "saved"); back(); back(); back()
        for _ in 0..<4 where !b("books-kept").isHittable { app.swipeDown(velocity: .slow); look(0.3) }
        press("books-kept"); XCTAssertTrue(b("folder-f1").exists, "its folder"); XCTAssertFalse(b("book-p2").exists, "not loose beside the folders"); shot("saved-folders")
        press("folder-f1"); XCTAssertFalse(b("folder-f3").exists, "a folder without a saved book is not shown"); press("folder-f2"); XCTAssertTrue(b("book-p2").exists); shot("saved-folder")
        for _ in 0..<6 where !(b("remove-kept").exists && b("remove-kept").isHittable) { app.swipeUp(velocity: .slow); look(0.3) }
        b("remove-kept").tap(); look(1); shot("saved-remove"); app.buttons.matching(NSPredicate(format: "label == 'Remove this folder' AND identifier != 'remove-kept'")).firstMatch.tap(); look(1.5); XCTAssertFalse(b("book-p2").exists, "gone from this phone")
    }
}

/// The one window before an exam is left or handed in: a phone, its side, an iPad, three languages.
extension TourTests {
    @MainActor func test115ExamWindow() {
        continueAfterFailure = true
        func b(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-new-\(name)"; a.lifetime = .keepAlways; add(a) }
        for l in ["en", "bn", "ar"] {
            open(["-screen", "exam", "-language", l, "-AppleLanguages", "(\(l))", "-AppleLocale", l]); XCTAssertTrue(b("leave-exam").waitForExistence(timeout: 60)); look(1)
            b("leave-exam").tap(); look(1); XCTAssertTrue(b("window-stay").isHittable && b("window-go-0").isHittable && b("window-go-1").isHittable, "\(l): every choice is seen"); shot("\(l)-leave")
            XCTAssertGreaterThanOrEqual(b("window-stay").frame.height, 44); XCTAssertEqual(b("window-stay").frame.height, b("window-go-1").frame.height, accuracy: 1, "\(l): one height")
            if l == "bn" {
                XCUIDevice.shared.orientation = .landscapeLeft; look(1.5); shot("bn-leave-side"); XCTAssertTrue(b("window-stay").isHittable && b("window-go-1").isHittable, "on its side too"); XCTAssertEqual(b("window-stay").frame.midY, b("window-go-1").frame.midY, accuracy: 2, "one line"); XCUIDevice.shared.orientation = .portrait; look(1.5)
            }
            b("window-stay").tap(); look(1); XCTAssertFalse(b("window-stay").exists); XCTAssertTrue(b("leave-exam").isHittable, "\(l): the exam goes on")
            b("map").tap(); look(1); b("map-hand-in").tap(); look(1.2); shot("\(l)-hand-in"); XCTAssertTrue(b("window-stay").exists); b("window-stay").tap(); look(1); XCTAssertTrue(b("leave-exam").isHittable, "\(l): at an open question"); app.terminate()
        }
    }
}
