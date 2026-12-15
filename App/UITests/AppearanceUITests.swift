import XCTest

/// Apple TV: Settings > Display > Appearance (John 2026-12-04). Light and
/// Dark keep the app on one look whatever the Apple TV's own setting is,
/// and a choice applies as it's picked. The app was dark only until then.
/// TESTING_GUIDE DES-30.
final class AppearanceUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ appearance: String) -> XCUIApplication {
        .launched(seed: "servers", tab: "settings", extra: ["-uiTestingAppearance", appearance])
    }

    /// How bright the page is, 0 (black) to 1 (white).
    private func pageBrightness(_ app: XCUIApplication, _ name: String) -> CGFloat {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return AppearancePixels.medianLuminance(of: shot.image) ?? -1
    }

    private func waitForBrightness(_ app: XCUIApplication, _ passes: @escaping (CGFloat) -> Bool) {
        let changed = expectation(for: NSPredicate { _, _ in
            AppearancePixels.medianLuminance(of: app.screenshot().image).map(passes) ?? false
        }, evaluatedWith: nil)
        wait(for: [changed], timeout: 5)
    }

    func testLightAndDarkEachHoldTheirLook() {
        var app = launch("light")
        XCTAssertTrue(app.element("settings.appearance").waitForExistence(timeout: 15),
                      "No Appearance row in Settings:\n\(app.debugDescription)")
        let light = pageBrightness(app, "Settings, Light")
        XCTAssertGreaterThan(light, 0.6, "Light: the page should be light (brightness \(light))")
        app.terminate()

        app = launch("dark")
        XCTAssertTrue(app.element("settings.appearance").waitForExistence(timeout: 15))
        let dark = pageBrightness(app, "Settings, Dark")
        XCTAssertLessThan(dark, 0.25, "Dark: the page should be dark (brightness \(dark))")
    }

    func testPickingAnAppearanceAppliesAtOnce() {
        let app = launch("dark")
        let row = app.element("settings.appearance")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No Appearance row in Settings:\n\(app.debugDescription)")
        XCTAssertLessThan(pageBrightness(app, "Before"), 0.25)

        // Display sits low on the Settings root (18 focus stops down with
        // the "servers" seed, past focus()'s default 16), so allow more.
        select(row, maxPresses: 32)
        let light = app.element("settingsPicker.option.Light")
        XCTAssertTrue(light.waitForExistence(timeout: 5), "No Light choice on the panel:\n\(app.debugDescription)")
        XCTAssertTrue(app.element("settingsPicker.option.Automatic").exists)
        XCTAssertTrue(app.element("settingsPicker.option.Dark").exists)
        select(light)

        // Applied as picked: no Save button, and the row shows the choice.
        waitForBrightness(app) { $0 > 0.6 }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Settings should still be showing")
        XCTAssertGreaterThan(pageBrightness(app, "After picking Light"), 0.6)
    }

    /// Look job 11 (Brand surfaces): Home sits on the brand ground,
    /// midnight in Dark and #FFFBF7 in Light, with the ato。 mark beside
    /// the tab bar; other tabs have no mark. TESTING_GUIDE DES-30.
    func testHomeHasTheBrandGroundAndMark() {
        for (appearance, isLight) in [("dark", false), ("light", true)] {
            let app = XCUIApplication.launched(seed: "servers", tab: "home",
                                               extra: ["-uiTestingAppearance", appearance])
            let mark = app.element("tvTabMark")
            XCTAssertTrue(mark.waitForExistence(timeout: 15), "\(appearance): no ato。 mark on Home:\n\(app.debugDescription)")
            let shot = app.screenshot()
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = "Home, \(appearance)"
            attachment.lifetime = .keepAlways
            add(attachment)
            let ground = AppearancePixels.medianLuminance(of: shot.image) ?? -1
            if isLight {
                XCTAssertGreaterThan(ground, 0.9, "Light: brand ground #FFFBF7 expected (brightness \(ground))")
            } else {
                // Midnight #191023 is 0.07; the system's dark ground is darker or grey.
                XCTAssertEqual(ground, 0.07, accuracy: 0.03, "Dark: brand ground #191023 expected (brightness \(ground))")
            }
            app.terminate()
        }

        let app = XCUIApplication.launched(seed: "servers", tab: "library")
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 15))
        sleep(1) // the mark is set half a second after the tab changes
        XCTAssertFalse(app.element("tvTabMark").exists, "The mark is on Home only")
    }
}

/// Reads how bright a screenshot's page background is.
enum AppearancePixels {
    /// The median luminance, 0 to 1, of a column of pixels 2 pt in from the
    /// leading edge, between 30 % and 70 % of the height: page margin on
    /// every screen, clear of the bars.
    static func medianLuminance(of image: UIImage) -> CGFloat? {
        guard let cg = image.cgImage else { return nil }
        let width = cg.width, height = cg.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let x = min(width - 1, Int(2 * image.scale))
        var values: [CGFloat] = []
        for y in stride(from: height * 3 / 10, to: height * 7 / 10, by: 4) {
            let i = (y * width + x) * 4
            values.append((0.2126 * CGFloat(bytes[i]) + 0.7152 * CGFloat(bytes[i + 1]) + 0.0722 * CGFloat(bytes[i + 2])) / 255)
        }
        guard !values.isEmpty else { return nil }
        return values.sorted()[values.count / 2]
    }
}
