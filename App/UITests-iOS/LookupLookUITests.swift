import XCTest

/// Look Up and Word List in the Look (job 10): the Look Up sheet at both
/// heights, then Collection > Word List with a saved word and phrase, in
/// Light and Dark, both orientations, for the look check on iPhone and
/// iPads (screenshots.yml). The demo reader's drawn Japanese and the
/// fixture dictionary, as in `LookupUITests`.
final class LookupLookUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let fixture: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/fixture.json").path

    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func launch(_ args: [String], _ appearance: String) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-wordListPersist", "-lookupDictionaryFixture", Self.fixture,
                               "-uiTestingAppearance", appearance] + args
        app.launch()
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Holds 猫が魚を食べている on the demo's first page (`DemoJapanesePage`)
    /// until the panel opens.
    private func openPanel() {
        let page = element("reader.page.0")
        XCTAssertTrue(page.waitForExistence(slow: 15), "No first page")
        let aspect = page.frame.height > 0 ? page.frame.width / page.frame.height : 0.7
        let spot = page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62 + (0.062 * 1.25 / 2 + 0.062 * 0.7) * aspect))
        let deadline = Date().addingTimeInterval(40 * ciSlow)
        while Date() < deadline, !element("lookup.panel").exists {
            spot.press(forDuration: 1.3)
            _ = element("lookup.panel").waitForExistence(slow: 3)
        }
        XCTAssertTrue(element("lookup.panel").exists, "Look Up didn't open")
    }

    private func shoot(_ orientation: UIDeviceOrientation, _ name: String) {
        XCUIDevice.shared.orientation = orientation
        for appearance in ["light", "dark"] {
            let tag = "\(name)-\(appearance)"
            launch(["-readerDemo", "-readerDemoJapanese", "1"], appearance)
            openPanel()
            for id in ["lookup.card.saveWord", "lookup.savePhrase"] {
                let save = app.buttons[id]
                XCTAssertTrue(save.waitForExistence(slow: 5), "No \(id)")
                if save.label != "Saved" { save.tap() }
            }
            sleep(1)
            snapshot("lookup-\(tag)-half")
            element("lookup.panel").swipeUp()
            sleep(1)
            snapshot("lookup-\(tag)-large")
            app.terminate()

            // Launched upright, then turned: an iPhone launched in landscape
            // can open the Collection pager on another section's page, so
            // Word List's rows never load.
            XCUIDevice.shared.orientation = .portrait
            launch(["-uiTestingTab", "wordList"], appearance)
            XCTAssertTrue(element("wordList.rows").waitForExistence(slow: 15), "No Word List rows")
            XCUIDevice.shared.orientation = orientation
            sleep(1)
            snapshot("wordlist-\(tag)")
            // In a landscape iPhone the rows start below the filters.
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.'")).firstMatch
            for _ in 0..<3 where !(row.exists && row.isHittable) { element("wordList.kinds").swipeUp() }
            snapshot("wordlist-\(tag)-rows")
            // The hold menu itself is tested in LookupUITests; this is only its
            // picture, so a row that won't scroll into view skips it.
            if row.exists {
                row.press(forDuration: 1.0)
                sleep(1)
                snapshot("wordlist-\(tag)-menu")
            }
            app.terminate()
        }
    }

    /// The violet tint app-wide (PR 687): Settings' switches, links and
    /// values, top and scrolled, Light and Dark.
    func testSettingsTint() {
        for appearance in ["light", "dark"] {
            launch(["-demoServers", "-demoFavorites", "-uiTestingTab", "settings"], appearance)
            sleep(2)
            snapshot("settings-\(appearance)-top")
            app.swipeUp()
            sleep(1)
            snapshot("settings-\(appearance)-middle")
            app.terminate()
        }
    }

    func testLookUpAndWordListPortrait() { shoot(.portrait, "portrait") }

    func testLookUpAndWordListLandscape() { shoot(.landscapeLeft, "landscape") }
}
