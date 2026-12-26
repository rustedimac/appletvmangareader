import XCTest

/// Search's steps on iPhone and iPad (docs/TESTING_GUIDE.md SRC-02):
/// recents when the field is selected and empty, suggestions while typing,
/// results after Search.
final class SearchFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(seed: String? = nil, appearance: String? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "search"]
            + (seed.map { ["-uiTestingSeed", $0] } ?? [])
            + (appearance.map { ["-uiTestingAppearance", $0] } ?? [])
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Typing shows suggestions (titles first) and no Search row (Return
    /// searches); Search shows the results grouped by server and keeps the
    /// text as a recent search.
    func testTypingSuggestsThenSearchShowsResults() {
        launch()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(element("search.hint").exists, "the empty page isn't the hint")
        field.tap()
        field.typeText("Lantern")
        let title = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.suggestion.title.'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "no title suggestions:\n\(app.debugDescription)")
        XCTAssertFalse(element("search.submitRow").exists, "Return searches on iPhone and iPad: no Search row")
        XCTAssertFalse(app.staticTexts["shelf.search.Demo Kavita"].exists, "results showed before Search")

        app.typeText("\n")
        XCTAssertTrue(app.staticTexts["shelf.search.Demo Kavita"].waitForExistence(timeout: 15), "Search showed no results")
        XCTAssertFalse(element("search.suggestions").exists)

        // Emptied with the field still selected: the search is now a recent
        // one. (iOS 26's search bar has no Cancel button to tap.)
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Lantern".count))
        XCTAssertTrue(element("search.recent.Lantern").waitForExistence(timeout: 5), "the search wasn't kept as recent")
    }

    /// Recents show once the field is selected and empty, not before; swipe
    /// left removes one, Clear All the rest. iPad lets go of the field on
    /// the first touch below it: the list stays and the touch still lands.
    func testRecentsRemoveBySwipeAndClearAll() {
        launch(seed: "searchRecents")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertFalse(element("search.recents").exists, "recents showed before the field was selected")
        field.tap()
        let lantern = element("search.recent.Lantern")
        XCTAssertTrue(lantern.waitForExistence(timeout: 5), "no recents with the field selected")
        XCTAssertTrue(element("search.recent.Romance").exists)

        lantern.swipeLeft()
        let remove = app.buttons["Remove"].firstMatch
        if remove.waitForExistence(timeout: 2) { remove.tap() }
        XCTAssertTrue(lantern.waitForNonExistence(timeout: 5), "swipe left didn't remove the entry")

        element("search.clearRecents").tap()
        // An alert's button is listed twice: take the first.
        let confirm = app.alerts.buttons["search.confirmClearRecents"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(slow: 5), "Clear All didn't ask first")
        confirm.tap()
        XCTAssertTrue(element("search.recent.Romance").waitForNonExistence(timeout: 5), "Clear All left an entry")
        XCTAssertTrue(element("search.hint").waitForExistence(timeout: 5), "the hint didn't come back")
    }

    /// Operators (SRC-03): typing a field's value offers it as a filter,
    /// picking it writes it into the box, and Return runs the query.
    func testOperatorSuggestionWritesTheFilter() {
        launch()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Chronicles genre:myst")
        let mystery = element("search.operator.genre:Mystery")
        XCTAssertTrue(mystery.waitForExistence(timeout: 15), "no genre value offered:\n\(app.debugDescription)")
        mystery.tap()
        XCTAssertEqual(field.value as? String, "Chronicles genre:Mystery ")
        app.typeText("\n")
        let kavita = app.staticTexts["shelf.search.Demo Kavita"]
        XCTAssertTrue(kavita.waitForExistence(timeout: 20), "the filtered search showed no results")
        // Mystery is every third demo series (2, 5, 8 …): every poster shown is one.
        let posters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 5))
        for poster in posters.allElementsBoundByIndex.prefix(8) {
            let id = Int(poster.identifier.dropFirst("poster.".count)) ?? 0
            XCTAssertEqual(id % 3, 2, "\(poster.identifier) isn't a Mystery series")
        }
    }

    /// Holding Surprise Me offers genres; one opens a series of it (SRC-05).
    func testHoldSurpriseMePicksAGenre() {
        launch()
        let surprise = element("discover.surprise")
        XCTAssertTrue(element("discover.chip.Mystery").waitForExistence(slow: 20), "no genres loaded")
        for _ in 0..<4 where !surprise.isHittable { app.swipeUp() }
        surprise.press(forDuration: 1.2)
        let mystery = app.buttons["Mystery"].firstMatch
        let item = element("discover.surprise.Mystery")
        XCTAssertTrue(item.waitForExistence(slow: 5) || mystery.isHittable, "no genres in the menu:\n\(app.debugDescription)")
        keepShot("surprise-genres")
        (item.exists ? item : mystery).tap()
        XCTAssertTrue(element("series.title").waitForExistence(slow: 20), "no series opened")
    }

    /// Browse > Year opens a year's series with Sort and Filter; Language
    /// lists the servers' languages (SRC-04).
    func testBrowseYearAndLanguage() {
        launch()
        let year = element("browse.tile.year")
        XCTAssertTrue(year.waitForExistence(slow: 10), "no Year tile")
        year.tap()
        let tile = element("browse.year.2013")
        XCTAssertTrue(tile.waitForExistence(slow: 10))
        XCTAssertTrue(element("browse.year.1990s").exists)
        keepShot("browse-year")
        tile.tap()
        XCTAssertTrue(app.staticTexts["shelf.search.Demo Kavita"].waitForExistence(slow: 15), "2013 lists nothing")
        XCTAssertTrue(element("facet.sort.menu").waitForExistence(slow: 5), "the year page has no Sort")
        XCTAssertTrue(element("facet.filter").exists)
        keepShot("browse-year-2013")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        let language = element("browse.tile.language")
        XCTAssertTrue(language.waitForExistence(slow: 10))
        language.tap()
        let japanese = element("browse.row.Japanese")
        XCTAssertTrue(japanese.waitForExistence(slow: 15), "no languages:\n\(app.debugDescription)")
        keepShot("browse-language")
        japanese.tap()
        XCTAssertTrue(app.staticTexts["shelf.search.Demo Kavita"].waitForExistence(slow: 15))
    }

    /// Nothing matched: the filter can be taken out in one tap (SRC-03).
    func testNoResultsOffersTheSearchWithoutItsFilter() {
        launch()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Lantern genre:nosuch\n")
        let without = element("search.without.genre:nosuch")
        XCTAssertTrue(without.waitForExistence(slow: 20), "no way out of no results:\n\(app.debugDescription)")
        keepShot("search-no-results")
        without.tap()
        XCTAssertTrue(app.staticTexts["shelf.search.Demo Kavita"].waitForExistence(slow: 15))
        XCTAssertEqual(field.value as? String, "Lantern")
    }

    /// Settings > Search > Search Filters lists the operators (SRC-03).
    func testSearchFiltersPage() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "settings",
                               "-uiTestingAppearance", "dark"]
        app.launch()
        let search = element("settings.search")
        for _ in 0..<4 where !(search.waitForExistence(timeout: 3) && search.isHittable) { app.swipeUp() }
        search.tap()
        let filters = element("settings.searchFilters")
        XCTAssertTrue(filters.waitForExistence(slow: 5))
        keepShot("settings-search")
        filters.tap()
        XCTAssertTrue(element("searchFilters.-genre:horror").waitForExistence(slow: 5))
        keepShot("search-filters")
        for _ in 0..<12 where !element("searchFilters.collection:classics").isHittable { app.swipeUp() }
        XCTAssertTrue(element("searchFilters.collection:classics").exists)
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1) // let the form lay out on its side
        keepShot("search-filters-end-landscape")
    }

    private func keepShot(_ name: String) {
        // The whole screen: on its side, `app.screenshot()` cuts the picture off.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A genre suggestion picked mid-query joins the query as `genre:`
    /// instead of opening the genre's page (John, 2026-12-15).
    func testGenrePickedMidQueryJoinsTheQuery() {
        launch()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Chronicles myst")
        let mystery = element("search.suggestion.tag.Mystery")
        XCTAssertTrue(mystery.waitForExistence(timeout: 15), "no genre suggested for the last word:\n\(app.debugDescription)")
        mystery.tap()
        XCTAssertEqual(field.value as? String, "Chronicles genre:Mystery ")
        XCTAssertFalse(app.navigationBars["Mystery"].exists, "the genre's page opened")
    }

    /// Results of a search with filters offer Save as Smart List, whose
    /// alert says the rules it makes.
    func testASearchWithFiltersSavesAsASmartList() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        for appearance in ["light", "dark"] {
            launch(appearance: appearance)
            let field = app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap()
            field.typeText("genre:Mystery is:completed\n")
            let save = app.buttons["search.saveSmartList"]
            XCTAssertTrue(save.waitForExistence(slow: 15), "no Save as Smart List over the results:\n\(app.debugDescription)")
            keepShot("search-save-smart-list-\(appearance)")
            save.tap()
            let rules = NSPredicate(format: "label CONTAINS 'Genre is Mystery and Status is Completed'")
            XCTAssertTrue(app.alerts.staticTexts.matching(rules).firstMatch.waitForExistence(slow: 10))
            XCTAssertEqual(app.alerts.textFields.firstMatch.value as? String, "genre:Mystery is:completed", "the name isn't the search")
            keepShot("search-name-smart-list-\(appearance)")
            app.alerts.buttons["Create List"].tap()
            XCTAssertTrue(element("facet.saved").waitForExistence(slow: 5), "nothing says the list was saved")
            XCUIDevice.shared.orientation = .landscapeLeft
            Thread.sleep(forTimeInterval: 2)
            keepShot("search-saved-smart-list-landscape-\(appearance)")
            XCUIDevice.shared.orientation = .portrait
            Thread.sleep(forTimeInterval: 2)
        }
    }

    /// A recent search picked runs it again (iPad too, where the pick's
    /// own touch ends the search first).
    func testPickingARecentSearchShowsItsResults() {
        launch(seed: "searchRecents")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        let lantern = element("search.recent.Lantern")
        XCTAssertTrue(lantern.waitForExistence(timeout: 5))
        lantern.tap()
        XCTAssertTrue(app.staticTexts["shelf.search.Demo Kavita"].waitForExistence(timeout: 15))
        XCTAssertEqual(field.value as? String, "Lantern")
    }

    /// Browse > Genres lists the demo servers' genres; one opens its series
    /// with Sort and Filter, and a sort change keeps the page (plan step 3).
    func testBrowseGenresOpensAGenreWithSortAndFilter() {
        launch()
        let tile = element("browse.tile.genres")
        XCTAssertTrue(tile.waitForExistence(slow: 10), "no Browse tiles under the search field")
        tile.tap()
        let mystery = element("browse.genre.Mystery")
        XCTAssertTrue(mystery.waitForExistence(slow: 15), "Genres lists no Mystery:\n\(app.debugDescription)")
        mystery.tap()
        let sort = element("facet.sort.menu")
        XCTAssertTrue(sort.waitForExistence(slow: 15), "the genre page has no Sort")
        XCTAssertTrue(element("facet.filter").exists)
        sort.tap()
        let order = app.buttons["A to Z"].firstMatch
        XCTAssertTrue(order.waitForExistence(slow: 5), "no order button in the sort panel:\n\(app.debugDescription)")
        order.tap()
        XCTAssertTrue(app.buttons["Z to A"].firstMatch.waitForExistence(slow: 5), "the order didn't switch in the open panel")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "genre-sort-menu"
        shot.lifetime = .keepAlways
        add(shot)
        app.closePopover(app.buttons["facet.sort.titleAscending"])
        element("facet.filter").tap()
        XCTAssertTrue(app.buttons["Reset"].firstMatch.waitForExistence(slow: 5), "a changed sort offers no Reset")
    }

    /// Discover under the field: genre chips open their series, Surprise Me
    /// opens a series page (plan step 4).
    func testDiscoverChipsAndSurpriseMe() {
        launch()
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'discover.chip.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(slow: 15), "Discover shows no genre chips:\n\(app.debugDescription)")
        chip.tap()
        XCTAssertTrue(element("facet.sort.menu").waitForExistence(slow: 15), "a chip didn't open its genre page")
        app.navigationBars.buttons.firstMatch.tap()
        let surprise = element("discover.surprise")
        XCTAssertTrue(surprise.waitForExistence(slow: 10))
        surprise.tap()
        XCTAssertTrue(element("series.title").waitForExistence(slow: 20), "Surprise Me opened no series")
    }
}
