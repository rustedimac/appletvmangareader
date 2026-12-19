import XCTest

/// BOK-27: a hold on text, then Highlight, marks it and opens its card;
/// a colour and a note stay; the card closes with a tap outside; a tap on
/// the mark opens it again; Remove takes it off.
final class BookHighlightsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testHighlightColourNoteAndRemove() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"]
        app.launch()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load")
        wait(page, "value BEGINSWITH '1.1'")

        let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
        start.press(forDuration: 0.8, thenDragTo: start.withOffset(CGVector(dx: 80, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        let highlight = element("book.selection.highlight")
        XCTAssertTrue(highlight.waitForExistence(slow: 5), "No Highlight in the menu:\n\(app.debugDescription)")
        highlight.tap()

        let card = element("book.highlight")
        XCTAssertTrue(card.waitForExistence(slow: 5), "Highlight didn't open its card")
        element("book.highlight.color.green").tap()
        wait(element("book.highlight.color.green"), "isSelected == true")
        let note = element("book.highlight.note")
        note.tap()
        note.typeText("Ferry scene")
        shot("book-highlight-card")
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        wait(card, "exists == false")
        wait(page, "value BEGINSWITH '1.1'")
        shot("book-highlight-mark")

        // The mark opens its card; the note was kept.
        start.withOffset(CGVector(dx: 10, dy: 0)).tap()
        XCTAssertTrue(card.waitForExistence(slow: 5), "A tap on the mark didn't open it")
        wait(element("book.highlight.note"), "value == 'Ferry scene'")
        element("book.highlight.remove").tap()
        wait(card, "exists == false")
        start.withOffset(CGVector(dx: 10, dy: 0)).tap()
        XCTAssertFalse(card.waitForExistence(timeout: 2), "The removed mark still opens a card")
    }
}
