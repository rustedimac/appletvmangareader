import XCTest

/// Picture Presets on iPhone and iPad (John 2026-12-20): the reader's
/// Picture group applies a preset and saves the current picture as a new
/// one; Hold to Compare is there while the picture is changed; the
/// `picturePresets` gate hides all of it.
final class PicturePresetUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDirectionCueOff", "1"] + extra
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "Reader did not appear")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// Same as `PageToneUITests.openOptions`.
    private func openOptions() {
        if !element("reader.chrome.options").exists { point(0.5, 0.5).tap() }
        XCTAssertTrue(element("reader.chrome.options").waitForExistence(slow: 5), "No options button")
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        sleep(1)
    }

    /// Same as `PageToneUITests.scrollTo`.
    private func scrollTo(_ row: XCUIElement) {
        for _ in 0..<10 where !(row.exists && row.isHittable) {
            let win: CGRect = window.frame
            let panel: CGRect = element("reader.options.panel").frame.intersection(win)
            let x: CGFloat = (panel.midX - win.minX) / win.width
            let y0: CGFloat = (panel.maxY - 40 - win.minY) / win.height
            let y1: CGFloat = (panel.minY + 80 - win.minY) / win.height
            point(x, y0).press(forDuration: 0.05, thenDragTo: point(x, max(y1, y0 - 0.3)),
                               withVelocity: .slow, thenHoldForDuration: 0.3)
        }
    }

    private func pickPreset(_ name: String) {
        let row = app.buttons["reader.menu.picture.preset"]
        scrollTo(row)
        row.tap()
        let item = app.buttons[name].firstMatch
        XCTAssertTrue(item.waitForExistence(slow: 3), "No \(name) preset:\n\(app.debugDescription)")
        item.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", name), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5 * ciSlow), .completed, "Preset row didn't show \(name)")
    }

    func testApplySaveAndCompare() {
        launch()
        openOptions()
        let compare = element("reader.menu.picture.compare")
        scrollTo(compare)
        XCTAssertFalse(compare.isEnabled, "Nothing to compare on an unchanged picture")

        pickPreset("Night")
        XCTAssertEqual(element("reader.menu.picture.color").value as? String, "Night (Invert)")
        XCTAssertEqual(element("reader.page.0").value as? String, "loaded, adjusted")
        scrollTo(compare)
        XCTAssertTrue(compare.isEnabled)
        compare.press(forDuration: 1)
        XCTAssertEqual(element("reader.page.0").value as? String, "loaded, adjusted", "Letting go brings the picture back")

        // Changed from Night, so the new preset is the only one it matches.
        let more = element("reader.menu.picture.contrast.increase")
        scrollTo(more)
        more.tap()
        let save = element("reader.menu.picture.savePreset")
        scrollTo(save)
        save.tap()
        let prompt = app.alerts.firstMatch
        XCTAssertTrue(prompt.waitForExistence(slow: 5), "No name prompt:\n\(app.debugDescription)")
        let field = prompt.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(slow: 3), "No name field:\n\(prompt.debugDescription)")
        field.tap()
        field.typeText("Bedtime")
        prompt.buttons["Add"].firstMatch.tap()
        // The saved preset matches the picture, so the row names it.
        let row = app.buttons["reader.menu.picture.preset"]
        let named = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Bedtime'"), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [named], timeout: 5 * ciSlow), .completed)
        pickPreset("Old Scan")
        pickPreset("Bedtime")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// For the look check: the reader's Picture group and the Picture
    /// Presets page, in Light and Dark, in both orientations.
    func testScreenshots() {
        for appearance in ["light", "dark"] {
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                XCUIDevice.shared.orientation = orientation
                launch(["-uiTestingAppearance", appearance])
                openOptions()
                scrollTo(element("reader.menu.picture.reset"))
                attach("picture-group-\(appearance)-\(orientation == .portrait ? "portrait" : "landscape")")
                app.terminate()
            }
            // Settings in portrait: a swipe in a landscape window scrolls sideways.
            XCUIDevice.shared.orientation = .portrait
            app.launchArguments = ["-uiTesting", "-uiTestingAppearance", appearance]
            app.launch()
            let tab = app.tabBars.buttons["Settings"].exists ? app.tabBars.buttons["Settings"] : app.buttons["Settings"].firstMatch
            XCTAssertTrue(tab.waitForExistence(slow: 10), "No Settings tab")
            tab.tap()
            let readerDefaults = element("settings.readerDefaults")
            XCTAssertTrue(readerDefaults.waitForExistence(slow: 10))
            readerDefaults.tap()
            element("readerDefaults.manga").tap()
            let row = element("readerDefaults.picturePresets")
            for _ in 0..<20 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
            attach("defaults-picture-\(appearance)")
            row.tap()
            XCTAssertTrue(element("picturePresets.builtin-night").waitForExistence(slow: 5))
            attach("presets-page-\(appearance)")
            app.terminate()
        }
    }

    /// Dim in Dark Mode: pages are drawn darker while the app is dark, and
    /// left alone while it's light.
    func testDimInDarkMode() throws {
        for appearance in ["light", "dark"] {
            launch(["-uiTestingAppearance", appearance])
            let before = try pageBrightness()
            attach("dim-off-\(appearance)")
            openOptions()
            let row = element("reader.menu.dimInDarkMode")
            scrollTo(row)
            row.tap()
            attach("dim-row-\(appearance)")
            point(0.5, 0.08).tap()
            XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Options didn't close")
            sleep(1)
            let after = try pageBrightness()
            attach("dim-on-\(appearance)")
            XCTAssertEqual(after / before, appearance == "dark" ? 0.8 : 1, accuracy: 0.05, appearance)
            app.terminate()
        }
    }

    /// Average brightness of the middle of the page, 0 to 1.
    private func pageBrightness() throws -> Double {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let side = image.width / 3
        let middle = try XCTUnwrap(image.cropping(to: CGRect(x: side, y: image.height / 2 - side / 2, width: side, height: side)))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .medium
        context.draw(middle, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(pixel[0]) + Double(pixel[1]) + Double(pixel[2])) / 765
    }

    func testLockedGateHidesPresets() {
        launch(["-featureGate", "locked"])
        openOptions()
        let reset = element("reader.menu.picture.reset")
        scrollTo(reset)
        XCTAssertTrue(reset.exists)
        XCTAssertFalse(element("reader.menu.picture.preset").exists)
        XCTAssertFalse(element("reader.menu.picture.savePreset").exists)
    }
}
