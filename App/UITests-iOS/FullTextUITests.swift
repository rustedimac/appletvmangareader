import XCTest

/// Cut-off text always has a way to the whole of it (John, 2026-12-08;
/// docs/DESIGN_GUIDE.md, "Cut-off text"). On iPhone and iPad a long press
/// on a row shows its whole text as the menu's title, with Copy. Demo
/// Suwayomi's series 1 with `-demoLongText` has chapter titles and team
/// names too long for a row.
final class FullTextUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoReleases", "-demoLongText",
                               "-uiTestingOpenLink", "series:Demo Suwayomi:1"]
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The row cuts the team name, never the date; a long press shows the
    /// whole title and line, and Copy.
    func testChapterRowLongPressShowsWholeText() {
        let row = app.buttons["chapter.1-1H"]
        XCTAssertTrue(row.waitForExistence(slow: 10), "No chapter row")
        // Well clear of the tab bar, so the press lands on the row.
        let bar = app.tabBars.firstMatch
        for _ in 0..<6 where !row.isHittable || (bar.exists && row.frame.maxY > bar.frame.minY - 40) {
            app.swipeUp()
        }
        snapshot("fulltext-rows")

        row.press(forDuration: 1.2)
        // Menu items show their label, not always their identifier.
        let copy = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'fullText.copy' OR label == 'Copy Text'")).firstMatch
        let shown = copy.waitForExistence(slow: 5)
        snapshot("fulltext-menu")
        XCTAssertTrue(shown, "The long-press menu has no Copy for the whole text:\n\(app.debugDescription)")
        let whole = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Harbor Team and the Night Harbor Translation Collective'"))
        XCTAssertTrue(whole.firstMatch.exists, "The menu doesn't show the whole team name")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'After the Lantern Festival'"))
            .firstMatch.exists, "The menu doesn't show the whole chapter title")
    }
}
