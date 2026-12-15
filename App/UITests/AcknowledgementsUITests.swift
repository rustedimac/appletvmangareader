import XCTest

/// Settings > About > Acknowledgements on Apple TV: the page opens from the
/// bottom of Settings, lists the tvOS credits (the iPhone and iPad items
/// stay out), and a licence page shows its full text. The words come from
/// Acknowledgements.json, which tools/check_credits.py makes from
/// docs/CREDITS.md.
final class AcknowledgementsUITests: XCTestCase {
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    func testAcknowledgementsOpensFromSettingsAndShowsLicence() {
        let app = XCUIApplication.launched(tab: "settings")
        // About sits at the bottom of the Settings form, below the owner sections.
        focus(app.element("settings.acknowledgements"), maxPresses: 30)
        remote.press(.select)
        XCTAssertTrue(app.element("acknowledgements.intro").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("acknowledgements.item.libarchive").exists)
        XCTAssertFalse(app.element("acknowledgements.item.kanjium").exists,
                       "Pitch accents are an iPhone and iPad credit, not on Apple TV")
        attachScreenshot(app, name: "Acknowledgements TV 1")

        focus(app.element("acknowledgements.licence.libarchive"), maxPresses: 30)
        attachScreenshot(app, name: "Acknowledgements TV 2 licence row")
        remote.press(.select)
        XCTAssertTrue(app.element("licence.paragraph.0").waitForExistence(timeout: 5))
        attachScreenshot(app, name: "Acknowledgements TV 3 licence page")
    }

    /// Pictures for Screenshots on request (docs/CI.md).
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
