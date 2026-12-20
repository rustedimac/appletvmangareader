import XCTest

/// Checklist tour: cover tags (#297). Home's Continue Reading row and a
/// library grid, where every demo cover carries a format tag and a
/// percentage. Pass when: format tag left, percentage right, never
/// overlapping, even padding (`CoverTagsUITests` asserts the geometry).
final class TourCoverTagsUITests: ChecklistTour {
    func testCoverTags() {
        eachLook(["-demoServers", "-demoProgress", "-demoContinueReading", "-demoCoverTags"]) { look in
            XCTAssertTrue(app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.coverPercent.'")).firstMatch
                .waitForExistence(slow: 15), "No cover tags on Home (\(look))")
            checkpoint("home", look)
            let library = app.tabBars.buttons["Library"].exists ? app.tabBars.buttons["Library"]
                : app.buttons.matching(NSPredicate(format: "label == 'Library'")).firstMatch
            library.tap()
            let server = app.buttons["library.server.Demo Kavita"]
            XCTAssertTrue(server.waitForExistence(slow: 10), "No server list (\(look))")
            server.tap()
            sleep(2)
            checkpoint("library", look)
        }
    }
}
