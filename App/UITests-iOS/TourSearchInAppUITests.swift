import XCTest

/// Checklist tour: SearchInApp (#265). Steps: a poster on Home opens its
/// series page, a tap on the title, Search in App (checkpoint), then Back
/// (checkpoint). Navigation and assertions as in `SeriesLookupUITests`
/// (`testTitleOffersAppAndWebSearch`, `assertResultsOnPage`).
/// Pass when: Results open over the series page; Back returns to it.
final class TourSearchInAppUITests: ChecklistTour {
    func testSearchInApp() {
        eachLook(["-demoServers"]) { look in
            let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home (\(look))")
            poster.tap()
            let title = app.buttons["series.title"]
            XCTAssertTrue(title.waitForExistence(slow: 10), "No series page (\(look))")
            title.tap()
            let inApp = app.buttons["Search in App"]
            XCTAssertTrue(inApp.waitForExistence(slow: 5), "No Search in App choice (\(look))")
            checkpoint("title-choices", look)
            inApp.tap()
            let results = app.descendants(matching: .any)["seriesQuery"]
            XCTAssertTrue(results.waitForExistence(slow: 10), "Search in App didn't open the results (\(look))")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'shelf.search.'"))
                .firstMatch.waitForExistence(slow: 15), "No search results (\(look))")
            checkpoint("search-results", look)
            let back = app.backButton()
            XCTAssertTrue(back.exists, "No back button on the results (\(look))")
            back.tap()
            XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 5), "Back didn't return to the series page (\(look))")
            checkpoint("series-after-back", look)
        }
    }
}
