import XCTest

/// A switch shows or hides rows only below itself: flipping it never adds,
/// removes or resizes a row above it, so the switch stays under the finger
/// and the page doesn't jump (docs/DESIGN_GUIDE.md, "Switches add rows below
/// themselves"; TESTING_GUIDE IOS-62). Turning on Shared Device used to add
/// Switch Profile, Manage Profiles and Read as Guest above the switch and
/// the whole Settings page moved (John, 2026-12-05).
///
/// Every switch on the Settings pages is flipped and flipped back. Each time:
/// - every row fully on screen above the switch is still there, the same
///   distance above it, and no new row came in between;
/// - the switch itself stays where it was on screen. The one allowed move
///   is the list settling back when rows under the switch went away while
///   the page was scrolled to its end, which the test checks by trying to
///   scroll further.
final class SettingsSwitchStabilityUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let tolerance: CGFloat = 1

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
    }

    func testSettingsPageSwitchesKeepRowsAboveInPlace() {
        openSettings()
        let flipped = checkSwitches(page: "Settings")
        XCTAssertTrue(flipped.contains("settings.sharedDevice") || flipped.contains("Shared Device"),
                      "Settings: Shared Device wasn't flipped (\(flipped)):\n\(app.debugDescription)")
    }

    func testSettingsSubpageSwitchesKeepRowsAboveInPlace() {
        // Add Server is on the Servers page (Settings > Servers > Add Server).
        for path in [["settings.readerDefaults", "readerDefaults.allReaders"], ["settings.readerDefaults", "readerDefaults.manga"],
                     ["settings.readerDefaults", "readerDefaults.books"], ["settings.customizeHome"], ["settings.downloads"],
                     ["settings.notifications"],
                     ["settings.servers", "settings.addServer"]] {
            openSettings()
            guard path.allSatisfy({ open($0) }) else { continue }
            let page = path.last ?? ""
            let flipped = checkSwitches(page: page)
            XCTAssertFalse(flipped.isEmpty, "\(page): no switches found:\n\(app.debugDescription)")
            for _ in path {
                app.backButton().tap()
                sleep(1)
            }
        }
    }

    // MARK: Checking one page

    private struct Cell {
        let name: String
        let frame: CGRect
        let isSwitch: Bool
    }

    /// Flips every switch on the page, top to bottom, twice each. Returns
    /// the names of the switches it flipped.
    @discardableResult
    private func checkSwitches(page: String) -> [String] {
        var done: [String] = []
        for _ in 0..<6 { app.swipeDown() }
        sleep(1)
        var lastSignature = ""
        for _ in 0..<12 {
            let cells = visibleCells()
            for cell in cells where cell.isSwitch && !done.contains(cell.name) {
                done.append(cell.name)
                flip(cell.name, page: page)
                flip(cell.name, page: page)
            }
            let signature = visibleCells().map { "\($0.name)@\(Int($0.frame.minY))" }.joined(separator: ",")
            if signature == lastSignature { break }
            lastSignature = signature
            app.swipeUp()
            sleep(1)
        }
        print("SWITCHSTABILITY \(page) | flipped \(done)")
        return done
    }

    private func flip(_ name: String, page: String) {
        let before = visibleCells()
        guard let target = before.first(where: { $0.name == name && $0.isSwitch }) else { return }
        let above = before.filter { $0.frame.maxY <= target.frame.minY + Self.tolerance }

        let control = app.switches.matching(NSPredicate(format: "identifier == %@ OR label == %@", name, name)).firstMatch
        let valueBefore = control.value as? String
        tapSwitch(in: target.frame)
        sleep(1)
        // The switch really flipped: a flip that did nothing would pass the
        // checks below without testing anything. One more tap, recorded,
        // if the first was ignored (see SharedDeviceUITests.tapSwitch).
        if control.exists, (control.value as? String) == valueBefore {
            XCTContext.runActivity(named: "\(page): \"\(name)\" ignored the first tap; tapping it again") { activity in
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.lifetime = .keepAlways
                activity.add(shot)
            }
            tapSwitch(in: target.frame)
            sleep(1)
            if control.exists {
                XCTAssertNotEqual(control.value as? String, valueBefore, "\(page): \"\(name)\" ignored two taps")
            }
        }

        let after = visibleCells()
        guard let moved = after.first(where: { $0.name == name && $0.isSwitch }) else {
            XCTFail("\(page): \"\(name)\" went off screen when flipped:\n\(app.debugDescription)")
            return
        }
        let afterAbove = after.filter { $0.frame.maxY <= moved.frame.minY + Self.tolerance }
        // The rows that were above are still there, as far above.
        for row in above {
            let gap = target.frame.minY - row.frame.minY
            let kept = afterAbove.contains { $0.name == row.name
                && abs((moved.frame.minY - $0.frame.minY) - gap) <= Self.tolerance }
            XCTAssertTrue(kept, "\(page): flipping \"\(name)\" moved or removed \"\(row.name)\" above it\n"
                          + "before: \(describe(above, from: target))\nafter: \(describe(afterAbove, from: moved))")
        }
        // Nothing new between the highest of them and the switch.
        if let top = above.map(\.frame.minY).min() {
            let topGap = target.frame.minY - top
            let between = afterAbove.filter { moved.frame.minY - $0.frame.minY < topGap - Self.tolerance }
            XCTAssertEqual(between.count, above.count - 1,
                           "\(page): flipping \"\(name)\" added a row above it\n"
                           + "before: \(describe(above, from: target))\nafter: \(describe(afterAbove, from: moved))")
        }
        // The switch stays put, unless the list settled back at its end.
        let shift = moved.frame.minY - target.frame.minY
        if abs(shift) > Self.tolerance {
            XCTAssertTrue(shift > 0 && pageIsAtEnd(switchNamed: name),
                          "\(page): \"\(name)\" moved \(shift) pt on screen when flipped")
        }
    }

    /// Drags the page up a little and lets go: at the end of the page it
    /// springs back to where it was.
    private func pageIsAtEnd(switchNamed name: String) -> Bool {
        guard let before = visibleCells().first(where: { $0.name == name && $0.isSwitch }) else { return false }
        let window = app.windows.firstMatch
        // On the left, clear of the iPad tab menu.
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        sleep(1)
        guard let after = visibleCells().first(where: { $0.name == name && $0.isSwitch }) else { return false }
        return abs(after.frame.minY - before.frame.minY) <= Self.tolerance
    }

    private func describe(_ cells: [Cell], from target: Cell) -> String {
        cells.map { "\($0.name) \(Int(target.frame.minY - $0.frame.minY)) pt above" }.joined(separator: ", ")
    }

    /// Taps the switch at the trailing end of the row: a tap on the middle
    /// of a wide toggle row can land on the label.
    private func tapSwitch(in frame: CGRect) {
        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: frame.maxX - 40, dy: frame.midY)).tap()
    }

    /// The form cells fully on screen, clear of the bars, named by their
    /// control's identifier or label.
    private func visibleCells() -> [Cell] {
        guard let snap = try? app.windows.firstMatch.snapshot() else {
            XCTFail("No accessibility snapshot")
            return []
        }
        let window = snap.frame
        var cells: [XCUIElementSnapshot] = []
        Self.collect(snap, into: &cells) { $0.elementType == .cell }
        // iPad: the floating tab menu sits over the bottom right corner,
        // where a row's switch is; a tap there would land on a tab.
        var menus: [XCUIElementSnapshot] = []
        Self.collect(snap, into: &menus) { $0.identifier == "ipadMenu.tabs" }
        let menuTop = menus.map(\.frame.minY).min() ?? .infinity
        return cells.compactMap { cell in
            let frame = cell.frame
            guard frame.width > 100, frame.height > 20,
                  frame.minY >= window.minY + 100, frame.maxY <= window.maxY - 100,
                  frame.maxY <= menuTop else { return nil }
            var switches: [XCUIElementSnapshot] = []
            Self.collect(cell, into: &switches, outermostOnly: true) { $0.elementType == .switch }
            var named: [XCUIElementSnapshot] = []
            Self.collect(cell, into: &named, outermostOnly: true) { !$0.identifier.isEmpty || !$0.label.isEmpty }
            let source = switches.first ?? named.first
            let name = source.map { $0.identifier.isEmpty ? $0.label : $0.identifier } ?? cell.label
            guard !name.isEmpty else { return nil }
            return Cell(name: name, frame: frame, isSwitch: switches.count == 1)
        }
    }

    private static func collect(_ node: XCUIElementSnapshot, into out: inout [XCUIElementSnapshot],
                                outermostOnly: Bool = false, where match: (XCUIElementSnapshot) -> Bool) {
        for child in node.children {
            if match(child) {
                out.append(child)
                if outermostOnly { continue }
            }
            collect(child, into: &out, outermostOnly: outermostOnly, where: match)
        }
    }

    // MARK: Navigation

    private func openSettings() {
        let inBar = app.tabBars.buttons["Settings"]
        if inBar.waitForExistence(slow: 15) {
            inBar.tap()
        } else {
            let other = app.buttons.matching(NSPredicate(format: "label == 'Settings'")).firstMatch
            XCTAssertTrue(other.waitForExistence(slow: 5), "No Settings tab:\n\(app.debugDescription)")
            other.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].waitForExistence(slow: 10),
                      "Settings didn't open")
        for _ in 0..<6 { app.swipeDown() }
    }

    private func open(_ identifier: String) -> Bool {
        let row = app.descendants(matching: .any)[identifier].firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        guard row.exists && row.isHittable else {
            XCTFail("No \(identifier) row:\n\(app.debugDescription)")
            return false
        }
        row.tap()
        sleep(1)
        return true
    }
}
