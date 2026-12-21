import XCTest

/// Checklist tour: ChapterMenus (#315). Steps: a series page opened with
/// `-uiTestingOpenLink` (Demo Kavita's series 11, as in `ChapterSwipeUITests`),
/// an unread chapter row (checkpoint), then a long press on it (checkpoint).
/// Menu items as in `LargeScreenLayoutUITests.testChapterDownloadTargetIsTheRowsTrailingEnd`.
/// Pass when: Mark as Read, Mark as Unread, Mark Previous as Read; no Mark Series as Unread.
final class TourChapterMenusUITests: ChecklistTour {
    func testChapterMenus() {
        eachLook(["-demoServers", "-downloadsDemo", "-uiTestingOpenLink", "series:Demo Kavita:11"]) { look in
            XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page (\(look))")
            let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.' AND value == 'unread'"))
            let first = rows.firstMatch
            XCTAssertTrue(first.scrolledIntoView(in: app), "No unread chapter row (\(look))")
            checkpoint("chapter-rows", look)
            let row = app.buttons[first.identifier]
            row.press(forDuration: 1.2)
            // The menu items show their label, not always their identifier.
            let item = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.menu.' OR label == 'Mark as Read'")).firstMatch
            XCTAssertTrue(item.waitForExistence(slow: 5), "No long-press menu on a chapter row (\(look)):\n\(app.debugDescription)")
            checkpoint("chapter-long-press", look)
        }
    }
}
