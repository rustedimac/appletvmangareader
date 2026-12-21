import XCTest

/// Checklist tour: HomeSeeAll (#375). Steps: Home's Newly Added header
/// (checkpoint), See All on its title line, the full-screen grid it opens
/// once loaded (checkpoint), then Back to Home (checkpoint). Navigation and
/// assertions as in `HomeSeeAllUITests` (`checkSeeAll`).
/// Pass when: See All on the title line, ends on the right margin; opens the row as a full-screen grid.
final class TourHomeSeeAllUITests: ChecklistTour {
    func testHomeSeeAll() {
        eachLook(["-demoServers"]) { look in
            let title = app.staticTexts["shelf.newlyAdded"]
            XCTAssertTrue(title.waitForExistence(slow: 15), "no Newly Added row (\(look))")
            checkpoint("home", look)
            let seeAll = app.buttons["shelf.seeAll.newlyAdded"]
            XCTAssertTrue(seeAll.exists, "no See All on Newly Added (\(look))")
            seeAll.tap()
            let grid = app.descendants(matching: .any)["homeGrid.newlyAdded"]
            XCTAssertTrue(grid.waitForExistence(slow: 10), "See All didn't open the grid (\(look))")
            // The longer list has come in once the spinner is gone.
            let loading = app.descendants(matching: .any)["homeGrid.loading"]
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: loading)
            XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 20 * ciSlow), .completed,
                           "the grid never finished loading (\(look))")
            checkpoint("see-all-grid", look)
            let back = app.backButton()
            XCTAssertTrue(back.exists, "No back button on the grid (\(look))")
            back.tap()
            XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(slow: 10), "Back didn't return to Home (\(look))")
            checkpoint("home-after-back", look)
        }
    }
}
