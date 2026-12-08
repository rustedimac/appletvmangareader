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
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(slow: 10), "No chapter row")
        snapshot("fulltext-rows")

        row.press(forDuration: 1.0)
        let copy = app.buttons["fullText.copy"]
        XCTAssertTrue(copy.waitForExistence(slow: 5), "The long-press menu has no Copy for the whole text")
        let whole = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Harbor Team and the Night Harbor Translation Collective'"))
            .firstMatch
        XCTAssertTrue(whole.exists, "The menu doesn't show the whole team name")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'After the Lantern Festival'"))
            .firstMatch.exists, "The menu doesn't show the whole chapter title")
        snapshot("fulltext-menu")
    }
}
