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

    /// Chapter III is one sentence: play, pause, play again, then the end
    /// card once it's read.
    func testReadsToTheEndOfTheChapter() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"]
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 15), "The book didn't load")
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.chapter.next").waitForExistence(slow: 5))
        element("book.chapter.next").tap()
        element("book.chapter.next").tap()
        element("book.bar.chapters").tap()

        let speaker = element("book.bar.readAloud")
        XCTAssertTrue(speaker.waitForExistence(slow: 5), "No Read Aloud button")
        XCTAssertEqual(speaker.label, "Read Aloud")
        speaker.tap()
        wait(speaker, label: "Pause Read Aloud")
        speaker.tap()
        wait(speaker, label: "Read Aloud")
        speaker.tap()
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 40), "Reading didn't reach the end card")
    }

    /// Locked, the speaker isn't on the bar.
    func testLockedHidesTheSpeaker() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-featureGate", "locked"]
        app.launch()
        XCTAssertTrue(element("book.bar.chapters").waitForExistence(slow: 15), "No book bar")
        XCTAssertFalse(element("book.bar.readAloud").exists, "Read Aloud shows while locked")
    }
}
