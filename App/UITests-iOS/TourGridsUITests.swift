import XCTest

/// Checklist tour: Grids (#497 #444). Steps: Library, Demo Kavita's library
/// with eleven series (checkpoint of the grid from the top), then the A–Z
/// index in the grid layout: sliding from E to T (checkpoint). Navigation
/// as in `GridAlignmentUITests.checkLastRow`; the index touch as in
/// `BrowseBarUITests.testIndexJumpsInTheGridLayoutByTouch`.
/// Not driven by any existing test: the full length of the grid at once,
/// and the absence of a system index over A–Z; this tour does not check them.
/// Pass when: Fills from the top left; full length at once; no system index over A–Z.
final class TourGridsUITests: ChecklistTour {
    func testGrids() {
        eachLook(["-demoServers", "-demoSeriesCount", "11"]) { look in
            let inBar = app.tabBars.buttons["Library"]
            let library = inBar.exists ? inBar : app.buttons.matching(NSPredicate(format: "label == 'Library'")).firstMatch
            XCTAssertTrue(library.waitForExistence(slow: 15), "No Library tab (\(look))")
            library.tap()
            let server = app.buttons["library.server.Demo Kavita"]
            XCTAssertTrue(server.waitForExistence(slow: 10), "No server list (\(look))")
            server.tap()
            XCTAssertTrue(app.buttons["poster.1"].waitForExistence(slow: 10), "No posters (\(look))")
            sleep(1)
            checkpoint("grid-top", look)

            let index = app.descendants(matching: .any)["library.jump"].firstMatch
            XCTAssertTrue(index.waitForExistence(slow: 5), "No A–Z index (\(look)):\n\(app.debugDescription)")
            indexPoint("E").press(forDuration: 0.1, thenDragTo: indexPoint("T"))
            sleep(1)
            checkpoint("grid-slid", look)
        }
    }

    /// A point on an index letter, 2 pt left of its centre (the centre
    /// itself can fall on the grid's scroll view on iPad).
    private func indexPoint(_ letter: String) -> XCUICoordinate {
        let frame: CGRect = app.descendants(matching: .any)["library.jump.\(letter)"].firstMatch.frame
        return app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - 2, dy: frame.midY))
    }
}
