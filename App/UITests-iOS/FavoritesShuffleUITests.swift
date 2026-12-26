import XCTest

/// iPhone and iPad: Shuffle on Collection > Favorites (docs/COLLECTION.md),
/// against the demo favorites (`-demoFavorites`, series 1 to 4). Shuffle
/// switches to Random, which has no direction, keeps every favorite and
/// deals a new order on each press. Screenshots in Light and Dark.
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
        XCTAssertTrue(app.buttons["favorites.shuffle"].waitForExistence(timeout: 15),
                      "No Shuffle on Favorites:\n\(app.debugDescription)")
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    func testShuffleSwitchesToRandomInLightAndDark() {
        for appearance in ["light", "dark"] {
            launch(appearance)
            app.buttons["favorites.shuffle"].tap()
            wait(app.buttons["favorites.sort.menu"], "value == 'random'")
            XCTAssertFalse(app.buttons["favorites.sort.direction"].exists, "Random has no direction")
            let grid = app.descendants(matching: .any)["favorites.grid"].firstMatch
            XCTAssertEqual((grid.value as? String ?? "").split(separator: ",").sorted(), ["1", "2", "3", "4"])
            shot("favorites-random-\(appearance)")
            // A second press deals again: the seed changes.
            let seed = app.buttons["favorites.shuffle"].value as? String
            app.buttons["favorites.shuffle"].tap()
            wait(app.buttons["favorites.shuffle"], "value != '\(seed ?? "")'")
            // Undo brings the order before the shuffle back.
            XCTAssertEqual(app.descendants(matching: .any)["undo.text"].firstMatch.label, "Favorites shuffled")
            app.buttons["undo.button"].tap()
            wait(app.buttons["favorites.shuffle"], "value == '\(seed ?? "")'")
            // Picking another sort brings the direction back.
            app.buttons["favorites.sort.menu"].tap()
            let title = app.buttons["Title"].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 5), "No Title in the Sort menu")
            title.tap()
            wait(app.buttons["favorites.sort.direction"], "exists == true")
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
