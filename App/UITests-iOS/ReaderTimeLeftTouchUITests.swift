import XCTest

/// iPhone and iPad: the time left in the chapter follows the chapter name in
/// the reader's top bar and stays whole when the name is cut short.
final class ReaderTimeLeftTouchUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func testTopBarShowsTimeLeftInsideTheBar() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerPace", "30"]
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15))
        let chrome = element("reader.chrome")
        if !chrome.waitForExistence(timeout: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(chrome.waitForExistence(timeout: 5), "No reader bar:\n\(app.debugDescription)")
        let timeLeft = element("reader.chrome.timeLeft")
        XCTAssertTrue(timeLeft.waitForExistence(timeout: 5), "No time left:\n\(app.debugDescription)")
        XCTAssertTrue(timeLeft.label.hasSuffix("3 min left"), "got \"\(timeLeft.label)\"")
        let bar = chrome.frame
        let text = timeLeft.frame
        XCTAssertGreaterThanOrEqual(text.minX, bar.minX)
        XCTAssertLessThanOrEqual(text.maxX, bar.maxX, "the time left stays inside the bar")
        let close = element("reader.chrome.close").frame
        // Options sits in the bottom bar; bookmark starts the top bar's right end.
        let buttons = element("reader.chrome.bookmark").frame
        XCTAssertGreaterThanOrEqual(text.minX, close.maxX, "clear of Close")
        XCTAssertLessThanOrEqual(text.maxX, buttons.minX, "clear of the buttons on the right")
    }
}
