import XCTest

/// iPhone and iPad at the largest accessibility text size: the readers'
/// options stay inside the screen. One long row name used to widen the
/// whole sheet past both edges.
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

    func testMangaOptions() {
        assertOptionsStayOnScreen([], rows: ["reader.menu.title", "reader.menu.mode"])
    }

    func testBookOptions() {
        assertOptionsStayOnScreen(["-readerBook"], rows: ["book.menu.size.smaller", "book.menu.font"])
    }
}
