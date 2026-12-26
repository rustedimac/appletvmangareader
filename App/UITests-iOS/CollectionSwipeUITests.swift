import XCTest

/// iPhone and iPad: a swipe left or right on Collection's content turns to
/// the next or previous section, and the section button (iPad:
/// the segments) follows (docs/COLLECTION.md). A picked section still turns the pages. Screenshots in
/// Light and Dark. Tapping Collection's tab again goes back to Favorites.
final class CollectionSwipeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ appearance: String, _ more: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoWords", "-uiTestingTab", "favorites",
                               "-uiTestingAppearance", appearance] + more
        app.launch()
        XCTAssertTrue(pages.waitForExistence(slow: 15), "No Collection pages:\n\(app.debugDescription)")
    }

    private var pages: XCUIElement { app.descendants(matching: .any)["collection.pages"].firstMatch }

    func testSwipeTurnsSectionsInLightAndDark() {
        for appearance in ["light", "dark"] {
            launch(appearance)
            app.expectCollectionSection("favorites")
            pages.swipeLeft()
            app.expectCollectionSection("updates")
            pages.swipeLeft()
            app.expectCollectionSection("lists")
            pages.swipeLeft()
            app.expectCollectionSection("bookmarks")
            shot("collection-swipe-bookmarks-\(appearance)")
            pages.swipeRight()
            app.expectCollectionSection("lists")
            // A picked section turns the pages, and a swipe right after it goes
            // on from there.
            app.openCollectionSection("favorites")
            app.expectCollectionSection("favorites")
            pages.swipeLeft()
            app.expectCollectionSection("updates")
            pages.swipeLeft()
            pages.swipeLeft()
            pages.swipeLeft()
            app.expectCollectionSection("wordList")
            shot("collection-swipe-wordlist-\(appearance)")
            // Tapping Collection's tab again goes back to Favorites.
            let menuTab = app.buttons["ipadMenu.tab.collection"]
            (menuTab.exists ? menuTab : app.tabBars.buttons["Collection"]).tap()
            app.expectCollectionSection("favorites")
        }
    }

    /// iPhone: the section button is in the bar beside the title, says that
    /// it opens a menu, and the menu has every section, Stats last.
    func testSectionMenuInLightAndDark() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad has the sections in the bar")
        for appearance in ["light", "dark"] {
            launch(appearance)
            let button = app.collectionSections
            let bar: CGRect = app.navigationBars.firstMatch.frame
            XCTAssertTrue(bar.contains(CGPoint(x: button.frame.midX, y: button.frame.midY)), "Not in the bar: \(button.frame)")
            XCTAssertGreaterThan(button.frame.minX, app.staticTexts["browseBar.title"].firstMatch.frame.maxX, "Over the title")
            XCTAssertLessThanOrEqual(button.frame.maxX, bar.maxX, "Past the edge")
            shot("collection-menu-closed-\(appearance)")
            let stats = app.collectionItem("collection.section.stats", "Stats")
            XCTAssertTrue(stats.waitForExistence(slow: 5), "No Stats in the menu:\n\(app.debugDescription)")
            var above: CGFloat = 0
            for section in ["Favorites", "Updates", "Lists", "Bookmarks", "Word List", "History", "Downloads", "Stats"] {
                let item = app.collectionViews.buttons.matching(NSPredicate(format: "label == %@", section)).firstMatch
                XCTAssertTrue(item.exists, "No \(section) in the menu")
                XCTAssertGreaterThan(item.frame.minY, above, "\(section) is out of order")
                above = item.frame.minY
            }
            shot("collection-menu-open-\(appearance)")
            stats.tap()
            app.expectCollectionSection("stats")
        }
    }

    /// Downloads' rows don't take the swipe: from Downloads it goes on to
    /// Stats, the last page, and back past Downloads.
    func testSwipeGoesOnFromDownloadsToStatsAndBack() {
        for appearance in ["light", "dark"] {
            launch(appearance, ["-downloadsDemoStates", "-demoHistory"])
            app.openCollectionSection("downloads")
            let row = app.descendants(matching: .any)["downloads.series.3"].firstMatch
            XCTAssertTrue(row.waitForExistence(slow: 10), "No downloads:\n\(app.debugDescription)")
            shot("collection-swipe-downloads-\(appearance)")
            row.swipeLeft()
            app.expectCollectionSection("stats")
            shot("collection-swipe-stats-\(appearance)")
            pages.swipeRight()
            app.expectCollectionSection("downloads")
            row.swipeRight()
            app.expectCollectionSection("history")
        }
    }

    /// iPhone: with the largest text the section button stays out of the
    /// bar's "…" menu, and opens.
    func testSectionButtonStaysInTheBarWithTheLargestText() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad has the sections in the bar")
        launch("light", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.collectionSections.waitForExistence(slow: 5), "No section button:\n\(app.debugDescription)")
        shot("collection-largest-text-favorites")
        XCTAssertTrue(app.staticTexts["browseBar.title"].firstMatch.exists, "No title beside the button")
        XCTAssertTrue(app.descendants(matching: .any)["favorites.sort.menu"].firstMatch.exists, "No Sort beside the button")
        let bar: CGRect = app.navigationBars.firstMatch.frame
        XCTAssertTrue(bar.contains(app.collectionSections.frame), "Not in the bar: \(app.collectionSections.frame)")
        XCTAssertGreaterThanOrEqual(app.collectionSections.frame.minX,
                                    app.staticTexts["browseBar.title"].firstMatch.frame.maxX, "Over the title")
        app.openCollectionSection("bookmarks")
        app.expectCollectionSection("bookmarks")
        shot("collection-largest-text-bookmarks")
        app.openCollectionSection("wordList")
        app.expectCollectionSection("wordList")
        shot("collection-largest-text-wordlist")
        // Export stays on the screen, and the chips scroll to Recent.
        XCTAssertLessThanOrEqual(app.descendants(matching: .any)["wordList.export"].firstMatch.frame.maxX,
                                 app.windows.firstMatch.frame.maxX)
        app.buttons["wordList.kind.word"].firstMatch.swipeLeft()
        app.buttons["wordList.kind.recent"].firstMatch.tap()
        shot("collection-largest-text-wordlist-recent")
    }

    /// A drag held partway, for a picture of the button and the dots between
    /// two sections; let go before halfway, it springs back.
    func testDragHeldPartwaySpringsBack() {
        launch("light")
        let window = app.windows.firstMatch
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "collection-swipe-partway"
            attachment.lifetime = .keepAlways
            self.add(attachment)
        }
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 4)
        app.expectCollectionSection("favorites")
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
