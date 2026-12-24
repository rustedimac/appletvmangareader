import XCTest

/// iPhone and iPad at the largest accessibility text size: the readers'
/// options stay inside the screen. One long row name used to widen the
/// whole sheet past both edges.
final class LargestTextUITests: XCTestCase {
    /// Opens the demo reader at the largest size and taps a button on its bars.
    private func openReader(_ args: [String], button: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-UIPreferredContentSizeCategoryName",
                               "UICTContentSizeCategoryAccessibilityXXXL"] + args
        app.launch()
        let target = app.descendants(matching: .any)[button].firstMatch
        if !target.waitForExistence(timeout: 15) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        }
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        target.tap()
        return app
    }

    private func assertOptionsStayOnScreen(_ args: [String], rows: [String]) {
        let app = openReader(args, button: "reader.chrome.options")
        let window = app.windows.firstMatch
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

    /// The panel's title and buttons stack; they must not stretch it over
    /// the whole page.
    func testBookChaptersPanelLeavesThePageInView() {
        let app = openReader(["-readerBook"], button: "book.bar.chapters")
        let panel = app.descendants(matching: .any)["book.chaptersPanel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        XCTAssertLessThan(panel.frame.height, app.windows.firstMatch.frame.height * 0.8)
    }
}
