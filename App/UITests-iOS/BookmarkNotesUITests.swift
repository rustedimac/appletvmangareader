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

    private func waitForGone(_ element: XCUIElement) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [gone], timeout: 5 * ciSlow) == .completed
    }
}
