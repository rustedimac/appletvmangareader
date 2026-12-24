import XCTest

/// Read Aloud in the book reader (docs/READ_ALOUD.md): the bottom bar's
/// speaker reads the demo book, turns into Pause, and reading stops at the
/// chapter's end card.
final class ReadAloudUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func wait(_ element: XCUIElement, label: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "\(element) never read \(label)", file: file, line: line)
    }

    /// Opens the demo book at chapter III, which is one sentence.
    private func openLastChapter(_ extra: [String] = []) -> XCUIElement {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"] + extra
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 15), "The book didn't load")
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.chapter.next").waitForExistence(slow: 5))
        // One tap at a time: a tap while the last chapter loads is lost.
        for number in ["2.", "3."] {
            element("book.chapter.next").tap()
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", number),
                                                   object: element("book.page"))
            XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 8 * ciSlow), .completed, "Chapter \(number) didn't open")
        }
        element("book.bar.chapters").tap()
        let speaker = element("book.bar.readAloud")
        XCTAssertTrue(speaker.waitForExistence(slow: 5), "No Read Aloud button")
        XCTAssertEqual(speaker.label, "Read Aloud")
        return speaker
    }

    func testReadsToTheEndOfTheChapter() {
        let speaker = openLastChapter()
        speaker.tap()
        wait(speaker, label: "Pause Read Aloud")
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 40), "Reading didn't reach the end card")
    }

    /// Pause, then play again: reading still gets to the end card.
    func testPauseThenPlayAgain() {
        let speaker = openLastChapter()
        speaker.tap()
        wait(speaker, label: "Pause Read Aloud")
        speaker.tap()
        wait(speaker, label: "Read Aloud")
        speaker.tap()
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 40), "Reading didn't reach the end card after a pause")
    }

    /// Paused, two pages turned by hand, then the Lock Screen's Play (its
    /// action, from a test hook): it reads there, not back on page 1.
    func testLockScreenPlayReadsFromThePageTurnedTo() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Chapter I has fewer pages on iPad")
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-uiTestingShortcut", "readAloud",
                               "-uiTestingShortcutWhenReading", "\(20 * ciSlow)"]
        app.launch()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load")
        let speaker = element("book.bar.readAloud")
        XCTAssertTrue(speaker.waitForExistence(slow: 5), "No Read Aloud button")
        speaker.tap()
        wait(speaker, label: "Pause Read Aloud")
        speaker.tap()
        wait(speaker, label: "Read Aloud")
        for place in ["1.2", "1.3"] {
            page.swipeLeft()
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", place), object: page)
            XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 8 * ciSlow), .completed, "Page \(place) didn't open")
        }
        wait(speaker, label: "Pause Read Aloud", timeout: 30)
        // The first sentence on page 3 may start on page 2, never on page 1.
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '1.1'"), object: page)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 3 * ciSlow), .timedOut, "Play went back to the old page")
    }

    /// While it reads, a tap on the text at the page's edge reads on from
    /// there instead of turning the page; paused, it turns.
    func testTapOnASentenceReadsFromThere() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"]
        app.launch()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load")
        let first = NSPredicate(format: "value BEGINSWITH '1.1'")
        let speaker = element("book.bar.readAloud")
        speaker.tap()
        wait(speaker, label: "Pause Read Aloud")
        let edge = page.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
        edge.tap()
        sleep(1)
        XCTAssertTrue(first.evaluate(with: page), "The tap turned the page: \(page.value ?? "")")
        XCTAssertEqual(speaker.label, "Pause Read Aloud")
        speaker.tap()
        wait(speaker, label: "Read Aloud")
        edge.tap()
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '1.2'"), object: page)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 8 * ciSlow), .completed, "A tap while paused didn't turn")
    }

    /// Another profile picked while it reads (by Siri): reading stops where
    /// it is, minutes before the end of chapter I.
    func testSwitchingProfileStopsReadAloud() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-uiTestingSeed", "profiles", "-sharedDevice",
                               "-uiTestingShortcut", "profile:Kid", "-uiTestingShortcutWhenReading", "\(5 * ciSlow)"]
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 15), "The book didn't load")
        let speaker = element("book.bar.readAloud")
        XCTAssertTrue(speaker.waitForExistence(slow: 5), "No Read Aloud button")
        speaker.tap()
        wait(speaker, label: "Pause Read Aloud")
        wait(speaker, label: "Read Aloud", timeout: 15)
        XCTAssertFalse(element("book.edge").exists, "Reading went to the end of the chapter")
    }

    /// A section with recorded narration (EPUB 3 media overlay) plays its
    /// clips one after another and stops at the end card.
    func testNarrationPlaysToTheEnd() {
        let speaker = openLastChapter(["-readerBookNarration"])
        speaker.tap()
        wait(speaker, label: "Pause Read Aloud")
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 30), "Narration didn't reach the end card")
    }

    /// Audio on the page opens the system player.
    func testAudioOnThePageOpensThePlayer() {
        _ = openLastChapter(["-readerBookNarration"])
        let audio = element("book.media.0")
        XCTAssertTrue(audio.waitForExistence(slow: 5), "The page's audio isn't offered:\n\(app.debugDescription)")
        audio.tap()
        XCTAssertTrue(element("book.media.player").waitForExistence(slow: 8), "No player opened")
    }

    /// Reader Options has Voice, Speaking Rate and Highlight; with words
    /// marked, reading still gets to the end card.
    func testWordHighlightStillReadsToTheEnd() {
        let speaker = openLastChapter()
        element("reader.chrome.options").tap()
        let row = app.buttons["book.menu.highlight"]
        XCTAssertTrue(row.waitForExistence(slow: 5), "No Highlight row:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["book.menu.voice"].exists, "No Voice row")
        XCTAssertTrue(app.buttons["book.menu.speechRate"].exists, "No Speaking Rate row")
        // The rows sit at the end of the options' scroll view.
        // A drag by window coordinates: while the popover settles, neither
        // the rows nor the scroll view report a frame XCUI can swipe on.
        let menu = element("book.menu")
        for _ in 0..<4 where !row.isHittable {
            sleep(1)
            let box = menu.frame
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: box.midX, dy: box.maxY - 60))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -box.height / 2)))
        }
        row.tap()
        app.buttons["Words"].firstMatch.tap()
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.3)).tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element("book.menu"))
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 5 * ciSlow), .completed, "The options didn't close")
        speaker.tap()
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 40), "Reading with words marked didn't reach the end card")
    }

    /// A PDF: its words are read from the page in view, and the pages turn
    /// by themselves to the end card. The demo's six pages have two short
    /// sentences each.
    func testPDFReadsToTheEndCard() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoPDF", "1"]
        app.launch()
        let speaker = element("reader.chrome.readAloud")
        XCTAssertTrue(speaker.waitForExistence(slow: 20), "No Read Aloud button")
        speaker.tap()
        // The first speech on a new simulator can take most of a minute.
        wait(speaker, label: "Pause Read Aloud", timeout: 20)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "pdf-read-aloud"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(element("reader.transition").waitForExistence(slow: 40), "The pages didn't turn to the end card")
    }

    /// The vertical reader stops on the last page, which is taller than an
    /// iPhone on its side: read to its end, the PDF is finished.
    func testPDFReadToItsEndIsFinishedInTheVerticalReader() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoPDF", "1", "-readerMode", "webtoon", "-readerStartPage", "5"]
        app.launch()
        let speaker = element("reader.chrome.readAloud")
        XCTAssertTrue(speaker.waitForExistence(slow: 20), "No Read Aloud button")
        let strip = element("reader.webtoon.strip")
        let finished = NSPredicate(format: "value CONTAINS 'finished'")
        XCTAssertFalse(finished.evaluate(with: strip), "Finished before it was read: \(strip.value ?? "")")
        speaker.tap()
        let done = XCTNSPredicateExpectation(predicate: finished, object: strip)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 40 * ciSlow), .completed, "Not finished: \(strip.value ?? "")")
    }
}
