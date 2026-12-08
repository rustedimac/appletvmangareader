import XCTest

/// Settings > Display > Appearance (John 2026-12-04): Light and Dark keep
/// the app on one look whatever the device says, and a choice applies at
/// once (no Save, no restart). TESTING_GUIDE IOS-60.
final class AppearanceUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ appearance: String?) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-uiTesting", "-demoServers", "-uiTestingTab", "settings"]
        if let appearance { args += ["-uiTestingAppearance", appearance] }
        app.launchArguments = args
        app.launch()
        return app
    }

    private func row(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "settings.appearance").firstMatch
    }

    /// Scrolls Settings until the Appearance row is on screen.
    private func showRow(_ app: XCUIApplication) -> XCUIElement {
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "settings.readerDefaults").firstMatch
            .waitForExistence(slow: 15), "Settings never showed:\n\(app.debugDescription)")
        // The row is below the first screen, and a list builds its rows
        // as they scroll in: scroll until it exists and can be tapped.
        let row = row(app)
        var swipes = 0
        while !(row.exists && row.isHittable), swipes < 10 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(row.exists && row.isHittable, "No Appearance row in Settings:\n\(app.debugDescription)")
        return row
    }

    /// How bright the page is, 0 (black) to 1 (white): the middle of the
    /// screen's left margin strip, which is always page background.
    private func pageBrightness(_ app: XCUIApplication, _ name: String) -> CGFloat {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return AppearancePixels.medianLuminance(of: shot.image) ?? -1
    }

    func testLightAndDarkEachHoldTheirLook() {
        var app = launch("light")
        _ = showRow(app)
        let light = pageBrightness(app, "Settings, Light")
        XCTAssertGreaterThan(light, 0.8, "Light: the page should be light (brightness \(light))")
        app.terminate()

        app = launch("dark")
        _ = showRow(app)
        let dark = pageBrightness(app, "Settings, Dark")
        XCTAssertLessThan(dark, 0.2, "Dark: the page should be dark (brightness \(dark))")
    }

    func testPickingAnAppearanceAppliesAtOnce() {
        let app = launch("light")
        let row = showRow(app)
        XCTAssertGreaterThan(pageBrightness(app, "Before"), 0.8)

        row.tap()
        let dark = app.buttons["Dark"].firstMatch
        XCTAssertTrue(dark.waitForExistence(slow: 5), "No Dark choice in the Appearance menu:\n\(app.debugDescription)")
        dark.tap()

        // Applied as picked: no Save button, same screen.
        let changed = expectation(for: NSPredicate { _, _ in
            (AppearancePixels.medianLuminance(of: app.screenshot().image) ?? 1) < 0.2
        }, evaluatedWith: nil)
        wait(for: [changed], timeout: 5 * ciSlow)
        XCTAssertLessThan(pageBrightness(app, "After picking Dark"), 0.2)
        XCTAssertTrue(self.row(app).exists, "Settings should still be showing")

        // And back, the same way.
        self.row(app).tap()
        let light = app.buttons["Light"].firstMatch
        XCTAssertTrue(light.waitForExistence(slow: 5))
        light.tap()
        let back = expectation(for: NSPredicate { _, _ in
            (AppearancePixels.medianLuminance(of: app.screenshot().image) ?? 0) > 0.8
        }, evaluatedWith: nil)
        wait(for: [back], timeout: 5 * ciSlow)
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
