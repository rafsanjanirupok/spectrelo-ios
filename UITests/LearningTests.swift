import XCTest

/// Words, results, own subjects, notices and comparing. The pages open with -screen words, progress, subjects, notices and compare.
extension TourTests {
    @MainActor private func keepLearning(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-learning-\(name)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func thing(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    @MainActor private func press(_ id: String, _ wait: TimeInterval = 1) {
        let b = app.buttons[id].firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 10), "\(id) is there")
        for _ in 0..<6 where !b.isHittable { app.swipeUp(velocity: .slow); look(0.4) }
        b.tap(); look(wait)
    }
    /// Up from under the bar at the foot, where a finger would meet the bar.
    @MainActor private func clear(_ id: String) { let b = thing(id); _ = b.waitForExistence(timeout: 10); for _ in 0..<6 where !b.isHittable || b.frame.maxY > app.frame.height - 170 { app.swipeUp(velocity: .slow); look(0.6) } }
    @MainActor private func text(_ words: String) -> Bool { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 6) } // a row is one button that holds all its words

    @MainActor func test36Dictionary() {
        open(["-screen", "words"]); XCTAssertTrue(app.buttons["word-refraction"].firstMatch.waitForExistence(timeout: 60)); look(); keepLearning("words")
        let field = app.searchFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("balance"); look(1.4)
        XCTAssertTrue(app.buttons["word-equilibrium"].exists, "found by its other name"); XCTAssertFalse(app.buttons["word-tangent"].exists, "only what fits stays"); keepLearning("words-found")
        press("word-equilibrium", 1.6); XCTAssertTrue(text("opposing changes")); keepLearning("word")
        press("save-word"); XCTAssertEqual(app.buttons["save-word"].firstMatch.label, "Remove from saved words")
        app.navigationBars.buttons.firstMatch.tap(); look()
        field.tap(); if app.buttons["Clear text"].exists { app.buttons["Clear text"].tap() }; field.typeText("zzz"); look(1.4); XCTAssertTrue(thing("no-words").exists, "says so when nothing fits"); keepLearning("words-none")
        open(["-screen", "words"]); press("saved-words", 1.4); XCTAssertTrue(app.buttons["word-refraction"].exists); XCTAssertFalse(app.buttons["word-tangent"].exists, "only saved words")
        press("word-refraction", 2); press("other-languages"); keepLearning("word-languages"); XCTAssertTrue(app.buttons["related-wavelength"].exists)
    }

    @MainActor func test37ProgressNoticesAndCompare() {
        open(["-screen", "progress"]); XCTAssertTrue(thing("usual-time").waitForExistence(timeout: 60)); look(1.4); keepLearning("progress")
        func down(to id: String) { for _ in 0..<8 where !(thing(id).exists && thing(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) } }
        down(to: "four-kinds"); keepLearning("four-kinds"); down(to: "times-chapter-t1"); clear("times-chapter-t1"); if !text("What a wave carries") { press("times-chapter-t1", 1) }; XCTAssertTrue(text("What a wave carries"), "its topics open under it"); app.swipeUp(velocity: .slow); look(0.8); keepLearning("topics")
        down(to: "times-change"); XCTAssertTrue(text("You are faster now")); keepLearning("weeks"); down(to: "meaning"); XCTAssertTrue(thing("meaning").exists)
        XCTAssertTrue(text("Of 10 new questions"), "one sentence says what the numbers mean")
        app.segmentedControls["days"].buttons.element(boundBy: 2).tap(); look(1.4); XCTAssertTrue(thing("over-time").exists)
        for _ in 0..<4 where !(thing("study-days").exists && thing("study-days").isHittable) { app.swipeUp(velocity: .slow); look(0.4) }
        thing("study-days").tap(); look(0.6); keepLearning("study-days")
        press("results-o1", 1.6); XCTAssertTrue(app.staticTexts["By chapter"].waitForExistence(timeout: 5)); app.swipeUp(); look(0.8); keepLearning("by-chapter")
        open(["-screen", "notices"]); XCTAssertTrue(app.buttons["notice-n1"].firstMatch.waitForExistence(timeout: 60)); look(); keepLearning("notices")
        app.segmentedControls["which-notices"].buttons.element(boundBy: 1).tap(); look(0.8); XCTAssertFalse(app.buttons["notice-n2"].exists, "a notice that was read is not unread")
        press("notice-n1", 1.4); app.navigationBars.buttons.firstMatch.tap(); look(); XCTAssertFalse(app.buttons["notice-n1"].exists, "read now")
        open(["-screen", "compare"]); let s = app.switches["compare-switch"].firstMatch; XCTAssertTrue(s.waitForExistence(timeout: 60)); look()
        if s.value as? String == "1" { s.switches.firstMatch.tap(); look() }
        XCTAssertTrue(thing("compare-off").exists); XCTAssertFalse(thing("place").exists, "off: nothing is shown"); s.switches.firstMatch.tap(); XCTAssertTrue(thing("place").waitForExistence(timeout: 8)); look(); keepLearning("compare")
    }

    /// Trash, a copy of everything, telling us, and help.
    @MainActor func test44Care() {
        continueAfterFailure = true
        open(["-screen", "trash"]); XCTAssertTrue(app.buttons["restore-t1"].firstMatch.waitForExistence(timeout: 60)); look(1); keepLearning("trash"); press("restore-t1", 1.6); XCTAssertFalse(app.buttons["restore-t1"].exists, "brought back"); keepLearning("trash-after")
        open(["-screen", "copy"]); press("copy-prepare", 1.4); keepLearning("copy"); XCTAssertTrue(thing("copy-ready").waitForExistence(timeout: 20)); press("copy-part-2", 1.4); XCTAssertTrue(thing("copy-share-2").exists, "the file is on the phone"); keepLearning("copy-ready")
        open(["-screen", "help"]); XCTAssertTrue(app.buttons["tell"].firstMatch.waitForExistence(timeout: 60)); look(1); keepLearning("help"); press("tell", 1.2); press("about-bug")
        let words = thing("tell-words"); words.tap(); look(0.6); words.typeText("The page stays white"); look(0.4); keepLearning("tell"); press("tell-send", 2); XCTAssertTrue(text("The page stays white"), "it stands in the list"); keepLearning("told")
    }

    /// Asking about one's own files, what is not in them, reporting, explaining a page, and finding one's own things.
    @MainActor func test45Assistant() {
        continueAfterFailure = true
        open(["-screen", "ask", "-ai", "off"]); XCTAssertTrue(app.buttons["ai-on"].firstMatch.waitForExistence(timeout: 60)); XCTAssertFalse(app.buttons["ask-send"].exists, "off: nothing can be sent"); look(1); keepLearning("ask-off")
        open(["-screen", "ask"]); let words = thing("ask-words"); XCTAssertTrue(words.waitForExistence(timeout: 60)); look(1); keepLearning("ask")
        XCTAssertFalse(app.buttons["ask-send"].firstMatch.isEnabled, "nothing to send yet")
        words.tap(); look(0.6); words.typeText("Does the water move along?"); look(0.4); press("ask-send", 2.4); XCTAssertTrue(thing("ask-answer").waitForExistence(timeout: 10)); keepLearning("ask-answer")
        press("ai-report", 1.2); XCTAssertFalse(app.buttons["plan-save"].firstMatch.isEnabled, "a report needs its reason"); press("why-wrong", 0.4); keepLearning("ask-report"); press("plan-save", 1.6)
        words.tap(); words.typeText("How far is the moon?"); look(0.4); press("ask-send", 2.4); XCTAssertTrue(text("This is not in your files")); XCTAssertTrue(app.buttons["ask-general"].firstMatch.isEnabled, "it can be asked at once"); press("ask-general", 2.2); XCTAssertTrue(thing("ask-general-answer").waitForExistence(timeout: 8)); keepLearning("ask-missing")
        press("ask-talks", 1.2); XCTAssertTrue(app.buttons["talk-talk1"].firstMatch.waitForExistence(timeout: 5)); keepLearning("ask-talks"); press("talk-talk1", 2)
        press("cited-1", 3); XCTAssertTrue(app.buttons["close-book"].firstMatch.waitForExistence(timeout: 10)); XCTAssertTrue(thing("found").exists, "the words the answer came from stand over the page"); keepLearning("ask-page")
        press("explain", 2); XCTAssertTrue(app.buttons["piece-0"].firstMatch.waitForExistence(timeout: 8)); keepLearning("explain"); press("piece-0", 1); press("explain-ask", 2); XCTAssertTrue(thing("explained").waitForExistence(timeout: 8)); keepLearning("explained")
    }

    /// The numbers in words: asked, answered with the numbers behind each sentence, reported, and one step further into practice.
    @MainActor func test50ExplainResults() {
        continueAfterFailure = true
        open(["-screen", "progress"]); XCTAssertTrue(thing("explain-results").waitForExistence(timeout: 60)); press("explain-results", 1.6); keepLearning("reading-before")
        press("reading-ask", 2); XCTAssertTrue(thing("finding-0").waitForExistence(timeout: 10), "the answer stands there"); XCTAssertTrue(text("Based on"), "with its numbers"); look(0.6); keepLearning("reading")
        clear("ai-report"); keepLearning("reading-end"); press("ai-report", 1.2); XCTAssertFalse(app.buttons["why-not_in_sources"].exists, "there are no files behind it"); app.buttons["Cancel"].firstMatch.exists ? app.buttons["Cancel"].firstMatch.tap() : app.swipeDown(velocity: .fast); look(1)
        open(["-screen", "progress", "-ai", "off"]); press("explain-results", 1.6); XCTAssertTrue(app.buttons["ai-on"].firstMatch.waitForExistence(timeout: 8), "nothing is asked while AI is off"); XCTAssertFalse(app.buttons["reading-ask"].exists)
        open(["-screen", "progress"]); press("explain-results", 1.6); press("reading-ask", 2); clear("reading-step-0"); press("reading-step-0", 2.5); XCTAssertTrue(thing("practice-stem").waitForExistence(timeout: 8), "it leads to a practice question"); XCTAssertFalse(app.buttons["reading-ask"].exists); keepLearning("reading-practice")
        for l in ["bn", "ar"] { open(["-screen", "progress", "-language", l, "-AppleLanguages", "(\(l))", "-AppleLocale", l]); press("explain-results", 1.6); keepLearning("reading-before-\(l)"); press("reading-ask", 2); XCTAssertTrue(thing("finding-0").waitForExistence(timeout: 10)); look(0.6); keepLearning("reading-\(l)") }
    }

    /// The next step on Today, and the student's own things in the search.
    @MainActor func test49NextStepAndOwnSearch() {
        continueAfterFailure = true
        func down(to id: String) { for _ in 0..<8 where !(thing(id).exists && thing(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) } }
        open(); XCTAssertTrue(app.buttons["you"].waitForExistence(timeout: 60)); down(to: "next-first"); XCTAssertTrue(thing("next-first").isHittable, "the next step stands on Today"); keepLearning("next-step")
        if app.buttons["next-more"].firstMatch.exists { press("next-more", 1); keepLearning("next-steps") }
        open(["-screen", "search"]); let field = app.searchFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 60)); field.tap(); field.typeText("wave"); look(2)
        let own = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'own-'")).firstMatch; XCTAssertTrue(own.waitForExistence(timeout: 10), "a note of the student's own is found"); keepLearning("search-own")
        own.tap(); look(1.6); keepLearning("search-opened"); XCTAssertFalse(own.exists && own.isHittable, "it opens where the note is")
    }

    /// Somebody new: the next thing to do, the whole list, and the guide put away. Then a lesson to watch before enrolling.
    @MainActor func test46StartAndFreeLesson() {
        continueAfterFailure = true
        open(["-student", "law"]); XCTAssertTrue(app.buttons["guide-next"].firstMatch.waitForExistence(timeout: 60)); look(1.6); keepLearning("start-guide")
        press("guide", 1); XCTAssertTrue(app.buttons["guide-plan"].firstMatch.waitForExistence(timeout: 5)); keepLearning("start-list"); press("guide-subject", 1.6); XCTAssertTrue(app.buttons["add-subject"].firstMatch.waitForExistence(timeout: 8)); app.navigationBars.buttons.firstMatch.tap(); look(1.4)
        press("guide-hide", 1); XCTAssertFalse(app.buttons["guide"].firstMatch.exists, "put away")
        open(["-screen", "item-course"]); XCTAssertTrue(app.buttons["free-l1"].firstMatch.waitForExistence(timeout: 60)); clear("free-l1"); press("free-l1", 1.6); XCTAssertTrue(thing("free-words").waitForExistence(timeout: 8)); keepLearning("free-lesson")
    }

    /// A stray thought written while the timer runs waits under today's list when the session is over.
    @MainActor func test47ThoughtPad() {
        continueAfterFailure = true
        open(); press("start", 1.4); press("strip", 1.8); press("pad", 1.2); let words = thing("thoughts"); XCTAssertTrue(words.waitForExistence(timeout: 5)); words.tap(); words.typeText("Ask about the pendulum"); look(0.6); keepLearning("pad")
        app.swipeDown(velocity: .fast); look(1); if !app.buttons["finish"].firstMatch.isHittable { app.swipeDown(velocity: .fast); look(1) }
        press("finish", 2.4); for _ in 0..<4 where !(thing("thoughts").exists && thing("thoughts").isHittable) { app.swipeUp(velocity: .slow); look(0.4) }
        XCTAssertTrue(thing("thoughts").exists); XCTAssertEqual(thing("thoughts").value as? String, "Ask about the pendulum"); keepLearning("pad-after")
    }

    @MainActor func test38OwnSubjects() {
        open(["-screen", "subjects"]); XCTAssertTrue(app.buttons["subject-o1"].firstMatch.waitForExistence(timeout: 60)); look(1.4); keepLearning("subjects"); XCTAssertTrue(thing("gpa").exists)
        press("subject-o1", 1.4); press("add"); let words = app.descendants(matching: .textView).firstMatch.exists ? app.textViews.firstMatch : app.textFields.element(boundBy: 1)
        words.tap(); words.typeText("Waves carry energy"); look(0.6); keepLearning("note-new"); press("close-editor")
        press("add"); XCTAssertTrue(text("What you wrote before is still here"), "closing throws nothing away"); press("save", 1.6); XCTAssertTrue(text("Waves carry energy"))
        press("note-n1"); press("delete", 1.6); XCTAssertFalse(app.buttons["note-n1"].exists); keepLearning("note-deleted"); press("undo", 1.4); XCTAssertTrue(app.buttons["note-n1"].exists, "taken back")
        app.segmentedControls["part"].buttons.element(boundBy: 1).tap(); look(1.2); press("doubt-d1", 1.2); keepLearning("doubt")
        app.navigationBars.buttons.firstMatch.tap(); look(); app.segmentedControls["part"].buttons.element(boundBy: 2).tap(); look(1.4); XCTAssertTrue(thing("needed").exists, "says what is needed in the rest"); keepLearning("marks")
    }
}
