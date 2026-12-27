import XCTest

/// iPhone and iPad at the largest accessibility text size: the readers'
/// options stay inside the screen (one long row name used to widen the whole
/// sheet past both edges), a series' chapter buttons stay apart, and the PIN
/// keys and Home's At a Glance line stay on the screen.
final class LargestTextUITests: XCTestCase {
    /// Opens the demo reader at the largest size and taps a button on its bars.
    private func openReader(_ args: [String], button: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-UIPreferredContentSizeCategoryName",
                               "UICTContentSizeCategoryAccessibilityXXXL"] + args
        app.launch()
        // The options button moves to the page's bar once the book is in.
        if args.contains("-readerBook") {
            XCTAssertTrue(app.descendants(matching: .any)["book.page"].firstMatch.waitForExistence(timeout: 45), "The book didn't load")
        }
        let target = app.descendants(matching: .any)[button].firstMatch
        if !target.waitForExistence(timeout: 15) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        }
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        target.tap()
        return app
    }

    @discardableResult
    private func assertOptionsStayOnScreen(_ args: [String], rows: [String]) -> XCUIApplication {
        let app = openReader(args, button: "reader.chrome.options")
        let window = app.windows.firstMatch
        for id in rows {
            let row = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), id)
            XCTAssertGreaterThanOrEqual(row.frame.minX, window.frame.minX, "\(id) starts off screen")
            XCTAssertLessThanOrEqual(row.frame.maxX, window.frame.maxX, "\(id) ends off screen")
        }
        return app
    }

    /// The Chapters line's two icons grew into each other.
    func testChapterButtonsStayApart() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let layout = app.buttons["series.chapterLayout"].firstMatch
        let sort = app.buttons["series.sort"].firstMatch
        for _ in 0..<6 where !layout.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(layout.exists && sort.exists)
        XCTAssertLessThanOrEqual(layout.frame.maxX, sort.frame.minX, "the icons overlap")
        XCTAssertLessThanOrEqual(sort.frame.maxX, app.windows.firstMatch.frame.maxX)
    }

    /// The words above the keys pushed the last row off the bottom.
    func testPINKeysStayOnScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-sharedDevice", "-uiTestingSeed", "pins",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let me = app.descendants(matching: .any)["profilePicker.Me"].firstMatch
        XCTAssertTrue(me.waitForExistence(timeout: 15))
        me.tap()
        let key = app.descendants(matching: .any)["pin.delete"].firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(key.frame.maxY, app.windows.firstMatch.frame.maxY - 8)
    }

    /// Home's At a Glance line ran off the right edge from xxLarge up.
    func testAtAGlanceStaysOnScreen() {
        for size in ["UICTContentSizeCategoryXXL", "UICTContentSizeCategoryAccessibilityXXXL"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoUpdates", "-demoHistory", "-demoGoals",
                                   "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            for id in ["home.updates", "home.glance"] {
                let chip = app.descendants(matching: .any)[id].firstMatch
                XCTAssertTrue(chip.waitForExistence(timeout: 20), "\(id) at \(size)")
                XCTAssertLessThanOrEqual(chip.frame.maxX, app.windows.firstMatch.frame.maxX, "\(id) at \(size)")
            }
            app.terminate()
        }
    }

    func testServersShots() {
        for (seed, size) in [("onlyMe", "UICTContentSizeCategoryAccessibilityXXXL"), ("servers", "UICTContentSizeCategoryAccessibilityXXXL"),
                             ("onlyMe", "UICTContentSizeCategoryAccessibilityM"), ("onlyMe", "UICTContentSizeCategoryL")] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-uiTestingSeed", seed, "-uiTestingTab", "settings", "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            let row = app.descendants(matching: .any)["settings.servers"].firstMatch
            for _ in 0..<8 where !(row.waitForExistence(timeout: 3) && row.isHittable) { app.swipeUp() }
            row.tap()
            sleep(8)
            for n in 0..<3 {
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "servers-\(seed)-\(size.suffix(6))-\(n)"
                shot.lifetime = .keepAlways
                add(shot)
                app.swipeUp()
                sleep(1)
            }
            app.terminate()
        }
    }

    func testMangaOptions() {
        assertOptionsStayOnScreen([], rows: ["reader.menu.title", "reader.menu.mode"])
    }

    func testBookOptions() {
        let app = assertOptionsStayOnScreen(["-readerBook"], rows: ["book.menu.size.smaller", "book.menu.font"])
        // The book's title used to hold most of the sheet, where it can't scroll.
        let font = app.descendants(matching: .any)["book.menu.font"].firstMatch
        // On the options: on iPad they're a popover in a corner.
        let menu = app.descendants(matching: .any)["book.menu"].firstMatch
        for _ in 0..<4 where !font.isHittable {
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
        XCTAssertTrue(font.isHittable, "The options don't scroll")
    }

    /// The panel's title and buttons stack; they must not stretch it over
    /// the whole page.
    func testBookChaptersPanelLeavesThePageInView() {
        let app = openReader(["-readerBook"], button: "book.bar.chapters")
        let panel = app.descendants(matching: .any)["book.chaptersPanel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        XCTAssertLessThan(panel.frame.height, app.windows.firstMatch.frame.height * 0.8)
    }
}
