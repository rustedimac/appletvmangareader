import XCTest

/// iPad: the tabs are a floating menu in the bottom trailing corner
/// (`IPadTabMenu`), horizontal or stacked (Settings > iPad > Menu), with no
/// system tab bar and no sidebar, in both orientations; the end of a page
/// scrolls clear of it. TESTING_GUIDE IOS-54.
final class IPadTabMenuUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let tolerance: CGFloat = 1

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"]
        app.launch()
        XCTAssertTrue(menu.waitForExistence(timeout: 15), "No iPad tab menu:\n\(app.debugDescription)")
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private var menu: XCUIElement { app.descendants(matching: .any)["ipadMenu.tabs"] }

    private func tabButton(_ value: String) -> XCUIElement {
        app.buttons["ipadMenu.tab.\(value)"]
    }

    /// In the bottom trailing corner, `IPadTabMenuMetrics.edge` (20 pt)
    /// from the edges, with Search beside (horizontal) or under (stacked)
    /// the tabs; no system tab bar.
    private func checkCorner(stacked: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let window: CGRect = app.windows.firstMatch.frame
        let tabs: CGRect = menu.frame
        let search: CGRect = tabButton("search").frame
        XCTAssertEqual(window.maxX - search.maxX, 20, accuracy: Self.tolerance,
                       "Search is \(window.maxX - search.maxX) pt from the trailing edge", file: file, line: line)
        XCTAssertGreaterThan(tabs.minX, window.midX - (stacked ? 0 : tabs.width), "The menu isn't trailing: \(tabs)",
                             file: file, line: line)
        if stacked {
            XCTAssertGreaterThan(tabs.height, tabs.width, "Stacked tabs are \(tabs.size)", file: file, line: line)
            XCTAssertGreaterThan(search.minY, tabs.maxY - Self.tolerance, "Search isn't under the tabs", file: file, line: line)
        } else {
            XCTAssertGreaterThan(tabs.width, tabs.height, "Horizontal tabs are \(tabs.size)", file: file, line: line)
            XCTAssertGreaterThan(search.minX, tabs.maxX - Self.tolerance, "Search isn't after the tabs", file: file, line: line)
            XCTAssertEqual(search.midY, tabs.midY, accuracy: Self.tolerance, "Search and the tabs aren't on one line",
                           file: file, line: line)
        }
        XCTAssertGreaterThan(search.maxY, window.maxY - 60, "The menu isn't at the bottom: \(search)", file: file, line: line)
        let bars = app.tabBars.allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertTrue(bars.isEmpty, "A system tab bar shows beside the menu", file: file, line: line)
        let sidebar = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar'")).firstMatch
        XCTAssertFalse(sidebar.exists, "A sidebar button shows", file: file, line: line)
    }

    func testMenuSitsInTheCornerInBothOrientations() {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            checkCorner(stacked: false)
        }
    }

    /// Every tab opens from the menu, and a pushed page (a server's
    /// library) keeps the menu and gets no system tab bar.
    func testTabsOpenAndPushedPagesKeepTheMenu() {
        tabButton("library").tap()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10), "Library didn't open")
        server.tap()
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "The server's library didn't open")
        checkCorner(stacked: false)
        tabButton("collection").tap()
        XCTAssertTrue(app.descendants(matching: .any)["collection.sections"].waitForExistence(timeout: 5),
                      "Collection didn't open")
        tabButton("settings").tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].waitForExistence(timeout: 10),
                      "Settings didn't open")
        tabButton("search").tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Search didn't open")
        // With the keyboard up the menu stays at the bottom, under it,
        // instead of riding up over the results.
        field.tap()
        if app.keyboards.firstMatch.waitForExistence(timeout: 5) {
            let window: CGRect = app.windows.firstMatch.frame
            let search: CGRect = tabButton("search").frame
            XCTAssertGreaterThan(search.maxY, window.maxY - 60, "The menu rode up with the keyboard: \(search)")
            app.typeText("\n")
            // The menu sits under the keyboard, so Home can only be tapped
            // once the keyboard has gone.
            let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.keyboards.firstMatch)
            if XCTWaiter.wait(for: [gone], timeout: 5) != .completed {
                app.keyboards.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'hide'")).firstMatch.tap()
            }
        }
        let hittable = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: tabButton("home"))
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "Home isn't tappable")
        tabButton("home").tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(timeout: 10), "Home didn't open")
    }

    /// Settings > iPad > Menu > Stacked puts the tabs in a column, in both
    /// orientations.
    func testStackedLayout() {
        tabButton("settings").tap()
        // The row's pop-up button (labelled with the row's name), not the
        // hidden value copy under it.
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'settings.ipadMenu' OR label == 'Menu'")).firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "No iPad Menu setting")
        row.tap()
        let stacked = choice("Stacked")
        XCTAssertTrue(stacked.waitForExistence(timeout: 5), "No Stacked choice")
        stacked.tap()
        sleep(1)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            checkCorner(stacked: true)
        }
        // A server's library: no A–Z letter under the stacked menu.
        tabButton("library").tap()
        let server = app.buttons["library.server.Demo Kavita"]
        if server.waitForExistence(timeout: 10) { server.tap() }
        XCTAssertTrue(app.buttons["library.jump.#"].waitForExistence(timeout: 10), "No A–Z index")
        sleep(1)
        let tabs: CGRect = menu.frame.union(tabButton("search").frame)
        let letters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library.jump.'"))
            .allElementsBoundByIndex.filter { $0.frame.height > 1 && $0.frame.intersects(tabs) }
        XCTAssertTrue(letters.isEmpty, "Letters under the menu: \(letters.map(\.identifier))")
        // No switch back: every launch with -uiTesting starts on
        // Horizontal (IPadMenuLayout.resetForUITesting).
    }

    /// An entry of the open pop-up menu (a button or a menu item,
    /// depending on the OS).
    private func choice(_ label: String) -> XCUIElement {
        let items = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
        _ = items.firstMatch.waitForExistence(timeout: 5)
        return items.allElementsBoundByIndex.first { $0.isHittable && $0.elementType != .staticText } ?? items.firstMatch
    }

    /// Scrolled to the end, Home's last posters sit clear of the menu.
    func testPageEndScrollsClearOfTheMenu() {
        let home = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        XCTAssertTrue(home.firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<10 { app.swipeUp() }
        sleep(1)
        let tabs: CGRect = menu.frame.union(tabButton("search").frame)
        let covered = home.allElementsBoundByIndex.filter { $0.frame.height > 1 && $0.frame.intersects(tabs) }
        XCTAssertTrue(covered.isEmpty, "At the end of Home the menu covers \(covered.map(\.identifier))")
    }
}
