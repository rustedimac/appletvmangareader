import XCTest

/// Apple TV's Play/Pause outside the reader (docs/CONTROLS.md, "Play on
/// posters and chapters"; TESTING_GUIDE CTL-08). On a poster it opens the
/// reader where the series page's Continue would, and Menu goes back to the
/// grid, not the series page. On a chapter row it opens that chapter, like
/// Select. With -demoProgress, Demo Kavita's series 1 (4 chapters) has 2
/// read and chapter 3 at page 6.
final class PlayButtonUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress"]
        app.launch()
    }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private var reader: XCUIElement { app.descendants(matching: .any)["reader.paged"] }
    private var seriesTitle: XCUIElement { app.element("series.title") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format). Focus: \(focusedDescription())", file: file, line: line)
    }

    /// Moves focus toward `element` by comparing frames, like a person
    /// would with the remote (as in `LibraryBrowsingUITests`).
    private func moveFocus(to element: XCUIElement, maxPresses: Int = 40,
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) doesn't exist", file: file, line: line)
        var last: CGRect?
        var stuck = 0
        for _ in 0..<maxPresses {
            Thread.sleep(forTimeInterval: 0.3)
            if isFocused(element) { return }
            let current = focused
            guard current.exists else { continue }
            let a = current.frame, b = element.frame
            stuck = a == last ? stuck + 1 : 0
            last = a
            if b.width == 0 || b.height == 0 || stuck >= 2 { remote.press(.down) }
            else if b.midY > a.maxY { remote.press(.down) }
            else if b.midY < a.minY { remote.press(.up) }
            else if b.midX > a.midX { remote.press(.right) }
            else { remote.press(.left) }
        }
        XCTAssertTrue(isFocused(element), "Couldn't focus \(element). Focus: \(focusedDescription())",
                      file: file, line: line)
    }

    /// Library tab → Demo Kavita → its grid.
    private func openKavitaLibrary() {
        let tab = app.tabBars.buttons["Library"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        let anyTab = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<8 where !anyTab.exists {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.35)
        }
        moveFocus(to: tab, maxPresses: 8)
        let server = app.buttons["library.server.Demo Kavita"]
        moveFocus(to: server)
        remote.press(.select)
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 10))
    }

    // MARK: Tests

    /// Play on a Library poster resumes chapter 3, and Menu goes straight
    /// back to the grid with the same poster focused.
    func testPlayOnPosterResumesAndMenuReturnsToTheGrid() {
        launch()
        openKavitaLibrary()
        let poster = app.buttons["poster.1"]
        moveFocus(to: poster)
        remote.press(.playPause)
        XCTAssertTrue(reader.waitForExistence(timeout: 15), "Play on the poster didn't open the reader")
        // Read to the end of chapter 3 (right to left: Left turns forward).
        let transition = app.descendants(matching: .any)["reader.transition"]
        for _ in 0..<20 where !transition.exists {
            remote.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(transition.waitForExistence(timeout: 5),
                      "never reached a chapter's end: the reader didn't open at chapter 3, page 6")
        remote.press(.menu) // close the reader
        wait(reader, "exists == false")
        XCTAssertTrue(poster.waitForExistence(timeout: 10))
        XCTAssertFalse(seriesTitle.exists, "Menu went to the series page, not back to the grid")
        wait(poster, "hasFocus == true")
        // The reader opened at chapter 3: it is the one now read.
        remote.press(.select)
        XCTAssertTrue(seriesTitle.waitForExistence(timeout: 10))
        moveToChapter(4)
        wait(app.buttons["chapter.1-3"], "value == 'read'", timeout: 15)
        XCTAssertEqual(app.buttons["chapter.1-4"].value as? String, "unread")
    }

    /// Steps down the chapter list row by row: the lazy list builds a row
    /// only once the one above it is near the screen.
    private func moveToChapter(_ number: Int) {
        for i in 2...number { moveFocus(to: app.buttons["chapter.1-\(i)"]) }
    }

    /// Play on a chapter row opens that chapter (as Select does), and Menu
    /// comes back to the series page.
    func testPlayOnChapterRowOpensThatChapter() {
        launch()
        openKavitaLibrary()
        moveFocus(to: app.buttons["poster.1"])
        remote.press(.select)
        XCTAssertTrue(seriesTitle.waitForExistence(timeout: 10))
        let chapter4 = app.buttons["chapter.1-4"]
        moveToChapter(4)
        remote.press(.playPause)
        XCTAssertTrue(reader.waitForExistence(timeout: 15), "Play on the chapter row didn't open the reader")
        // Turn one page so chapter 4 has progress to show afterwards.
        remote.press(.left)
        Thread.sleep(forTimeInterval: 1)
        remote.press(.menu)
        wait(reader, "exists == false")
        XCTAssertTrue(seriesTitle.waitForExistence(timeout: 10), "Menu didn't come back to the series page")
        // Opening chapter 4 started it.
        wait(chapter4, "value != 'unread'", timeout: 15)
    }
}
