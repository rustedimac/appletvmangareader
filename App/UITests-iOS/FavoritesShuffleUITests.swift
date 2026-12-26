import XCTest

/// iPhone and iPad: the Sort icon in Collection's bar (docs/COLLECTION.md),
/// against the demo favorites (`-demoFavorites`, series 1 to 4): plain
/// fields, one order button in the open panel, and Random, which has
/// Shuffle in its place. Screenshots in Light and Dark.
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

    private func pick(_ key: String) {
        let field = app.buttons["favorites.sort.\(key)"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "No \(key) in the sort panel:\n\(app.debugDescription)")
        field.tap()
    }

    func testSortFieldsOrderAndShuffleInLightAndDark() {
        for appearance in ["light", "dark"] {
            launch(appearance)
            let menu = app.buttons["favorites.sort.menu"]
            let grid = app.descendants(matching: .any)["favorites.grid"].firstMatch
            menu.tap()
            pick("title")
            let order = app.buttons["favorites.sort.direction"]
            wait(order, "label == 'A to Z'")
            shot("favorites-sort-panel-\(appearance)")
            // The panel stays open: the order flips in it.
            order.tap()
            wait(order, "label == 'Z to A'")
            app.closePopover(order)
            wait(grid, "value == '4,3,2,1'")
            // Random has Shuffle instead of an order.
            menu.tap()
            pick("random")
            let shuffle = app.buttons["favorites.sort.shuffle"]
            XCTAssertTrue(shuffle.waitForExistence(timeout: 5), "No Shuffle:\n\(app.debugDescription)")
            XCTAssertFalse(order.exists, "Random has no order")
            shot("favorites-random-\(appearance)")
            app.closePopover(shuffle)
            XCTAssertEqual((grid.value as? String ?? "").split(separator: ",").sorted(), ["1", "2", "3", "4"])
            // Undo brings the order before the shuffle back.
            let undo = app.descendants(matching: .any)["undo.text"].firstMatch
            XCTAssertTrue(undo.waitForExistence(timeout: 5))
            XCTAssertEqual(undo.label, "Favorites shuffled")
            app.buttons["undo.button"].tap()
            wait(grid, "value == '4,3,2,1'")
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
