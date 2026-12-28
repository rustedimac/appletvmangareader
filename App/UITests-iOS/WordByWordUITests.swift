import XCTest

/// Word by Word in the book reader (docs/WORD_BY_WORD.md, BOK-26): the
/// bar's button shows the demo book a word at a time, pauses, changes speed
/// for the series and closes back to the page. Screenshots in Light and
/// Dark, upright and turned, English and Japanese.
final class WordByWordUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func open(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"] + extra
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 15), "The book didn't load")
        let button = element("book.bar.wordByWord")
        XCTAssertTrue(button.waitForExistence(slow: 5), "No Word by Word button")
        button.tap()
        XCTAssertTrue(element("wordByWord.word").waitForExistence(slow: 10), "No word showed")
    }

    private func shot(_ name: String) {
        let orientation = XCUIDevice.shared.orientation.isLandscape ? "landscape" : "portrait"
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(orientation)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testShowsWordsPausesAndCloses() {
        open()
        let word = element("wordByWord.word")
        let first = word.label
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", first), object: word)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 5 * ciSlow), .completed, "The words didn't move on")

        element("wordByWord.play").tap()
        XCTAssertEqual(element("wordByWord.play").label, "Play")
        let held = word.label
        sleep(1)
        XCTAssertEqual(word.label, held, "A paused word moved on")
        shot("word-by-word-light")

        let speed = element("wordByWord.speed")
        let before = speed.value as? String
        speed.tap()
        let fast = app.buttons["350 wpm"]
        XCTAssertTrue(fast.waitForExistence(slow: 5), "No speeds in the menu")
        XCTAssertTrue(app.buttons["Default: 300 wpm"].isSelected, "The default speed isn't checked")
        shot("word-by-word-speeds")
        fast.tap()
        XCTAssertNotEqual(speed.value as? String, before, "Picking a speed didn't change it")
        // Back and Play sit on the bar's centre line.
        let bar = element("wordByWord.close").frame.midY
        let pair = (element("wordByWord.back").frame.minX + element("wordByWord.play").frame.maxX) / 2
        XCTAssertEqual(pair, app.windows.firstMatch.frame.midX, accuracy: 2, "Back and Play aren't centred")
        XCTAssertEqual(element("wordByWord.play").frame.midY, bar, accuracy: 1)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(word.waitForExistence(slow: 5))
        shot("word-by-word-light")

        element("wordByWord.close").tap()
        XCTAssertFalse(element("wordByWord").waitForExistence(timeout: 2), "Word by Word didn't close")
        XCTAssertTrue(element("book.page").exists)
    }

    /// Japanese in chunks, on the Dark page.
    func testJapaneseOnDark() {
        open(["-readerBookJapanese", "-uiTestingAppearance", "dark"])
        element("wordByWord.play").tap()
        XCTAssertFalse(element("wordByWord.word").label.isEmpty)
        shot("word-by-word-japanese-dark")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(element("wordByWord.word").waitForExistence(slow: 5))
        shot("word-by-word-japanese-dark")
    }

    /// Opens the demo book at chapter `number` (2 or 3) and starts Word by
    /// Word, for which chapter III fails to load its first `failures` times.
    private func openWithAMissingPart(at number: Int, failures: Int) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerPageFaults", "book.2=fail\(failures)"]
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 15), "The book didn't load")
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.chapter.next").waitForExistence(slow: 5))
        // One tap at a time: a tap while the last chapter loads is lost.
        for chapter in 2...number {
            element("book.chapter.next").tap()
            let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", "\(chapter)."),
                                                   object: element("book.page"))
            XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 8 * ciSlow), .completed, "Chapter \(chapter) didn't open")
        }
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.bar.wordByWord").waitForExistence(slow: 5), "No Word by Word button")
        element("book.bar.wordByWord").tap()
    }

    /// Started on a part that doesn't load: back on the page, no end card.
    func testAPartThatWontLoadDoesNotEndTheBook() {
        openWithAMissingPart(at: 3, failures: 999)
        XCTAssertFalse(element("book.edge").waitForExistence(timeout: 3 * ciSlow), "The end card shows")
        XCTAssertFalse(element("wordByWord.close").exists, "Word by Word is still up")
        XCTAssertEqual((element("book.page").value as? String)?.hasPrefix("3."), true, "The page moved")
        XCTAssertTrue(element("book.bar.wordByWord").exists, "No button to try again with")
    }

    /// The next part doesn't load: it pauses on the last word, and Play
    /// tries that part again. It loads then, and reading goes on to the end.
    func testANextPartThatWontLoadPauses() {
        openWithAMissingPart(at: 2, failures: 1)
        XCTAssertTrue(element("wordByWord.word").waitForExistence(slow: 10), "No word showed")
        // Chapter II is about 110 words: some 25 seconds at 300 a minute.
        let paused = NSPredicate(format: "exists == true AND label == %@", "Play")
        let play = element("wordByWord.play")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: paused, object: play)], timeout: 60 * ciSlow),
                       .completed, "Word by Word didn't pause at the end of chapter II (end card: \(element("book.edge").exists))")
        XCTAssertTrue(element("wordByWord.word").exists, "The last word is gone")
        XCTAssertFalse(element("book.edge").exists, "The end card shows")

        play.tap()
        // Chapter III is the last, about 40 words: some 10 seconds.
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 30), "Play didn't go on into chapter III")
    }
}
