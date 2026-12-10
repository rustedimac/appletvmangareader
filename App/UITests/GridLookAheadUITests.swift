import XCTest

/// Apple TV library grid: after each Down press, a row of posters is
/// already built below the focused one (`GridFocusFollow`), so the next
/// Down has somewhere to go at once instead of waiting for the slide to
/// bring the row in (TESTING_GUIDE LIB-16). The grid is lazy, so a poster
/// it hasn't built isn't on the screen's element list at all.
///
/// This checks the rows are there, not how fast a held Down moves: the
/// test runner waits for the app to settle after every press, so it can't
/// press faster than the slide. Settings > Diagnostics > Grid Focus
/// measures that by hand (LIB-15).
final class GridLookAheadUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoOneServer", "-demoSeriesCount", "120"]
        app.launch()
    }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private var focusedPoster: XCUIElement {
        app.buttons.matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'poster.'")).firstMatch
    }

    /// Moves focus onto the Library tab, then down onto the grid's first
    /// row (as `GridScrollSpeedUITests` does).
    private func openLibraryGrid() {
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
        XCTAssertTrue(focusedPoster.exists, "No poster took focus: \(focusedDescription())")
    }

    func testARowIsBuiltBelowFocusAfterEachDown() {
        openLibraryGrid()
        for press in 1...6 {
            let before = focusedPoster.identifier
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
            let poster = focusedPoster
            XCTAssertTrue(poster.exists, "Down \(press): no poster has focus (\(focusedDescription()))")
            XCTAssertNotEqual(poster.identifier, before, "Down \(press) didn't move focus")
            let bottom = poster.frame.maxY
            let below = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
                .allElementsBoundByIndex.filter { $0.frame.minY > bottom }
            XCTAssertFalse(below.isEmpty,
                           "Down \(press): nothing built below \(poster.identifier) at y \(Int(bottom)), so the next Down waits for the slide")
        }
    }
}
