import XCTest

/// iPhone and iPad smoke checks (docs/IOS.md §7): the app launches, every
/// tab opens, and the demo reader answers taps.
final class SmokeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A tab's button: in the bottom tab bar (iPhone, compact iPad) or in
    /// the iPad top tab bar / sidebar.
    private func tabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// The window is wide enough for the iPad top tab bar with all six
    /// tabs (`IOSTabMetrics.topBarMinWidth`).
    /// A window wide enough for the iPad top tab bar and sidebar.
    private static func isWideIPad(_ app: XCUIApplication) -> Bool {
        let width: CGFloat = app.windows.firstMatch.frame.width
        return UIDevice.current.userInterfaceIdiom == .pad && width >= 1000
    }

    func testLaunchOpensEveryTab() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        let home = tabButton("Home", in: app)
        XCTAssertTrue(home.waitForExistence(timeout: 15), "No Home tab:\n\(app.debugDescription)")
        // Five tabs, all visible on every device (iOS 27 hid Settings
        // behind the iPad top bar's overflow arrow when Bookmarks was a
        // sixth): Bookmarks is a Collection section.
        // Search goes last: on iPhone the bar collapses while it's open.
        let titles = ["Library", "Collection", "Settings", "Home", "Search"]
        for title in titles {
            let tab = tabButton(title, in: app)
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "No \(title) tab:\n\(app.debugDescription)")
            tab.tap()
            XCTAssertEqual(app.state, .runningForeground, "App left the foreground after \(title)")
        }
    }

    /// Bookmarks is a section of Collection on every device, never a tab,
    /// and switching sections there works.
    func testBookmarksReachableOnEveryDevice() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingTab", "favorites"]
        app.launch()
        XCTAssertTrue(tabButton("Home", in: app).waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.buttons["Bookmarks"].exists, "Bookmarks is back in the tab bar")
        XCTAssertTrue(app.staticTexts["No favorites yet"].waitForExistence(timeout: 10),
                      "Collection didn't open on Favorites:\n\(app.debugDescription)")
        // Section tabs where they fit, a segmented control on narrow iPhones.
        let pill = app.buttons["collection.section.bookmarks"]
        let button = pill.waitForExistence(timeout: 10) ? pill : app.segmentedControls.buttons["Bookmarks"]
        XCTAssertTrue(button.exists, "No Bookmarks section in Collection:\n\(app.debugDescription)")
        button.tap()
        XCTAssertTrue(app.staticTexts["No bookmarks yet"].waitForExistence(timeout: 5), "Bookmarks didn't open")
        XCTAssertTrue(button.isSelected, "the Bookmarks section isn't marked open")
    }

    /// iPad: the sidebar lists the servers and opens a server's library.
    func testSidebarListsServers() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "The sidebar is iPad only")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        XCTAssertTrue(tabButton("Home", in: app).waitForExistence(timeout: 15))
        try XCTSkipUnless(Self.isWideIPad(app), "Narrow iPad windows use the bottom tab bar, without the sidebar")
        // The servers aren't in the tab bar, only in the sidebar.
        XCTAssertFalse(app.buttons["Demo Kavita"].exists)
        let toggle = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar'")).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "No sidebar button:\n\(app.debugDescription)")
        toggle.tap()
        let server = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Demo Kavita'")).firstMatch
        XCTAssertTrue(server.waitForExistence(timeout: 5), "No server in the sidebar:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.navigationBars["Demo Kavita"].waitForExistence(timeout: 10)
                      || app.staticTexts["Demo Kavita"].waitForExistence(timeout: 2),
                      "Server library didn't open")
    }

    func testDemoReaderTapZones() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"]
        app.launch()
        let reader = app.descendants(matching: .any)["reader.paged"]
        XCTAssertTrue(reader.waitForExistence(timeout: 15), "Reader did not appear:\n\(app.debugDescription)")
        let chrome = app.descendants(matching: .any)["reader.chrome"]
        XCTAssertTrue(chrome.waitForExistence(timeout: 5), "Chrome hidden at open")

        // Centre tap hides the chrome, a second one brings it back.
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(chrome.waitForNonExistence(timeout: 3), "Centre tap didn't hide the chrome")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(chrome.waitForExistence(timeout: 3), "Centre tap didn't show the chrome")

        // The demo is right-to-left: the left third goes forward.
        XCTAssertTrue(app.descendants(matching: .any)["reader.page.0"].waitForExistence(timeout: 10))
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["reader.page.1"].waitForExistence(timeout: 5)
                      || app.descendants(matching: .any)["reader.page.1.right"].exists
                      || app.descendants(matching: .any)["reader.page.1.left"].exists,
                      "Left tap didn't turn forward:\n\(app.debugDescription)")
    }
}
