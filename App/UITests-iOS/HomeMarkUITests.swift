import XCTest

/// Home's top row shows the ato。 mark in place of the word "Home" (the
/// Look mockup's tab rule, John 2026-12-07), in Light and Dark, both
/// orientations, its "a" on the posters' line.
final class HomeMarkUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testHomeShowsTheMarkOnThePostersLine() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingAppearance", appearance]
            app.launch()
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                XCUIDevice.shared.orientation = orientation
                let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
                XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
                let mark = app.navigationBars.staticTexts
                    .matching(NSPredicate(format: "label == 'Ato Reader' AND identifier == 'browseBar.title'")).firstMatch
                XCTAssertTrue(mark.waitForExistence(slow: 5), "No ato。 mark on Home:\n\(app.debugDescription)")
                sleep(1)  // the mark moves onto the content line after layout
                XCTAssertEqual(mark.frame.minX, poster.frame.minX, accuracy: 1,
                               "\(appearance) \(orientation.rawValue): mark at \(mark.frame.minX), posters at \(poster.frame.minX)")
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "Home mark \(appearance) \(orientation == .portrait ? "portrait" : "landscape")"
                shot.lifetime = .keepAlways
                add(shot)
            }
            app.terminate()
            XCUIDevice.shared.orientation = .portrait
        }
    }
}
