import XCTest

/// IOS-87: Share Book… (docs/BOOKS-AND-PDF.md, "Share Book…") with
/// `-downloadsDemoBooks`: every demo chapter is an EPUB that the demo server
/// hands out whole (the opening of "Alice's Adventures in Wonderland",
/// public domain, built in code). The chapter hold menu and the book
/// reader's options both open the system share sheet with the book file.
/// Screenshots of the share sheet are attached (kept).
final class ShareBookUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemoBooks"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var posters: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label == %@", identifier, title)).firstMatch
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The first book chapter on the first series page.
    private func openFirstBookSeries(file: StaticString = #filePath, line: UInt = #line) -> String {
        XCTAssertTrue(posters.firstMatch.waitForExistence(slow: 15), "No posters on Home", file: file, line: line)
        posters.firstMatch.tap()
        let control = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'")).firstMatch
        XCTAssertTrue(control.waitForExistence(slow: 10), "No book chapters on the series page", file: file, line: line)
        return String(control.identifier.dropFirst("chapterDownload.".count))
    }

    private func expectShareSheet(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let shown = sheet.waitForExistence(slow: 15) || app.navigationBars["UIActivityContentView"].waitForExistence(slow: 2)
        XCTAssertFalse(element("bookShare.failed").exists, "Share Book… showed an error:\n\(app.debugDescription)",
                       file: file, line: line)
        XCTAssertTrue(shown || app.buttons["Copy"].exists, "Share Book… didn't open the share sheet:\n\(app.debugDescription)",
                      file: file, line: line)
        sleep(1)
        attach(name)
    }

    /// A book chapter's hold menu has Share Book…, which opens the share
    /// sheet with the EPUB (a picture chapter has none; `-downloadsDemo`
    /// series have no Share Book… because their chapters aren't books).
    func testHoldMenuSharesTheBook() {
        let id = openFirstBookSeries()
        app.buttons["chapter.\(id)"].press(forDuration: 1.2)
        let share = menuItem("chapter.menu.shareBook", "Share Book…")
        XCTAssertTrue(share.waitForExistence(slow: 5), "No Share Book… in the hold menu:\n\(app.debugDescription)")
        share.tap()
        expectShareSheet("Share Book from the hold menu")
    }

    /// The book reader's options have the share button at the header's
    /// trailing end, where the image reader has Share Page. The demo server
    /// can't open a book online, so the chapter is downloaded first, which
    /// also shares the copy saved on the device.
    func testBookReaderOptionsShareTheBook() {
        let id = openFirstBookSeries()
        let control = element("chapterDownload.\(id)")
        control.tap()
        let downloaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "downloaded"), object: control)
        XCTAssertEqual(XCTWaiter().wait(for: [downloaded], timeout: 20 * ciSlow), .completed,
                       "The chapter didn't download: \(String(describing: control.value))")
        app.buttons["chapter.\(id)"].tap()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 20), "The book didn't load")
        let options = app.buttons["reader.chrome.options"]
        XCTAssertTrue(options.waitForExistence(slow: 10), "No options button")
        options.tap()
        XCTAssertTrue(element("book.menu").waitForExistence(slow: 5), "Options didn't open")
        let share = app.buttons["book.menu.shareBook"]
        XCTAssertTrue(share.waitForExistence(slow: 5), "No Share Book in the book reader's options")
        attach("Book reader options with Share Book")
        share.tap()
        expectShareSheet("Share Book from the book reader")
    }
}
