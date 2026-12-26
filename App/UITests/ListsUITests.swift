import XCTest

/// Apple TV: Collection > Lists (docs/COLLECTION.md), against the demo
/// lists seeded by `-demoLists` (`AppModel.installDemoLists`): "Weekend
/// Reads" holds series 2, 5 and 1 in that order, "Try Next" holds 6.
final class ListsUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication.launched(tab: "lists", extra: ["-demoServers", "-demoFavorites", "-demoLists"])
    }

    func testListsOpenInListOrderAndShuffle() {
        let weekend = app.buttons["lists.list.Weekend Reads"]
        XCTAssertTrue(weekend.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
        XCTAssertEqual(weekend.value as? String, "3 series")
        XCTAssertTrue(app.buttons["lists.new"].exists)

        select(weekend)
        let grid = app.element("list.grid")
        XCTAssertTrue(grid.waitForExistence(timeout: 8), "The list's page didn't open")
        XCTAssertEqual(grid.value as? String, "2,5,1", "Not in list order")
        XCTAssertEqual(app.buttons["list.start"].value as? String, "2", "Start Reading opens the first series")

        // Shuffle switches the list to Random and keeps every series.
        let menu = app.buttons["list.sort.menu"]
        XCTAssertEqual(menu.value as? String, "listOrder")
        // The page opens on Start Reading; the sort row is below it.
        focus(menu, .down)
        select(app.buttons["list.sort.shuffle"], .right)
        let random = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'random'"), object: menu)
        XCTAssertEqual(XCTWaiter().wait(for: [random], timeout: 8), .completed, "Shuffle didn't switch to Random")
        XCTAssertEqual((grid.value as? String ?? "").split(separator: ",").sorted(), ["1", "2", "5"])

        // Menu goes back to the lists.
        remote.press(.menu)
        XCTAssertTrue(weekend.waitForExistence(timeout: 8), "Menu didn't go back to Lists")
    }

    /// Adding a series that isn't a favorite (5) to a list asks "Also Add
    /// to Favorites?"; Add to Favorites favorites it. Light and Dark shots.
    func testAddingToAListOffersFavorites() {
        for appearance in ["light", "dark"] {
            app.terminate()
            app = XCUIApplication.launched(tab: "lists", extra: ["-demoServers", "-demoFavorites", "-demoLists",
                                                                 "-uiTestingListFavoriteOffer",
                                                                 "-uiTestingAppearance", appearance])
            let weekend = app.buttons["lists.list.Weekend Reads"]
            XCTAssertTrue(weekend.waitForExistence(timeout: 15), "No lists:\n\(app.debugDescription)")
            select(weekend)
            let poster = app.buttons["poster.5"]
            XCTAssertTrue(poster.waitForExistence(timeout: 8), "The list's page didn't open")
            focus(app.buttons["poster.2"], .down)
            focus(poster, .right)
            remote.press(.select, forDuration: 1.5)
            select(menuItem("listMenu", "Add to List"))
            select(menuItem("listMenu.list.Try Next", "Try Next"))
            let alert = app.alerts["Also Add to Favorites?"]
            XCTAssertTrue(alert.waitForExistence(timeout: 5), "No offer after adding:\n\(app.debugDescription)")
            Thread.sleep(forTimeInterval: 0.6)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "list-favorite-offer-\(appearance)"
            shot.lifetime = .keepAlways
            add(shot)
            select(alert.buttons["Add to Favorites"].firstMatch)
            XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
            remote.press(.select, forDuration: 1.5)
            XCTAssertTrue(menuItem("poster.menu.favorite", "Unfavorite").waitForExistence(timeout: 5))
            XCTAssertEqual(menuItem("poster.menu.favorite", "Unfavorite").label, "Unfavorite", "Series 5 wasn't favorited")
        }
    }

    /// A menu item by identifier, or by title when the menu doesn't carry
    /// identifiers through.
    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label == %@", identifier, title)).firstMatch
    }
}
