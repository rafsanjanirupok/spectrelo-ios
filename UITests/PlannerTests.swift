import XCTest

/// The planner with made-up plans: a task is added, moved, deleted and brought back; a plan is made; a ready plan is started.
extension TourTests {
    @MainActor private func keep(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-planner-\(name)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func planButton(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    @MainActor private func press(_ id: String, _ wait: TimeInterval = 1) { let b = planButton(id); XCTAssertTrue(b.waitForExistence(timeout: 8), "\(id) is there"); seek(id); if b.exists { b.tap() }; look(wait) }
    @MainActor private func seek(_ id: String) { for _ in 0..<10 where !(planButton(id).exists && planButton(id).isHittable) { app.swipeUp(velocity: .slow); look(0.4) } }

    @MainActor func test33PlannerWeek() {
        continueAfterFailure = true
        open(["-screen", "planner"]); XCTAssertTrue(planButton("plan-add").waitForExistence(timeout: 60)); look(1.5); keep("day")
        XCTAssertTrue(planButton("plan-tick-s2").waitForExistence(timeout: 8), "today's tasks are the ones of Today")
        press("plan-tick-s2"); XCTAssertTrue(planButton("plan-tick-s2").isSelected, "ticked")
        press("plan-add"); press("plan-add-task", 1.4)
        let title = app.descendants(matching: .any)["plan-title"].firstMatch; XCTAssertTrue(title.waitForExistence(timeout: 5)); title.tap(); title.typeText("Draw the cell"); look(0.6); keep("task")
        press("plan-save", 1.6); let new = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Draw the cell")).firstMatch; for _ in 0..<5 where !new.exists { app.swipeUp(velocity: .slow); look(0.4) }; keep("added"); XCTAssertTrue(new.exists, "the new task stands in the day"); for _ in 0..<4 { app.swipeDown() }; look(0.6)
        // Undo stays eight seconds. A slow Mac needs that long for a few looks, so it is pressed first and asked about before.
        press("plan-more-s4"); let delete = app.buttons["Delete"].firstMatch; XCTAssertTrue(delete.waitForExistence(timeout: 5)); delete.tap()
        let undo = planButton("plan-undo"); XCTAssertTrue(undo.waitForExistence(timeout: 5), "Undo is in reach at once"); let isGone = !planButton("plan-tick-s4").exists; undo.tap(); look(1.4); XCTAssertTrue(isGone, "the task was gone")
        for _ in 0..<3 { app.swipeDown(); look(0.3) }; seek("plan-tick-s4"); keep("undone"); XCTAssertTrue(planButton("plan-tick-s4").exists, "and back again")
        for _ in 0..<4 where !app.buttons["Week"].firstMatch.isHittable { app.swipeDown(); look(0.3) }
        app.buttons["Week"].firstMatch.tap(); look(1); keep("week")
    }

    @MainActor func test34PlannerPlans() {
        continueAfterFailure = true
        open(["-screen", "planner"]); XCTAssertTrue(planButton("plan-add").waitForExistence(timeout: 60)); look()
        press("plan-card-pl1", 1.6); XCTAssertTrue(planButton("plan-catch-up").waitForExistence(timeout: 8), "it says what was missed"); keep("plan")
        press("plan-catch-up", 1.8); XCTAssertFalse(planButton("plan-catch-up").exists, "the missed sessions have moved")
        app.navigationBars.buttons.firstMatch.tap(); look(1.2)
        press("plan-new", 1.4); press("plan-for-e3"); press("plan-next", 1.6)
        XCTAssertTrue(planButton("plan-topic-t1").waitForExistence(timeout: 8), "the topics of the exam's subject"); press("plan-next", 1.4); press("plan-next", 1.8); keep("preview")
        press("plan-keep", 2); XCTAssertTrue(planButton("plan-open-made").waitForExistence(timeout: 8), "the plan is made")
    }

    @MainActor func test35HscAndReady() {
        continueAfterFailure = true
        open(["-screen", "hsc"]); press("hsc-make", 1.4); press("hsc-pick-h1"); press("hsc-pick-h4"); keep("chapters")
        press("hsc-next", 1.4); press("hsc-save", 2); let made = app.descendants(matching: .any)["hsc-made"].firstMatch; XCTAssertTrue(made.waitForExistence(timeout: 8), "the HSC plan is ready"); keep("hsc")
        open(["-screen", "ready"]); press("ready-start-o1", 2); press("ready-r1", 1.6); XCTAssertTrue(planButton("ready-item-ri0a").waitForExistence(timeout: 8), "the first day stands open"); keep("ready")
        press("ready-pause", 1.6); for _ in 0..<8 where !planButton("ready-resume").exists { app.swipeDown(); look(0.3) }; XCTAssertTrue(planButton("ready-resume").waitForExistence(timeout: 5), "a paused plan can go on")
    }
}
