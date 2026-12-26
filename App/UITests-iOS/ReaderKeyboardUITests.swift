import XCTest

/// Hardware keys in the readers on iPhone and iPad: external keyboards and
/// Bluetooth page turners or foot pedals, which pair as a keyboard and send
/// arrows, Page Up / Page Down, Space or Enter (docs/CONTROLS.md,
/// "Keyboards and page turners"; mapping: `ReaderKeyMapping`). The demo
/// series reads right to left unless a test says otherwise.
final class ReaderKeyboardUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        let reader = element(extra.contains("webtoon") ? "reader.webtoon.strip" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(slow: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }

    /// A hardware key. On iOS `typeKey` sends the arrows, Space and Tab
    /// from their `XCUIKeyboardKey` values, but nothing at all for
    /// `.pageUp`, `.pageDown`, `.escape` and `.return` (and Control-C for
    /// `.enter`): those keys go by the strings below, checked against the
    /// key codes the app receives (Page Up 75, Page Down 78, Escape 41,
    /// Return 40).
    private enum Key: String {
        case leftArrow, rightArrow, upArrow, downArrow, space, pageUp, pageDown, escape, `return`

        var input: String {
            switch self {
            case .leftArrow: return XCUIKeyboardKey.leftArrow.rawValue
            case .rightArrow: return XCUIKeyboardKey.rightArrow.rawValue
            case .upArrow: return XCUIKeyboardKey.upArrow.rawValue
            case .downArrow: return XCUIKeyboardKey.downArrow.rawValue
            case .space: return XCUIKeyboardKey.space.rawValue
            case .pageUp: return "\u{21DE}"
            case .pageDown: return "\u{21DF}"
            case .escape: return "\u{241B}"
            case .return: return "\n"
            }
        }
    }

    private func key(_ key: Key, shift: Bool = false) {
        app.typeKey(key.input, modifierFlags: shift ? .shift : [])
    }

    /// The page number is in the controls: show them if they're hidden.
    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        if !label.waitForExistence(slow: 1) {
            // Not a double tap with anything before it.
            usleep(400_000)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    private func stripOffset() -> Int {
        let value = element("reader.webtoon.strip").value as? String ?? ""
        let part = value.components(separatedBy: "; ").first { $0.hasPrefix("offset=") } ?? "offset=-1"
        return Int(part.dropFirst("offset=".count)) ?? -1
    }

    private func expectOffset(_ description: String, file: StaticString = #filePath, line: UInt = #line,
                              _ matches: @escaping (Int) -> Bool) -> Int {
        let deadline = Date().addingTimeInterval(5)
        var offset = stripOffset()
        while !matches(offset), Date() < deadline {
            usleep(200_000)
            offset = stripOffset()
        }
        XCTAssertTrue(matches(offset), "\(description): offset is \(offset)", file: file, line: line)
        // Let the glide finish so the next step starts from rest.
        var settled = stripOffset()
        for _ in 0..<15 {
            usleep(200_000)
            let now = stripOffset()
            if now == settled { break }
            settled = now
        }
        return settled
    }

    /// Arrows are sides of the screen, like the tap zones: in a
    /// right-to-left book the left arrow goes forward. A key turn leaves
    /// the controls as they are, as a tap turn does.
    func testArrowKeysAreScreenSidesRightToLeft() {
        launch()
        expectPage("1 / 6")
        key(.leftArrow)
        expectPage("2 / 6")
        XCTAssertTrue(element("reader.chrome").exists, "A key turn hid the controls")
        key(.leftArrow)
        expectPage("3 / 6")
        key(.rightArrow)
        expectPage("2 / 6")
    }

    func testArrowKeysAreScreenSidesLeftToRight() {
        launch(["-readerDirection", "leftToRight"])
        expectPage("1 / 6")
        key(.rightArrow)
        expectPage("2 / 6")
        key(.leftArrow)
        expectPage("1 / 6")
    }

    /// A page turner's "next" keys go forward and its "previous" keys go
    /// back whatever the reading direction.
    func testPageTurnerKeysGoForwardRightToLeft() {
        launch()
        expectPage("1 / 6")
        key(.pageDown)
        expectPage("2 / 6")
        key(.space)
        expectPage("3 / 6")
        key(.return)
        expectPage("4 / 6")
        key(.downArrow)
        expectPage("5 / 6")
        key(.pageUp)
        expectPage("4 / 6")
        key(.upArrow)
        expectPage("3 / 6")
        key(.space, shift: true)
        expectPage("2 / 6")
        key(.return, shift: true)
        expectPage("1 / 6")
    }

    func testPageTurnerKeysGoForwardLeftToRight() {
        launch(["-readerDirection", "leftToRight"])
        expectPage("1 / 6")
        key(.pageDown)
        expectPage("2 / 6")
        key(.space)
        expectPage("3 / 6")
        key(.pageUp)
        expectPage("2 / 6")
        key(.space, shift: true)
        expectPage("1 / 6")
    }

    /// With the options open the keys stay with them: nothing turns, and
    /// Escape closes the options, not the reader.
    func testOptionsKeepTheKeysAndEscapeClosesThem() {
        launch()
        expectPage("1 / 6")
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        key(.space)
        key(.leftArrow)
        key(.pageDown)
        sleep(1)
        XCTAssertTrue(element("reader.menu").exists, "A page key closed the options")
        key(.escape)
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Escape didn't close the options")
        XCTAssertTrue(element("reader.paged").exists, "Escape closed the reader with the options")
        expectPage("1 / 6")
        // The keys are the reader's again.
        key(.space)
        expectPage("2 / 6")
    }

    /// The options end with the Controls group: the game controller's
    /// buttons (as on Apple TV) and the keys, while they're connected. A tap
    /// on its title closes it.
    func testOptionsEndWithTheControlsLegend() {
        for appearance in ["light", "dark"] {
            launch(["-uiTestingAppearance", appearance, "-connectedInputs", "gamepad,keyboard"])
            expectPage("1 / 6")
            element("reader.chrome.options").tap()
            let title = element("reader.menu.controls")
            XCTAssertTrue(title.waitForExistence(slow: 5), "No Controls legend")
            let a = element("controls.reader.gamepad.A")
            XCTAssertTrue(a.exists)
            XCTAssertTrue(a.label.contains("zoom in"), a.label)
            XCTAssertTrue(element("controls.reader.gamepad.L1 / R1 (LB / RB)").exists)
            let esc = element("controls.reader.keyboard.Esc")
            XCTAssertTrue(esc.exists)
            // Scroll the legend in for a look (screenshots.yml).
            // By coordinates: in the iPad popover XCUITest finds the scroll
            // view's visible frame empty and refuses a plain swipeUp().
            let menu = element("reader.menu")
            for _ in 0..<12 where !esc.isHittable {
                menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                    .press(forDuration: 0.05, thenDragTo: menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            }
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "controls-legend-\(appearance)"
            shot.lifetime = .keepAlways
            add(shot)
            for _ in 0..<12 where !title.isHittable {
                menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                    .press(forDuration: 0.05, thenDragTo: menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
            }
            title.tap()
            XCTAssertTrue(a.waitForNonExistence(timeout: 3), "Controls didn't close")
            app.terminate()
        }
    }

    /// Nothing connected: no Controls. Only a keyboard: only its keys (John,
    /// 2026-12-25).
    func testControlsShowOnlyWhatIsConnected() {
        for (inputs, gamepad, keyboard) in [("none", false, false), ("keyboard", false, true)] {
            launch(["-connectedInputs", inputs])
            expectPage("1 / 6")
            element("reader.chrome.options").tap()
            XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
            XCTAssertEqual(element("reader.menu.controls").exists, gamepad || keyboard, inputs)
            XCTAssertEqual(element("controls.reader.gamepad.A").exists, gamepad, inputs)
            XCTAssertEqual(element("controls.reader.keyboard.Esc").exists, keyboard, inputs)
            app.terminate()
        }
    }

    /// Vertical reader: Down, Page Down, Space and Enter scroll down a
    /// step; Up, Page Up and Shift-Space scroll back; Right and Left jump
    /// to the next and previous page and are never mirrored.
    func testVerticalReaderKeysScroll() {
        launch(["-readerMode", "webtoon", "-readerDirection", "rightToLeft"])
        XCTAssertEqual(expectOffset("Starts at the top") { $0 == 0 }, 0)
        key(.downArrow)
        let one = expectOffset("Down scrolls down") { $0 > 0 }
        key(.pageDown)
        let two = expectOffset("Page Down scrolls down") { $0 > one }
        key(.space)
        let three = expectOffset("Space scrolls down") { $0 > two }
        key(.return)
        let four = expectOffset("Enter scrolls down") { $0 > three }
        key(.upArrow)
        let back1 = expectOffset("Up scrolls up") { $0 < four }
        key(.pageUp)
        let back2 = expectOffset("Page Up scrolls up") { $0 < back1 }
        key(.space, shift: true)
        let back3 = expectOffset("Shift-Space scrolls up") { $0 < back2 }
        key(.rightArrow)
        let next = expectOffset("Right goes to the next page") { $0 > back3 }
        key(.leftArrow)
        _ = expectOffset("Left goes to the previous page") { $0 < next }
    }
}
