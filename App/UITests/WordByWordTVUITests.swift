import XCTest

/// BOK-26 on Apple TV: Word by Word (docs/WORD_BY_WORD.md) opens from the
/// book options, the remote pauses it, moves by sentence and changes the
/// speed, and Back lands on the page of the last word shown.
final class WordByWordTVUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var word: XCUIElement { element("wordByWord.word") }

    private func wait(_ element: XCUIElement, _ format: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 10), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Opens the demo book on page 1 and starts Word by Word from its options.
    private func open(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"] + extra
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(timeout: 15), "The book didn't load")
        wait(element("book.page"), "value == '1.1'")
        remote.holdPlayPause()
        wait(element("book.menu.size.larger"), "hasFocus == true")
        shot("word-by-word-tv-row")
        MenuRowDriver(app: app, prefix: "book.menu").press("wordByWord")
        XCTAssertTrue(word.waitForExistence(timeout: 10), "No word showed")
        XCTAssertFalse(element("book.menu").exists, "The options stayed open")
    }

    func testRemotePausesMovesAndCloses() {
        open()
        let first = word.label
        wait(word, "label != '\(first)'")
        remote.press(.playPause)
        wait(element("wordByWord.play"), "label == 'Play'")
        let held = word.label
        sleep(1)
        XCTAssertEqual(word.label, held, "A paused word moved on")

        XCTAssertEqual(element("wordByWord.speed").value as? String, "300 words a minute")
        remote.press(.up)
        wait(element("wordByWord.speed"), "value == '325 words a minute'")
        remote.press(.down)
        wait(element("wordByWord.speed"), "value == '300 words a minute'")
        shot("word-by-word-tv")

        // A dozen sentences on is past the first page.
        for _ in 0..<12 {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.3)
        }
        let on = word.label
        remote.press(.left)
        wait(word, "label != '\(on)'")
        remote.press(.menu)
        wait(element("wordByWord"), "exists == false")
        wait(element("book.page"), "value == '1.2'")
        // The page takes the remote again.
        remote.press(.left)
        wait(element("book.page"), "value == '1.1'")
    }

    /// Japanese in chunks, to the end of the section and past it.
    func testJapaneseGoesOnIntoTheNextSection() {
        open(["-readerBookJapanese"])
        remote.press(.select)
        wait(element("wordByWord.play"), "label == 'Play'")
        shot("word-by-word-tv-japanese")
        // Right stops at the section's last sentence; playing goes on.
        for _ in 0..<30 {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.2)
        }
        remote.press(.select)
        let next = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '2.'"), object: element("book.page"))
        XCTAssertEqual(XCTWaiter().wait(for: [next], timeout: 40), .completed, "The next section never came")
        remote.press(.menu)
        wait(element("wordByWord"), "exists == false")
        XCTAssertTrue(element("book.reader").exists, "Back closed the book")
    }
}
