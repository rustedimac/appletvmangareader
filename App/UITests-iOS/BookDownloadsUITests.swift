import XCTest

/// IOS-43: EPUB downloads (docs/DOWNLOADS.md §7) with `-downloadsDemoBooks`:
/// every demo chapter is an EPUB handed out as one file (the opening of
/// "Alice's Adventures in Wonderland", public domain, built in code).
/// `-downloadsDemoOfflineAfter 1` makes the demo servers unreachable once
/// one chapter has downloaded, and a genre is hidden (`filtered`), so the
/// servers are used through content levels.
final class BookDownloadsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemoBooks", "-downloadsDemoOfflineAfter", "1",
                               "-uiTestingSeed", "filtered"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var posters: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    private func expectValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 20,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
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
        XCTAssertTrue(posters.firstMatch.waitForExistence(slow: 15), "No posters on Home")
        posters.firstMatch.tap()
        let controls = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'"))
        XCTAssertTrue(controls.firstMatch.waitForExistence(slow: 10))
        let running = controls.matching(NSPredicate(format: "value BEGINSWITH 'downloading'")).firstMatch
        XCTAssertTrue(running.waitForExistence(slow: 10), "No book row downloading")
        XCTAssertEqual(running.value as? String, "downloading")
    }

    /// Paused, two pages turned by hand, the reader closed, then the Lock
    /// Screen's Play: the book reads on from the page turned to.
    func testLockScreenPlayAfterClosingReadsFromThePageTurnedTo() {
        playFromTheLockScreenAfterClosing(turnedTo: "1.") { page in
            for place in ["1.2", "1.3"] {
                // Slow: a short stall on a busy machine can't swallow all of it.
                page.swipeLeft(velocity: .slow)
                expectPage(page, place)
            }
        }
    }

    /// The same after going to the next chapter: that one is loaded and read.
    func testLockScreenPlayAfterClosingReadsTheChapterTurnedTo() {
        playFromTheLockScreenAfterClosing(turnedTo: "2.") { page in
            element("book.bar.chapters").tap()
            XCTAssertTrue(element("book.chapter.next").waitForExistence(slow: 5))
            element("book.chapter.next").tap()
            expectPage(page, "2.1")
        }
    }

    /// Reads a downloaded book aloud, pauses, moves with `turn`, closes the
    /// reader, waits for the Lock Screen's Play (its action, from a test
    /// hook) and opens the book again, in the chapter `turnedTo`.
    private func playFromTheLockScreenAfterClosing(turnedTo chapter: String, _ turn: (XCUIElement) -> Void) {
        app.terminate()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemoBooks", "-downloadsDemoLongBook",
                               "-uiTestingShortcut", "readAloud", "-uiTestingShortcutWhenReading", "\(30 * ciSlow)"]
        app.launch()
        XCTAssertTrue(posters.firstMatch.waitForExistence(slow: 15), "No posters on Home")
        posters.firstMatch.tap()
        let control = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'")).firstMatch
        XCTAssertTrue(control.waitForExistence(slow: 10), "EPUB chapters have no download button")
        let chapterID = String(control.identifier.dropFirst("chapterDownload.".count))
        control.tap()
        expectValue(element("chapterDownload.\(chapterID)"), "downloaded")
        app.buttons["chapter.\(chapterID)"].tap()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load")
        let speaker = element("book.bar.readAloud")
        XCTAssertTrue(speaker.waitForExistence(slow: 5), "No Read Aloud button")
        speaker.tap()
        expectLabel(speaker, "Pause Read Aloud", timeout: 8)
        // Pause shows while the book loads too, and pausing then leaves the
        // Lock Screen nothing to play. On GitHub's machines a new simulator
        // can take minutes to list its voices the first time, and
        // closing the app starts that over, so this first wait is long there.
        let speaks = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != 'Loading'"), object: speaker)
        XCTAssertEqual(XCTWaiter().wait(for: [speaks], timeout: ciSlow > 1 ? 400 : 20), .completed, "Read Aloud never spoke")
        speaker.tap()
        expectLabel(speaker, "Read Aloud", timeout: 8)
        turn(page)
        element("reader.chrome.close").tap()
        let play = app.buttons.matching(identifier: "onDeck.readAloud.play").firstMatch
        XCTAssertTrue(play.waitForExistence(slow: 10), "The closed book isn't On Deck")
        expectLabel(play, "Pause", timeout: 40)
        app.buttons.matching(identifier: "onDeck.open").firstMatch.tap()
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't open again")
        expectPage(page, chapter)
        // The reader follows the voice: the first sentence on page 3 may
        // start on page 2, never on page 1.
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '1.1'"), object: page)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 5 * ciSlow), .timedOut, "Play went back to the old page")
    }

    private func expectPage(_ page: XCUIElement, _ place: String, file: StaticString = #filePath, line: UInt = #line) {
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", place), object: page)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 8 * ciSlow), .completed,
                       "Page \(place) didn't open: \(String(describing: page.value))", file: file, line: line)
    }

    private func expectLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "Expected \"\(label)\", got \"\(element.exists ? element.label : "<missing>")\"", file: file, line: line)
    }

    /// An EPUB chapter downloads as one file (its ring goes to the check),
    /// and with the server gone it opens in the book reader from the device,
    /// and On Deck's Play reads it aloud from there.
    func testEPUBDownloadsAndReadsOffline() {
        XCTAssertTrue(posters.firstMatch.waitForExistence(slow: 15), "No posters on Home")
        posters.firstMatch.tap()
        let control = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'")).firstMatch
        XCTAssertTrue(control.waitForExistence(slow: 10), "EPUB chapters have no download button")
        expectValue(control, "not downloaded")
        let chapterID = String(control.identifier.dropFirst("chapterDownload.".count))
        XCTAssertTrue(app.buttons["chapter.\(chapterID)"].descendants(matching: .any)["format.badge"].exists
                      || element("format.badge").exists, "No EPUB badge on the rows")
        control.tap()
        expectValue(element("chapterDownload.\(chapterID)"), "downloaded")
        let line = element("series.downloads")
        XCTAssertTrue(line.waitForExistence(slow: 5))
        XCTAssertTrue(line.label.contains("1 chapter downloaded"), line.label)

        // The server is gone now: Home's Downloaded row, the saved page,
        // and the book from the device.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("shelf.downloaded").waitForExistence(slow: 15), "No Downloaded row on Home")
        posters.firstMatch.tap()
        let offline = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Offline'"),
                                                object: element("series.downloads"))
        XCTAssertEqual(XCTWaiter().wait(for: [offline], timeout: 10 * ciSlow), .completed)
        app.buttons["chapter.\(chapterID)"].tap()
        XCTAssertTrue(element("book.reader").waitForExistence(slow: 15), "The book reader didn't open")
        XCTAssertTrue(element("book.page").waitForExistence(slow: 15), "The book didn't load")
        XCTAssertFalse(element("book.error").exists, "The book showed an error")
        XCTAssertFalse(element("book.unsupported").exists)

        let close = element("reader.chrome.close")
        XCTAssertTrue(close.waitForExistence(slow: 5), "No Close button")
        close.tap()
        let play = app.buttons.matching(identifier: "onDeck.readAloud.play").firstMatch
        XCTAssertTrue(play.waitForExistence(slow: 10), "The closed book isn't On Deck")
        play.tap()
        let reading = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause'"), object: play)
        XCTAssertEqual(XCTWaiter().wait(for: [reading], timeout: 10 * ciSlow), .completed,
                       "On Deck's Play didn't read the book")
        // It says Pause while the book loads, too: no "Couldn't Load".
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(slow: 3), "The book didn't load")
        XCTAssertEqual(play.label, "Pause")
    }
}
