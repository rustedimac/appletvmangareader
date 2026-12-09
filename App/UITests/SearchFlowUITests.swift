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
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("search.recent.Lantern").waitForExistence(timeout: 10), "no recents under the keyboard")
        XCTAssertTrue(app.element("search.clearRecents").exists)

        remote.press(.down)
        usleep(500_000)
        field.typeText("Lantern")
        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'search.suggestion.title.'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "no title suggestions")
        XCTAssertFalse(app.element("search.recents").exists, "recents stayed while typing")
        XCTAssertFalse(app.staticTexts["shelf.search.Demo Kavita"].exists, "results showed before Search")

        submitSearch(app)
        XCTAssertTrue(app.staticTexts["shelf.search.Demo Kavita"].waitForExistence(timeout: 15))
    }
}
