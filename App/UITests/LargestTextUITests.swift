import XCTest

/// Apple TV at the largest text size (tvOS 27 has Larger Text): the first
/// page can be left, and pages laid out around section tabs stay on screen.
final class LargestTextUITests: XCTestCase {
    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-UIPreferredContentSizeCategoryName",
                               "UICTContentSizeCategoryAccessibilityXXXL"] + args
        app.launch()
        return app
    }

    private func assertOnScreen(_ element: XCUIElement, _ app: XCUIApplication,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), file: file, line: line)
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(element.frame.minX, screen.minX, "\(element) starts off screen", file: file, line: line)
        XCTAssertLessThanOrEqual(element.frame.maxX, screen.maxX, "\(element) ends off screen", file: file, line: line)
    }

    /// The explanation filled the screen, and nothing below it took focus.
    func testWelcomeReachesEveryChoice() {
        let app = launch(["-welcome"])
        XCTAssertTrue(app.element("welcome.explanation").waitForExistence(timeout: 15))
        focus(app.element("welcome.start"))
        // The last rows aren't made until the list scrolls near them.
        let addServer = app.element("welcome.addServer")
        for _ in 0..<12 where !(addServer.exists && isFocused(addServer)) {
            XCUIRemote.shared.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(addServer.exists && isFocused(addServer), "Down never reached Add Server")
    }

    /// The section tabs widened all of Collection past both edges.
    func testCollectionStaysOnScreen() {
        let app = launch(["-demoServers", "-demoLists", "-uiTestingTab", "lists"])
        assertOnScreen(app.element("lists.list.Weekend Reads"), app)
    }

    /// Tabs that scroll open with the open one in view.
    func testLastSectionTabIsInView() {
        let app = launch(["-demoServers", "-demoProgress", "-uiTestingTab", "stats"])
        assertOnScreen(app.element("collection.section.stats"), app)
    }

    /// The reader's options did the same inside their panel.
    func testReaderOptionsStayOnScreen() {
        let app = launch(["-readerDemo"])
        XCTAssertTrue(app.element("reader.paged").waitForExistence(timeout: 15))
        XCUIRemote.shared.holdPlayPause()
        assertOnScreen(app.element("reader.menu.mode"), app)
    }
}
