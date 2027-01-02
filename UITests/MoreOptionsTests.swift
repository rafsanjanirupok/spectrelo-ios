import XCTest

/// The second lot of the website's options: the weekly timetable, what a study group works on, the tools of a subject, and the small AI helpers.
extension TourTests {
    private func saveMore(_ what: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-more-\(what)"; a.lifetime = .keepAlways; add(a) }
    private func more(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func moreButton(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    private func pressMore(_ id: String, _ wait: TimeInterval = 1) {
        for _ in 0..<10 where !(moreButton(id).exists && moreButton(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) }
        for _ in 0..<10 where !(moreButton(id).exists && moreButton(id).isHittable) { app.swipeDown(velocity: .slow); look(0.4) } // it may stand above
        XCTAssertTrue(moreButton(id).isHittable, "\(id) can be reached")
        if moreButton(id).isHittable { moreButton(id).tap() }
        look(wait)
    }
    /// A tap on the box or its name must be enough; what is typed goes where the keyboard is.
    private func writeMore(_ id: String, _ words: String) {
        let f = more(id); XCTAssertTrue(f.waitForExistence(timeout: 6), id); guard f.exists else { return }
        f.tap(); look(0.6); if !app.keyboards.firstMatch.exists { f.tap(); look(0.6) }
        XCTAssertTrue(app.keyboards.firstMatch.exists, "\(id) takes the keyboard"); if app.keyboards.firstMatch.exists { app.typeText(words) }; look(0.4)
    }
    private func saysMore(_ words: String) -> Bool { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: 8) }

    @MainActor func test57Timetable() {
        continueAfterFailure = true
        open(["-screen", "planner"]); XCTAssertTrue(moreButton("plan-add").waitForExistence(timeout: 60))
        pressMore("open-timetable", 1.6); saveMore("timetable")
        pressMore("add-class"); XCTAssertFalse(moreButton("class-save").isEnabled, "nothing to save without a name")
        writeMore("class-title", "Biology practical"); saveMore("class-new"); pressMore("class-save", 1.8)
        XCTAssertTrue(saysMore("Biology practical"), "the new class stands in the week"); saveMore("class-added")
    }

    @MainActor func test58GroupWork() {
        continueAfterFailure = true
        open(["-screen", "class-group"]); let parts = more("group-parts"); XCTAssertTrue(parts.waitForExistence(timeout: 60)); look()
        app.segmentedControls.firstMatch.buttons.element(boundBy: 1).tap(); look(1.4); saveMore("group-tasks")
        pressMore("add-group-task"); writeMore("group-task-title", "Print the notes"); pressMore("class-save", 1.6)
        XCTAssertTrue(saysMore("Print the notes"), "the new task stands in the list"); saveMore("group-task-added")
        for _ in 0..<4 where !app.segmentedControls.firstMatch.isHittable { app.swipeDown(); look(0.3) }
        app.segmentedControls.firstMatch.buttons.element(boundBy: 2).tap(); look(1.4); saveMore("group-times")
        XCTAssertTrue(moreButton("ask-time").exists)
    }

    @MainActor func test59SubjectTools() {
        continueAfterFailure = true
        open(["-screen", "subjects"]); XCTAssertTrue(moreButton("subject-o1").waitForExistence(timeout: 60)); look(1.2); saveMore("subjects")
        pressMore("gpa", 1.4); XCTAssertTrue(more("goal").waitForExistence(timeout: 8), "the target stands with the marks"); saveMore("goal")
        open(["-screen", "subjects"]); XCTAssertTrue(moreButton("subject-o1").waitForExistence(timeout: 60))
        pressMore("subject-o1", 1.4); app.segmentedControls["part"].buttons.element(boundBy: 1).tap(); look(1.2); pressMore("doubt-d1", 1.2)
        pressMore("ask-books", 2.4); XCTAssertTrue(moreButton("take-answer").waitForExistence(timeout: 8), "an answer came with its pages"); saveMore("ask-books")
        pressMore("take-answer", 2); XCTAssertTrue(moreButton("open-again").waitForExistence(timeout: 8), "the doubt is solved with it"); saveMore("ask-books-taken")
        app.navigationBars.buttons.firstMatch.tap(); look()
        app.segmentedControls["part"].buttons.element(boundBy: 3).tap(); look(1.4); saveMore("chapters")
    }

    @MainActor func test60SmallHelp() {
        continueAfterFailure = true
        // The day: a draft, changed by nobody, then added.
        open(); XCTAssertTrue(moreButton("timer").waitForExistence(timeout: 60)); look(1.2)
        pressMore("plan-day", 2.4); XCTAssertTrue(moreButton("plan-day-add").waitForExistence(timeout: 8)); saveMore("plan-day")
        pressMore("plan-day-add", 2); XCTAssertTrue(saysMore("Ten questions on waves"), "the draft is in the day now"); saveMore("plan-day-added")
        // A word and the week.
        open(["-screen", "words"]); pressMore("word-refraction", 1.6); pressMore("explain-word", 2.2); XCTAssertTrue(more("word-explained").waitForExistence(timeout: 8)); saveMore("word-explained")
        pressMore("keep-word", 1.4); XCTAssertTrue(saysMore("Saved in your glossary"))
        open(["-screen", "progress"]); look(2); pressMore("week-note", 2.2); XCTAssertTrue(more("week-note-words").waitForExistence(timeout: 8)); saveMore("week-note")
    }
}

extension TourTests {
    @MainActor func test61PastSessionsAndSettings() {
        continueAfterFailure = true
        open(["-screen", "progress"]); look(2); pressMore("past-focus", 1.6); XCTAssertTrue(more("focus-total").waitForExistence(timeout: 8)); saveMore("past-sessions")
        pressMore("session-f2", 1.2); saveMore("correct-session")
        open(["-screen", "home"]); let find = app.searchFields.firstMatch
        for _ in 0..<3 where !find.exists { app.swipeDown(); look(0.4) }
        look(1); if app.navigationBars.buttons.firstMatch.exists, !find.exists { app.navigationBars.buttons.firstMatch.tap(); look(1) }
        for _ in 0..<3 where !find.exists { app.swipeDown(); look(0.4) }
        XCTAssertTrue(find.waitForExistence(timeout: 6), "settings can be searched"); if find.exists { find.tap(); find.typeText("theme"); look(1); XCTAssertTrue(moreButton("appearance").exists, "found by another word"); saveMore("settings-found") }
    }

    @MainActor func test62AllCourses() {
        continueAfterFailure = true
        open(["-screen", "courses"]); XCTAssertTrue(moreButton("course-c1").waitForExistence(timeout: 60))
        pressMore("courses-all", 2); XCTAssertTrue(more("sold-i-batch").waitForExistence(timeout: 10), "batches stand with the courses"); saveMore("all-batches"); pressMore("kind-courses", 1); XCTAssertFalse(more("sold-i-batch").exists, "only courses"); XCTAssertTrue(more("listed-c8").waitForExistence(timeout: 10), "the free course is listed"); saveMore("all-courses")
        pressMore("listed-join-c8", 2.6)
        XCTAssertFalse(moreButton("listed-join-c8").exists, "joined, so it is not offered again"); saveMore("all-courses-joined")
    }

    /// Only what the student got, out of its folders too; the way back shows everything again.
    @MainActor func test103Purchased() {
        continueAfterFailure = true
        open(["-screen", "shelf"]); let half = app.segmentedControls.buttons["Books"].firstMatch
        if !moreButton("books-purchased").waitForExistence(timeout: 60) { half.tap(); look(1) }
        pressMore("books-purchased", 1.5); XCTAssertTrue(moreButton("book-u1").exists, "a book of theirs"); XCTAssertFalse(moreButton("book-u4").exists, "a locked book is not theirs"); saveMore("purchased")
        XCTAssertTrue(moreButton("folder-f1").exists, "purchased books keep their folders"); pressMore("folder-f1", 1.2); pressMore("folder-f2", 1.2); XCTAssertTrue(moreButton("book-p1").waitForExistence(timeout: 8)); XCTAssertFalse(moreButton("book-p9").exists, "only what is theirs"); saveMore("purchased-folder")
        app.navigationBars.buttons.firstMatch.tap(); look(1); app.navigationBars.buttons.firstMatch.tap(); look(1)
        pressMore("books-all", 1.2); XCTAssertFalse(more("purchased-shop").exists); saveMore("books-all")
    }

    @MainActor func test63Drafts() {
        continueAfterFailure = true
        open(["-screen", "questions"]); XCTAssertTrue(moreButton("own-add").waitForExistence(timeout: 60)); pressMore("ai-drafts", 2); XCTAssertTrue(more("draft-d1").waitForExistence(timeout: 10)); saveMore("drafts")
        pressMore("accept-d1", 1.8); XCTAssertTrue(more("drafts-taken").waitForExistence(timeout: 8), "it says that the question was added"); saveMore("drafts-taken")
        XCTAssertFalse(more("draft-d1").exists, "an accepted draft leaves the list")
    }

    /// AI writes a plan from a goal; the days are shown first and kept only by a press.
    @MainActor func test64PlanWithAI() {
        continueAfterFailure = true
        open(["-screen", "goal"])
        let words = app.textViews.firstMatch.waitForExistence(timeout: 60) ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5)); words.tap(); words.typeText("Waves before my test"); look(0.6); app.swipeUp(); look(0.6); saveMore("goal-page")
        pressMore("goal-build", 2.6)
        XCTAssertTrue(more("goal-sessions").waitForExistence(timeout: 10), "the days are shown before they are kept"); saveMore("goal-days")
        pressMore("goal-keep", 2.6); XCTAssertTrue(more("plan-made").waitForExistence(timeout: 10)); saveMore("goal-kept")
    }

    /// A number of My analysis opens the answers it is made of.
    @MainActor func test65AnswersBehindANumber() {
        continueAfterFailure = true
        open(["-screen", "progress"]); XCTAssertTrue(more("days").waitForExistence(timeout: 60)); look(1.4)
        pressMore("answers-first", 1.8); XCTAssertTrue(more("answers-behind").waitForExistence(timeout: 10)); saveMore("answers-behind")
    }

    /// A file of one's own: words marked with a finger, a note on them, a card with gaps, a word looked up, and the list of marks.
    @MainActor func test66MarkingAPage() {
        continueAfterFailure = true
        open(["-screen", "ask"]); XCTAssertTrue(more("ask-words").waitForExistence(timeout: 60)); look(1)
        pressMore("ask-talks", 1.2); pressMore("talk-talk1", 2); pressMore("cited-1", 3); XCTAssertTrue(moreButton("pen").waitForExistence(timeout: 15))
        pressMore("pen", 1); saveMore("marking")
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func draw() { at(0.16, 0.47).press(forDuration: 0.05, thenDragTo: at(0.7, 0.51)); look(2.5) }
        draw(); XCTAssertTrue(more("marked-words").waitForExistence(timeout: 10), "the words under the finger"); saveMore("marked-words"); for id in ["mark-yellow", "mark-done", "tool-note", "tool-look"] { let b = moreButton(id); print("PACE marking first words: \(id) \(b.exists ? "\(b.frame) can be touched \(b.isHittable)" : "is not there")") }
        pressMore("mark-green", 1.4); XCTAssertFalse(more("marked-words").exists, "it is kept"); saveMore("marked-green")
        // iOS 27 says of these that they cannot be touched, and a finger opens them all the same: so a finger it is.
        func finger(_ id: String, _ wait: TimeInterval) { XCTAssertTrue(moreButton(id).waitForExistence(timeout: 5), id); if moreButton(id).exists { moreButton(id).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }; look(wait) }
        func tell(_ when: String) { for id in ["mark-yellow", "mark-done", "tool-note", "tool-gaps", "tool-look"] { let b = moreButton(id); print("PACE marking \(when): \(id) \(b.exists ? "\(b.frame) can be touched \(b.isHittable)" : "is not there")") } }
        draw(); tell("second words"); moreButton("tool-note").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); look(1.4)
        print("PACE marking: a finger on Note opens it \(more("mark-text").exists)"); XCTAssertTrue(more("mark-text").exists, "a finger on Note opens it"); if !more("mark-text").exists { return }; writeMore("mark-text", "Ask about this"); saveMore("mark-note"); pressMore("mark-save", 2)
        draw(); finger("tool-gaps", 1.6); pressMore("gap-word-1", 0.6); saveMore("gap-card"); app.buttons["Close"].firstMatch.tap(); look(1)
        finger("tool-look", 2); saveMore("look-up"); app.buttons["Close"].firstMatch.tap(); look(1)
        pressMore("mark-done", 1); pressMore("list", 1.4); app.buttons["Highlights"].firstMatch.tap(); look(1); XCTAssertTrue(moreButton("light-row").exists); saveMore("marks-list")
    }

    /// A question with a fault, a file with a password, and the assistant from the search.
    @MainActor func test67FaultsAndLocks() {
        continueAfterFailure = true
        open(["-screen", "questions"]); let q = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'own-oq'")).firstMatch; XCTAssertTrue(q.waitForExistence(timeout: 60)); q.tap(); look(1.4)
        pressMore("own-more", 1); app.buttons["What is wrong with it?"].firstMatch.tap(); look(1.2); pressMore("wrong-old", 0.8); saveMore("what-is-wrong"); XCTAssertTrue(moreButton("wrong-out").exists)
        pressMore("wrong-key", 0.6); pressMore("wrong-edit", 1.4); saveMore("wrong-edit")
        open(["-screen", "files"]); XCTAssertTrue(moreButton("file-own3").waitForExistence(timeout: 60)); pressMore("file-own3", 1.6)
        let word = app.secureTextFields["file-password"].firstMatch; XCTAssertTrue(word.waitForExistence(timeout: 10)); saveMore("file-locked"); word.tap(); word.typeText("4321\n"); look(1.4)
        XCTAssertTrue(more("password-wrong").waitForExistence(timeout: 6)); word.tap(); word.typeText("1234"); pressMore("password-open", 2.5); XCTAssertTrue(moreButton("page-number").waitForExistence(timeout: 15)); saveMore("file-unlocked")
    }

    /// Subjects from AI, a note with form, and questions of a doubt.
    @MainActor func test68SubjectsMore() {
        continueAfterFailure = true
        open(["-screen", "subjects"]); XCTAssertTrue(moreButton("subject-o1").waitForExistence(timeout: 60))
        pressMore("suggest-subjects", 1.2); pressMore("ideas", 2.5); saveMore("subject-ideas"); XCTAssertTrue(moreButton("idea-0").exists); pressMore("ideas-none", 0.6); pressMore("idea-0-1", 0.6); pressMore("ideas-add", 2.0)
        pressMore("subject-o1", 1.4); pressMore("note-n1", 1.2); saveMore("note-looks")
        app.segmentedControls["note-look"].buttons.element(boundBy: 0).tap(); look(0.8); more("field-words").tap(); look(0.6); pressMore("form-list.bullet", 0.8); saveMore("note-form")
    }

    /// A class of one's own: started, invited to, a notice, a poll, the week, attendance, a file and a report.
    @MainActor func test69ClassRep() {
        continueAfterFailure = true
        open(["-screen", "classes"]); XCTAssertTrue(moreButton("start-class").waitForExistence(timeout: 60))
        pressMore("start-class", 1.2); writeMore("class-name", "Waves group"); saveMore("class-start"); pressMore("plan-save", 2.5)
        XCTAssertTrue(app.staticTexts["class-code"].waitForExistence(timeout: 8)); saveMore("class-rep")
        pressMore("post-notice", 1.2); writeMore("notice-title", "Bring a ruler"); writeMore("notice-body", "Tomorrow we draw."); pressMore("level-pinned", 0.5); saveMore("class-notice-write"); pressMore("plan-save", 2)
        pressMore("new-poll", 1.2); writeMore("poll-question", "Which day?"); writeMore("poll-option-0", "Sunday"); writeMore("poll-option-1", "Monday"); saveMore("class-poll-write"); pressMore("plan-save", 2)
        pressMore("open-routine", 1.4); pressMore("weekly", 1.2); pressMore("add-slot", 1.2); writeMore("slot-title", "Waves"); saveMore("class-slot"); pressMore("plan-save", 2); app.navigationBars.buttons.firstMatch.tap(); look(1.2); saveMore("class-week"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        pressMore("open-attendance", 1.4); pressMore("take-roll", 1.6); if app.buttons["other-class"].firstMatch.exists { pressMore("other-class", 0.6) }; writeMore("roll-title", "Waves"); saveMore("class-roll"); pressMore("plan-save", 2); saveMore("class-rolls"); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        pressMore("reports", 1.4); saveMore("class-reports"); pressMore("keep-r1", 1.5); app.navigationBars.buttons.firstMatch.tap(); look(1)
        pressMore("open-files", 1.4); saveMore("class-files-wait"); pressMore("approve-f3", 1.5); app.navigationBars.buttons.firstMatch.tap(); look(1)
        pressMore("open-people", 1.4); saveMore("class-people-rep")
    }

    /// A story with two questions of the own bank, opened, changed and put in the trash and back.
    @MainActor func test70QuestionSets() {
        continueAfterFailure = true
        open(["-screen", "questions"]); XCTAssertTrue(moreButton("own-sets").waitForExistence(timeout: 60)); pressMore("own-sets", 1.6); saveMore("sets")
        pressMore("set-set1", 1.8); XCTAssertFalse(moreButton("set-save").isEnabled, "nothing was changed yet"); saveMore("set-open"); pressMore("set-close", 1.2)
        pressMore("set-more-set1", 0.8); app.buttons["Move to the trash"].firstMatch.tap(); look(1.2); XCTAssertTrue(moreButton("set-undo").waitForExistence(timeout: 5)); pressMore("set-undo", 1.4)
        XCTAssertTrue(moreButton("set-set1").waitForExistence(timeout: 5), "it came back")
        pressMore("set-matching", 1.4); saveMore("set-matching")
    }

    /// Lectures and learning goals of an own subject.
    @MainActor func test71LecturesAndGoals() {
        continueAfterFailure = true
        open(["-screen", "subjects"]); XCTAssertTrue(moreButton("subject-o1").waitForExistence(timeout: 60)); pressMore("subject-o1", 1.4); pressMore("subject-lectures", 1.6); saveMore("lectures")
        pressMore("lecture-add", 1.2); writeMore("lecture-title", "Echo"); saveMore("lecture-new"); pressMore("plan-save", 1.6); XCTAssertTrue(saysMore("Echo")); app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        pressMore("subject-aims", 1.6); saveMore("goals"); pressMore("aim-add", 1.6); writeMore("aim-text", "Name three waves"); saveMore("goal-new"); pressMore("plan-save", 1.6); XCTAssertTrue(saysMore("Name three waves"))
    }

    /// An oral exam: answered aloud, judged, stopped, kept.
    @MainActor func test72OralExam() {
        continueAfterFailure = true
        open(["-screen", "practice"]); XCTAssertTrue(moreButton("practice-bank").waitForExistence(timeout: 60)); pressMore("practice-oral", 1.6); saveMore("oral")
        if !moreButton("oral-start").isEnabled { more("practice-course").tap(); look(0.8); app.buttons["Physics"].firstMatch.tap(); look(1) }
        pressMore("oral-start", 1.8); XCTAssertTrue(moreButton("oral-begin").waitForExistence(timeout: 8)); pressMore("oral-begin", 1.6); saveMore("oral-answer")
        pressMore("oral-pause", 0.8); pressMore("oral-pause", 0.8); pressMore("oral-done", 1.2); saveMore("oral-review"); pressMore("oral-got", 0.6); pressMore("oral-next", 1.4)
        moreButton("oral-close").tap(); look(0.8); app.buttons["Stop here"].firstMatch.tap(); look(1.2); saveMore("oral-over"); pressMore("oral-keep", 2); XCTAssertTrue(saysMore("Had it: 1"))
    }

    /// References: found by a number, cited, linked, handed out as a file.
    @MainActor func test73References() {
        continueAfterFailure = true
        open(["-screen", "subjects"]); XCTAssertTrue(moreButton("subject-o1").waitForExistence(timeout: 60)); pressMore("subject-o1", 1.4); pressMore("subject-references", 1.6); saveMore("subject-references")
        open(["-screen", "references"]); XCTAssertTrue(moreButton("reference-ref1").waitForExistence(timeout: 60)); look(1); saveMore("references")
        pressMore("reference-ref1", 1.6); saveMore("reference"); app.navigationBars.buttons.firstMatch.tap(); look(1)
        pressMore("reference-add", 0.8); app.buttons["By its number (DOI or PubMed)"].firstMatch.tap(); look(1); more("reference-number").tap(); app.typeText("10.1000/made-up.2"); pressMore("reference-look", 1.6); saveMore("reference-found"); pressMore("plan-save", 2)
        XCTAssertTrue(moreButton("reference-link").waitForExistence(timeout: 8)); app.navigationBars.buttons.firstMatch.tap(); look(1)
        pressMore("reference-select", 0.8); pressMore("reference-bib", 1); XCTAssertTrue(more("reference-file").waitForExistence(timeout: 5)); saveMore("reference-files")
    }

    /// Worksheets: fill one in, see the answers, a copy on paper, make a new one.
    @MainActor func test74Worksheets() {
        continueAfterFailure = true
        open(["-screen", "worksheets"]); XCTAssertTrue(moreButton("worksheet-ws1").waitForExistence(timeout: 60)); saveMore("worksheets")
        pressMore("worksheet-ws1", 1.6); saveMore("worksheet"); pressMore("practice-option-b", 1.6); XCTAssertTrue(app.staticTexts["All answers are saved"].waitForExistence(timeout: 6))
        pressMore("worksheet-show", 1.6); XCTAssertTrue(app.descendants(matching: .any)["worksheet-score"].waitForExistence(timeout: 5) || moreButton("worksheet-show").exists); saveMore("worksheet-answers")
        moreButton("worksheet-paper").tap(); look(0.6); app.buttons["Blank copy"].firstMatch.tap(); look(4); saveMore("worksheet-paper")
        open(["-screen", "worksheets"]); pressMore("worksheet-add", 1.4); more("worksheet-title").tap(); app.typeText("Waves"); saveMore("worksheet-new"); pressMore("part-add-lines", 0.6); pressMore("plan-save", 2)
        XCTAssertTrue(more("worksheet-state").waitForExistence(timeout: 8))
    }

    /// Words of own files in one file for another tool.
    @MainActor func test75Packet() {
        continueAfterFailure = true
        open(["-screen", "packet"]); XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'packet-own'")).firstMatch.waitForExistence(timeout: 60)); app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'packet-own'")).firstMatch.tap(); look(0.6); saveMore("packet")
        pressMore("packet-look", 2.4); saveMore("packet-result"); XCTAssertTrue(more("packet-count").waitForExistence(timeout: 5)); for _ in 0..<6 where !more("packet-file-pdf").exists { app.swipeUp(); look(0.4) }; XCTAssertTrue(more("packet-file-pdf").exists); saveMore("packet-files")
    }

    /// Recordings: heard, searched, noted and turned into text.
    @MainActor func test76Recordings() {
        continueAfterFailure = true
        open(["-screen", "recordings"]); XCTAssertTrue(more("recording-au1").waitForExistence(timeout: 60)); look(0.6); saveMore("recordings")
        pressMore("recording-au1", 1.2); XCTAssertTrue(more("sound-play").waitForExistence(timeout: 20)); pressMore("sound-play", 3); saveMore("recording-text"); pressMore("sound-play", 0.6)
        app.buttons["Notes"].firstMatch.tap(); look(0.6); let field = more("note-words"); if field.waitForExistence(timeout: 10) { field.tap(); field.typeText("Ask about this"); pressMore("note-save", 1.2) }; saveMore("recording-notes")
        open(["-screen", "recordings"]); XCTAssertTrue(more("recording-au2").waitForExistence(timeout: 60)); pressMore("recording-au2", 1.2); pressMore("make-text", 1.2); saveMore("recording-make"); pressMore("text-start", 2); XCTAssertTrue(app.staticTexts["Example text of the phone."].waitForExistence(timeout: 20))
    }

    /// A picture with covered labels, and a study pack of an own file.
    @MainActor func test77CoversAndPack() {
        continueAfterFailure = true
        open(["-screen", "questions"]); XCTAssertTrue(moreButton("own-cover").waitForExistence(timeout: 60)); pressMore("own-cover", 1.6); saveMore("cover-start"); pressMore("cover-picture", 1.6); saveMore("cover-pick")
        let old = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'picture-old-'")).firstMatch; for _ in 0..<4 where !old.isHittable { app.swipeUp(); look(0.4) }; old.tap(); look(1.6)
        let canvas = more("cover-canvas"); XCTAssertTrue(canvas.waitForExistence(timeout: 8)); canvas.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.2)).press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.4))); look(0.8)
        let label = more("cover-label-1"); XCTAssertTrue(label.waitForExistence(timeout: 5), "a drag draws a cover"); label.tap(); label.typeText("Crest"); look(0.4); saveMore("cover-drawn")
        if app.buttons["No subject"].exists || !moreButton("cover-save").isEnabled { for _ in 0..<4 where !more("practice-course").isHittable { app.swipeUp(); look(0.4) }; more("practice-course").tap(); look(0.8); app.buttons["Physics"].firstMatch.tap(); look(0.8) }
        pressMore("cover-save", 1.8); XCTAssertTrue(moreButton("own-cover").waitForExistence(timeout: 8), "saved and closed")
    }

    /// A free book is taken and read: its words flow, a chapter opens, the letters grow, a word is found, and a page is kept.
    @MainActor func test78WordBook() {
        continueAfterFailure = true
        open(["-screen", "files"]); XCTAssertTrue(moreButton("free-books").waitForExistence(timeout: 60)); pressMore("free-books", 1.4); saveMore("free-books")
        pressMore("free-read-free1", 1); XCTAssertTrue(moreButton("page-next").waitForExistence(timeout: 25), "the book opens"); look(2.5); saveMore("words-open")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "boats came home")).firstMatch.waitForExistence(timeout: 30), "its words are there")
        XCTAssertFalse(app.staticTexts["a program of the book ran"].exists, "the book's own programs do not run")
        pressMore("page-next", 1.2); pressMore("mark", 1.2); saveMore("words-kept"); pressMore("look", 0.8); for _ in 0..<4 { pressMore("letters-more", 0.4) }; saveMore("words-large"); app.windows.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.85)).tap(); look(1)
        pressMore("list", 1); XCTAssertTrue(moreButton("chapter-2").waitForExistence(timeout: 5)); saveMore("words-contents"); pressMore("chapter-2", 1.6); XCTAssertTrue(moreButton("back-to-page").waitForExistence(timeout: 5)); saveMore("words-chapter"); pressMore("back-to-page", 1.2)
        pressMore("find", 1); app.searchFields.firstMatch.typeText("story"); XCTAssertTrue(moreButton("word-hit-0").waitForExistence(timeout: 10)); saveMore("words-found"); pressMore("word-hit-0", 1.6); saveMore("words-hit")
        let words = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "boats came home")).firstMatch
        words.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.5)).press(forDuration: 1.2); look(1); XCTAssertTrue(more("mark-bar").waitForExistence(timeout: 5), "words that are held can be marked"); saveMore("words-picked")
        if moreButton("mark-green").exists { pressMore("mark-green", 1.4); saveMore("words-marked") }
    }

    /// A scan is read on the phone, a page is looked at and saved: afterwards the file can be searched.
    @MainActor func test79Scan() {
        continueAfterFailure = true
        open(["-screen", "files"]); XCTAssertTrue(moreButton("more-own-scan").waitForExistence(timeout: 60)); pressMore("more-own-scan", 0.8); pressMore("scan-own-scan", 1.6)
        XCTAssertTrue(moreButton("scan-begin").waitForExistence(timeout: 15)); saveMore("scan-choose"); let began = Date(); pressMore("scan-begin", 1); saveMore("scan-reading")
        XCTAssertTrue(moreButton("scan-page-3").waitForExistence(timeout: 90), "all three pages are read"); print("PACE scan: three pages in \(Int(-began.timeIntervalSinceNow)) s"); look(1); saveMore("scan-read")
        pressMore("scan-page-1", 1.6); let text = more("scan-text"); XCTAssertTrue(text.waitForExistence(timeout: 5)); XCTAssertGreaterThan((text.value as? String ?? "").count, 40, "its words were found: \(text.value ?? "")"); print("PACE scan words: \((text.value as? String ?? "").prefix(200))"); saveMore("scan-look")
        pressMore("scan-right", 1.2); app.navigationBars.buttons.firstMatch.tap(); look(1); pressMore("scan-save", 2); saveMore("scan-saved")
        XCTAssertFalse(more("scan-trouble").exists)
    }

    /// A step of a ready plan opens what it is about, and closing leads back to the plan. Then Spectrelo's own live room: here
    /// without a room behind it, so it has to say so and leave cleanly, with the course's resources beside it.
    @MainActor func test80StepsAndRoom() {
        continueAfterFailure = true
        open(["-screen", "ready"]); pressMore("ready-start-o1", 2); pressMore("ready-r1", 1.6); XCTAssertTrue(moreButton("open-step-ri0b").waitForExistence(timeout: 10), "a step that leads somewhere"); saveMore("step")
        pressMore("open-step-ri0b", 2.5); XCTAssertTrue(moreButton("close-step").waitForExistence(timeout: 10), "the lesson opens over the plan"); saveMore("step-open"); pressMore("close-step", 1.2); XCTAssertTrue(moreButton("ready-item-ri0a").waitForExistence(timeout: 5), "back on the plan")
        open(["-screen", "classes"]); let live = moreButton("join-w1"); XCTAssertTrue(app.buttons["class-k1"].firstMatch.waitForExistence(timeout: 20)); for _ in 0..<6 where !(live.exists && live.isHittable && live.frame.maxY < app.frame.height - 170) { app.swipeUp(velocity: .slow); look(0.6) }
        live.tap(); look(1.5); XCTAssertTrue(moreButton("leave-room").waitForExistence(timeout: 8)); saveMore("room")
        XCTAssertTrue(moreButton("room-again").waitForExistence(timeout: 40), "it says that the room could not load"); saveMore("room-failed"); pressMore("room-back", 1.2); XCTAssertFalse(moreButton("leave-room").exists)
    }

    /// Without internet a page says that it shows the copy on the phone, what waits, and what the account did not take.
    @MainActor func test81Pocket() {
        continueAfterFailure = true
        open(["-screen", "subjects", "-away", "YES"]); XCTAssertTrue(more("pocket").waitForExistence(timeout: 20)); saveMore("pocket")
        pressMore("pocket-read", 1); XCTAssertFalse(moreButton("pocket-read").exists, "what was read goes"); XCTAssertTrue(more("pocket").exists, "what waits is still said"); saveMore("pocket-read")
    }

    /// A tutor lets a waiting student in, changes the price only after agreeing to what it does, adds a link to a lesson, and starts another course.
    @MainActor func test82Teaching() {
        continueAfterFailure = true
        open(["-screen", "teaching", "-teacher", "YES"]); XCTAssertTrue(moreButton("taught-t1").waitForExistence(timeout: 60)); saveMore("teaching"); pressMore("taught-t1", 1.6); saveMore("taught")
        pressMore("waiting", 1.4); XCTAssertTrue(moreButton("give-p5").waitForExistence(timeout: 6)); saveMore("course-people"); pressMore("give-p5", 1.6); XCTAssertFalse(moreButton("give-p5").exists, "who was let in no longer waits")
        app.navigationBars.buttons.firstMatch.tap(); look(1.2); pressMore("course-about", 1.2); saveMore("course-price"); pressMore("price-free", 0.8); XCTAssertFalse(moreButton("plan-save").isEnabled, "it asks first")
        let agree = app.switches["price-agree"].firstMatch; for _ in 0..<5 where !(agree.exists && agree.isHittable) { app.swipeUp(velocity: .slow); look(0.4) }; saveMore("course-free"); agree.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); look(0.6); pressMore("plan-save", 1.8)
        XCTAssertTrue(app.switches["switch-listed"].firstMatch.waitForExistence(timeout: 6), "a free course can be shown to everyone")
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }; look(0.6); pressMore("open-files", 1.4); pressMore("add-link", 1); writeMore("resource-title", "Reading list"); writeMore("resource-link", "example.org/list"); saveMore("resource-new"); pressMore("plan-save", 1.8)
        XCTAssertTrue(saysMore("Reading list")); saveMore("resources")
        app.navigationBars.buttons.firstMatch.tap(); look(1); app.navigationBars.buttons.firstMatch.tap(); look(1); pressMore("start-course", 1); writeMore("course-name", "Heat"); saveMore("course-new"); pressMore("plan-save", 2); XCTAssertTrue(saysMore("Heat")); saveMore("course-started")
    }

    /// A tutor names a section, adds a lesson from a link into it, publishes a draft, sorts the lessons and sees who has finished.
    @MainActor func test83TeachingLessons() {
        continueAfterFailure = true
        open(["-screen", "taught", "-teacher", "YES"]); XCTAssertTrue(moreButton("open-lessons").waitForExistence(timeout: 60)); pressMore("open-lessons", 1.4); saveMore("lessons")
        pressMore("lesson-sections", 1); pressMore("add-section", 0.8); writeMore("section-0", "Later"); saveMore("sections"); pressMore("plan-save", 1.8); XCTAssertTrue(saysMore("Later"), "an empty section stands too")
        pressMore("add-lesson", 1); XCTAssertFalse(moreButton("plan-save").isEnabled); writeMore("lesson-name", "Sound"); pressMore("kind-embed", 0.8); writeMore("lesson-link", "youtu.be/abc"); saveMore("lesson-new")
        pressMore("plan-save", 2.4); XCTAssertTrue(more("lesson-title").waitForExistence(timeout: 8), "the new lesson opens"); saveMore("lesson-made")
        app.navigationBars.buttons.firstMatch.tap(); look(1.2); pressMore("taught-lesson-tl2", 1.4); XCTAssertTrue(moreButton("publish-lesson").exists); saveMore("lesson-draft"); pressMore("publish-lesson", 1.6); XCTAssertFalse(moreButton("publish-lesson").exists, "it is out")
        pressMore("lesson-resources", 1.2); XCTAssertTrue(moreButton("add-link").exists); app.navigationBars.buttons.firstMatch.tap(); look(1); app.navigationBars.buttons.firstMatch.tap(); look(1)
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }; look(0.6); pressMore("lesson-order", 1.2); saveMore("lesson-order"); app.navigationBars.buttons["Cancel"].firstMatch.tap(); look(0.8)
        pressMore("students-progress", 1.4); saveMore("students")
    }
    @MainActor func test84TeachingLiveClasses() {
        continueAfterFailure = true
        open(["-screen", "taught", "-teacher", "YES"]); XCTAssertTrue(moreButton("open-live").waitForExistence(timeout: 60)); pressMore("open-live", 1.4); saveMore("live")
        pressMore("plan-live", 1); XCTAssertFalse(moreButton("plan-save").isEnabled); writeMore("live-title", "Sound"); pressMore("live-link", 0.8); XCTAssertFalse(moreButton("plan-save").isEnabled, "a link is needed"); pressMore("live-room", 0.8); saveMore("live-new")
        pressMore("plan-save", 2); XCTAssertTrue(saysMore("Sound"))
        pressMore("edit-lv1", 1); saveMore("live-edit"); pressMore("plan-cancel", 1)
        pressMore("cancel-lv1", 1); saveMore("live-cancel"); app.buttons["Cancel the live class"].firstMatch.tap(); look(1.6); XCTAssertFalse(moreButton("cancel-lv1").exists); saveMore("live-cancelled")
        pressMore("record-lv2", 1.2); XCTAssertTrue((more("lesson-name").value as? String ?? "").hasPrefix("Recording: ")); pressMore("kind-embed", 0.8); writeMore("lesson-link", "youtu.be/abc"); pressMore("plan-save", 2.4); XCTAssertTrue(moreButton("film-lv2").exists); saveMore("live-recording")
    }
    @MainActor func test85TeachingExams() {
        continueAfterFailure = true
        open(["-screen", "taught", "-teacher", "YES"]); XCTAssertTrue(moreButton("open-exams").waitForExistence(timeout: 60)); pressMore("open-exams", 1.4); saveMore("exams")
        pressMore("new-exam", 1); writeMore("exam-title", "Sound"); pressMore("plan-save", 2.2); XCTAssertTrue(moreButton("publish-exam").waitForExistence(timeout: 8)); XCTAssertFalse(moreButton("publish-exam").isEnabled); saveMore("exam-empty")
        pressMore("add-questions", 1.6); saveMore("exam-add"); let bank = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bank-'")); XCTAssertTrue(bank.firstMatch.waitForExistence(timeout: 8))
        bank.element(boundBy: 0).tap(); look(0.5); bank.element(boundBy: 1).tap(); look(0.5); pressMore("plan-save", 2); saveMore("exam-filled"); XCTAssertTrue(moreButton("publish-exam").isEnabled)
        pressMore("exam-question-1", 1.2); writeMore("question-marks", "0.5"); saveMore("exam-question"); pressMore("plan-cancel", 1)
        pressMore("exam-order", 1.2); saveMore("exam-order"); app.navigationBars.buttons["Cancel"].firstMatch.tap(); look(0.8)
        pressMore("exam-settings", 1.2); saveMore("exam-rules"); pressMore("plan-cancel", 1)
        pressMore("publish-exam", 1); saveMore("exam-publish"); app.buttons["Publish"].firstMatch.tap(); look(1.8); XCTAssertFalse(moreButton("publish-exam").exists); XCTAssertTrue(moreButton("exam-results").exists)
    }
    @MainActor func test86Marking() {
        continueAfterFailure = true
        open(["-screen", "taught", "-teacher", "YES"]); XCTAssertTrue(moreButton("to-mark").waitForExistence(timeout: 60)); pressMore("to-mark", 1.4); pressMore("taught-exam-te1", 1.4); saveMore("exam-sat")
        pressMore("exam-settings", 1.2); XCTAssertTrue(more("exam-locked").exists); saveMore("exam-rules-fixed"); pressMore("plan-cancel", 1)
        pressMore("exam-results", 1.4); saveMore("results"); pressMore("result-tp1", 1.4); saveMore("paper")
        writeMore("score-k2", "9"); pressMore("save-marks", 1); saveMore("paper-wrong"); let field = more("score-k2"); field.tap(); look(0.6); app.typeText(XCUIKeyboardKey.delete.rawValue + "3.5"); pressMore("save-marks", 1.8); XCTAssertTrue(saysMore("4.5")); saveMore("paper-marked")
    }
    @MainActor func test87LessonVideo() {
        continueAfterFailure = true
        open(["-screen", "taught", "-teacher", "YES"]); XCTAssertTrue(moreButton("open-lessons").waitForExistence(timeout: 60)); pressMore("open-lessons", 1.4)
        pressMore("add-lesson", 1); writeMore("lesson-name", "Sound"); pressMore("kind-upload", 0.8); XCTAssertFalse(moreButton("plan-save").isEnabled, "it needs its video"); saveMore("lesson-video")
        pressMore("film-photos", 1); XCTAssertTrue(more("film-ready").waitForExistence(timeout: 40)); saveMore("lesson-video-ready")
        pressMore("plan-save", 1); saveMore("lesson-video-going"); XCTAssertTrue(more("lesson-title").waitForExistence(timeout: 60), "the new lesson opens"); saveMore("lesson-video-there")
    }
    @MainActor func test88Invitation() {
        continueAfterFailure = true
        open(["-screen", "teaching"]); XCTAssertTrue(moreButton("add-invitation").waitForExistence(timeout: 60)); saveMore("invitation"); pressMore("add-invitation", 1)
        writeMore("invitation-link", "another-invitation-code"); pressMore("plan-save", 1.2); XCTAssertTrue(more("invitation-refused").exists); saveMore("invitation-refused")
    }
}
