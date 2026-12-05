import XCTest

/// Page Tone (warm or sepia reading tint) on iPhone and iPad: picking it in
/// the reader options visibly changes the page on screen, in the paged and
/// the vertical reader. Measured on real screen pixels: the demo pages'
/// white margins (`-readerDemoMargins`) turn cream.
///
/// John, 2026-12-02: "page tone settings dont seem to do anything". The old
/// row only cleaned up yellowed scans, so on white digital pages nothing
/// changed; this test is what proves the new row does.
final class PageToneUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoMargins", "1",
                               "-readerDirectionCueOff", "1"] + extra
        app.launch()
        let reader = element(extra.contains("webtoon") ? "reader.webtoon.strip" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(timeout: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func openOptions() {
        if !element("reader.chrome.options").exists { point(0.5, 0.5).tap() }
        XCTAssertTrue(element("reader.chrome.options").waitForExistence(timeout: 5), "No options button")
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5), "Options didn't open")
        sleep(1)
    }

    /// Same as `ReaderTouchUITests.closeOptions`.
    private func closeOptions() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            point(0.3, 0.6).tap()
        } else {
            let panel: CGRect = element("reader.options.panel").frame
            let screen: CGRect = window.frame
            let origin: XCUICoordinate = window.coordinate(withNormalizedOffset: .zero)
            let grab = origin.withOffset(CGVector(dx: panel.midX, dy: max(screen.minY + 2, panel.minY - 6)))
            let drop = origin.withOffset(CGVector(dx: panel.midX, dy: screen.maxY - 10))
            grab.press(forDuration: 0.1, thenDragTo: drop)
            for _ in 0..<4 where element("reader.menu").exists {
                sleep(1)
                if element("reader.menu").exists { element("reader.menu").swipeDown(velocity: .fast) }
            }
        }
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Options didn't close")
        // The page controls fade with the options; let the tint settle too.
        sleep(1)
    }

    /// Same as `DoubleTapZoomUITests.scrollTo`.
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

    /// Picks `choice` in the Page Tone row's pop-up menu.
    private func pickTone(_ choice: String) {
        openOptions()
        let row = app.buttons["reader.menu.picture.tint"]
        scrollTo(row)
        XCTAssertTrue(row.exists, "No Page Tone row:\n\(app.debugDescription)")
        XCTAssertEqual(row.label, "Page Tone")
        row.tap()
        let item = app.buttons[choice].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 3), "No \(choice) choice:\n\(app.debugDescription)")
        item.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", choice), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5), .completed, "Row didn't show \(choice)")
        closeOptions()
    }

    /// Average color (0...255) of a 9×9 point patch of the screen around
    /// `at` (in window points), from a real screenshot.
    private func color(at p: CGPoint) -> (r: Double, g: Double, b: Double) {
        let shot = XCUIScreen.main.screenshot()
        let image = shot.image
        guard let cg = image.cgImage else { XCTFail("No screenshot pixels"); return (0, 0, 0) }
        let scale = CGFloat(cg.width) / image.size.width
        let side = Int(9 * scale)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            // Core Graphics counts y from the bottom.
            let x = (p.x * scale).rounded() - CGFloat(side / 2)
            let y = (p.y * scale).rounded() - CGFloat(side / 2)
            context.draw(cg, in: CGRect(x: -x, y: -(CGFloat(cg.height) - y - CGFloat(side)),
                                        width: CGFloat(cg.width), height: CGFloat(cg.height)))
            return true
        }
        guard drawn else { XCTFail("Couldn't read the screenshot"); return (0, 0, 0) }
        var sum = [0.0, 0.0, 0.0]
        for i in stride(from: 0, to: pixels.count, by: 4) {
            for c in 0..<3 { sum[c] += Double(pixels[i + c]) }
        }
        let n = Double(side * side)
        return (sum[0] / n, sum[1] / n, sum[2] / n)
    }

    /// A point in the white side margin of the page `id` (10 % at the
    /// sides on the demo pages): 4 % in from the left, at mid-height, so
    /// the reader's top and bottom bars never cover it (on iPad mini the
    /// top bar sat over a point near the page's top).
    private func marginPoint(_ id: String) -> CGPoint {
        let page = element(id)
        XCTAssertTrue(page.waitForExistence(timeout: 10), "No \(id):\n\(app.debugDescription)")
        let f: CGRect = page.frame
        return CGPoint(x: f.minX + f.width * 0.04, y: f.midY)
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testPageToneTintsThePagedReader() {
        launch()
        // Let the page and the controls settle, then hide the controls.
        XCTAssertTrue(element("reader.page.0").waitForExistence(timeout: 10))
        sleep(1)
        let spot = marginPoint("reader.page.0")
        let before = color(at: spot)
        XCTAssertGreaterThan(before.b, 245, "Margin starts white: \(before)")

        pickTone("Warm")
        let warm = color(at: spot)
        attach("page tone warm")
        XCTAssertGreaterThan(warm.r, 245, "Warm keeps red: \(warm)")
        XCTAssertLessThan(warm.b, 225, "Warm turns white paper cream: \(warm)")
        XCTAssertLessThan(warm.b, warm.g, "Cream, not gray: \(warm)")
        XCTAssertEqual(element("reader.page.0").value as? String, "loaded, adjusted")

        pickTone("Sepia")
        let sepia = color(at: spot)
        attach("page tone sepia")
        XCTAssertLessThan(sepia.b, warm.b, "Sepia is browner than Warm: \(sepia) vs \(warm)")

        pickTone("Original")
        let original = color(at: spot)
        XCTAssertGreaterThan(original.b, 245, "Original is white again: \(original)")
    }

    /// The vertical reader offers Page Tone too (Scan Clean-Up stays paged
    /// only), and the strip takes the tint.
    func testPageToneTintsTheVerticalReader() {
        launch(["-readerMode", "webtoon"])
        XCTAssertTrue(element("reader.webtoon.strip").waitForExistence(timeout: 10))
        sleep(2)
        // The strip's first page: its white top margin, a little in from the left.
        let strip: CGRect = element("reader.webtoon.strip").frame
        let firstPage = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.webtoon.page'")).firstMatch
        let spot: CGPoint
        if firstPage.exists {
            let f: CGRect = firstPage.frame
            spot = CGPoint(x: f.minX + f.width * 0.04, y: max(strip.minY, f.minY) + f.height * 0.03)
        } else {
            spot = CGPoint(x: strip.midX - strip.width * 0.37, y: strip.minY + 20)
        }
        let before = color(at: spot)

        openOptions()
        XCTAssertFalse(app.buttons["reader.menu.picture.tone"].exists, "Scan Clean-Up is paged only")
        closeOptions()
        pickTone("Warm")
        let warm = color(at: spot)
        attach("vertical page tone warm")
        XCTAssertLessThan(warm.b, before.b - 15, "The strip turned warmer: \(before) → \(warm)")
        XCTAssertGreaterThan(warm.r, before.r - 8, "Red stays: \(before) → \(warm)")
    }
}
