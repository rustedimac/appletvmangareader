import XCTest

/// IOS-43: EPUB downloads (docs/DOWNLOADS.md §7) with `-downloadsDemoBooks`:
/// every demo chapter is an EPUB handed out as one file (the opening of
/// "Alice's Adventures in Wonderland", public domain, built in code).
/// `-downloadsDemoOfflineAfter 1` makes the demo servers unreachable once
/// one chapter has downloaded.
final class BookDownloadsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemoBooks", "-downloadsDemoOfflineAfter", "1"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var posters: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    private func expectValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 20,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "Expected \"\(value)\", got \"\(element.exists ? String(describing: element.value ?? "") : "<missing>")\"",
                       file: file, line: line)
    }

    /// A book downloading is one file with no pages to count: its ring
    /// spins (still and dashed under Reduce Motion) and says "downloading"
    /// with no percentage. `-downloadsDemoStates` puts the third chapter
    /// mid-download.
    func testOneFileDownloadHasNoPercentage() {
        app.terminate()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemoBooks", "-downloadsDemoStates"]
        app.launch()
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 15), "No posters on Home")
        posters.firstMatch.tap()
        let controls = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'"))
        XCTAssertTrue(controls.firstMatch.waitForExistence(timeout: 10))
        let running = controls.matching(NSPredicate(format: "value BEGINSWITH 'downloading'")).firstMatch
        XCTAssertTrue(running.waitForExistence(timeout: 10), "No book row downloading")
        XCTAssertEqual(running.value as? String, "downloading")
    }

    /// An EPUB chapter downloads as one file (its ring goes to the check),
    /// and with the server gone it opens in the book reader from the device.
    func testEPUBDownloadsAndReadsOffline() {
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 15), "No posters on Home")
        posters.firstMatch.tap()
        let control = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'")).firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 10), "EPUB chapters have no download button")
        expectValue(control, "not downloaded")
        let chapterID = String(control.identifier.dropFirst("chapterDownload.".count))
        XCTAssertTrue(app.buttons["chapter.\(chapterID)"].descendants(matching: .any)["format.badge"].exists
                      || element("format.badge").exists, "No EPUB badge on the rows")
        control.tap()
        expectValue(element("chapterDownload.\(chapterID)"), "downloaded")
        let line = element("series.downloads")
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        XCTAssertTrue(line.label.contains("1 chapter downloaded"), line.label)

        // The server is gone now: Home's Downloaded row, the saved page,
        // and the book from the device.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("shelf.downloaded").waitForExistence(timeout: 15), "No Downloaded row on Home")
        posters.firstMatch.tap()
        let offline = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Offline'"),
                                                object: element("series.downloads"))
        XCTAssertEqual(XCTWaiter().wait(for: [offline], timeout: 10), .completed)
        app.buttons["chapter.\(chapterID)"].tap()
        XCTAssertTrue(element("book.reader").waitForExistence(timeout: 15), "The book reader didn't open")
        XCTAssertTrue(element("book.page").waitForExistence(timeout: 15), "The book didn't load")
        XCTAssertFalse(element("book.error").exists, "The book showed an error")
        XCTAssertFalse(element("book.unsupported").exists)
    }
}
