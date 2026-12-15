import XCTest

/// Pages pushed from Settings keep a small title that never jumps on scroll (John 2026-12-01, iPad Customize Home), the Settings tab's title is level with the other tabs', and Add Server's Server Type picker has no card behind it. TESTING_GUIDE IOS-52.
final class SettingsTitleUITests: XCTestCase {
    private var app: XCUIApplication!

    /// A small (inline) title is about 17 pt tall; a large title is ~41 pt.
    private static let smallTitleHeight: CGFloat = 30
    private static let jumpTolerance: CGFloat = 2
    /// Per channel, out of 255.
    private static let colorTolerance = 3

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"]
        app.launch()
        XCTAssertTrue(tab("Home").waitForExistence(slow: 15), "No Home tab:\n\(app.debugDescription)")
    }

    // MARK: Small titles on pushed pages

    func testPushedSettingsPagesKeepASmallTitle() {
        openFromSettings("settings.customizeHome")
        checkSmallTitle("Customize Home")
        goBack()

        openFromSettings("settings.addServer")
        checkSmallTitle("Add Server")
        goBack()

        openFromSettings("settings.readerDefaults")
        checkSmallTitle("Default Reader Settings")
        goBack()
    }

    // MARK: Settings' own title, level with the other tabs

    /// The Settings tab's title sits where Home's, Library's and
    /// Collection's do: same height, same leading line, same size. Its
    /// system large title used to sit on a row under the bar, about 50 pt
    /// lower (John 2026-12-02, iPhone). Where the iPad tab bar names the
    /// screen, tab roots draw no title and there is nothing to compare.
    func testSettingsTitleIsLevelWithTheOtherTabs() throws {
        var others: [(String, CGRect)] = []
        for name in ["Home", "Library", "Collection"] {
            open(name)
            // Home's title is the ato。 mark, read as "Ato Reader".
            if let frame = barTitleFrame(name == "Home" ? "Ato Reader" : name) { others.append((name, frame)) }
        }
        guard !others.isEmpty else { throw XCTSkip("Tab roots draw no title here (the tab bar names them)") }
        open("Settings")
        guard let settings = barTitleFrame("Settings") else {
            XCTFail("No Settings title in the bar (the other tabs have one):\n\(app.debugDescription)")
            return
        }
        for (name, frame) in others {
            XCTAssertEqual(settings.minY, frame.minY, accuracy: 1,
                           "Settings title top \(settings.minY), \(name) \(frame.minY)")
            XCTAssertEqual(settings.minX, frame.minX, accuracy: 1,
                           "Settings title leading \(settings.minX), \(name) \(frame.minX)")
            XCTAssertEqual(settings.height, frame.height, accuracy: 1,
                           "Settings title height \(settings.height), \(name) \(frame.height)")
        }
    }

    /// The frame of a tab root's drawn bar title, nil if it draws none.
    private func barTitleFrame(_ title: String) -> CGRect? {
        let text = app.navigationBars.staticTexts
            .matching(NSPredicate(format: "label == %@ AND identifier == 'browseBar.title'", title)).firstMatch
        guard text.waitForExistence(slow: 5) else { return nil }
        sleep(1)  // the title moves onto the content line after layout
        return text.frame
    }

    // MARK: Server Type picker

    /// Add Server's Server Type picker sits on the page: the pixel just left
    /// of the track matches the page above it, so no card is behind it (with
    /// a card, the track sat inset in it and that pixel was the card).
    /// On an iPhone in portrait the type is a menu row (a card row, not a
    /// segmented track), so there is no track to check there.
    func testServerTypePickerHasNoCard() throws {
        openFromSettings("settings.addServer")
        XCTAssertTrue(app.textFields["serverEditor.name"].waitForExistence(slow: 5), "Add Server didn't open")
        sleep(1)

        var control = app.segmentedControls["serverEditor.kind"]
        if !control.exists {
            control = app.descendants(matching: .any)["serverEditor.kind"].firstMatch
        }
        guard control.waitForExistence(slow: 5) else {
            XCTFail("No Server Type picker:\n\(app.debugDescription)")
            return
        }
        guard control.elementType == .segmentedControl else {
            throw XCTSkip("Server Type is a menu row in this window, so there is no segmented track to check")
        }

        let window: CGRect = app.windows.firstMatch.frame
        let track: CGRect = control.frame
        let y = track.midY
        // The window's own picture: on iPad the app can be a floating window
        // that doesn't start at the screen's corner (iPad mini landscape,
        // iOS 27.2), and `pixel` counts from the window's corner.
        let shot = app.windows.firstMatch.screenshot().image

        // The page itself, above the track beside the "Server Type" header
        // (the header text starts further in). The window's edge could be
        // the iPad sidebar.
        guard let page = pixel(atX: track.minX - 6, y: track.minY - 44, in: shot, window: window),
              let beside = pixel(atX: track.minX - 6, y: y, in: shot, window: window) else {
            XCTFail("Couldn't read the screenshot pixels at y \(y)")
            return
        }
        XCTAssertTrue(sameColour(page, beside),
                      "Server Type has a card behind it: page \(page), 6 pt left of the track \(beside) (track \(track))")
    }

    // MARK: Helpers

    /// The title in the navigation bar stays small and in place when the
    /// form scrolls down and back up.
    private func checkSmallTitle(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(slow: 10), "\(title) didn't open:\n\(app.debugDescription)",
                      file: file, line: line)
        let text = bar.staticTexts[title]
        XCTAssertTrue(text.waitForExistence(slow: 5), "No title \"\(title)\" in the bar:\n\(app.debugDescription)",
                      file: file, line: line)
        sleep(1)
        let before: CGRect = text.frame
        XCTAssertLessThan(before.height, Self.smallTitleHeight,
                          "\(title): title is \(before.height) pt tall, not a small title", file: file, line: line)

        let form = formElement()
        form.swipeUp()
        sleep(1)
        form.swipeDown()
        form.swipeDown()
        sleep(1)

        let after = app.navigationBars[title].staticTexts[title]
        XCTAssertTrue(after.waitForExistence(slow: 5), "\(title): title gone after scrolling",
                      file: file, line: line)
        let afterFrame: CGRect = after.frame
        XCTAssertLessThan(afterFrame.height, Self.smallTitleHeight,
                          "\(title): title is \(afterFrame.height) pt tall after scrolling", file: file, line: line)
        XCTAssertEqual(afterFrame.minY, before.minY, accuracy: Self.jumpTolerance,
                       "\(title): title jumped from \(before.minY) to \(afterFrame.minY) on scroll",
                       file: file, line: line)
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
        XCTAssertTrue(button.waitForExistence(slow: 5), "No \(title) tab")
        button.tap()
    }

    /// Opens the Settings tab, scrolls back to its top, scrolls to the row
    /// and opens it.
    private func openFromSettings(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        open("Settings")
        // Swipes go to the form: a swipe on the app didn't scroll Settings
        // in landscape.
        for _ in 0..<6 { formElement().swipeDown() }
        let row = app.descendants(matching: .any)[identifier]
        XCTAssertTrue(scrollTo(row), "No \(identifier) row:\n\(app.debugDescription)", file: file, line: line)
        row.tap()
    }

    /// Scrolls the form until `element` is on screen: down first, then
    /// back up (a swipe back to the top doesn't always land there in
    /// iPhone landscape, and the row can be above).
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

    /// The bar's Back button. In iPad landscape the first bar button can
    /// be the sidebar's Edit, which put the sidebar into edit mode.
    private func goBack() {
        let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        if back.waitForExistence(slow: 3) {
            back.tap()
        } else {
            app.navigationBars.buttons.matching(NSPredicate(format: "label == 'Settings' OR label == 'Back'")).firstMatch.tap()
        }
    }

    private typealias RGB = (r: Int, g: Int, b: Int)

    private func sameColour(_ a: RGB, _ b: RGB) -> Bool {
        let tolerance = Self.colorTolerance
        return abs(a.r - b.r) <= tolerance && abs(a.g - b.g) <= tolerance && abs(a.b - b.b) <= tolerance
    }

    /// The colour of the screenshot at a point in window points. The pixel
    /// scale is the image width over the window's width; a landscape
    /// screenshot comes back in portrait pixels and is turned upright first
    /// (as SettingsRowLayoutUITests does).
    private func pixel(atX x: CGFloat, y: CGFloat, in image: UIImage, window: CGRect) -> RGB? {
        guard let raw = image.cgImage, window.width > 0 else { return nil }
        let cg = (raw.width > raw.height) == (window.width > window.height) ? raw : (Self.uprightInLandscape(raw) ?? raw)
        let scale = CGFloat(cg.width) / window.width
        let spot = CGRect(x: ((x - window.minX) * scale).rounded(.down),
                          y: ((y - window.minY) * scale).rounded(.down),
                          width: 1, height: 1)
        guard let crop = cg.cropping(to: spot) else { return nil }
        var pixels = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        return (Int(pixels[0]), Int(pixels[1]), Int(pixels[2]))
    }

    /// A screenshot taken in landscape-left, turned to match the window.
    private static func uprightInLandscape(_ image: CGImage) -> CGImage? {
        let width = image.height, height = image.width
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: CGFloat(width), y: 0)
        context.rotate(by: .pi / 2)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}
