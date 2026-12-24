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
        focus(app.element("welcome.addServer"))
    }

    /// The section tabs widened all of Collection past both edges.
    func testCollectionStaysOnScreen() {
        let app = launch(["-demoServers", "-demoLists", "-uiTestingTab", "lists"])
        assertOnScreen(app.element("lists.list.Weekend Reads"), app)
    }

    /// The reader's options did the same inside their panel.
    func testReaderOptionsStayOnScreen() {
        let app = launch(["-readerDemo"])
        XCTAssertTrue(app.element("reader.paged").waitForExistence(timeout: 15))
        XCUIRemote.shared.holdPlayPause()
        assertOnScreen(app.element("reader.menu.mode"), app)
    }
}
