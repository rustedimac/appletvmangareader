import XCTest

/// iPhone and iPad: the Sort icon in Collection's bar (docs/COLLECTION.md),
/// against the demo favorites (`-demoFavorites`, series 1 to 4): plain
/// fields, one order button that leaves the menu open, and Random, which
/// has Shuffle Again in its place. Screenshots in Light and Dark.
final class FavoritesShuffleUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ appearance: String) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-uiTestingTab", "favorites",
                               "-uiTestingAppearance", appearance]
        app.launch()
        XCTAssertTrue(app.buttons["favorites.sort.menu"].waitForExistence(timeout: 15),
                      "No Sort on Favorites:\n\(app.debugDescription)")
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format):\n\(app.debugDescription)", file: file, line: line)
    }

    private func pick(_ title: String) {
        app.buttons["favorites.sort.menu"].tap()
        let item = app.buttons[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "No \(title) in the Sort menu:\n\(app.debugDescription)")
        item.tap()
    }

    func testSortFieldsOrderAndShuffleInLightAndDark() {
        for appearance in ["light", "dark"] {
            launch(appearance)
            let menu = app.buttons["favorites.sort.menu"]
            let grid = app.descendants(matching: .any)["favorites.grid"].firstMatch
            pick("Title")
            wait(menu, "value == 'title'")
            wait(grid, "value == '1,2,3,4'")
            menu.tap()
            let order = app.buttons["A to Z"].firstMatch
            XCTAssertTrue(order.waitForExistence(timeout: 5), "No order button:\n\(app.debugDescription)")
            shot("favorites-sort-menu-\(appearance)")
            order.tap()
            wait(grid, "value == '4,3,2,1'")
            let flipped = app.buttons["Z to A"].firstMatch
            XCTAssertTrue(flipped.waitForExistence(timeout: 5), "The menu closed, or kept the old order's name")
            // Random has Shuffle Again instead of an order.
            app.buttons["Random"].firstMatch.tap()
            wait(menu, "value == 'random'")
            XCTAssertEqual((grid.value as? String ?? "").split(separator: ",").sorted(), ["1", "2", "3", "4"])
            menu.tap()
            XCTAssertTrue(app.buttons["Shuffle Again"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Z to A"].exists, "Random has no order")
            shot("favorites-random-\(appearance)")
            app.buttons["Shuffle Again"].firstMatch.tap()
            // Undo brings the order before the shuffle back.
            let undo = app.descendants(matching: .any)["undo.text"].firstMatch
            XCTAssertTrue(undo.waitForExistence(timeout: 5))
            XCTAssertEqual(undo.label, "Favorites shuffled")
            app.buttons["undo.button"].tap()
            pick("Title")
            wait(menu, "value == 'title'")
        }
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
