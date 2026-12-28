import XCTest

/// Favorites' sort row, against the demo favorites seeded by
/// `-demoFavorites` (see `AppModel.installDemoFavoritesAndBookmarks`):
/// series 1–4 are Ember, Harbor, Lantern and Meadow Chronicles.
final class FavoritesSortUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-uiTestingTab", "favorites"]
        app.launch()
        XCTAssertTrue(app.buttons["favorites.sort.menu"].waitForExistence(timeout: 15))
    }

    /// Series ids of the grid's posters, left to right, top to bottom.
    private var posterOrder: String {
        let grid = app.descendants(matching: .any)["favorites.grid"]
        let posters = grid.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
        return posters
            .map { ($0.frame, String($0.identifier.dropFirst("poster.".count))) }
            .sorted { ($0.0.minY.rounded(), $0.0.minX) < ($1.0.minY.rounded(), $1.0.minX) }
            .map(\.1)
            .joined()
    }

    private func expectOrder(_ order: String, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(8)
        while posterOrder != order, Date() < deadline { Thread.sleep(forTimeInterval: 0.3) }
        let modelOrder = (app.descendants(matching: .any)["favorites.grid"].value as? String) ?? "?"
        XCTAssertEqual(posterOrder, order,
                       "model order \(modelOrder), sort \(app.buttons["favorites.sort.direction"].value ?? "?")",
                       file: file, line: line)
    }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    /// Moves focus by geometry: down into the sort row, then along it.
    private func choose(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = app.buttons[id]
        XCTAssertTrue(target.waitForExistence(timeout: 5), file: file, line: line)
        for _ in 0..<20 {
            // By place: tvOS reports a focused Menu as an unnamed element.
            if isFocused(target) { break }
            let a = focused.frame, b = target.frame
            if !focused.exists || b.midY > a.maxY { remote.press(.down) }
            else if b.midY < a.minY { remote.press(.up) }
            else if b.midX > a.midX { remote.press(.right) }
            else { remote.press(.left) }
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(isFocused(target), "Couldn't focus \(id). Focus: \(focusedDescription())", file: file, line: line)
        // Let the bar's scroll and focus animation finish, or the click can be dropped.
        Thread.sleep(forTimeInterval: 0.8)
        // If nothing changes, the click was dropped: press again.
        let before = sortState
        for _ in 0..<3 {
            remote.press(.select)
            let deadline = Date().addingTimeInterval(3)
            while sortState == before, !menuOpened(id), Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
            if sortState != before || menuOpened(id) { return }
        }
        XCTFail("Pressing \(id) changed nothing", file: file, line: line)
    }

    /// The Sort menu is up: its Author item (never a control on the page).
    private func menuOpened(_ id: String) -> Bool { id == "favorites.sort.menu" && item("Author").exists }

    private func item(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// Opens the Sort menu and picks a field.
    private func pick(_ title: String, _ key: String, file: StaticString = #filePath, line: UInt = #line) {
        choose("favorites.sort.menu", file: file, line: line)
        let target = item(title)
        XCTAssertTrue(target.waitForExistence(timeout: 5), "No \(title) in the menu", file: file, line: line)
        Thread.sleep(forTimeInterval: 0.6)
        for _ in 0..<20 {
            let a = focused.frame, b = target.frame
            if abs(a.midY - b.midY) < 10 { break }
            remote.press(b.midY > a.midY ? .down : .up)
            Thread.sleep(forTimeInterval: 0.35)
        }
        keep("favorites-sort-panel-\(key)")
        remote.press(.select)
        let menu = app.buttons["favorites.sort.menu"]
        let picked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", key), object: menu)
        XCTAssertEqual(XCTWaiter().wait(for: [picked], timeout: 8), .completed,
                       "\(title) wasn't picked. Sort: \(sortState)", file: file, line: line)
    }

    /// The sort key, direction and shuffle seed, as the sort row shows them.
    private var sortState: String {
        ["favorites.sort.menu", "favorites.sort.direction", "favorites.sort.shuffle"].map { id in
            app.buttons[id].exists ? (app.buttons[id].value as? String) ?? "" : "none"
        }.joined(separator: " ")
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testDefaultIsNewlyUpdatedFirst() {
        XCTAssertEqual(app.buttons["favorites.sort.menu"].value as? String, "latestChapter")
        XCTAssertEqual(app.buttons["favorites.sort.direction"].value as? String, "descending")
        expectOrder("4231")
    }

    func testEachSortOption() {
        pick("Title", "title")
        expectOrder("1234")
        pick("Last Updated", "latestChapter")
        expectOrder("4231")
        pick("Last Read", "lastRead")
        expectOrder("3124")
        pick("Unread", "unread")
        expectOrder("3412")
        pick("Server", "server")
        expectOrder("1234")
    }

    func testDirectionFlipsAndSurvivesTabSwitch() {
        pick("Title", "title")
        expectOrder("1234")
        choose("favorites.sort.direction")
        XCTAssertEqual(app.buttons["favorites.sort.direction"].value as? String, "descending")
        expectOrder("4321")
        XCTAssertEqual(app.buttons["favorites.sort.direction"].label, "Z to A")
        keep("favorites-order")
        choose("favorites.sort.direction")
        expectOrder("1234")
        choose("favorites.sort.direction")
        expectOrder("4321")

        // Leave the tab and come back: the choice is saved for the profile.
        remote.press(.menu)
        let tab = app.tabBars.buttons["Home"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        for _ in 0..<6 where !tab.hasFocus { remote.press(.left); Thread.sleep(forTimeInterval: 0.3) }
        for _ in 0..<6 where !app.tabBars.buttons["Collection"].hasFocus { remote.press(.right); Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertTrue(app.buttons["favorites.sort.menu"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["favorites.sort.menu"].value as? String, "title")
        expectOrder("4321")
    }

    /// Shuffle switches to Random (no direction) and keeps every favorite;
    /// a second press deals again. Screenshot for the look check.
    func testShuffleSwitchesToRandom() {
        choose("favorites.sort.shuffle")
        XCTAssertEqual(app.buttons["favorites.sort.menu"].value as? String, "random")
        XCTAssertFalse(app.buttons["favorites.sort.direction"].exists, "Random has no direction")
        let shown = (app.descendants(matching: .any)["favorites.grid"].value as? String ?? "").split(separator: ",").sorted()
        XCTAssertEqual(shown, ["1", "2", "3", "4"])
        keep("favorites-random")
        let seed = app.buttons["favorites.sort.shuffle"].value as? String
        choose("favorites.sort.shuffle")
        XCTAssertNotEqual(app.buttons["favorites.sort.shuffle"].value as? String, seed, "a new shuffle")
    }
}
