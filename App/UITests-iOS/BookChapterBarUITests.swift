import XCTest

/// The book reader's chapter bar on iPhone and iPad (App/Sources-iOS/BookChapterBar.swift):
/// Previous and Next Chapter at the ends, the chapter name between them
/// (tap it for Contents), and the bar fits the screen in both orientations.
final class BookChapterBarUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        // A test that failed sideways must not leave the next one sideways.
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"]
        app.launch()
        XCTAssertTrue(element("book.chapter.bar").waitForExistence(timeout: 15), "No chapter bar:\n\(app.debugDescription)")
        XCTAssertTrue(element("book.page").waitForExistence(timeout: 15), "The book didn't load")
    }

    /// The PDF demo chapter (`-readerDemoPDF 1`) in the image reader, as
    /// ReaderTouchUITests launches it.
    private func launchPDF() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoPDF", "1"]
        app.launch()
        XCTAssertTrue(element("reader.chrome.pageNumber").waitForExistence(timeout: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var page: XCUIElement { element("book.page") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    // MARK: Tests

    func testPreviousAndNextChapter() {
        launch()
        let previous = element("book.chapter.previous")
        XCTAssertTrue(previous.waitForExistence(timeout: 5), "No Previous Chapter button")
        XCTAssertFalse(previous.isEnabled, "Previous Chapter is enabled on the first chapter")
        element("book.chapter.next").tap()
        wait(page, "value BEGINSWITH '2.'")
        XCTAssertTrue(previous.isEnabled, "Previous Chapter is disabled on section 2")
        previous.tap()
        wait(page, "value == '1.1'")
    }

    func testChapterNameOpensContents() {
        launch()
        element("book.chapter.contents").tap()
        let row = element("book.toc.0")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Contents didn't open")
        wait(row, "isSelected == true", timeout: 5)
        element("book.toc.3").tap()
        wait(page, "value BEGINSWITH '3.'")
    }

    /// The Pages panel's header on a PDF with an outline: Previous Chapter
    /// is off on the first chapter, Next Chapter moves on, and the Contents
    /// button opens the options on Contents with the open page's row marked.
    func testPDFPagesPanelChapterButtons() {
        launchPDF()
        sleep(2)
        element("reader.chrome.pages").tap()
        let next = element("reader.scrubber.nextChapter")
        XCTAssertTrue(next.waitForExistence(timeout: 10), "No Next Chapter button in the Pages panel:\n\(app.debugDescription)")
        XCTAssertFalse(element("reader.scrubber.previousChapter").isEnabled, "Previous Chapter is enabled on the first chapter")
        next.tap()
        wait(element("reader.chrome.pageNumber"), "label == '3 / 6'")
        // Jumping closes the panel, as picking a thumbnail does.
        element("reader.chrome.pages").tap()
        XCTAssertTrue(element("reader.scrubber.contents").waitForExistence(timeout: 5))
        element("reader.scrubber.contents").tap()
        let row = element("reader.menu.outline.1")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Contents didn't open")
        wait(row, "isSelected == true", timeout: 5)
    }

    func testBarFitsInEveryOrientation() {
        launch()
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(1)  // let the bar lay out in the new orientation
            let bar = element("book.chapter.bar")
            let previous = element("book.chapter.previous")
            let next = element("book.chapter.next")
            XCTAssertTrue(bar.exists && previous.exists && next.exists, "Chapter bar missing (\(orientation.rawValue))")
            let window: CGRect = app.windows.firstMatch.frame
            let barFrame: CGRect = bar.frame
            XCTAssertTrue(window.contains(barFrame), "Bar \(barFrame) is outside the window \(window) (\(orientation.rawValue))")
            XCTAssertGreaterThanOrEqual(previous.frame.minX, barFrame.minX,
                                        "Previous Chapter is past the bar's leading edge (\(orientation.rawValue))")
            XCTAssertLessThanOrEqual(next.frame.maxX, barFrame.maxX,
                                     "Next Chapter is past the bar's trailing edge (\(orientation.rawValue))")
            XCTAssertLessThan(abs(previous.frame.midY - next.frame.midY), 1,
                              "Previous and Next Chapter are not on one line (\(orientation.rawValue))")
        }
    }
}
