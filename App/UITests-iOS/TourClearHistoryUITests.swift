import XCTest

/// Checklist tour: ClearHistory (#421). Settings > History and Privacy >
/// Clear History & Stats, with the demo history. Steps, as
/// LargeScreenLayoutUITests.testClearHistoryKeepsReadingTimeByDefault
/// does, up to its confirmation: the page opens with History List on,
/// Reading Time off and Time Range on All Time; Clear asks first. This
/// tour stops at that confirmation and cancels it, so nothing is cleared.
/// Pass when: Opens a page with Time Range; nothing is cleared until you confirm.
final class TourClearHistoryUITests: ChecklistTour {
    func testClearHistory() {
        eachLook(["-demoServers", "-demoHistory", "-uiTestingTab", "settings"]) { look in
            let page = element("settings.historyPrivacy")
            for _ in 0..<12 where !(page.exists && page.isHittable) { app.swipeUp() }
            XCTAssertTrue(page.exists, "No History and Privacy row in Settings (\(look)):\n\(app.debugDescription)")
            page.tap()

            let row = element("settings.clearHistory")
            for _ in 0..<12 where !(row.exists && row.isHittable) { app.swipeUp() }
            XCTAssertTrue(row.exists, "No Clear History & Stats row (\(look)):\n\(app.debugDescription)")
            row.tap()

            let history = app.switches["clearHistory.history"]
            XCTAssertTrue(history.waitForExistence(slow: 8), "Clear History & Stats didn't open (\(look)):\n\(app.debugDescription)")
            XCTAssertTrue(app.switches["clearHistory.readingTime"].exists, "No Reading Time switch (\(look))")
            XCTAssertTrue(app.staticTexts["All Time"].exists, "No Time Range on All Time (\(look))")
            checkpoint("clear-history", look)

            // Clear asks first. Stop at the confirmation and cancel it.
            element("clearHistory.clear").tap()
            let confirm = app.alerts.firstMatch
            XCTAssertTrue(confirm.waitForExistence(slow: 5), "Clear didn't ask first (\(look))")
            checkpoint("clear-history-confirm", look)
            confirm.buttons["Cancel"].firstMatch.tap()

            // Cancelled: still on the page, and the row is still there.
            XCTAssertTrue(history.waitForExistence(slow: 5), "Cancel left the Clear History page (\(look))")
            checkpoint("clear-history-cancelled", look)
        }
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
}
