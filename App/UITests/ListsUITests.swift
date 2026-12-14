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
        focus(app.buttons["list.sort.direction"], .down)
        select(app.buttons["list.shuffle"], .right)
        let random = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'random'"), object: menu)
        XCTAssertEqual(XCTWaiter().wait(for: [random], timeout: 8), .completed, "Shuffle didn't switch to Random")
        XCTAssertEqual((grid.value as? String ?? "").split(separator: ",").sorted(), ["1", "2", "5"])

        // Menu goes back to the lists.
        remote.press(.menu)
        XCTAssertTrue(weekend.waitForExistence(timeout: 8), "Menu didn't go back to Lists")
    }
}
