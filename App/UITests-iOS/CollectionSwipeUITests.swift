import XCTest

/// iPhone and iPad: a swipe left or right on Collection's content turns to
/// the next or previous section, and the section tabs follow
/// (docs/COLLECTION.md). A tapped tab still turns the pages. Screenshots in
/// Light and Dark. Tapping Collection's tab again goes back to Favorites.
final class CollectionSwipeUITests: XCTestCase {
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
        XCTAssertTrue(pages.waitForExistence(slow: 15), "No Collection pages:\n\(app.debugDescription)")
    }

    private var pages: XCUIElement { app.descendants(matching: .any)["collection.pages"].firstMatch }

    private func expectOpen(_ section: String, file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.descendants(matching: .any)["collection.section.\(section)"].firstMatch
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: tab)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "\(section) isn't the open section", file: file, line: line)
    }

    func testSwipeTurnsSectionsInLightAndDark() {
        for appearance in ["light", "dark"] {
            launch(appearance)
            expectOpen("favorites")
            pages.swipeLeft()
            expectOpen("lists")
            pages.swipeLeft()
            expectOpen("bookmarks")
            shot("collection-swipe-bookmarks-\(appearance)")
            pages.swipeRight()
            expectOpen("lists")
            // A tapped tab turns the pages, and a swipe right after it goes
            // on from there.
            app.descendants(matching: .any)["collection.section.favorites"].firstMatch.tap()
            expectOpen("favorites")
            pages.swipeLeft()
            expectOpen("lists")
            pages.swipeLeft()
            pages.swipeLeft()
            expectOpen("wordList")
            shot("collection-swipe-wordlist-\(appearance)")
            // Tapping Collection's tab again goes back to Favorites.
            let menuTab = app.buttons["ipadMenu.tab.collection"]
            (menuTab.exists ? menuTab : app.tabBars.buttons["Collection"]).tap()
            expectOpen("favorites")
        }
    }

    /// A launch in landscape on Lists shows Lists' page, not Favorites'
    /// (the rotation at launch kept page 1's portrait offset).
    func testLandscapeLaunchShowsTheOpenSection() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoLists", "-uiTestingTab", "lists"]
        app.launch()
        let newList = app.descendants(matching: .any)["lists.new"].firstMatch
        XCTAssertTrue(newList.waitForExistence(slow: 15), "No Lists page:\n\(app.debugDescription)")
        sleep(2)
        XCTAssertLessThan(newList.frame.minX, pages.frame.maxX, "Lists' page isn't in view: \(newList.frame) in \(pages.frame)")
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
