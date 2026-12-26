import XCTest

/// Settings > About > Acknowledgements on iPhone and iPad: the credits for
/// iOS (the dictionary's own credits sit under Dictionary Sources), each
/// credit's rows in a card of their own under its words, and a licence page
/// shows its full text. The words come from Acknowledgements.json, which
/// tools/check_credits.py makes from docs/CREDITS.md.
final class AcknowledgementsIOSUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        launch()
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(appearance: String? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        if let appearance { app.launchArguments += ["-uiTestingAppearance", appearance] }
        app.launch()
        XCTAssertTrue(tab("Home").waitForExistence(timeout: 15), "No Home tab:\n\(app.debugDescription)")
    }

    func testAcknowledgementsShowsCreditsAndLicence() {
        openAcknowledgements()
        // Two credits link Dictionary Sources, so two rows carry the name.
        XCTAssertTrue(scrollTo(element("acknowledgements.dictionarySources")),
                      "No acknowledgements.dictionarySources row:\n\(app.debugDescription)")

        let licence = element("acknowledgements.licence.libarchive")
        XCTAssertTrue(scrollTo(licence), "No acknowledgements.licence.libarchive row:\n\(app.debugDescription)")
        licence.tap()
        XCTAssertTrue(element("licence.paragraph.0").waitForExistence(slow: 5),
                      "The libarchive licence didn't open:\n\(app.debugDescription)")
    }

    /// A credit's rows (a licence page, Dictionary Sources, web links) sit
    /// right under its words, as one card, with a wider gap before the next
    /// credit. When every credit of a group shared one section, a credit's
    /// rows sat as square strips between loose text, as close to the next
    /// credit as to their own (John, 2026-12-14). Measured on Stroke order,
    /// which has two links and Korean meanings after it. Keeps pictures of
    /// Dictionary Sources and of the whole page, top to bottom, then of its
    /// top in Dark, upright and on its side, for Screenshots on request
    /// (docs/CI.md).
    func testCreditRowsSitWithTheirCredit() {
        openAcknowledgements()
        attachScreenshot("Acknowledgements 01")

        let sources = element("acknowledgements.dictionarySources")
        XCTAssertTrue(scrollTo(sources), "No acknowledgements.dictionarySources row:\n\(app.debugDescription)")
        sources.tap()
        XCTAssertTrue(element("lookupSources.edrdg").waitForExistence(slow: 5),
                      "Dictionary Sources didn't open:\n\(app.debugDescription)")
        attachScreenshot("Dictionary Sources 1")
        scrollUp(0.6)
        attachScreenshot("Dictionary Sources 2")
        app.backButton().tap()

        let words = element("acknowledgements.item.kanjivg")
        let firstLink = element("acknowledgements.link.kanjivg.KanjiVG")
        let lastLink = element("acknowledgements.link.kanjivg.CC BY-SA 3.0")
        let next = element("acknowledgements.item.basic-korean-dictionary")
        XCTAssertTrue(words.waitForExistence(slow: 5), "Back from Dictionary Sources, no Stroke order credit")
        for _ in 0..<8 where !(next.exists && next.isHittable) { scrollUp(0.2) }
        for (name, part) in [("words", words), ("first link", firstLink), ("last link", lastLink),
                             ("next credit", next)] {
            XCTAssertTrue(part.exists, "Stroke order's \(name) isn't on screen:\n\(app.debugDescription)")
        }
        let inside = firstLink.frame.minY - words.frame.maxY
        let between = next.frame.minY - lastLink.frame.maxY
        attachScreenshot("Acknowledgements 02 Stroke order")

        // The rest of the page, a little over half a screen at a time.
        let last = element("acknowledgements.item.server-names")
        var shot = 2
        for _ in 0..<24 where !(last.exists && last.isHittable) {
            scrollUp(0.6)
            shot += 1
            attachScreenshot(String(format: "Acknowledgements %02d", shot))
        }
        XCTAssertTrue(last.exists, "The last credit (Servers) never came on screen")
        scrollUp(0.6)
        attachScreenshot(String(format: "Acknowledgements %02d end", shot + 1))

        // The top of the page in Dark, where a card is closest to the page
        // in tone, upright and on its side.
        app.terminate()
        launch(appearance: "dark")
        openAcknowledgements()
        attachScreenshot("Acknowledgements Dark 1")
        scrollUp(0.6)
        attachScreenshot("Acknowledgements Dark 2")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)  // let the form lay out in the new orientation
        attachScreenshot("Acknowledgements Dark 3 landscape")
        XCUIDevice.shared.orientation = .portrait

        XCTAssertGreaterThan(between, inside + 8,
                             "Stroke order's links are as close to the next credit (\(between) pt) as to their own words (\(inside) pt): a credit's rows should sit with it, apart from the next")
    }

    private func openAcknowledgements() {
        open("Settings")
        // Swipes go to the form, as in SettingsTitleUITests.
        for _ in 0..<6 { formElement().swipeDown() }
        let row = element("settings.acknowledgements")
        XCTAssertTrue(scrollTo(row), "No settings.acknowledgements row:\n\(app.debugDescription)")
        row.tap()
        XCTAssertTrue(element("acknowledgements.item.jmdict-and-kanjidic2").waitForExistence(slow: 5),
                      "Acknowledgements didn't open:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Moves the page up by `part` of the form's height, with no fling, so
    /// pictures taken between moves overlap.
    private func scrollUp(_ part: CGFloat) {
        let form = formElement()
        let from = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + part / 2))
        let to = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 - part / 2))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    private func attachScreenshot(_ name: String) {
        // The whole screen: on its side, `app.screenshot()` cuts the
        // picture off (it crops the upright screen to the turned frame).
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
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
