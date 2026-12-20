import XCTest

/// Checklist tour: FavoritesShuffle (#534). Collection > Favorites with the
/// demo favorites (`-demoFavorites`: series 1 to 4). Steps, as
/// FavoritesShuffleUITests does: pick Random in the Sort menu; Shuffle
/// deals an order and shows Undo; Undo brings the order back; a second
/// press deals again.
/// Pass when: Posters stay put until you shuffle again; Undo shows.
final class TourFavoritesShuffleUITests: ChecklistTour {
    func testFavoritesShuffle() {
        eachLook(["-demoServers", "-demoFavorites", "-uiTestingTab", "favorites"]) { look in
            let shuffle = app.buttons["favorites.shuffle"]
            XCTAssertTrue(shuffle.waitForExistence(slow: 15), "No Shuffle on Favorites (\(look)):\n\(app.debugDescription)")
            let grid = app.descendants(matching: .any)["favorites.grid"].firstMatch
            XCTAssertTrue(grid.waitForExistence(slow: 8), "No favorites grid (\(look))")
            checkpoint("favorites-default", look)

            // Sort: Random.
            app.buttons["favorites.sort.menu"].tap()
            let random = app.buttons["Random"].firstMatch
            XCTAssertTrue(random.waitForExistence(slow: 5), "No Random in the Sort menu (\(look))")
            random.tap()
            let sortIsRandom = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'random'"),
                                                         object: app.buttons["favorites.sort.menu"])
            XCTAssertEqual(XCTWaiter().wait(for: [sortIsRandom], timeout: 8 * ciSlow), .completed,
                           "Random didn't become the sort (\(look))")
            checkpoint("favorites-random", look)

            // Shuffle: a new order, and Undo offered.
            shuffle.tap()
            XCTAssertTrue(app.buttons["undo.button"].waitForExistence(slow: 5), "No Undo after Shuffle (\(look)):\n\(app.debugDescription)")
            checkpoint("favorites-shuffled", look)

            // Undo brings the order before the shuffle back.
            app.buttons["undo.button"].tap()
            sleep(1)
            checkpoint("favorites-undone", look)

            // Shuffle again deals another order.
            shuffle.tap()
            XCTAssertTrue(app.buttons["undo.button"].waitForExistence(slow: 5), "No Undo after the second Shuffle (\(look))")
            checkpoint("favorites-shuffled-again", look)
        }
    }
}
