import XCTest

/// iPad: the tabs are a floating menu in the bottom trailing corner
/// (`IPadTabMenu`), one row, with no system tab bar and no sidebar, in both
/// orientations; the end of a page scrolls clear of it with room to spare.
/// TESTING_GUIDE IOS-54.
final class IPadTabMenuUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let tolerance: CGFloat = 1

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"]
        app.launch()
        XCTAssertTrue(menu.waitForExistence(slow: 15), "No iPad tab menu:\n\(app.debugDescription)")
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private var menu: XCUIElement { app.descendants(matching: .any)["ipadMenu.tabs"] }

    private func tabButton(_ value: String) -> XCUIElement {
        app.buttons["ipadMenu.tab.\(value)"]
    }

    /// In the bottom trailing corner, `IPadTabMenuMetrics.edge` (20 pt)
    /// from the edges, with Search beside the tabs; no system tab bar.
    private func checkCorner(file: StaticString = #filePath, line: UInt = #line) {
        let window: CGRect = app.windows.firstMatch.frame
        let tabs: CGRect = menu.frame
        let search: CGRect = tabButton("search").frame
        XCTAssertEqual(window.maxX - search.maxX, 20, accuracy: Self.tolerance,
                       "Search is \(window.maxX - search.maxX) pt from the trailing edge", file: file, line: line)
        XCTAssertGreaterThan(tabs.minX, window.midX - tabs.width, "The menu isn't trailing: \(tabs)",
                             file: file, line: line)
        XCTAssertGreaterThan(tabs.width, tabs.height, "The tabs aren't in a row: \(tabs.size)", file: file, line: line)
        XCTAssertGreaterThan(search.minX, tabs.maxX - Self.tolerance, "Search isn't after the tabs", file: file, line: line)
        XCTAssertEqual(search.midY, tabs.midY, accuracy: Self.tolerance, "Search and the tabs aren't on one line",
                       file: file, line: line)
        // The tabs' element is the union of the buttons, without the
        // group's 4 pt rim: Search is a button plus both rims.
        let tab: CGRect = tabButton("home").frame
        XCTAssertEqual(search.height, tab.height + 8, accuracy: Self.tolerance,
                       "Search (\(search.height) pt) isn't as tall as the tab group (\(tab.height) + 8 pt)",
                       file: file, line: line)
        XCTAssertGreaterThan(search.maxY, window.maxY - 60, "The menu isn't at the bottom: \(search)", file: file, line: line)
        let bars = app.tabBars.allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertTrue(bars.isEmpty, "A system tab bar shows beside the menu", file: file, line: line)
        let sidebar = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar'")).firstMatch
        XCTAssertFalse(sidebar.exists, "A sidebar button shows", file: file, line: line)
    }

    func testMenuSitsInTheCornerInBothOrientations() {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            checkCorner()
        }
    }

    /// Every tab opens from the menu, and a pushed page (a server's
    /// library) keeps the menu and gets no system tab bar.
    func testTabsOpenAndPushedPagesKeepTheMenu() {
        tabButton("library").tap()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "Library didn't open")
        server.tap()
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(slow: 10), "The server's library didn't open")
        checkCorner()
        tabButton("collection").tap()
        XCTAssertTrue(app.descendants(matching: .any)["collection.sections"].waitForExistence(slow: 5),
                      "Collection didn't open")
        tabButton("settings").tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].waitForExistence(slow: 10),
                      "Settings didn't open")
        tabButton("search").tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(slow: 5), "Search didn't open")
        // With the keyboard up the menu stays at the bottom, under it,
        // instead of riding up over the results.
        field.tap()
        if app.keyboards.firstMatch.waitForExistence(slow: 5) {
            let window: CGRect = app.windows.firstMatch.frame
            let search: CGRect = tabButton("search").frame
            XCTAssertGreaterThan(search.maxY, window.maxY - 60, "The menu rode up with the keyboard: \(search)")
            app.typeText("\n")
            // The menu sits under the keyboard, so Home can only be tapped
            // once the keyboard has gone.
            let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.keyboards.firstMatch)
            if XCTWaiter.wait(for: [gone], timeout: 5 * ciSlow) != .completed {
                app.keyboards.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'hide'")).firstMatch.tap()
            }
        }
        let hittable = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: tabButton("home"))
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5 * ciSlow), .completed, "Home isn't tappable")
        tabButton("home").tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(slow: 10), "Home didn't open")
    }

    /// The selected tab tapped again does what the iPhone's tab bar does
    /// (John 2026-12-04): a pushed page pops back to the tab's first
    /// screen, and on the first screen the page scrolls back to the top.
    /// Both orientations.
    func testSelectedTabTappedAgainGoesBackThenToTheTop() {
        let posters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        var scrolled = 0
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            // A tap during the rotation is lost.
            sleep(2)
            let named = orientation == .portrait ? "portrait" : "landscape"

            // Library: a server's library pops back to the server list.
            tabButton("library").tap()
            let server = app.buttons["library.server.Demo Kavita"]
            XCTAssertTrue(server.waitForExistence(timeout: 10), "Library didn't open (\(named))")
            server.tap()
            let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category.'")).firstMatch
            XCTAssertTrue(chip.waitForExistence(timeout: 10), "The server's library didn't open (\(named))")
            tabButton("library").tap()
            XCTAssertTrue(chip.waitForNonExistence(timeout: 5), "Library stayed on the server's library (\(named))")
            XCTAssertTrue(server.waitForExistence(timeout: 5), "Library isn't on its first screen (\(named))")

            // Home: a series page pops back to Home.
            tabButton("home").tap()
            XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 10), "Home didn't open (\(named))")
            posters.firstMatch.tap()
            let title = app.buttons["series.title"]
            XCTAssertTrue(title.waitForExistence(timeout: 10), "No series page (\(named))")
            tabButton("home").tap()
            XCTAssertTrue(title.waitForNonExistence(timeout: 5), "Home stayed on the series page (\(named))")

            // Home on its first screen: scrolled down, it scrolls back up.
            // The demo Home fits an iPad Pro 13" in portrait, so this runs
            // where the page scrolls; it must in at least one orientation.
            let first = posters.firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 10))
            let top: CGFloat = first.frame.minY
            for _ in 0..<6 { app.swipeUp() }
            sleep(1)
            // Any scroll counts: the iPad mini's demo Home is 83 pt taller than
            // the screen in portrait, and a scroll left there would carry into
            // landscape's top. (An app-wide swipeDown to reset it drags the app
            // into a window on the iPad mini in landscape.)
            if !first.exists || first.frame.minY < top - 20 {
                scrolled += 1
                tabButton("home").tap()
                let back = expectation(for: NSPredicate { _, _ in first.exists && abs(first.frame.minY - top) < 2 },
                                       evaluatedWith: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [back], timeout: 5), .completed,
                               "Home didn't scroll back to the top (\(named)): \(first.exists ? first.frame.minY : -1) vs \(top)")
            }
        }
        XCTAssertGreaterThan(scrolled, 0, "Home scrolled in neither orientation, so the scroll back up went untested")
    }

    /// Scrolled to the end, a page's last content (Home's posters with their
    /// titles and server names, Settings' last rows) sits clear of the
    /// menu with air between (John 2026-12-03: `IPadTabMenuMetrics.air`,
    /// 24 pt; 20 here for rounding).
    func testPageEndScrollsClearOfTheMenu() {
        let home = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        XCTAssertTrue(home.firstMatch.waitForExistence(slow: 10))
        checkEndIsClear("Home")
        tabButton("settings").tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].waitForExistence(slow: 10),
                      "Settings didn't open")
        checkEndIsClear("Settings")
    }

    /// Swipes to the end of the page and fails for any text or button under
    /// the menu or within 20 pt above it.
    private func checkEndIsClear(_ page: String, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<12 { app.swipeUp() }
        sleep(1)
        let tabs: CGRect = menu.frame.union(tabButton("search").frame)
        let room = CGRect(x: tabs.minX, y: tabs.minY - 20, width: tabs.width, height: tabs.height + 20)
        let content = app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex
        // The menu's own buttons and their names don't count.
        let menuNames: Set<String> = ["Home", "Library", "Collection", "Settings", "Search"]
        let covered = content.filter { element in
            let frame: CGRect = element.frame
            guard frame.height > 1, frame.intersects(room), !element.identifier.hasPrefix("ipadMenu.") else {
                return false
            }
            return !(tabs.contains(frame) && menuNames.contains(element.label))
        }
        let names = covered.map { "\($0.identifier.isEmpty ? $0.label : $0.identifier) \($0.frame)" }
        XCTAssertTrue(covered.isEmpty, "At the end of \(page) these sit under or within 20 pt of the menu "
                      + "\(tabs): \(names)", file: file, line: line)
    }
}
