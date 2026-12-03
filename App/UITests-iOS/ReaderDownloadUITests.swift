import XCTest

/// iPhone and iPad: a PDF that comes as one file (a Kavita PDF the first
/// time) shows "Downloading PDF" with a bar, "N of 120 MB" and Cancel
/// (`ReaderDownloadCard`), then its first page. Cancel closes the reader.
/// `-readerDemoDownload <seconds>` fakes the download.
final class ReaderDownloadUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func testDownloadShowsProgressThenTheFirstPage() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoDownload", "6"]
        app.launch()
        let card = element("reader.download")
        XCTAssertTrue(card.waitForExistence(timeout: 15), "No download card:\n\(app.debugDescription)")
        let size = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'of 120 MB'")).firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 5), "No size line:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Downloading PDF"].exists)
        // No page bar ("1 / 1", Play, Pages) for a book that isn't here yet.
        let counter = element("reader.chrome.pageNumber")
        XCTAssertFalse(counter.exists && counter.isHittable, "The page bar shows during the download")
        let pagesButton = element("reader.chrome.pages")
        XCTAssertFalse(pagesButton.exists && pagesButton.isHittable, "Pages can be opened during the download")
        // Centred and inside the screen.
        let window = app.windows.firstMatch.frame
        XCTAssertEqual(card.frame.midX, window.midX, accuracy: 2)
        XCTAssertGreaterThan(card.frame.minX, window.minX)
        XCTAssertLessThan(card.frame.maxX, window.maxX)
        // The reader is built (hidden) under the card, so wait for the card to go.
        XCTAssertTrue(card.waitForNonExistence(timeout: 20), "The download card stayed")
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 5), "No page after the download")
    }

    func testCancelClosesTheReader() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoCover", "-readerDemoDownload", "60"]
        app.launch()
        let open = app.buttons["Open Reader"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        open.tap()
        let cancel = element("reader.download.cancel")
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "No Cancel:\n\(app.debugDescription)")
        cancel.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5), "The reader didn't close")
    }
}
