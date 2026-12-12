import XCTest

/// Apple TV: on a screen with a section or category row (Collection's
/// sections, a Library server's libraries), the first Back (Menu) from
/// anywhere in the grid puts focus on the row's selected button, scrolled
/// down or not: never the first poster, never the tab bar. The second Back
/// goes on as before: the tab bar, or back to the server list
/// (`backFocusesSectionRow`, John 2026-12-07; TESTING_GUIDE NAV-03).
final class SectionRowBackUITests: XCTestCase {
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func focusedTab(_ app: XCUIApplication) -> XCUIElement {
        app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func focusedPoster(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
    }

    /// Down until a poster has focus.
    private func focusAPoster(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<6 where !focusedPoster(app).exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(focusedPoster(app).exists, "no poster took focus: \(focusedDescription())", file: file, line: line)
    }

    private func back() {
        remote.press(.menu)
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Collection, Favorites at the top of the page: Back from a poster
    /// lands on the Favorites tab, then on the tab bar.
    func testCollectionBackFromGridGoesToOpenSectionThenTabBar() {
        collectionBackFromGrid(appearance: "light")
    }

    /// The same in Dark: focus behaviour doesn't depend on the appearance.
    func testCollectionBackFromGridInDark() {
        collectionBackFromGrid(appearance: "dark")
    }

    private func collectionBackFromGrid(appearance: String) {
        let app = XCUIApplication.launched(tab: "favorites", extra: ["-demoServers", "-demoFavorites",
                                                                      "-uiTestingAppearance", appearance])
        let favorites = app.buttons["collection.section.favorites"]
        XCTAssertTrue(favorites.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .firstMatch.waitForExistence(timeout: 15), "no favorites")
        focusAPoster(app)

        back()
        attachScreenshot(app, name: "after first Back (\(appearance))")
        XCTAssertTrue(favorites.hasFocus, "first Back didn't land on Favorites: \(focusedDescription())")
        XCTAssertFalse(focusedTab(app).exists, "first Back went to the tab bar")

        back()
        XCTAssertTrue(focusedTab(app).exists, "second Back didn't reach the tab bar: \(focusedDescription())")
        XCTAssertEqual(focusedTab(app).label, "Collection")
    }

    /// Collection, History scrolled down: Back scrolls up onto the open
    /// History tab, not the first section.
    func testCollectionBackFromScrolledSectionGoesToItsTab() {
        let app = XCUIApplication.launched(tab: "history", extra: ["-demoServers", "-demoHistory"])
        let history = app.buttons["collection.section.history"]
        XCTAssertTrue(focus(history, .down))
        for _ in 0..<6 {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertFalse(history.hasFocus)

        back()
        XCTAssertTrue(history.hasFocus, "Back didn't land on History: \(focusedDescription())")

        back()
        XCTAssertTrue(focusedTab(app).exists, "second Back didn't reach the tab bar: \(focusedDescription())")
    }

    /// Library: with the second library open, Back from its grid lands on
    /// that library's chip (not the first one, not a poster); Back again
    /// goes back to the server list.
    func testLibraryBackFromGridGoesToOpenLibrary() {
        let app = XCUIApplication.launched(extra: ["-demoServers"])
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 15))
        remote.press(.up)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(focus(app.tabBars.buttons["Library"], .right))
        let server = app.buttons["library.server.Demo Kavita"]
        select(server)
        let all = app.buttons["category.all"]
        let short = app.buttons["category.short"]
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 10))
        XCTAssertTrue(focus(all, .up))
        select(short, .right)
        XCTAssertTrue(app.buttons["poster.3"].waitForExistence(timeout: 10))
        XCTAssertEqual(short.value as? String, "selected")
        focusAPoster(app)

        back()
        attachScreenshot(app, name: "after first Back")
        XCTAssertTrue(short.hasFocus, "first Back didn't land on the open library: \(focusedDescription())")

        back()
        XCTAssertTrue(server.waitForExistence(timeout: 5), "second Back didn't go back to the server list")
    }
}
