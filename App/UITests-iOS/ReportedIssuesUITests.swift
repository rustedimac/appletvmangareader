import XCTest

/// Issues John found on his iPhone (2026-11-28), docs/TESTING_GUIDE.md
/// IOS-11 and IOS-12.
final class ReportedIssuesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func tabButton(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// The search field shows as soon as Search opens, with nothing typed
    /// and nothing tapped (it used to stay hidden until the top was tapped).
    func testSearchFieldShowsRightAway() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        let search = tabButton("Search", in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 15), "No Search tab:\n\(app.debugDescription)")
        search.tap()
        XCTAssertTrue(app.descendants(matching: .any)["search.hint"].waitForExistence(timeout: 5))
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3), "No search field without tapping:\n\(app.debugDescription)")
        XCTAssertTrue(field.isHittable, "Search field exists but is off screen: \(field.frame)")
    }

    /// Customize Home fits the screen: every row's text inside the window
    /// (the tvOS layout used fixed 560 pt rows that ran off both sides).
    func testCustomizeHomeFitsTheScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        let link = app.buttons["home.customize"]
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15) || link.waitForExistence(timeout: 1))
        for _ in 0..<8 where !(link.exists && link.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(link.isHittable, "Customize Home not reachable:\n\(app.debugDescription)")
        link.tap()
        let toggle = app.switches["homeLayout.toggle.continueReading"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "No row switches:\n\(app.debugDescription)")
        let window: CGRect = app.windows.firstMatch.frame
        let rows: [XCUIElement] = app.switches.allElementsBoundByIndex.filter { $0.identifier.hasPrefix("homeLayout.toggle.") }
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let f: CGRect = row.frame
            XCTAssertGreaterThanOrEqual(f.minX, window.minX, "\(row.identifier) starts off screen: \(f)")
            XCTAssertLessThanOrEqual(f.maxX, window.maxX, "\(row.identifier) ends off screen: \(f)")
        }
        // Showing and hiding still works.
        let before = toggle.value as? String
        let knob = toggle.switches.firstMatch
        if knob.exists { knob.tap() } else { toggle.tap() }
        XCTAssertNotEqual(toggle.value as? String, before, "Switch didn't change")
    }

    /// The A–Z index hugs the trailing screen edge inside the margin, the
    /// grid keeps equal margins on both sides, and no poster sits under the
    /// letters.
    func testJumpBarHugsTheEdge() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        let library = tabButton("Library", in: app)
        XCTAssertTrue(library.waitForExistence(timeout: 15), "No Library tab:\n\(app.debugDescription)")
        library.tap()
        let server = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library.server.'")).firstMatch
        if server.waitForExistence(timeout: 3) { server.tap() }
        let letter = app.buttons["library.jump.A"]
        XCTAssertTrue(letter.waitForExistence(timeout: 10), "No jump bar:\n\(app.debugDescription)")
        sleep(1)
        let window: CGRect = app.windows.firstMatch.frame
        let bar: CGRect = letter.frame
        // The letter is centered in a 16 pt column at the edge, so its own
        // frame ends a few points in.
        XCTAssertLessThanOrEqual(window.maxX - bar.maxX, 8, "Jump bar not at the trailing edge: \(bar)")
        let posters: [CGRect] = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .allElementsBoundByIndex.map { $0.frame }.filter { $0.width > 1 && window.intersects($0) }
        XCTAssertFalse(posters.isEmpty, "No posters:\n\(app.debugDescription)")
        let left: CGFloat = posters.map { $0.minX }.min() ?? 0
        let right: CGFloat = posters.map { $0.maxX }.max() ?? 0
        XCTAssertLessThanOrEqual(right, window.maxX - 16, "A poster runs into the jump bar's margin: \(right)")
        let leading: CGFloat = left - window.minX
        let trailing: CGFloat = window.maxX - right
        XCTAssertLessThanOrEqual(abs(leading - trailing), 6, "Grid leans to one side: \(leading) vs \(trailing)")
    }
}
