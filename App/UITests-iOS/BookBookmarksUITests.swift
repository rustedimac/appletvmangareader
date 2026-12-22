import XCTest

/// BOK-29: a book bookmark keeps its place in the text. The top bar's
/// bookmark button marks the page in view; a bigger text size and turning
/// sideways and back still show the bookmarked text; the next page isn't
/// bookmarked.
final class BookBookmarksUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    func testBookmarkKeepsItsTextAcrossSizesAndOrientation() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"]
        app.launch()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load")
        page.swipeLeft()
        wait(page, "value BEGINSWITH '1.2'")

        let bookmark = element("reader.chrome.bookmark")
        XCTAssertTrue(bookmark.waitForExistence(slow: 10), "No bookmark button on a book page")
        wait(bookmark, "label == 'Bookmark This Page'")
        bookmark.tap()
        XCTAssertFalse(element("reader.notice").waitForExistence(timeout: 1), "The button says it; no notice shows")
        wait(bookmark, "label == 'Remove Bookmark'")

        // Bigger text: the pages are cut again, the same text stays in view.
        element("reader.chrome.options").tap()
        let larger = element("book.menu.size.larger")
        XCTAssertTrue(larger.waitForExistence(slow: 5), "The options didn't open")
        larger.tap()
        larger.tap()
        // iPhone: a sheet, pulled down; iPad: a popover, closed by a tap beside it.
        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        if UIDevice.current.userInterfaceIdiom == .pad {
            origin.withOffset(CGVector(dx: 12, dy: window.frame.midY)).tap()
        } else {
            // Pulled down from just above its first row.
            let top = max(window.frame.minY + 60, larger.frame.minY - 40)
            origin.withOffset(CGVector(dx: window.frame.midX, dy: top))
                .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: window.frame.midX, dy: window.frame.maxY - 10)))
        }
        wait(larger, "exists == false")
        wait(bookmark, "label == 'Remove Bookmark'", timeout: 15)

        // Sideways and back.
        XCUIDevice.shared.orientation = .landscapeLeft
        wait(bookmark, "label == 'Remove Bookmark'", timeout: 15)
        XCUIDevice.shared.orientation = .portrait
        wait(bookmark, "label == 'Remove Bookmark'", timeout: 15)

        page.swipeLeft()
        wait(bookmark, "label == 'Bookmark This Page'")
        page.swipeRight()
        wait(bookmark, "label == 'Remove Bookmark'")
        bookmark.tap()
        wait(bookmark, "label == 'Bookmark This Page'")
    }

    /// BOK-28: the Chapters panel's bookmark button lists the book's
    /// bookmarks and highlights; a row opens its page.
    func testListOpensABookmark() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"]
        app.launch()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load")
        page.swipeLeft()
        wait(page, "value BEGINSWITH '1.2'")
        let bookmark = element("reader.chrome.bookmark")
        XCTAssertTrue(bookmark.waitForExistence(slow: 10))
        bookmark.tap()
        wait(bookmark, "label == 'Remove Bookmark'")
        page.swipeRight()
        wait(page, "value BEGINSWITH '1.1'")

        element("book.bar.chapters").tap()
        element("book.chapters.marks").tap()
        XCTAssertTrue(element("book.marksPanel").waitForExistence(slow: 5), "The list didn't open")
        wait(element("book.marks.label"), "label == '1 bookmark · 0 highlights'")
        element("book.marks.0").tap()
        wait(page, "value BEGINSWITH '1.2'")
        wait(element("book.marksPanel"), "exists == false")
        wait(bookmark, "label == 'Remove Bookmark'")
    }
}
