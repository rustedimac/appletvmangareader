import XCTest

/// BOK-15 on Apple TV: picture zoom in the book reader
/// (App/Sources/Reader/Book/BookTVPictureZoom.swift). Holding Select on a
/// page with a picture zooms it to its first view; clicks step 1.5x, 2x and
/// back; Back returns to the same page. On a page without pictures a hold
/// does nothing. The book is the demo Alice with the code-drawn test plates
/// (`-readerBookImages`): section 2 has plate 1 and an ornament.
final class BookPictureZoomTVUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var page: XCUIElement { element("book.page") }
    private var zoom: XCUIElement { element("book.pictureZoom") }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookImages"]
        app.launch()
        XCTAssertTrue(page.waitForExistence(timeout: 15), "The book didn't load")
        wait(page, "value == '1.1'")
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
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

    /// Turns to the page with plate 1 (section 2) and zooms it.
    private func zoomPlate() -> String {
        for _ in 0..<20 where !((page.value as? String) ?? "").hasPrefix("2.") {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.4)
        }
        for _ in 0..<3 {
            remote.press(.select, forDuration: 1)
            if zoom.waitForExistence(timeout: 2) { break }
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(zoom.exists, "Holding Select on section 2 didn't zoom its plate:\n\(app.debugDescription)")
        return (page.value as? String) ?? ""
    }

    func testHoldZoomsClicksStepAndBackReturns() {
        launch()
        let at = zoomPlate()
        wait(zoom, "value == 'step 0'")
        shot("book-picture-zoom-tv-fit")
        remote.press(.select)
        wait(zoom, "value == 'step 1'")
        remote.press(.select)
        wait(zoom, "value == 'step 2'")
        shot("book-picture-zoom-tv-2x")
        remote.press(.select)
        wait(zoom, "value == 'step 0'")
        // One picture on the page (the ornament doesn't count): left and
        // right stay on it, and don't turn the page underneath.
        remote.press(.right)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(zoom.exists, "Right left the zoom")
        remote.press(.menu)
        wait(zoom, "exists == false")
        wait(page, "value == '\(at)'")
        XCTAssertTrue(element("book.reader").exists, "Back closed the book")
    }

    func testHoldOnATextPageDoesNothing() {
        launch()
        remote.press(.select, forDuration: 1)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(zoom.exists, "A hold on a page without pictures zoomed")
        wait(page, "value == '1.1'")
    }
}
