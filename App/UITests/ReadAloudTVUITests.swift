import XCTest

/// BOK-39: Read Aloud on Apple TV (docs/READ_ALOUD.md). Play/Pause reads the
/// page, Left and Right move by sentence while it reads and turn pages while
/// it's paused, and the end of the chapter shows its end card.
final class ReadAloudTVUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var page: XCUIElement { element("book.page") }
    private var menu: MenuRowDriver { MenuRowDriver(app: app, prefix: "book.menu") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func open(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"] + extra
        app.launch()
        XCTAssertTrue(page.waitForExistence(timeout: 15), "The book didn't load")
        wait(page, "value == '1.1'")
    }

    private func openOptions() {
        remote.holdPlayPause()
        wait(element("book.menu.size.larger"), "hasFocus == true")
    }

    /// Presses Right, a sentence each, until the page's value starts with
    /// `place`. The first presses can come before a cold simulator's voices.
    private func nextSentences(to place: String, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(150)
        while Date() < deadline {
            if element("book.edge").exists || (page.value as? String)?.hasPrefix(place) == true { return }
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTFail("Reading never reached \(place)", file: file, line: line)
    }

    func testPlaysMovesBySentenceAndPauses() {
        open()
        remote.press(.playPause)
        shot("read-aloud-tv-start")
        nextSentences(to: "1.2")
        shot("read-aloud-tv")
        openOptions()
        XCTAssertEqual(menu.item("readAloud").label, "Pause Read Aloud")
        menu.press("readAloud")
        wait(element("book.menu"), "exists == false")
        // Paused, the arrows turn pages again.
        remote.press(.left)
        wait(page, "value == '1.1'")
        openOptions()
        XCTAssertEqual(menu.item("readAloud").label, "Read Aloud")
    }

    /// From the options, on into the next sections, to the end card.
    func testReadsToTheEndOfTheChapter() {
        open()
        openOptions()
        menu.press("readAloud")
        wait(element("book.menu"), "exists == false")
        nextSentences(to: "3.")
        XCTAssertTrue(element("book.edge").waitForExistence(timeout: 60), "Reading didn't reach the end card")
    }

    /// Voice, Speaking Rate and Highlight are in the options. The last
    /// picture shows a sentence and a word marked on a light page.
    func testOptionsAndWordMarkInJapanese() {
        open(["-readerBookJapanese"])
        openOptions()
        menu.pick("theme.sepia")
        menu.pick("highlight.wordsAndSentences")
        menu.expectValue("highlight", "Words and Sentences")
        menu.moveFocus(to: "voice")
        shot("read-aloud-tv-options")
        remote.press(.playPause)
        wait(element("book.menu"), "exists == false")
        remote.press(.playPause)
        sleep(8)
        remote.press(.right)
        sleep(1)
        shot("read-aloud-tv-japanese")
    }
}
