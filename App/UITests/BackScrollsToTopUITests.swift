import XCTest

/// Apple TV has no "tap the status bar to scroll to the top". On Home,
/// Library, Collection, series pages and Search results, Back (Menu) on a scrolled-down page first
/// scrolls it all the way up and puts focus on the top left item; at the
/// top, Back goes on to the tab bar or the page before, as it always did
/// (`backScrollsToTop()`, John 2026-12-02).
final class BackScrollsToTopUITests: XCTestCase {
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func focused(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func focusedTab(_ app: XCUIApplication) -> XCUIElement {
        app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func press(_ button: XCUIRemote.Button, times: Int) {
        for _ in 0..<times {
            remote.press(button)
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// Waits for the scroll and focus to settle after Back.
    private func settle() { Thread.sleep(forTimeInterval: 1.5) }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Scrolls down with `presses` Down presses and checks `marker` (an
    /// element at the top of the page) moved up off its place.
    private func scrollDown(_ app: XCUIApplication, presses: Int, marker: XCUIElement,
                            file: StaticString = #filePath, line: UInt = #line) -> CGRect {
        XCTAssertTrue(marker.waitForExistence(timeout: 15), "\(marker) doesn't exist", file: file, line: line)
        let top = marker.frame
        press(.down, times: presses)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(marker.frame.minY, top.minY - 60,
                          "the page didn't scroll down: \(marker.frame) vs \(top). Focus: \(focusedDescription())",
                          file: file, line: line)
        XCTAssertFalse(focusedTab(app).exists, "focus went to the tab bar", file: file, line: line)
        attachScreenshot(app, name: "scrolled down")
        return top
    }

    /// Back once: the page is back at the top (`marker` where it started)
    /// and focus is still in the page, not on the tab bar.
    private func backScrollsUp(_ app: XCUIApplication, marker: XCUIElement, top: CGRect,
                               file: StaticString = #filePath, line: UInt = #line) {
        remote.press(.menu)
        settle()
        // A slow machine can still be scrolling here: wait until the page
        // stands still, then check where it stopped.
        var last = marker.frame
        for _ in 0..<8 {
            Thread.sleep(forTimeInterval: 0.7)
            let now = marker.frame
            if now == last { break }
            last = now
        }
        // Centres: a focused chip or button is drawn a little bigger. The
        // page can sit a few points lower than where it started, when focus
        // there had already nudged it up; never higher.
        XCTAssertGreaterThanOrEqual(marker.frame.midY, top.midY - 2,
                                    "Back didn't scroll to the top: \(marker.frame) vs \(top)", file: file, line: line)
        XCTAssertLessThanOrEqual(marker.frame.midY, top.midY + 12,
                                 "the page moved down past its top: \(marker.frame) vs \(top)", file: file, line: line)
        XCTAssertFalse(focusedTab(app).exists, "Back went to the tab bar before scrolling up", file: file, line: line)
        XCTAssertTrue(focused(app).exists, "nothing has focus after Back", file: file, line: line)
        attachScreenshot(app, name: "after Back: at the top")
    }

    /// The top left poster on screen (topmost row, then leftmost).
    private func topLeftPoster(_ app: XCUIApplication) -> CGRect? {
        let screen = app.windows.firstMatch.frame
        return app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .map(\.frame)
            .filter { !$0.isEmpty && screen.intersects($0) && $0.minY >= 0 }
            .min { ($0.minY.rounded(), $0.minX) < ($1.minY.rounded(), $1.minX) }
    }

    /// Home's first row title.
    private func topShelfTitle(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15), file: file, line: line)
        let titles = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'shelf.'")).allElementsBoundByIndex
        let first = titles.min { $0.frame.minY < $1.frame.minY }
        return app.staticTexts[first?.identifier ?? "shelf.recentlyUpdated"]
    }

    /// From the tab bar, Down onto Home's first row; returns the focused
    /// poster's frame.
    private func focusFirstRow(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> CGRect {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
        for _ in 0..<3 where !poster.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.8)
        }
        XCTAssertTrue(poster.exists, "no poster in the first row took focus: \(focusedDescription())", file: file, line: line)
        return poster.frame
    }

    // MARK: Tests

    /// Home: Back from a lower row scrolls up onto the first row's first
    /// poster; Back again goes to the tab bar.
    func testHomeBackScrollsToTopThenTabBar() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        let firstShelf = topShelfTitle(app)
        // Home opens with focus on the tab bar; Down reaches the first row.
        let firstPoster = focusFirstRow(app)
        let top = scrollDown(app, presses: 4, marker: firstShelf)

        backScrollsUp(app, marker: firstShelf, top: top)
        let now = focused(app)
        XCTAssertTrue(now.identifier.hasPrefix("poster."), "focus isn't on a poster: \(focusedDescription())")
        if let expected = topLeftPoster(app) {
            XCTAssertEqual(now.frame.midX, expected.midX, accuracy: 30,
                           "focus isn't on the top left poster: \(now.frame) vs \(expected)")
            XCTAssertEqual(now.frame.midY, expected.midY, accuracy: 30,
                           "focus isn't on the top row: \(now.frame) vs \(expected)")
        }
        // Down from the tab bar lands under the Home tab, not always on the
        // first poster: only the row has to match.
        XCTAssertEqual(now.frame.midY, firstPoster.midY, accuracy: 30, "not the first row")

        // At the top, Back goes on to the tab bar, as before.
        remote.press(.menu)
        settle()
        XCTAssertTrue(focusedTab(app).exists, "Back at the top didn't reach the tab bar: \(focusedDescription())")
        XCTAssertEqual(focusedTab(app).label, "Home")
    }

    /// Library (a server's page, pushed from the server list): Back from
    /// deep in the grid scrolls up onto the open library's chip (the first,
    /// All Series, here); Back again
    /// goes back to the server list.
    func testLibraryBackScrollsToTopThenLeavesThePage() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 15))
        remote.press(.up)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(focus(app.tabBars.buttons["Library"], .right))
        selectServer("Demo Kavita")
        let firstChip = app.buttons["category.all"]
        XCTAssertTrue(firstChip.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 10))
        let top = scrollDown(app, presses: 8, marker: firstChip)

        backScrollsUp(app, marker: firstChip, top: top)
        XCTAssertTrue(isFocused(firstChip), "focus isn't on the first library: \(focusedDescription())")

        // At the top, Back leaves the page.
        remote.press(.menu)
        settle()
        XCTAssertTrue(app.buttons["library.server.Demo Kavita"].waitForExistence(timeout: 5), "Back at the top didn't go back to the server list")
        XCTAssertFalse(firstChip.exists)
    }

    /// Collection: Back from lower in a section scrolls up onto the open
    /// section's tab; Back again goes to the tab bar.
    func testCollectionBackScrollsToTopThenTabBar() {
        // History is taller than the screen; Stats fits it on Apple TV.
        let app = XCUIApplication.launched(tab: "history", extra: ["-demoServers", "-demoHistory"])
        let tabs = app.element("collection.sections")
        XCTAssertTrue(tabs.waitForExistence(timeout: 15))
        XCTAssertTrue(focus(app.buttons["collection.section.history"], .down))
        let top = scrollDown(app, presses: 6, marker: tabs)

        backScrollsUp(app, marker: tabs, top: top)
        // The open section's tab (SectionRowBackUITests).
        XCTAssertTrue(app.buttons["collection.section.history"].hasFocus,
                      "focus isn't on the History tab: \(focusedDescription())")

        remote.press(.menu)
        settle()
        XCTAssertTrue(focusedTab(app).exists, "Back at the top didn't reach the tab bar: \(focusedDescription())")
    }

    /// Back from the first row, with Home at the top, still goes straight to
    /// the tab bar: no extra press.
    func testBackAtTheTopGoesStraightToTheTabBar() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        _ = topShelfTitle(app)
        _ = focusFirstRow(app)
        remote.press(.menu)
        settle()
        XCTAssertTrue(focusedTab(app).exists, "Back at the top didn't reach the tab bar: \(focusedDescription())")
    }

    /// Series page: Back from down in the chapters puts focus on Continue
    /// (its own rule since 2026-12-08, `SeriesFocusUITests`); Back again
    /// leaves the series.
    func testSeriesPageBackScrollsToTopThenLeaves() {
        let app = XCUIApplication.launched(extra: ["-demoServers"])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .firstMatch.waitForExistence(timeout: 15), "No posters on Home")
        openFocusedPoster(app)
        let title = app.buttons["series.title"]
        XCTAssertTrue(app.buttons["series.continue"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        _ = scrollDown(app, presses: 5, marker: title)

        remote.press(.menu)
        settle()
        XCTAssertTrue(app.buttons["series.continue"].hasFocus,
                      "Back didn't put focus on Continue: \(focusedDescription())")
        XCTAssertTrue(title.exists, "Back left the series page")

        remote.press(.menu)
        settle()
        XCTAssertFalse(title.exists, "Back on Continue didn't leave the series page")
    }

    /// Search: Back from lower results scrolls them up onto the first
    /// result; Back again goes on as before (to the search field).
    func testSearchResultsBackScrollsToTop() {
        let app = XCUIApplication.launched(tab: "search", extra: ["-demoServers"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        remote.press(.down)
        Thread.sleep(forTimeInterval: 0.5)
        field.typeText("Chronicles")
        submitSearch(app)
        let firstShelf = app.staticTexts["shelf.search.Demo Kavita"]
        XCTAssertTrue(firstShelf.waitForExistence(timeout: 15))
        // Down from the keyboard into the results.
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
        for _ in 0..<8 where !poster.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(poster.exists, "no result took focus: \(focusedDescription())")
        let firstResult = poster.frame
        let top = scrollDown(app, presses: 2, marker: firstShelf)

        backScrollsUp(app, marker: firstShelf, top: top)
        let now = focused(app)
        XCTAssertTrue(now.identifier.hasPrefix("poster."), "focus isn't on a result: \(focusedDescription())")
        XCTAssertEqual(now.frame.midY, firstResult.midY, accuracy: 30, "not the first row of results")
        if let expected = topLeftPoster(app) {
            XCTAssertEqual(now.frame.midX, expected.midX, accuracy: 30,
                           "focus isn't on the first result: \(now.frame) vs \(expected)")
        }
    }
}
