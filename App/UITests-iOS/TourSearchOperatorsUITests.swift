import XCTest

/// Checklist tour: SearchOperators (#388). The Search tab with the demo
/// servers. Each query is typed into the field and run with Return, as
/// SearchFlowUITests.testOperatorSuggestionWritesTheFilter does for
/// `genre:` (typing, then Return). Queries: an exact phrase, OR, a
/// negated word, genre:, and two with bad syntax (an unclosed quote and
/// stray operators). Only `genre:` is driven by an existing UI test; the
/// other forms are typed the same way and checked by eye (SearchQueryTests
/// in Packages/MangaCore covers their parsing).
/// Pass when: Each narrows results as written; bad syntax still searches.
final class TourSearchOperatorsUITests: ChecklistTour {
    private static let queries = [
        "\"Lantern\"",
        "Lantern OR Chronicles",
        "Chronicles -Romance",
        "genre:Romance",
        "\"Lantern",
        "OR -- genre:",
    ]

    func testSearchOperators() {
        eachLook(["-demoServers", "-uiTestingTab", "search"]) { look in
            let field = app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(slow: 10), "No search field (\(look)):\n\(app.debugDescription)")
            for (index, query) in Self.queries.enumerated() {
                field.tap()
                // Clear whatever the last query left in the field.
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 60))
                field.typeText(query)
                sleep(1)
                checkpoint("operator-\(index + 1)-typed", look)
                app.typeText("\n")
                // Return runs the search: no suggestions are open after it.
                sleep(3)
                XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "search.suggestions").firstMatch.exists,
                               "Suggestions still open after Return for \(query) (\(look))")
                checkpoint("operator-\(index + 1)-results", look)
            }
        }
    }
}
