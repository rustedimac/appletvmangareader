import XCTest

/// Apple TV library grid: quick Up presses, or Up held, deep in a long
/// grid move up row by row and stay in the grid. Before, the rows above
/// weren't built yet, so focus fell out to the category chips or the tab
/// bar and the page flew to the top; only Back should do that (John
/// 2026-12-21, TESTING_GUIDE LIB-16).
final class GridUpPressUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoOneServer", "-demoSeriesCount", "400"]
        app.launch()
    }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private var focusedPoster: XCUIElement {
        app.buttons.matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'poster.'")).firstMatch
    }

    private func focusedDescription() -> String {
        let element = focused
        return element.exists ? "\(element.identifier) \(element.label) \(element.frame)" : "nothing"
    }

    /// Opens the Library grid and goes 15 rows down it.
    private func goDeep() {
        let tab = app.tabBars.buttons["Library"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "No Library tab:\n\(app.debugDescription)")
        let anyTab = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<8 where !anyTab.exists {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.35)
        }
        for _ in 0..<8 where !tab.hasFocus {
            remote.press(focused.frame.midX < tab.frame.midX ? .right : .left)
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 15), "No poster.1:\n\(app.debugDescription)")
        for _ in 0..<6 where !focusedPoster.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        for _ in 0..<15 {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(focusedPoster.exists, "No poster has focus deep in the grid: \(focusedDescription())")
        XCTAssertFalse(app.buttons["poster.1"].exists, "The first row is still built 15 rows down")
    }

    /// Focus is still on a poster and the page is not back at the top.
    private func assertStillInGrid(_ what: String) {
        Thread.sleep(forTimeInterval: 1.5)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = what
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(focusedPoster.exists, "\(what): focus left the grid: \(focusedDescription())")
        XCTAssertFalse(app.buttons["poster.1"].exists, "\(what): the page went back to the top")
    }

    func testThreeQuickUpsStayInTheGrid() {
        goDeep()
        let before = focusedPoster.identifier
        for _ in 0..<3 { remote.press(.up) }
        assertStillInGrid("3 quick Ups")
        XCTAssertNotEqual(focusedPoster.identifier, before, "Up didn't move focus")
    }

    func testHeldUpStaysInTheGrid() {
        goDeep()
        remote.press(.up, forDuration: 1.0)
        assertStillInGrid("Up held 1 s")
    }
}
