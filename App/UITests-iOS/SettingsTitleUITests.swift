import XCTest

/// The Look update's titles: pages pushed from Settings have the small title in the bar beside Back, never a large title under it, and it stays put through a scroll (John 2026-12-08); the Settings tab has its name in the bar row like every other tab (John 2026-12-20); Add Server's Server Type picker has no card behind it. TESTING_GUIDE IOS-52.
final class SettingsTitleUITests: XCTestCase {
    private var app: XCUIApplication!

    /// A small (bar) title is about 17-22 pt tall; a large title is ~41 pt.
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

    // MARK: Small bar titles on pushed pages

    func testPushedSettingsPagesHaveASmallBarTitle() {
        openFromSettings("settings.customizeHome")
        checkBarTitle("Customize Home")
        goBack()

        openFromSettings("settings.readerDefaults")
        checkBarTitle("Default Reader Settings")
        goBack()

        openFromSettings("settings.servers")
        checkBarTitle("Servers")
        goBack()
    }

    /// The Settings tab tapped again closes the open page, and the same row
    /// then opens it again.
    func testSettingsTabTappedAgainShowsTheRows() {
        openFromSettings("settings.customizeHome")
        let bar = app.navigationBars["Customize Home"]
        XCTAssertTrue(bar.waitForExistence(slow: 10), "Customize Home didn't open")
        open("Settings")
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5 * ciSlow), "Settings stayed on Customize Home")
        openFromSettings("settings.customizeHome")
        XCTAssertTrue(bar.waitForExistence(slow: 10), "Customize Home didn't open a second time")
    }

    // MARK: Settings' root: its name in the bar, like the other tabs

    /// Every main tab has its name in the bar row (John 2026-12-20), so
    /// Settings' title is level with Library's, the profile card starts
    /// under the bar, and a pull down at the top leaves it there.
    func testSettingsRootTitleIsLevelWithTheOtherTabs() {
        open("Library")
        let libraryTitle = barTitle("Library")
        XCTAssertTrue(libraryTitle.waitForExistence(slow: 10), "No Library title:\n\(app.debugDescription)")
        let libraryFrame: CGRect = libraryTitle.frame

        open("Settings")
        let title = barTitle("Settings")
        XCTAssertTrue(title.waitForExistence(slow: 10), "No Settings title in the bar:\n\(app.debugDescription)")
        let card = app.descendants(matching: .any)["settings.profileCard"]
        XCTAssertTrue(card.waitForExistence(slow: 10), "No profile card:\n\(app.debugDescription)")
        for _ in 0..<4 { formElement().swipeDown() }
        sleep(1)
        let titleFrame: CGRect = title.frame
        XCTAssertEqual(titleFrame.midY, libraryFrame.midY, accuracy: Self.jumpTolerance,
                       "Settings' title at \(titleFrame.midY), Library's at \(libraryFrame.midY)")
        // iPad puts Settings' title on its centered column instead.
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertEqual(titleFrame.minX, libraryFrame.minX, accuracy: Self.jumpTolerance,
                           "Settings' title starts at \(titleFrame.minX), Library's at \(libraryFrame.minX)")
        }
        let cardFrame: CGRect = card.frame
        XCTAssertGreaterThan(cardFrame.minY, titleFrame.maxY,
                             "The profile card (\(cardFrame.minY)) starts above the title's bottom (\(titleFrame.maxY))")
        // Not a grouped list's extra space lower (47 pt before, Library's first row 32).
        XCTAssertLessThan(cardFrame.minY - titleFrame.maxY, 34,
                          "The profile card starts \(cardFrame.minY - titleFrame.maxY) pt under the title")
    }

    // MARK: A folding iPhone held open wide

    /// The rows are on the left of the fold and a page on the right, as wide
    /// as each other: Default Reader Settings until a row is picked, then
    /// that page, whose own links stay on the right.
    func testTwoHalvesAtTheFold() {
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launchArguments += ["-uiTestingFold", "flat", "-uiTestingTab", "settings"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        func row(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        let card = row("settings.profileCard"), first = row("readerDefaults.allReaders")
        XCTAssertTrue(first.waitForExistence(slow: 10), "No page on the right:\n\(app.debugDescription)")
        sleep(1)
        let fold = app.windows.firstMatch.frame.midX
        XCTAssertLessThan(card.frame.maxX, fold)
        XCTAssertGreaterThan(first.frame.minX, fold)
        XCTAssertEqual(card.frame.width, first.frame.width, accuracy: 1)
        XCTAssertEqual(card.frame.minY, first.frame.minY, accuracy: 1, "The halves don't start on one line")

        func opens(_ title: String, from id: String) {
            row(id).tap()
            let bar = app.navigationBars[title]
            XCTAssertTrue(bar.waitForExistence(slow: 5), "\(title) didn't open")
            XCTAssertGreaterThanOrEqual(bar.frame.minX, fold - 1, title)
            XCTAssertTrue(card.isHittable, "\(title) opened over the rows")
        }
        opens("All Readers", from: "readerDefaults.allReaders")
        opens("Customize Home", from: "settings.customizeHome")
    }

    /// Turning the phone keeps the open page: on top of the rows upright, on
    /// the right of the fold sideways. Back then shows the rows.
    func testTurningKeepsTheOpenPage() {
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launchArguments += ["-uiTestingFold", "flat", "-uiTestingTab", "settings"]
        app.launch()
        let bar = app.navigationBars["Customize Home"], card = app.descendants(matching: .any)["settings.profileCard"].firstMatch
        app.descendants(matching: .any)["settings.customizeHome"].firstMatch.tap()
        XCTAssertTrue(bar.waitForExistence(slow: 10), "Customize Home didn't open")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(card.waitForExistence(slow: 5), "No rows beside the page")
        XCTAssertGreaterThanOrEqual(bar.frame.minX, app.windows.firstMatch.frame.midX - 1)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(card.waitForNonExistence(timeout: 5 * ciSlow), "The page isn't on top of the rows")
        XCTAssertTrue(bar.exists, "Turning upright closed the page")
        goBack()
        XCTAssertTrue(card.waitForExistence(slow: 5), "Back didn't show the rows")
    }

    // MARK: Server Type picker

    /// Add Server's Server Type picker sits on the page: the pixel just left
    /// of the track matches the page above it, so no card is behind it (with
    /// a card, the track sat inset in it and that pixel was the card).
    /// On an iPhone in portrait the type is a menu row (a card row, not a
    /// segmented track), so there is no track to check there.
    func testServerTypePickerHasNoCard() throws {
        openAddServer()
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

    /// The page opens with the small title in the bar, level with the
    /// Back button, and after a scroll down and back up it is still small
    /// and in the same place.
    private func checkBarTitle(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(slow: 10), "\(title) didn't open:\n\(app.debugDescription)",
                      file: file, line: line)
        let text = bar.staticTexts[title]
        XCTAssertTrue(text.waitForExistence(slow: 5), "No title \"\(title)\" in the bar:\n\(app.debugDescription)",
                      file: file, line: line)
        sleep(1)
        let before: CGRect = text.frame
        XCTAssertLessThan(before.height, Self.smallTitleHeight,
                          "\(title): title is \(before.height) pt tall, a large title", file: file, line: line)
        let back = bar.buttons.firstMatch
        if back.exists {
            let backFrame: CGRect = back.frame
            XCTAssertEqual(before.midY, backFrame.midY, accuracy: 6,
                           "\(title): title at \(before.midY), not level with Back at \(backFrame.midY)",
                           file: file, line: line)
        }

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
                          "\(title): title is \(afterFrame.height) pt tall after scrolling back", file: file, line: line)
        XCTAssertEqual(afterFrame.minY, before.minY, accuracy: Self.jumpTolerance,
                       "\(title): title moved from \(before.minY) to \(afterFrame.minY) after scrolling back",
                       file: file, line: line)
    }

    /// A tab root's own bar title (`browseBar`).
    private func barTitle(_ label: String) -> XCUIElement {
        app.navigationBars.staticTexts
            .matching(NSPredicate(format: "label == %@ AND identifier == 'browseBar.title'", label)).firstMatch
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

    /// Settings > Servers > Add Server (the server list is its own page).
    private func openAddServer(file: StaticString = #filePath, line: UInt = #line) {
        openFromSettings("settings.servers", file: file, line: line)
        let add = app.descendants(matching: .any)["settings.addServer"]
        XCTAssertTrue(add.waitForExistence(slow: 5), "No Add Server row on the Servers page:\n\(app.debugDescription)",
                      file: file, line: line)
        add.tap()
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
