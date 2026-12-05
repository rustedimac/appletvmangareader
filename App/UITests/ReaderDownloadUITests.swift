import XCTest

/// Apple TV: a PDF that comes as one file (a Kavita PDF the first time)
/// shows "Downloading PDF" with a bar, "N of 120 MB" and Cancel
/// (`ReaderDownloadCard`), then its first page. Cancel (or Menu) closes the
/// reader. `-readerDemoDownload <seconds>` fakes the download.
final class ReaderDownloadUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func testDownloadShowsProgressThenTheFirstPage() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoDownload", "6"]
        app.launch()
        let card = element("reader.download")
        XCTAssertTrue(card.waitForExistence(timeout: 20), "No download card:\n\(app.debugDescription)")
        let size = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'of 120 MB'")).firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 5), "No size line:\n\(app.debugDescription)")
        let window = app.windows.firstMatch.frame
        XCTAssertEqual(card.frame.midX, window.midX, accuracy: 2)
        // The reader is built (hidden) under the card, so wait for the card to go.
        XCTAssertTrue(card.waitForNonExistence(timeout: 20), "The download card stayed")
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 5), "No page after the download")
    }

    func testCancelClosesTheReader() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoCover", "-readerDemoDownload", "60"]
        app.launch()
        // -readerDemoCover opens the reader by itself at launch ("Open
        // Reader" stays underneath), so no press here: one would land on
        // the focused Cancel.
        let open = app.buttons["Open Reader"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        let cancel = element("reader.download.cancel")
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "No Cancel:\n\(app.debugDescription)")
        let focused = NSPredicate(format: "hasFocus == true")
        let exp = XCTNSPredicateExpectation(predicate: focused, object: cancel)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed, "Cancel isn't focused")
        // The opening press must not have cancelled it.
        sleep(2)
        XCTAssertTrue(cancel.exists, "The press that opened the reader cancelled the download")
        remote.press(.select)
        XCTAssertTrue(open.waitForExistence(timeout: 5), "The reader didn't close")
    }
}
