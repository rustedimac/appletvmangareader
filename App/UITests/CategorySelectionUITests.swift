import XCTest

/// Picking which libraries/categories to import, against the offline demo
/// servers. Their categories are "all" (All Series) and "short" (Every Third).
final class CategorySelectionUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(tab: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", tab]
        app.launch()
        return app
    }

    private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    func testServerEditorListsCategoriesAndSavesTicks() {
        let app = launch(tab: "settings")
        select(app.element("settings.server.Demo Suwayomi"))

        // Editing a saved server loads its categories right away, all ticked.
        let all = app.element("categories.item.all")
        let short = app.element("categories.item.short")
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        XCTAssertEqual(all.value as? String, "on")
        XCTAssertEqual(short.value as? String, "on")

        XCTAssertTrue(focus(short, maxPresses: 16))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitUntil(short, "value == 'off'"))

        // A connection test keeps the ticks.
        XCTAssertTrue(focus(app.element("serverEditor.test"), maxPresses: 22))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(short.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil(short, "value == 'off'"))

        XCTAssertTrue(focus(app.element("serverEditor.save"), maxPresses: 22))
        XCUIRemote.shared.press(.select)
        let row = app.element("settings.server.Demo Suwayomi")
        XCTAssertTrue(row.waitForExistence(timeout: 10))

        // Reopening shows the saved choice.
        select(row)
        XCTAssertTrue(short.waitForExistence(timeout: 10))
        XCTAssertEqual(short.value as? String, "off")
        XCTAssertEqual(all.value as? String, "on")
    }

    func testSavedServerTicksApplyWithoutSave() {
        let app = launch(tab: "settings")
        let row = app.element("settings.server.Demo Suwayomi")
        select(row)
        let short = app.element("categories.item.short")
        XCTAssertTrue(short.waitForExistence(timeout: 10))
        select(short)
        XCTAssertTrue(waitUntil(short, "value == 'off'"))

        // Leave with Menu instead of Save; the tick sticks.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        select(row)
        XCTAssertTrue(short.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntil(short, "value == 'off'"))
    }

    func testCannotSaveWithNothingTicked() {
        let app = launch(tab: "settings")
        select(app.element("settings.server.Demo Suwayomi"))
        let toggleAll = app.element("categories.toggleAll")
        XCTAssertTrue(toggleAll.waitForExistence(timeout: 10))
        XCTAssertTrue(focus(toggleAll, maxPresses: 16))
        XCUIRemote.shared.press(.select) // "Select None"
        XCTAssertTrue(waitUntil(app.element("categories.item.all"), "value == 'off'"))
        XCTAssertFalse(app.element("serverEditor.save").isEnabled)
        select(toggleAll) // "Select All"
        XCTAssertTrue(waitUntil(app.element("serverEditor.save"), "isEnabled == true"))
    }

    func testLibraryTabPickerHidesUntickedCategory() {
        let app = launch(tab: "library")
        select(app.element("library.server.Demo Kavita"))
        XCTAssertTrue(app.element("category.all").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("category.short").exists)

        selectLibraryOption(app.element("library.chooseCategories"))
        let all = app.element("categories.item.all")
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        select(all)
        XCTAssertTrue(waitUntil(all, "value == 'off'"))
        // No Save button: the tick already applied, Menu just goes back.
        XCTAssertFalse(app.element("categories.save").exists)
        XCUIRemote.shared.press(.menu)

        XCTAssertTrue(app.element("category.short").waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilGone(app.element("category.all")), "the unticked library is still listed")
    }

    /// The picker's first row opens the server's content filters, and
    /// locking a library there still asks for a parental PIN first.
    func testLibraryTabPickerLinksToContentFilters() {
        let app = launch(tab: "library")
        select(app.element("library.server.Demo Kavita"))
        XCTAssertTrue(app.element("category.all").waitForExistence(timeout: 10))
        selectLibraryOption(app.element("library.chooseCategories"))
        let link = app.element("categories.contentFilters")
        XCTAssertTrue(app.element("categories.item.all").waitForExistence(timeout: 10))
        attach("Choose Libraries")
        select(link, .up)

        let level = app.element("content.category.all")
        XCTAssertTrue(level.waitForExistence(timeout: 10), "the server's content filters didn't open")
        attach("Content Filters")
        select(level)
        select(app.element("settingsPicker.option.Blurred and Locked"))
        XCTAssertTrue(app.alerts["Set a Parental PIN First"].waitForExistence(timeout: 10), "no PIN question")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// Waits for `predicate` (NSPredicate format) to hold for `element`.
func waitUntil(_ element: XCUIElement, _ predicate: String, timeout: TimeInterval = 10) -> Bool {
    let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)
    return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
}
