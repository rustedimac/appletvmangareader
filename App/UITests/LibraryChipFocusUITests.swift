import XCTest

/// The Library's category chips stay readable in every state on Apple TV:
/// the open chip is a system button tinted with the accent, and a tinted
/// button kept its label white when focus turned the platter white, so the
/// focused "All Series 90" was white on white (seen on tvOS 27.2). Measured
/// from screenshots: inside each chip the text must stand out from the
/// platter under it.
final class LibraryChipFocusUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
    }

    func testCategoryChipTextReadsInEveryState() {
        selectTab("Library")
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        XCTAssertTrue(press(.down, until: server, max: 4))
        remote.press(.select)

        let all = app.buttons["category.all"]
        let short = app.buttons["category.short"]
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 10))
        XCTAssertTrue(press(.up, until: all, max: 6), "the open chip should take focus")
        XCTAssertEqual(all.value as? String, "selected")

        // Focused and open: the bug.
        assertTextStandsOut(all, "focused open chip")
        // Focused, not open; and the open one once focus has left it.
        XCTAssertTrue(press(.right, until: short, max: 2))
        assertTextStandsOut(short, "focused chip")
        assertTextStandsOut(all, "open chip without focus")
    }

    // MARK: Helpers

    private func selectTab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        let anyTab = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        if !anyTab.exists { press(.up, until: anyTab, max: 8) }
        XCTAssertTrue(anyTab.exists, "tab bar never took focus")
        if press(.right, until: tab, max: 6) { return }
        XCTAssertTrue(press(.left, until: tab, max: 6), "couldn't focus the \(name) tab")
    }

    /// Presses `direction` until `element` has focus.
    @discardableResult
    private func press(_ direction: XCUIRemote.Button, until element: XCUIElement, max: Int) -> Bool {
        for _ in 0..<max {
            if element.exists && element.hasFocus { return true }
            remote.press(direction)
            usleep(350_000)
        }
        return element.exists && element.hasFocus
    }

    /// Inside the middle of the chip, the darkest or brightest pixel (the
    /// text) differs from the platter (the most common shade) by at least
    /// 0.35 in luminance. White text on the white focus platter measured
    /// under 0.1; black text on it is about 0.9, white on the accent about 0.6.
    private func assertTextStandsOut(_ chip: XCUIElement, _ state: String,
                                     file: StaticString = #filePath, line: UInt = #line) {
        // Let the focus animation settle.
        Thread.sleep(forTimeInterval: 1)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "library chips, \(state)"
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let pixels = ChipPixels(shot.image) else {
            return XCTFail("[\(state)] couldn't read the screenshot", file: file, line: line)
        }
        let scale = CGFloat(pixels.width) / app.frame.width
        let frame = chip.frame
        // The middle of the chip: clear of the capsule's rounded ends and
        // its edge, wide and tall enough to cross the name's letters.
        let xs = Int((frame.minX + frame.width * 0.2) * scale)...Int((frame.maxX - frame.width * 0.2) * scale)
        let ys = Int((frame.midY - frame.height * 0.2) * scale)...Int((frame.midY + frame.height * 0.2) * scale)
        var shades: [Int: Int] = [:]
        var values: [CGFloat] = []
        for y in ys {
            for x in xs {
                let l = pixels.luminance(x, y)
                values.append(l)
                shades[Int(l * 50), default: 0] += 1
            }
        }
        guard let platterBucket = shades.max(by: { $0.value < $1.value })?.key, !values.isEmpty else {
            return XCTFail("[\(state)] chip has no pixels", file: file, line: line)
        }
        let platter = (CGFloat(platterBucket) + 0.5) / 50
        let ink = values.map { abs($0 - platter) }.max() ?? 0
        XCTAssertGreaterThanOrEqual(ink, 0.35,
                                    String(format: "[%@] text barely differs from the platter (%.2f vs platter %.2f): unreadable",
                                           state, ink, platter),
                                    file: file, line: line)
    }
}

/// RGBA pixels of a screenshot.
private struct ChipPixels {
    let width: Int
    let height: Int
    private let data: [UInt8]

    init?(_ image: UIImage) {
        guard let cg = image.cgImage else { return nil }
        width = cg.width
        height = cg.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: cg.width, height: cg.height,
                                          bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            return true
        }
        guard drawn else { return nil }
        data = bytes
    }

    /// 0 (black) to 1 (white). `y` counts from the top.
    func luminance(_ x: Int, _ y: Int) -> CGFloat {
        let i = (min(max(y, 0), height - 1) * width + min(max(x, 0), width - 1)) * 4
        return (0.2126 * CGFloat(data[i]) + 0.7152 * CGFloat(data[i + 1]) + 0.0722 * CGFloat(data[i + 2])) / 255
    }
}
