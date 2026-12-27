import XCTest

/// iPhone and iPad: a note on a bookmark from Collection > Bookmarks, shown
/// under the row and found by the search box (docs/COLLECTION.md).
final class BookmarkNotesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-uiTestingTab", "bookmarks"]
        app.launch()
    }

    func testAddNoteThenFindItBySearching() {
        let row = app.buttons["bookmark.1-2.4"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "No bookmarks:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["bookmark.2-1.0"].exists)

        app.buttons["bookmark.note.1-2.4"].tap()
        let field = app.descendants(matching: .any)["bookmarkNote.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(slow: 5), "The note editor didn't open")
        field.tap()
        field.typeText("Harbor chase")
        app.buttons["bookmarkNote.close"].tap()
        let noted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Harbor chase'"), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [noted], timeout: 5 * ciSlow), .completed, "The note isn't under the row: \(row.label)")

        let search = app.textFields["bookmarks.search"]
        XCTAssertTrue(search.exists)
        search.tap()
        search.typeText("chase")
        XCTAssertTrue(row.waitForExistence(slow: 5))
        XCTAssertTrue(waitForGone(app.buttons["bookmark.2-1.0"]), "Search didn't filter by the note")

        app.buttons["bookmarks.search.clear"].tap()
        XCTAssertTrue(app.buttons["bookmark.2-1.0"].waitForExistence(slow: 5), "Clearing the search didn't bring rows back")
    }

    /// A series locked since it was bookmarked: only the server says so, and
    /// the bookmark asks for the PIN (1111) before the reader opens.
    func testABookmarkOfASeriesLockedSinceAsksForThePIN() {
        app.launchArguments += ["-demoLockedSince", "-uiTestingSeed", "blurred"]
        app.launch()
        let row = app.buttons["bookmark.3-1.1"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "No bookmark in series 3:\n\(app.debugDescription)")
        row.tap()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["pin.title"].firstMatch.waitForExistence(slow: 10), "The bookmark opened without the PIN")
        XCTAssertFalse(any["reader.paged"].firstMatch.exists)
        for _ in 0..<4 { app.buttons["pin.key.1"].tap() }
        XCTAssertTrue(any["reader.paged"].firstMatch.waitForExistence(slow: 15), "The PIN didn't open the reader")
    }

    /// The same bookmark's Go to Series: the page asks once it's loaded.
    func testTheSeriesPageOfASeriesLockedSinceAsksForThePIN() {
        app.launchArguments += ["-demoLockedSince", "-uiTestingSeed", "blurred"]
        app.launch()
        let row = app.buttons["bookmark.3-1.1"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "No bookmark in series 3:\n\(app.debugDescription)")
        row.press(forDuration: 1.2)
        let goTo = app.buttons["Go to Series"]
        XCTAssertTrue(goTo.waitForExistence(slow: 5), "No menu on the row")
        goTo.tap()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["pin.title"].firstMatch.waitForExistence(slow: 10), "The series page opened without the PIN")
        for _ in 0..<4 { app.buttons["pin.key.1"].tap() }
        XCTAssertTrue(any["series.title"].firstMatch.waitForExistence(slow: 10), "The PIN didn't open the series")
    }

    /// A folding iPhone held open wide: a tap shows the bookmarked page right
    /// of the fold, and Open there opens the reader, which stays open as the
    /// phone turns.
    func testABookmarkShowsItsPageAtTheFold() {
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launchArguments += ["-uiTestingFold", "flat"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        let row = app.buttons["bookmark.1-2.4"], open = app.buttons["bookmarkPane.open"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "No bookmarks:\n\(app.debugDescription)")
        row.tap()
        let page = app.descendants(matching: .any)["bookmarkPane.page"].firstMatch
        XCTAssertTrue(page.waitForExistence(slow: 10), "No page on the right:\n\(app.debugDescription)")
        let fold = app.windows.firstMatch.frame.midX
        XCTAssertLessThan(row.frame.maxX, fold)
        XCTAssertGreaterThan(page.frame.minX, fold)
        XCTAssertEqual(open.label, "Open Page 5")
        XCTAssertTrue(open.isHittable, "Open is off the screen: \(open.frame)")
        open.tap()
        let reader = app.descendants(matching: .any)["reader.paged"].firstMatch
        XCTAssertTrue(reader.waitForExistence(slow: 15), "The reader didn't open")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertFalse(reader.waitForNonExistence(timeout: 3 * ciSlow), "Turning the phone closed the reader")
    }

    /// History's search box (FAV-30) narrows the list by title or server;
    /// a search with no match says so, and clearing it brings the rows back.
    func testHistorySearch() {
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoHistory", "-uiTestingTab", "history"]
        app.launch()
        let any = app.descendants(matching: .any)
        let ember = any["history.1"], harbor = any["history.2"]
        XCTAssertTrue(ember.waitForExistence(slow: 15), "No History:\n\(app.debugDescription)")
        XCTAssertTrue(harbor.exists)
        let search = app.textFields["history.search"]
        XCTAssertLessThan(search.frame.maxY, ember.frame.minY, "The search box isn't over the list")
        search.tap()
        search.typeText("harbor kavita")
        XCTAssertTrue(waitForGone(ember), "Search didn't filter by title and server")
        XCTAssertTrue(harbor.exists, "Search lost the series it names")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "history-search"
        shot.lifetime = .keepAlways
        add(shot)
        search.typeText(" nowhere")
        XCTAssertTrue(any["history.noMatch"].waitForExistence(slow: 5), "No message when nothing matches")
        app.buttons["history.search.clear"].tap()
        XCTAssertTrue(ember.waitForExistence(slow: 5), "Clearing the search didn't bring rows back")
    }

    private func waitForGone(_ element: XCUIElement) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [gone], timeout: 5 * ciSlow) == .completed
    }
}
