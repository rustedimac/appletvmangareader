import XCTest

/// iPhone and iPad at the largest accessibility text size: the readers'
/// options stay inside the screen (one long row name used to widen the whole
/// sheet past both edges), and a series' chapter buttons stay apart.
final class LargestTextUITests: XCTestCase {
    private func assertOptionsStayOnScreen(_ args: [String], rows: [String]) {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-UIPreferredContentSizeCategoryName",
                               "UICTContentSizeCategoryAccessibilityXXXL"] + args
        app.launch()
        let window = app.windows.firstMatch
        let options = app.descendants(matching: .any)["reader.chrome.options"].firstMatch
        if !options.waitForExistence(timeout: 15) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        }
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        for id in rows {
            let row = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), id)
            XCTAssertGreaterThanOrEqual(row.frame.minX, window.frame.minX, "\(id) starts off screen")
            XCTAssertLessThanOrEqual(row.frame.maxX, window.frame.maxX, "\(id) ends off screen")
        }
    }

    /// The Chapters line's two icons grew into each other.
    func testChapterButtonsStayApart() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let layout = app.buttons["series.chapterLayout"].firstMatch
        let sort = app.buttons["series.sort"].firstMatch
        for _ in 0..<6 where !layout.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(layout.exists && sort.exists)
        XCTAssertLessThanOrEqual(layout.frame.maxX, sort.frame.minX, "the icons overlap")
        XCTAssertLessThanOrEqual(sort.frame.maxX, app.windows.firstMatch.frame.maxX)
    }

    func testMangaOptions() {
        assertOptionsStayOnScreen([], rows: ["reader.menu.title", "reader.menu.mode"])
    }

    func testBookOptions() {
        assertOptionsStayOnScreen(["-readerBook"], rows: ["book.menu.size.smaller", "book.menu.font"])
    }
}
