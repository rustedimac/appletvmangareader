import XCTest

/// Search's steps on Apple TV (docs/TESTING_GUIDE.md SRC-02): recents
/// under the keyboard while nothing is typed, suggestions while typing,
/// results after the "Search “…”" row.
final class SearchFlowUITests: XCTestCase {
    let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    func testRecentsThenSuggestionsThenResults() {
        let app = XCUIApplication.launched(seed: "searchRecents", tab: "search", extra: ["-demoServers"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no search field: \(fieldsSummary(app))")
        XCTAssertTrue(app.element("search.recent.Lantern").waitForExistence(timeout: 10), "no recents under the keyboard")
        XCTAssertTrue(app.element("search.clearRecents").exists)

        remote.press(.down)
        usleep(500_000)
        // The page changes under the field while typing (recents, then
        // suggestions and their results); the field keeps what was typed
        // (John, 2026-12-09: Korean syllables broke when it was rewritten).
        field.typeText("Lan")
        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'search.suggestion.title.'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "no title suggestions")
        XCTAssertFalse(app.element("search.recents").exists, "recents stayed while typing")
        field.typeText("tern")
        XCTAssertTrue(waitForValue(field, "Lantern"), "the field lost typed text: \(field.value ?? "nil")")
        XCTAssertFalse(app.staticTexts["shelf.search.Demo Kavita"].exists, "results showed before Search")

        submitSearch(app)
        XCTAssertTrue(app.staticTexts["shelf.search.Demo Kavita"].waitForExistence(timeout: 15))
        XCTAssertEqual(field.value as? String, "Lantern", "the field changed after Search")

        // A result poster opens its series page.
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 10), "no result posters")
        select(poster, .down)
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10), "a result poster didn't open its series")
    }

    /// Merged results drawn as a List open their series too: rows, like
    /// posters, sit under `TVSearchField`, where a NavigationLink can't
    /// reach the stack.
    func testMergedListResultOpensSeries() {
        let app = XCUIApplication.launched(seed: "searchMergedList", tab: "search", extra: ["-demoServers"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no search field: \(fieldsSummary(app))")
        remote.press(.down)
        usleep(500_000)
        field.typeText("Lantern")
        XCTAssertTrue(waitForValue(field, "Lantern"), "the field lost typed text: \(field.value ?? "nil")")
        submitSearch(app)
        let row = app.descendants(matching: .any)["search.merged"].buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no merged result rows")
        select(row, .down)
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10), "a merged List row didn't open its series")
    }

    /// A Browse tile opens its page: the tiles sit under `TVSearchField`,
    /// where a NavigationLink can't reach the stack.
    func testBrowseTileOpensItsPage() {
        let app = XCUIApplication.launched(tab: "search", extra: ["-demoServers"])
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10), "no search field: \(fieldsSummary(app))")
        select(app.element("browse.tile.people"), .down)
        XCTAssertTrue(app.element("browse.people").waitForExistence(timeout: 10), "the People tile didn't open its page")
    }

    func testStatusTileOpensAStatusPage() {
        let app = XCUIApplication.launched(tab: "search", extra: ["-demoServers"])
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10), "no search field: \(fieldsSummary(app))")
        _ = focus(app.element("browse.tile.people"), .down)
        select(app.element("browse.tile.status"), .right) // right of People, on the same row
        XCTAssertTrue(app.element("browse.status").waitForExistence(timeout: 10), "the Status tile didn't open its page")
        select(app.element("browse.status.Ongoing"), .left) // the first tile
        XCTAssertTrue(app.element("seriesQuery").waitForExistence(timeout: 10), "Ongoing didn't open its series")
    }

    func testYearTileOpensTheYears() {
        let app = XCUIApplication.launched(tab: "search", extra: ["-demoServers"])
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10), "no search field: \(fieldsSummary(app))")
        _ = focus(app.element("browse.tile.people"), .down)
        _ = focus(app.element("browse.tile.genres"), .left)
        _ = focus(app.element("browse.tile.year"), .down) // under Genres
        attach(app, "browse-tiles")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.element("browse.year.2013").waitForExistence(timeout: 10), "the Year tile didn't open its page")
        attach(app, "browse-year")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The app's fields and keyboard on one line, so a CI log that keeps
    /// only "error:" lines shows what the search field turned into.
    private func fieldsSummary(_ app: XCUIApplication) -> String {
        let lines = app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let fields = lines.filter { $0.range(of: "field|search|keyboard", options: .caseInsensitive) != nil }
        let shown = fields.isEmpty ? Array(lines.prefix(60)) : Array(fields.prefix(40))
        return String(shown.joined(separator: " ¦ ").prefix(6000))
    }

    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
