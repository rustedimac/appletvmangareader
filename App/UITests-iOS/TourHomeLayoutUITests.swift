import XCTest

/// Checklist tour: HomeLayout (#417). Steps: Home with `-demoContinueReading`
/// (checkpoint), Customize Home (checkpoint: its row switches), Back to
/// Home, then See All on Newly Added, its grid/list switch flipped to List
/// (checkpoint), and Back. Navigation as in `ReportedIssuesUITests`
/// (`testCustomizeHomeFitsTheScreen`) and `HomeSeeAllUITests`
/// (`testLayoutSwitchShowsListAndIsRemembered`). Poster Size is not driven
/// by any existing test, so this tour does not open it.
/// Pass when: List is no longer a poster size; See All switches between grid and list; Continue Reading stays one row.
final class TourHomeLayoutUITests: ChecklistTour {
    func testHomeLayout() {
        eachLook(["-demoServers", "-demoContinueReading"]) { look in
            XCTAssertTrue(app.staticTexts["shelf.continueReading"].waitForExistence(slow: 15), "no Continue Reading row (\(look))")
            checkpoint("home", look)

            let customize = app.buttons["home.customize"]
            for _ in 0..<8 where !(customize.exists && customize.isHittable) {
                app.swipeUp()
            }
            XCTAssertTrue(customize.isHittable, "Customize Home not reachable (\(look)):\n\(app.debugDescription)")
            customize.tap()
            XCTAssertTrue(app.switches["homeLayout.toggle.continueReading"].waitForExistence(slow: 5),
                          "No row switches in Customize Home (\(look))")
            checkpoint("customize-home", look)
            let back = app.backButton()
            XCTAssertTrue(back.exists, "No back button in Customize Home (\(look))")
            back.tap()

            let seeAll = app.buttons["shelf.seeAll.newlyAdded"]
            for _ in 0..<8 where !(seeAll.exists && seeAll.isHittable) {
                app.swipeUp()
            }
            XCTAssertTrue(seeAll.exists, "no See All on Newly Added (\(look))")
            seeAll.tap()
            let layout = app.buttons["homeGrid.layout"]
            XCTAssertTrue(layout.waitForExistence(slow: 10), "no grid/list switch (\(look))")
            layout.tap()
            XCTAssertTrue(app.descendants(matching: .any)["series.list"].waitForExistence(slow: 10), "List didn't show (\(look))")
            checkpoint("see-all-list", look)
            let back2 = app.backButton()
            XCTAssertTrue(back2.exists, "No back button on See All (\(look))")
            back2.tap()
            XCTAssertTrue(app.staticTexts["shelf.continueReading"].waitForExistence(slow: 10), "Home lost Continue Reading (\(look))")
            checkpoint("home-after-see-all", look)
        }
    }
}
