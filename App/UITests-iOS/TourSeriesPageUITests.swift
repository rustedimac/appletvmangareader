import XCTest

/// Checklist tour: SeriesPage (#484). Steps: a poster on Home opens its
/// series page with `-demoManyTags` (checkpoint: Favorite, the "…" button,
/// Continue and the round download button), then the tags and description
/// (checkpoint). Controls as in `LargeScreenLayoutUITests.testSeriesActionsLineUp`
/// and `testSeriesTagsCollapseToThree`.
/// Pass when: Heart and … in the top bar; round download button beside Continue; 3 tags then +N; description 3 lines.
final class TourSeriesPageUITests: ChecklistTour {
    func testSeriesPage() {
        eachLook(["-demoServers", "-demoManyTags"]) { look in
            let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home (\(look))")
            poster.tap()
            XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(slow: 10), "No series page (\(look)):\n\(app.debugDescription)")
            XCTAssertTrue(app.buttons["series.more"].waitForExistence(slow: 10), "No More button (\(look))")
            XCTAssertTrue(app.buttons["series.continue"].waitForExistence(slow: 10), "No Continue button (\(look))")
            XCTAssertTrue(app.buttons["series.download"].exists, "No download button beside Continue (\(look))")
            checkpoint("series-actions", look)
            XCTAssertTrue(app.buttons["series.tags.more"].waitForExistence(slow: 10), "No +N after the tags (\(look))")
            XCTAssertTrue(app.staticTexts["series.synopsis"].waitForExistence(slow: 10), "No description (\(look))")
            checkpoint("series-tags-description", look)
        }
    }
}
