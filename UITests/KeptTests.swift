import XCTest

/// A saved book without internet, through the app's own code: a made-up server whose connection breaks, the phone's own keychain
/// and files, and the app really closed in between.
extension TourTests {
    @MainActor private func start(_ mode: String, net: String) {
        app = XCUIApplication(); app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-rehearsal", mode, "-net", net]; app.launch()
        XCTAssertTrue(app.tabBars.buttons["Learn"].waitForExistence(timeout: 60), "signed in"); look(1); app.tabBars.buttons["Learn"].tap(); look(1)
    }
    @MainActor private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-real-\(name)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func b(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    @MainActor private func thing(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    @MainActor private func page(_ id: String) {
        let book = b("book-\(id)"); XCTAssertTrue(book.waitForExistence(timeout: 30), "\(id) is on the shelf")
        for _ in 0..<4 where !book.isHittable { app.swipeUp(velocity: .slow); look(0.5) }
        book.tap(); XCTAssertTrue(b("read").waitForExistence(timeout: 10)); look(1.2)
    }
    @MainActor private func back() { app.navigationBars.buttons.firstMatch.tap(); look(1.2) }
    @MainActor private func bars() { if !b("close-book").isHittable { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); look(0.8) } }
    @MainActor private var number: String { b("page-number").value as? String ?? "" }

    @MainActor func test90SavedBookWithoutInternet() {
        // The large one, from the shop: the connection goes half way.
        start("new", net: "break"); page("big")
        XCTAssertTrue(b("keep").isHittable, "the button is in sight without scrolling"); XCTAssertTrue(b("get-book").label.contains("Download the PDF")); shot("offer")
        b("keep").tap(); XCTAssertTrue(thing("keep-trouble").waitForExistence(timeout: 60), "it says that the connection went"); look(0.8); shot("broken")
        XCTAssertTrue(b("keep").label.contains("Save the rest"), b("keep").label); b("keep").tap()
        XCTAssertTrue(thing("kept").waitForExistence(timeout: 90), "the rest came"); look(0.8); shot("saved"); back()
        // The small one, from a batch: saved from inside the reader.
        page("small"); b("read").tap(); XCTAssertTrue(b("page-number").waitForExistence(timeout: 30)); look(1); bars()
        XCTAssertTrue(b("keep-here").isHittable, "the button is in the reader"); shot("reader-offer"); b("keep-here").tap()
        XCTAssertTrue(thing("kept").waitForExistence(timeout: 30)); shot("reader-saved")
        app.terminate()

        // Closed, and no internet at all.
        start("on", net: "off"); shot("shelf-off"); page("big"); b("read").tap()
        XCTAssertTrue(b("page-number").waitForExistence(timeout: 30), "the large book opens without internet"); look(1.5); bars(); shot("open-off")
        let first = number
        app.swipeLeft(); look(1); app.swipeLeft(); look(1.2); bars(); XCTAssertNotEqual(number, first, "pages turn"); XCTAssertTrue(number.contains("3"), number)
        b("mark").tap(); look(0.8); XCTAssertEqual(b("mark").label, "Remove bookmark"); shot("marked-off"); b("close-book").tap(); look(1.4); back()
        page("small"); b("read").tap(); XCTAssertTrue(b("page-number").waitForExistence(timeout: 30), "the batch's book opens without internet"); look(1); shot("batch-off")
        app.terminate()

        // Closed again: the place and the bookmark are still there.
        start("on", net: "off"); page("big"); b("read").tap(); XCTAssertTrue(b("page-number").waitForExistence(timeout: 30)); look(1.5); bars()
        XCTAssertTrue(number.contains("3"), "at the page where it was left: \(number)"); XCTAssertEqual(b("mark").label, "Remove bookmark", "the bookmark stayed")
    }

    /// Half a book, the app closed: opened with internet, the rest comes by itself. A book that was not saved says why it does not open.
    @MainActor func test91HalfABookGoesOn() {
        start("new", net: "break"); page("big"); b("keep").tap(); XCTAssertTrue(thing("keep-trouble").waitForExistence(timeout: 60)); app.terminate()
        start("on", net: "off"); page("big"); XCTAssertTrue(b("keep").label.contains("Save the rest"), b("keep").label); shot("half-off")
        b("read").tap(); XCTAssertTrue(b("again").waitForExistence(timeout: 30), "half a book does not open"); shot("half-refused"); app.terminate()
        start("on", net: "on"); page("big"); XCTAssertTrue(thing("kept").waitForExistence(timeout: 90), "the rest came by itself"); shot("half-done")
    }

    /// "Spectrelo" and the short code over a book, slides, an exam and a lesson's video: never in the way of a finger, and not said aloud.
    /// The pictures show whether the code (8B0D8B, letters that are easily mixed up) can be read on light, sepia and dark pages.
    @MainActor func test92Watermark() {
        start("new", net: "on"); page("small"); b("read").tap(); XCTAssertTrue(b("page-number").waitForExistence(timeout: 30)); look(1.5); bars(); shot("mark-page")
        let first = number; app.swipeLeft(); look(1.2); bars(); XCTAssertNotEqual(number, first, "a swipe goes through it")
        for l in ["sepia", "dark"] { bars(); b("look").tap(); look(0.8); b("look-\(l)").tap(); look(0.8); app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap(); look(1); shot("mark-\(l)") }
        app.terminate() // test101 listens whether the mark is read aloud
        open(["-screen", "slides", "-mark", "YES"]); XCTAssertTrue(thing("slide").waitForExistence(timeout: 60)); look(15); shot("mark-slides"); app.terminate()
        open(["-screen", "lesson", "-mark", "YES"]); look(8); shot("mark-film")
    }
}
