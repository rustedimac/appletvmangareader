import XCTest

/// Settings > About > Acknowledgements on iPhone and iPad: the credits for
/// iOS (the dictionary's own credits sit under Dictionary Sources), and a
/// licence page shows its full text. The words come from
/// Acknowledgements.json, which tools/check_credits.py makes from
/// docs/CREDITS.md.
final class AcknowledgementsIOSUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
        XCTAssertTrue(tab("Home").waitForExistence(timeout: 15), "No Home tab:\n\(app.debugDescription)")
    }

    func testAcknowledgementsShowsCreditsAndLicence() {
        open("Settings")
        // Swipes go to the form, as in SettingsTitleUITests.
        for _ in 0..<6 { formElement().swipeDown() }
        let row = app.descendants(matching: .any)["settings.acknowledgements"]
        XCTAssertTrue(scrollTo(row), "No settings.acknowledgements row:\n\(app.debugDescription)")
        row.tap()

        XCTAssertTrue(app.descendants(matching: .any)["acknowledgements.item.jmdict-and-kanjidic2"]
            .waitForExistence(timeout: 5), "Acknowledgements didn't open:\n\(app.debugDescription)")
        XCTAssertTrue(scrollTo(app.descendants(matching: .any)["acknowledgements.dictionarySources"]),
                      "No acknowledgements.dictionarySources row:\n\(app.debugDescription)")

        let licence = app.descendants(matching: .any)["acknowledgements.licence.libarchive"]
        XCTAssertTrue(scrollTo(licence), "No acknowledgements.licence.libarchive row:\n\(app.debugDescription)")
        licence.tap()
        XCTAssertTrue(app.descendants(matching: .any)["licence.paragraph.0"].waitForExistence(timeout: 5),
                      "The libarchive licence didn't open:\n\(app.debugDescription)")
    }

    private func formElement() -> XCUIElement {
        let form = app.descendants(matching: .any)["settingsPage.form"].firstMatch
        if form.exists { return form }
        return app.collectionViews.firstMatch
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        // An iPad sidebar row is a cell.
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func open(_ title: String) {
        let button = tab(title)
        XCTAssertTrue(button.waitForExistence(timeout: 5), "No \(title) tab")
        button.tap()
    }

    /// Scrolls the form until `element` is on screen: up first, then back
    /// down (as in SettingsTitleUITests).
    private func scrollTo(_ element: XCUIElement) -> Bool {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return true }
            formElement().swipeUp()
        }
        for _ in 0..<12 {
            if element.exists && element.isHittable { return true }
            formElement().swipeDown()
        }
        return element.exists && element.isHittable
    }
}
