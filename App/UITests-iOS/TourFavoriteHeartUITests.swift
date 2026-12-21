import XCTest

/// Checklist tour: FavoriteHeart (#505). The Library's Demo Kavita with
/// `-demoFavorites` (series 1 to 4 are favorites, so none needs favoriting
/// here). Steps, as FavoriteMarkUITests does: the heart shows on a
/// favorite's poster in the Library grid; then Settings > Customize Home
/// (`settings.customizeHome`, as SettingsTitleUITests opens it), turn Show
/// Favorite Mark off (`browse.showsFavoriteMark`, the Posters switch, as
/// AuthorSortUITests flips its switch); back in the Library the heart is gone.
/// Pass when: White heart on its poster tag; gone when off.
final class TourFavoriteHeartUITests: ChecklistTour {
    func testFavoriteHeart() {
        eachLook(["-demoServers", "-demoFavorites", "-uiTestingTab", "library"]) { look in
            let server = app.buttons["library.server.Demo Kavita"]
            XCTAssertTrue(server.waitForExistence(slow: 15), "No server list (\(look)):\n\(app.debugDescription)")
            server.tap()
            let poster = app.buttons["poster.1"]
            XCTAssertTrue(poster.waitForExistence(slow: 10), "No posters (\(look))")
            sleep(1)
            let heart = app.descendants(matching: .any)["poster.favorite.1"]
            XCTAssertTrue(heart.waitForExistence(slow: 5), "No heart on favorite 1 (\(look)):\n\(app.debugDescription)")
            checkpoint("heart-on", look)

            // Settings > Customize Home > Show Favorite Mark off.
            tab("Settings").tap()
            let customize = app.buttons["settings.customizeHome"]
            for _ in 0..<8 where !(customize.exists && customize.isHittable) { app.swipeUp() }
            XCTAssertTrue(customize.exists && customize.isHittable, "No Customize Home in Settings (\(look))")
            customize.tap()
            let mark = app.descendants(matching: .any)["browse.showsFavoriteMark"].firstMatch
            for _ in 0..<10 where !(mark.exists && mark.isHittable) { app.swipeUp() }
            XCTAssertTrue(mark.exists, "No Show Favorite Mark switch (\(look)):\n\(app.debugDescription)")
            mark.switches.firstMatch.exists ? mark.switches.firstMatch.tap() : mark.tap()
            sleep(1)
            checkpoint("mark-off-settings", look)

            // Back to the Library: no heart while it is off.
            tab("Library").tap()
            if server.waitForExistence(slow: 3) { server.tap() }
            XCTAssertTrue(app.buttons["poster.1"].waitForExistence(slow: 10), "No posters after turning the mark off (\(look))")
            sleep(1)
            XCTAssertFalse(app.descendants(matching: .any)["poster.favorite.1"].exists, "The heart still shows with Show Favorite Mark off (\(look))")
            checkpoint("heart-off", look)
        }
    }

    /// The tab in the bottom bar, or the iPad tab menu's button for it
    /// (as TourCoverTagsUITests finds Library).
    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }
}
