import XCTest

/// BOK-22 on iPhone and iPad: links in the WebKit book reader
/// (App/Sources-iOS/BookWeb/BookWebLink.swift). A footnote reference opens
/// its note over the page; Go to Note and a link to another chapter open
/// that place, and ↩ above the bar returns. The book is the demo Alice with
/// `-readerBookNotes`: a "*" note reference and a link to Chapter III at
/// the start of the first section. A screenshot of the note is attached
/// for the visual check.
final class BookLinksUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var page: XCUIElement { element("book.page") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    func testNoteOpensAndLinksComeBack() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookNotes"]
        app.launch()
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load")
        wait(page, "value BEGINSWITH '1.1'")
        let noteRef = element("book.link.0")
        XCTAssertTrue(noteRef.waitForExistence(slow: 10), "The links aren't listed:\n\(app.debugDescription)")
        XCTAssertEqual(noteRef.elementType, .link, "VoiceOver doesn't read it as a link")

        // The note opens over the page, the page stays.
        noteRef.tap()
        XCTAssertTrue(element("book.note").waitForExistence(slow: 5), "The note didn't open:\n\(app.debugDescription)")
        XCTAssertTrue(element("book.note.text").label.contains("First published in 1865."))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "book-note"
        shot.lifetime = .keepAlways
        add(shot)
        wait(page, "value BEGINSWITH '1.1'")

        // Go to Note opens it in the book; ↩ comes back.
        element("book.note.go").tap()
        wait(element("book.note"), "exists == false")
        let back = element("book.linkReturn")
        XCTAssertTrue(back.waitForExistence(slow: 5), "No way back:\n\(app.debugDescription)")
        wait(page, "NOT (value BEGINSWITH '1.1')")
        back.tap()
        wait(page, "value BEGINSWITH '1.1'")
        wait(back, "exists == false")

        // A link to another chapter.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let chapterLink = element("book.link.1")
        XCTAssertTrue(chapterLink.waitForExistence(slow: 5))
        chapterLink.tap()
        wait(page, "value BEGINSWITH '3.'")
        XCTAssertTrue(back.waitForExistence(slow: 5))
        back.tap()
        wait(page, "value BEGINSWITH '1.1'")
    }
}
