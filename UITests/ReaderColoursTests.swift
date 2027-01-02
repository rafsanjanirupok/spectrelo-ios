import XCTest

/// Whatever the phone and the page look like, the reader's symbols and words can be told from what is behind them. Measured on the picture of the screen.
extension TourTests {
    @MainActor private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "scroll-colours-\(name)"; a.lifetime = .keepAlways; add(a) }
    @MainActor private func b(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    @MainActor private func bars() { if !b("close-book").isHittable { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); look(1) } }

    /// The strongest contrast inside a frame against its commonest colour. A symbol or a word that cannot be seen leaves next to none.
    @MainActor private func contrast(_ screen: CGImage, _ frame: CGRect) -> Double {
        let s = CGFloat(screen.width) / app.windows.firstMatch.frame.width, box = frame.applying(CGAffineTransform(scaleX: s, y: s)).integral.intersection(CGRect(x: 0, y: 0, width: screen.width, height: screen.height))
        guard let cut = screen.cropping(to: box) else { return 0 }
        let w = cut.width, h = cut.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        func part(_ v: UInt8) -> Double { let c = Double(v) / 255; return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let light = stride(from: 0, to: px.count, by: 4).map { i in 0.2126 * part(px[i]) + 0.7152 * part(px[i + 1]) + 0.0722 * part(px[i + 2]) }
        var often = [Int](repeating: 0, count: 101); for l in light { often[Int(l * 100)] += 1 }
        let ground = Double(often.firstIndex(of: often.max()!)!) / 100
        let all = light.map { (max($0, ground) + 0.05) / (min($0, ground) + 0.05) }.sorted(by: >)
        return all[min(all.count - 1, max(3, all.count / 200))] // half a percent of the frame: more than a stray point, less than a thin symbol
    }
    @MainActor private func check(_ things: [(String, XCUIElement, Double)], _ place: String) {
        guard let screen = XCUIScreen.main.screenshot().image.cgImage else { return XCTFail("no picture") }
        for (name, e, least) in things {
            guard e.exists, !e.frame.isEmpty else { XCTFail("\(place): \(name) is not there"); continue }
            let c = contrast(screen, e.frame), said = String(format: "%.1f", c)
            print("PACE colours \(place) \(name) \(said)"); XCTAssertGreaterThanOrEqual(c, least, "\(place): \(name) can be seen, \(said)")
        }
    }
    @MainActor private func symbols(_ ids: [String]) -> [(String, XCUIElement, Double)] { ids.map { ($0, b($0), 3) } }
    /// In a search the first press only ends the typing.
    @MainActor private func closeSheet() { for _ in 0..<3 where !b("look").isHittable { app.buttons.matching(NSPredicate(format: "label == 'Close'")).allElementsBoundByIndex.last { $0.isHittable && $0.identifier != "close-book" }?.tap(); look(1.2) } }
    /// A page of the web can be busy for a moment, and then the system tells the test nothing about the screen.
    @MainActor private func panel() { for _ in 0..<4 where !b("look").exists { look(1.5) }; b("look").tap(); look(0.8) }

    /// The page is changed while the book is open, as a student does it.
    @MainActor private func walk(_ name: String, _ arguments: [String], looks: [String]) {
        open(["-screen", "reader"] + arguments); XCTAssertTrue(b("page-number").waitForExistence(timeout: 60)); look(1.5)
        for l in looks {
            let place = "\(name)-\(l)"
            bars(); panel(); b("look-\(l)").tap(); look(0.8); check([("the panel", b("look-\(l)"), 3)], place)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap(); look(1); bars()
            check(symbols(["close-book", "find", "look", "mark", "list"]) + [("page number", b("page-number"), 4.5), ("title", app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Waves'")).firstMatch, 4.5)], place); shot(place)
            b("list").tap(); look(1.2); shot("\(place)-contents")
            let row = app.cells.firstMatch, parts = ["Contents", "Pages", "Bookmarks"].map { ($0, b($0), 4.5) }
            check([("a chapter", row, 4.5), ("sheet's title", app.navigationBars.staticTexts.firstMatch, 4.5)] + parts, "\(place)-contents")
            b("Pages").tap(); look(1.4); check(parts, "\(place)-pages"); if l == "light" { shot("\(place)-pages") }
            b("Bookmarks").tap(); look(1); check(parts, "\(place)-bookmarks"); if l == "light" { shot("\(place)-bookmarks") }
            closeSheet()
            if l == "light" { bars(); b("find").tap(); look(1.2); check([("search's title", app.navigationBars.staticTexts.firstMatch, 4.5)], "\(place)-search")
                let field = app.searchFields.firstMatch.exists ? app.searchFields.firstMatch : app.textFields.firstMatch
                if field.exists { if app.keyboards.count == 0 { field.tap() }; field.typeText("wave"); look(3) }
                check([("typed words", field, 4.5), ("a found page", app.cells.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Page '")).firstMatch, 4.5)], "\(place)-search"); shot("\(place)-search"); closeSheet() }
        }
        app.terminate()
    }
    @MainActor func test97ReaderColours() {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark; look(1); walk("dark-phone", [], looks: ["light", "sepia", "dark", "light"])
        XCUIDevice.shared.appearance = .light; look(1); walk("light-phone", [], looks: ["dark", "light", "sepia"])
        walk("night-theme", ["-theme", "night"], looks: ["light"])
        XCUIDevice.shared.appearance = .dark; look(1); walk("light-theme", ["-theme", "light"], looks: ["light", "dark"]); XCUIDevice.shared.appearance = .light
    }
    /// A theme with one look stays itself on a phone of the other kind: on the day, in a sheet and in an exam.
    @MainActor func test102OneLookThemes() {
        continueAfterFailure = true
        for (phone, theme) in [(XCUIDevice.Appearance.dark, "light"), (.dark, "desert"), (.light, "night"), (.light, "vice"), (.light, "dark")] {
            XCUIDevice.shared.appearance = phone; look(0.6)
            open(["-theme", theme]); let title = app.descendants(matching: .any)["page-title"].firstMatch; XCTAssertTrue(title.waitForExistence(timeout: 60)); look(2)
            check([("the title", title, 4.5)], "\(theme)-today"); shot("\(theme)-today")
            app.buttons["you"].firstMatch.tap(); look(1.4); check([("sheet's title", app.navigationBars.staticTexts.firstMatch, 4.5), ("a row", app.cells.element(boundBy: 1), 4.5)], "\(theme)-settings"); shot("\(theme)-settings"); app.terminate()
        }
        XCUIDevice.shared.appearance = .light
    }
    @MainActor func test98OtherReadersColours() {
        continueAfterFailure = true
        for (phone, look_) in [(XCUIDevice.Appearance.dark, "Light"), (.light, "Dark")] {
            XCUIDevice.shared.appearance = phone; look(1); let name = phone == .dark ? "dark-phone" : "light-phone"
            open(["-screen", "slides"]); XCTAssertTrue(b("slide-number").waitForExistence(timeout: 60)); look(2)
            panel(); app.segmentedControls.buttons[look_].firstMatch.tap(); look(0.6); app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.7)).tap(); look(1)
            check(symbols(["close-book", "look", "full", "list", "slide-number"]), "\(name)-slides-\(look_)"); shot("\(name)-slides-\(look_)")
            b("list").tap(); look(1.2); check([("a chapter", app.cells.firstMatch, 4.5)], "\(name)-slides-\(look_)-contents"); shot("\(name)-slides-\(look_)-contents"); app.terminate()

            open(["-screen", "files"]); XCTAssertTrue(b("free-books").waitForExistence(timeout: 60)); b("free-books").tap(); look(1.4); b("free-read-free1").tap(); XCTAssertTrue(b("page-next").waitForExistence(timeout: 30)); look(2)
            panel(); shot("\(name)-words-panel"); let l = b("look-\(look_.lowercased())"); if l.exists { l.tap() } else { XCTFail("the word book's page colours") }; look(0.6); app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.85)).tap(); look(1)
            check(symbols(["close-book", "find", "look", "mark", "list", "page-next"]), "\(name)-words-\(look_)"); shot("\(name)-words-\(look_)")
            b("list").tap(); look(1.2); check([("a chapter", b("chapter-2"), 4.5)], "\(name)-words-\(look_)-contents"); shot("\(name)-words-\(look_)-contents"); app.terminate()

            open(["-screen", "lesson"]); look(8); check([("back", app.navigationBars.buttons.firstMatch, 3)], "\(name)-lesson"); shot("\(name)-lesson"); app.terminate()
        }
        XCUIDevice.shared.appearance = .light
    }
}
