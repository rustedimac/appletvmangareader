import XCTest

/// Checklist tour: ChapterRows (#416 #409). Steps: Demo Suwayomi's series 1
/// with `-demoLongText` (checkpoint of its chapter rows), then a long press
/// on the row with a cut-off title (checkpoint of the menu). Navigation and
/// assertions as in `FullTextUITests.testChapterRowLongPressShowsWholeText`.
/// Not driven by any existing test: the date at the start of each row, and
/// a left swipe that shows Download (or Delete); this tour does not do them.
/// Pass when: Rows lead with the date; long press shows the whole text; swipe shows a Download (or Delete) button.
final class TourChapterRowsUITests: ChecklistTour {
    func testChapterRows() {
        eachLook(["-demoServers", "-demoReleases", "-demoLongText", "-uiTestingOpenLink", "series:Demo Suwayomi:1"]) { look in
            XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page (\(look))")
            let row = app.buttons["chapter.1-1H"]
            XCTAssertTrue(row.waitForExistence(slow: 10), "No chapter row (\(look))")
            // Well clear of the tab bar, so the press lands on the row.
            let bar = app.tabBars.firstMatch
            for _ in 0..<6 where !row.isHittable || (bar.exists && row.frame.maxY > bar.frame.minY - 40) {
                app.swipeUp()
            }
            checkpoint("chapter-rows", look)

            row.press(forDuration: 1.2)
            // Menu items show their label, not always their identifier.
            let copy = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == 'fullText.copy' OR label == 'Copy Text'")).firstMatch
            XCTAssertTrue(copy.waitForExistence(slow: 5), "The long-press menu has no Copy for the whole text (\(look)):\n\(app.debugDescription)")
            XCTAssertTrue(app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'After the Lantern Festival'")).firstMatch.exists,
                "The menu doesn't show the whole chapter title (\(look))")
            checkpoint("chapter-long-press", look)
        }
    }
}
