import XCTest

/// BOK-36 on iPhone and iPad: a section set right to left
/// (`<html dir="rtl">`), as Arabic and Hebrew books are. The demo book's
/// first section is made-up Arabic sentences over several pages
/// (`-readerBookRightToLeft`). Screenshots are kept for the visual check.
final class BookRightToLeftUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private var page: XCUIElement { app.descendants(matching: .any)["book.page"] }

    private func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'book.block.' AND label CONTAINS %@", words)).firstMatch
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookRightToLeft"] + extra
        app.launch()
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load:\n\(app.debugDescription)")
        wait("value == '1.1'", "The book didn't open on its first page")
    }

    private func wait(_ format: String, _ message: String) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: page)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 8 * ciSlow), .completed,
                       "\(message): \(String(describing: page.value))")
    }

    private func tap(_ x: CGFloat) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Every page of the section opens before the next section does, the
    /// last one with the section's last words, and the text starts on the
    /// right.
    func testEveryPageOpens() {
        launch()
        let short = text("صباح الخير")
        XCTAssertTrue(short.waitForExistence(slow: 8), "No text on the first page")
        XCTAssertGreaterThan(short.frame.minX, app.windows.firstMatch.frame.midX, "A short line isn't on the right")
        shot("book-right-to-left-1")
        let first = app.descendants(matching: .any)["book.block.0"]
        XCTAssertTrue(first.label.hasPrefix("في الصباح"), "The first page's text doesn't start the section: \(first.label)")
        let start = first.frame.minY, words = first.label
        tap(0.9)
        wait("value == '1.2'", "The section's second page didn't open")
        // The first page starts below its paragraph's margin; the second
        // goes on at the very top, and its text for VoiceOver with it.
        let next = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", words), object: first)
        XCTAssertEqual(XCTWaiter().wait(for: [next], timeout: 8 * ciSlow), .completed, "The second page has the first one's text")
        XCTAssertLessThan(first.frame.minY, start, "The second page's text doesn't start at its first line")
        shot("book-right-to-left-2")
        for _ in 0..<40 {
            guard let at = page.value as? String, at.hasPrefix("1.") else { break }
            tap(0.9)
            wait("value != '\(at)'", "The page didn't turn")
        }
        wait("value == '2.1'", "The next section didn't follow")
        tap(0.1)
        wait("value BEGINSWITH '1.' AND value != '1.1'", "Back didn't open the section's last page")
        XCTAssertTrue(text("النهاية").waitForExistence(slow: 8), "The last page doesn't end the section")
        shot("book-right-to-left-last")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        shot("book-right-to-left-landscape")
    }

    /// A fixed-layout page that says it's right to left is whole on screen.
    func testFixedPageStaysOnScreen() {
        launch(["-readerBookFixed"])
        let line = text("having nothing to do")
        XCTAssertTrue(line.waitForExistence(slow: 8), "No text on the page")
        shot("book-right-to-left-fixed")
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(line.frame.minX, screen.minX, "The page starts left of the screen")
        XCTAssertLessThanOrEqual(line.frame.maxX, screen.maxX, "The page ends right of the screen")
    }
}
