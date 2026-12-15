import XCTest

/// See All on a Home row's header (John, 2026-12-06), only on rows the
/// servers have more of (2026-12-08): it sits on the
/// title's line at the trailing screen margin, opens the row as a
/// full-screen grid that holds more than the row (each demo server has
/// about 40 Newly Added series, a Home row asks for 20), and Back returns
/// to Home. Checked in both orientations.
final class HomeSeeAllUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"] + extra
        app.launch()
    }

    func testSeeAllOpensNewlyAddedGridPortrait() {
        launch()
        checkSeeAll("portrait")
    }

    func testSeeAllOpensNewlyAddedGridLandscape() {
        launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        checkSeeAll("landscape")
    }

    /// Rows the servers have more of get See All; a row that already shows
    /// every series doesn't (John, 2026-12-08): demo Continue Reading has
    /// six series per server, all in the row.
    func testSeeAllOnlyWhenTheRowHasMore() {
        launch(["-demoContinueReading"])
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(slow: 15))
        for row in ["recentlyUpdated", "newlyAdded"] {
            XCTAssertTrue(app.buttons["shelf.seeAll.\(row)"].exists, "no See All on \(row)")
        }
        XCTAssertTrue(app.staticTexts["shelf.continueReading"].exists, "no Continue Reading row")
        XCTAssertFalse(app.buttons["shelf.seeAll.continueReading"].exists, "See All on a row that shows everything")
    }

    /// The switch in See All's top right corner shows the row as a list
    /// and back, and every See All remembers it (John, 2026-12-08). Home's
    /// rows stay posters either way.
    func testLayoutSwitchShowsListAndIsRemembered() {
        launch()
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(slow: 15))
        app.buttons["shelf.seeAll.newlyAdded"].tap()
        let layout = app.buttons["homeGrid.layout"]
        XCTAssertTrue(layout.waitForExistence(slow: 10), "no grid/list switch")
        // A bar button reads its label, not its value: it names the
        // layout a tap switches to.
        XCTAssertEqual(layout.label, "Show as List")
        let list = app.descendants(matching: .any)["series.list"]
        XCTAssertFalse(list.exists)
        // In the top bar, right of the middle.
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(layout.frame.midX, window.midX, "the switch isn't on the right")
        XCTAssertLessThan(layout.frame.maxY, posters.firstMatch.frame.minY, "the switch isn't above the grid")

        layout.tap()
        XCTAssertTrue(list.waitForExistence(slow: 10), "List didn't show")
        XCTAssertEqual(layout.label, "Show as Grid")

        app.backButton().tap()
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(slow: 10))
        XCTAssertFalse(list.exists, "Home's rows turned into a list")
        app.buttons["shelf.seeAll.recentlyUpdated"].tap()
        XCTAssertTrue(list.waitForExistence(slow: 10), "another See All didn't remember List")
        layout.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: list)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10 * ciSlow), .completed, "Grid didn't come back")
        XCTAssertEqual(layout.label, "Show as List")
    }

    // MARK: Helpers

    private var posters: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    private func checkSeeAll(_ when: String) {
        let title = app.staticTexts["shelf.newlyAdded"]
        XCTAssertTrue(title.waitForExistence(slow: 15), "no Newly Added row (\(when))")
        let seeAll = app.buttons["shelf.seeAll.newlyAdded"]
        XCTAssertTrue(seeAll.exists, "no See All on Newly Added (\(when))")
        let window = app.windows.firstMatch.frame
        let titleFrame = app.drawnFrame("shelf.newlyAdded")
        let seeAllFrame = app.drawnFrame("shelf.seeAll.newlyAdded")
        // Same line as the title, and the left and right margins match.
        XCTAssertLessThan(abs(seeAllFrame.midY - titleFrame.midY), 6,
                          "See All \(seeAllFrame) isn't on the title's line \(titleFrame) (\(when))")
        XCTAssertLessThan(abs((window.maxX - seeAllFrame.maxX) - (titleFrame.minX - window.minX)), 1.5,
                          "See All \(seeAllFrame) and the title \(titleFrame) have different margins in \(window) (\(when))")

        seeAll.tap()
        let grid = app.descendants(matching: .any)["homeGrid.newlyAdded"]
        XCTAssertTrue(grid.waitForExistence(slow: 10), "See All didn't open the grid (\(when))")
        XCTAssertTrue(posters.firstMatch.waitForExistence(slow: 10), "the grid has no posters (\(when))")
        // The longer list has come in once the spinner is gone.
        let loading = app.descendants(matching: .any)["homeGrid.loading"]
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: loading)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 20 * ciSlow), .completed, "the grid never finished loading (\(when))")

        // The grid's posters end on the same margins as the row's header.
        let frames = posters.allElementsBoundByIndex.map(\.frame).filter { $0.width > 1 && window.intersects($0) }
        let left = frames.map(\.minX).min() ?? 0, right = frames.map(\.maxX).max() ?? 0
        XCTAssertLessThan(abs(left - titleFrame.minX), 1.5, "grid starts at \(left), title at \(titleFrame.minX) (\(when))")
        XCTAssertLessThan(abs(right - seeAllFrame.maxX), 1.5, "grid ends at \(right), See All at \(seeAllFrame.maxX) (\(when))")

        // Scrolling the grid reaches more series than a Home row holds.
        var seen = Set(posters.allElementsBoundByIndex.map(\.identifier))
        // Dragged on the grid itself: an app-wide swipe can miss the scroll
        // view in iPhone landscape.
        for _ in 0..<12 where seen.count <= 20 {
            let start = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            start.press(forDuration: 0.05, thenDragTo: grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
            seen.formUnion(posters.allElementsBoundByIndex.map(\.identifier))
        }
        XCTAssertGreaterThan(seen.count, 20, "the grid holds no more than the Home row (\(when))")

        app.backButton().tap()
        XCTAssertTrue(app.staticTexts["shelf.newlyAdded"].waitForExistence(slow: 10), "Back didn't return to Home (\(when))")
    }
}
