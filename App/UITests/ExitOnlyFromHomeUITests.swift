import XCTest

/// Menu (Back) leaves the app only from Home in the tab bar (John,
/// 2026-12-09). From any other tab in the bar it selects Home and keeps focus
/// there; the next Menu leaves (`ExitOnlyFromHome`, docs/CONTROLS.md).
final class ExitOnlyFromHomeUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(tab: String = "home") {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", tab]
        app.launch()
    }

    private var focusedTab: XCUIElement {
        app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func tabButton(_ name: String) -> XCUIElement { app.tabBars.buttons[name] }

    /// Presses Up until a tab has focus.
    private func focusTabBar(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(tabButton("Home").waitForExistence(timeout: 15), "no tab bar", file: file, line: line)
        for _ in 0..<14 where !focusedTab.exists {
            remote.press(.up)
            usleep(400_000)
        }
        XCTAssertTrue(focusedTab.exists, "the tab bar never took focus. Focus: \(focusedDescription())",
                      file: file, line: line)
    }

    /// Moves sideways in the tab bar until `name` has focus (which selects it).
    private func focusTab(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let tab = tabButton(name)
        for direction in [XCUIRemote.Button.right, .left] {
            for _ in 0..<6 where !tab.hasFocus {
                remote.press(direction)
                usleep(400_000)
            }
        }
        XCTAssertTrue(tab.hasFocus, "couldn't focus the \(name) tab. Focus: \(focusedDescription())",
                      file: file, line: line)
    }

    /// Menu lands on Home in the tab bar and the app stays open.
    private func assertMenuGoesHome(from name: String, file: StaticString = #filePath, line: UInt = #line) {
        remote.press(.menu)
        let home = tabButton("Home")
        let focusedHome = NSPredicate(format: "hasFocus == true")
        let landed = XCTWaiter().wait(for: [expectation(for: focusedHome, evaluatedWith: home)], timeout: 5)
        XCTAssertEqual(app.state, .runningForeground, "Menu on \(name) left the app", file: file, line: line)
        XCTAssertEqual(landed, .completed, "Menu on \(name) didn't put focus on Home. Focus: \(focusedDescription())",
                       file: file, line: line)
        // XCUITest doesn't report `isSelected` for tvOS tab bar buttons
        // (always false), so check Home's own content is showing instead.
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15),
                      "Menu on \(name) didn't show Home", file: file, line: line)
    }

    private func assertMenuLeavesTheApp(file: StaticString = #filePath, line: UInt = #line) {
        remote.press(.menu)
        let left = NSPredicate { [app] _, _ in app?.state != .runningForeground }
        let waited = XCTWaiter().wait(for: [expectation(for: left, evaluatedWith: nil)], timeout: 10)
        XCTAssertEqual(waited, .completed, "Menu on Home didn't leave the app", file: file, line: line)
    }

    /// Each of the other four tabs: Menu goes to Home. Then Menu on Home
    /// leaves the app.
    func testMenuOnAnyOtherTabGoesHomeAndOnlyHomeLeaves() {
        launch()
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15), "Home didn't load")
        focusTabBar()
        for name in ["Library", "Collection", "Search", "Settings"] {
            focusTab(name)
            Thread.sleep(forTimeInterval: 0.8)
            assertMenuGoesHome(from: name)
        }
        assertMenuLeavesTheApp()
    }

    /// A tab with a page pushed (Settings > Customize Home): Menu with focus
    /// in the tab bar goes back a page, and only from the tab's top to Home.
    func testMenuOnTabWithPushedPageGoesBackAPage() {
        launch(tab: "settings")
        select(app.element("settings.customizeHome"))
        XCTAssertTrue(app.element("homeLayout.reset").waitForExistence(timeout: 10), "Customize Home didn't open")
        focusTabBar()
        XCTAssertTrue(tabButton("Settings").hasFocus, "focus went to another tab: \(focusedDescription())")
        remote.press(.menu)
        XCTAssertTrue(app.element("settings.customizeHome").waitForExistence(timeout: 10), "Menu didn't go back to Settings")
        XCTAssertFalse(app.element("homeLayout.reset").exists, "Customize Home is still open")
        focusTabBar()
        assertMenuGoesHome(from: "Settings")
    }

    /// The same from a series page, in Home too: Menu on the tab goes back
    /// to the posters, and the app stays open (John, 2026-12-22).
    func testMenuOnTabFromSeriesGoesBackToThePosters() {
        for tab in ["home", "library"] {
            launch(tab: tab)
            if tab == "library" {
                select(app.buttons["library.server.Demo Kavita"])
                XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
                    .waitForExistence(timeout: 15), "no posters in the Library")
            }
            openFocusedPoster(app, maxPresses: 10)
            XCTAssertTrue(app.element("series.continue").waitForExistence(timeout: 10))
            focusTabBar()
            remote.press(.menu)
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.element("series.title"))
            XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 8), .completed, "Menu on the tab didn't leave the series page")
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
                .waitForExistence(timeout: 4), "no posters (\(tab))")
            XCTAssertTrue(tabButton(tab.capitalized).hasFocus, "focus left the tab (\(tab)): \(focusedDescription())")
            // And a series opens again from there.
            openFocusedPoster(app, maxPresses: 10)
            app.terminate()
        }
    }
}
