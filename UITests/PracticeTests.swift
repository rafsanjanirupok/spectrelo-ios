import XCTest

/// Practising with made-up questions: a session with its end page, a question of one's own, a mock exam from the rules to the result.
extension TourTests {
    @MainActor private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-practice-\(name)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func spot(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    @MainActor private func near(_ id: String) { for _ in 0..<10 where !(spot(id).exists && spot(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) } }
    @MainActor private func push(_ id: String, _ wait: TimeInterval = 1.2) { near(id); XCTAssertTrue(spot(id).waitForExistence(timeout: 8), "\(id) is there"); if spot(id).exists { spot(id).tap() }; look(wait) }
    @MainActor private func write(_ id: String, _ words: String) { near(id); XCTAssertTrue(spot(id).waitForExistence(timeout: 5), "\(id) is there"); spot(id).tap(); look(0.6)
        if spot(id).value(forKey: "hasKeyboardFocus") as? Bool != true { print("PACE \(id) needed a second tap"); if spot(id).frame.minY < 130 { app.swipeDown(velocity: .slow); look(0.6) }; near(id); spot(id).tap(); look(0.6) }
        spot(id).typeText(words); look(0.4)
    }
    @MainActor private func goBack() { app.navigationBars.buttons.firstMatch.tap(); look(1.2) }
    /// The button in a dialog lies above the one of the page with the same words.
    @MainActor private func confirm(_ words: String) { let all = app.buttons.matching(NSPredicate(format: "label == %@", words)); XCTAssertTrue(all.firstMatch.waitForExistence(timeout: 5), "\(words) is asked"); all.element(boundBy: max(0, all.count - 1)).tap(); look(2) }

    @MainActor func test40PracticeSession() {
        continueAfterFailure = true
        open(["-screen", "practice"]); XCTAssertTrue(spot("practice-due").waitForExistence(timeout: 60), "what is due today"); look(); shot("home")
        push("practice-open-ps1", 1.6); XCTAssertTrue(spot("practice-show").waitForExistence(timeout: 8), "it goes on at the first open question")
        push("practice-show"); push("practice-rate-good"); XCTAssertTrue(spot("practice-result").waitForExistence(timeout: 5), "the answer is with the server"); shot("card")
        push("practice-next"); goBack()
        push("practice-setup"); push("practice-focus-missed"); XCTAssertTrue(spot("practice-found").waitForExistence(timeout: 5), "how many questions fit"); shot("setup")
        push("practice-start", 1.6); push("practice-option-a"); push("practice-check"); XCTAssertTrue(spot("practice-result").waitForExistence(timeout: 5)); shot("answer")
        if spot("why-wrong").exists { push("why-wrong", 1.2); push("why-ask", 2); shot("why-wrong") }
        push("practice-next", 1.6); XCTAssertTrue(spot("practice-score").waitForExistence(timeout: 5), "the end page counts"); shot("end")
        push("practice-done"); XCTAssertTrue(spot("practice-start").waitForExistence(timeout: 5), "back at the set-up")
        open(["-screen", "mistakes"]); XCTAssertTrue(spot("mistake-oq1").waitForExistence(timeout: 60), "what went wrong twice")
    }

    @MainActor func test41OwnQuestions() {
        continueAfterFailure = true
        open(["-screen", "first-questions"]); XCTAssertTrue(spot("pack-sp1").waitForExistence(timeout: 60)); shot("first")
        push("pack-sp1", 1.6); XCTAssertTrue(spot("pack-added-sp1").waitForExistence(timeout: 5), "the questions are copied")
        open(["-screen", "questions", "-camera", "made-up"]); XCTAssertTrue(spot("own-add").waitForExistence(timeout: 60)); look(); shot("bank")
        push("own-add"); push("practice-course"); app.buttons["Physics"].firstMatch.tap(); look(0.8)
        write("edit-stem", "What is the unit of force?"); write("edit-option-a", "Newton"); write("edit-option-b", "Joule"); push("edit-right-a", 0.6); shot("editor")
        push("picture-add-stem", 1.4); XCTAssertTrue(spot("picture-old-im1").waitForExistence(timeout: 5), "a picture added before"); shot("picture-pick")
        push("picture-library", 2); write("picture-credit", "My photo"); shot("picture-form"); app.buttons["Choose another"].firstMatch.tap(); look(1)
        push("picture-old-im1", 1.6); XCTAssertTrue(spot("picture-remove-stem").waitForExistence(timeout: 5), "it stands under the question"); shot("picture-in")
        XCTAssertTrue(spot("edit-save").isEnabled, "nothing is missing"); spot("edit-save").tap(); look(2)
        XCTAssertTrue(app.staticTexts["What is the unit of force?"].waitForExistence(timeout: 8), "the new question opens")
        spot("own-more").tap(); look(0.8); app.buttons["Delete"].firstMatch.tap(); look(2)
        XCTAssertTrue(spot("own-undo").waitForExistence(timeout: 5), "it can be taken back"); spot("own-undo").tap(); look(1.6)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "unit of force")).firstMatch.waitForExistence(timeout: 5), "and stands in the list again")
    }

    /// Questions out of a file: the columns are chosen, the questions shown, then added; and the bank saved as a file.
    @MainActor func test48Decks() {
        continueAfterFailure = true
        open(["-screen", "questions"]); push("own-files"); app.buttons["Add from a file"].firstMatch.tap(); look(1.2)
        push("deck-choose", 0.8); push("deck-course", 1); app.buttons["Physics"].firstMatch.tap(); look(1); push("deck-look", 1.4)
        XCTAssertTrue(spot("deck-front").waitForExistence(timeout: 5), "a table asks which column is which"); push("deck-front", 0.8); app.buttons["Question"].firstMatch.tap(); look(0.8); push("deck-back", 0.8); app.buttons["Answer"].firstMatch.tap(); look(0.8)
        push("deck-look", 1.4); XCTAssertTrue(spot("deck-count").waitForExistence(timeout: 5)); shot("deck-preview"); push("deck-add", 1.6)
        XCTAssertTrue(spot("deck-added").waitForExistence(timeout: 5)); shot("deck-added"); push("deck-done", 1.4)
        push("own-files"); app.buttons["Save as a file"].firstMatch.tap(); look(1.2); push("save-csv", 1.4); XCTAssertTrue(spot("deck-share").waitForExistence(timeout: 5)); shot("deck-saved")
    }

    @MainActor func test42MockExam() {
        continueAfterFailure = true
        open(["-screen", "mocks"]); push("mock-mx1", 2); XCTAssertTrue(spot("mock-result").waitForExistence(timeout: 8), "an old exam shows its result"); shot("result")
        push("mock-line-sure_wrong-"); XCTAssertTrue(spot("mock-all").waitForExistence(timeout: 5), "only the questions behind the line"); goBack()
        push("mock-new"); push("mock-count-10", 0.6); push("mock-time-15", 0.6); shot("mock-setup"); push("mock-make", 2)
        push("mock-start", 1.6); XCTAssertTrue(spot("mock-time").waitForExistence(timeout: 8), "the time runs")
        push("practice-option-a"); push("mock-sure", 0.8); shot("mock"); XCTAssertTrue(spot("mock-saved").waitForExistence(timeout: 5), "the answer is saved")
        push("mock-map"); XCTAssertTrue(spot("mock-cell-10").waitForExistence(timeout: 5), "ten questions"); push("mock-map-hand-in", 1.6); confirm("Hand in")
        XCTAssertTrue(spot("mock-result").waitForExistence(timeout: 8), "the exam is marked at once")
    }
}
