import XCTest

/// SER-02: a chapter row's full swipe to the right marks it read, and on a
/// read chapter unread (John, 2026-12-13), with the system's swipe action:
/// nothing stays open and nothing downloads.
final class ChapterSwipeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemo",
                               "-uiTestingOpenLink", "series:Demo Kavita:11"]
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
    }

    private func expectValue(_ row: XCUIElement, _ value: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 10 * ciSlow), .completed,
                       "Expected \"\(value)\", got \"\(String(describing: row.value ?? ""))\"", file: file, line: line)
    }

    func testFullSwipeMarksReadThenUnread() {
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.' AND value == 'unread'"))
        let first = rows.firstMatch
        XCTAssertTrue(first.scrolledIntoView(in: app), "No unread chapter row")
        let row = app.buttons[first.identifier]
        let download = app.descendants(matching: .any).matching(identifier: "chapterDownload.\(row.identifier.dropFirst("chapter.".count))").firstMatch
        let downloadBefore = download.exists ? download.value as? String : nil

        row.fullSwipeRight()
        expectValue(row, "read")
        XCTAssertFalse(app.buttons["chapter.swipe.unread"].exists, "The swipe left its button showing")
        XCTAssertTrue(app.buttons["series.title"].exists, "The swipe opened the chapter")

        row.fullSwipeRight()
        expectValue(row, "unread")
        XCTAssertFalse(app.buttons["chapter.swipe.read"].exists, "The swipe left its button showing")
        if let downloadBefore {
            XCTAssertEqual(download.value as? String, downloadBefore, "The swipe changed the download")
        }
    }
}

extension XCUIElement {
    /// Swipes a row right, from near its leading edge to past its trailing
    /// edge: a full swipe.
    func fullSwipeRight() {
        let from = coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        let to = coordinate(withNormalizedOffset: CGVector(dx: 1.2, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
    }
}
