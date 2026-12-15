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
        element("wordByWord.faster").tap()
        XCTAssertNotEqual(speed.value as? String, before, "Faster didn't change the speed")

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
}
