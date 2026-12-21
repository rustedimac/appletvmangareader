import XCTest

/// Checklist tour: SettingsRows (#210 #262 #324). Steps: the Settings tab,
/// then Default Reader Settings (checkpoint, Back), then Customize Home
/// (checkpoint). Navigation as in `SettingsRowLayoutUITests`
/// (`openSettingsPage`, `settingsTab`).
/// Pass when: Secondary text readable; "Apple Intelligence" and "Fill Release Gaps" on one line; tapping anywhere on a picker row opens its menu; choice titles plain, check mark in accent.
final class TourSettingsRowsUITests: ChecklistTour {
    func testSettingsRows() {
        eachLook(["-demoServers"]) { look in
            openSettingsPage("settings.readerDefaults", title: "Default Reader Settings", look)
            checkpoint("reader-defaults", look)
            let back = app.backButton()
            XCTAssertTrue(back.exists, "No back button on Default Reader Settings (\(look))")
            back.tap()
            openSettingsPage("settings.customizeHome", title: nil, look)
            checkpoint("customize-home", look)
        }
    }

    private func openSettingsPage(_ identifier: String, title: String?, _ look: String) {
        let settings = settingsTab()
        XCTAssertTrue(settings.waitForExistence(slow: 15), "No Settings tab (\(look)):\n\(app.debugDescription)")
        settings.tap()
        let row = app.descendants(matching: .any)[identifier]
        // The list builds its rows as they scroll in, so scroll for a row
        // below the screen before giving up.
        if !row.waitForExistence(slow: 5) {
            for _ in 0..<6 where !row.exists { app.swipeUp() }
        }
        XCTAssertTrue(row.waitForExistence(slow: 5), "No \(identifier) row (\(look)):\n\(app.debugDescription)")
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        if let title {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(slow: 5), "\(title) didn't open (\(look))")
        }
        sleep(1)
    }

    private func settingsTab() -> XCUIElement {
        let inBar = app.tabBars.buttons["Settings"]
        if inBar.waitForExistence(slow: 15) { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == 'Settings'")).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == 'Settings'")).firstMatch
    }
}
