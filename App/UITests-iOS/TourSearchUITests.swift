import XCTest

/// Checklist tour: Search (#373). The Search tab with the demo servers and
/// the seeded recent searches (`-uiTestingSeed searchRecents`: Lantern,
/// Romance). Steps, as SearchFlowUITests does: select the empty field to
/// see the recents; swipe Lantern left to remove it; Clear All, which asks
/// first: its confirmation is checked and then Cancelled, so nothing is
/// cleared; type "Lantern" for suggestions; press Search for the results.
/// Pass when: Recent searches (swipe to remove, Clear All); suggestions
/// while typing; results only after Search.
final class TourSearchUITests: ChecklistTour {
    func testSearch() {
        eachLook(["-demoServers", "-uiTestingTab", "search", "-uiTestingSeed", "searchRecents"]) { look in
            let field = app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(slow: 10), "No search field (\(look)):\n\(app.debugDescription)")
            field.tap()
            let lantern = element("search.recent.Lantern")
            XCTAssertTrue(lantern.waitForExistence(slow: 5), "No recents with the field selected (\(look))")
            checkpoint("recents", look)

            // Swipe left removes one recent search.
            lantern.swipeLeft()
            let remove = app.buttons["Remove"].firstMatch
            if remove.waitForExistence(slow: 2) { remove.tap() }
            XCTAssertTrue(lantern.waitForNonExistence(timeout: 5 * ciSlow), "Swipe left didn't remove Lantern (\(look))")
            checkpoint("recents-after-swipe", look)

            // Clear All asks first. Stop at the confirmation and cancel it.
            element("search.clearRecents").tap()
            let confirm = app.alerts.buttons["search.confirmClearRecents"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(slow: 5), "Clear All didn't ask first (\(look))")
            checkpoint("clear-all-confirm", look)
            app.alerts.buttons["Cancel"].firstMatch.tap()
            XCTAssertTrue(element("search.recent.Romance").waitForExistence(slow: 5), "Cancel cleared the recents (\(look))")
            checkpoint("recents-kept", look)

            // Typing shows suggestions, not results.
            field.tap()
            field.typeText("Lantern")
            let title = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.suggestion.title.'")).firstMatch
            XCTAssertTrue(title.waitForExistence(slow: 15), "No title suggestions (\(look)):\n\(app.debugDescription)")
            XCTAssertFalse(app.staticTexts["shelf.search.Demo Kavita"].exists, "Results showed before Search (\(look))")
            checkpoint("suggestions", look)

            // Search (Return) shows the results.
            app.typeText("\n")
            XCTAssertTrue(app.staticTexts["shelf.search.Demo Kavita"].waitForExistence(slow: 15), "Search showed no results (\(look))")
            XCTAssertFalse(element("search.suggestions").exists, "Suggestions still open after Search (\(look))")
            checkpoint("results", look)
        }
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
}
