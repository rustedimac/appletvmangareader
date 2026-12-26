import XCTest

/// Rows of an iPhone / iPad settings form share one height and one trailing
/// line (docs/DESIGN_GUIDE.md "Form rows: one height, one trailing edge"):
/// a row that picks a value or holds a segmented picker is as tall as a
/// toggle row beside it, and switches, up/down chevrons and link chevrons
/// all end on one line. (Picker rows were 74 pt and segmented rows 61 pt
/// beside 52 pt toggles; switches ended 4 pt right of the link chevrons.)
///
/// Heights come from the accessibility frames of the form's cells. The
/// trailing line is measured in the pixels of each row: the last column of
/// the row's middle band that isn't the row's background.
final class SettingsRowLayoutUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let heightTolerance: CGFloat = 0.5
    private static let edgeTolerance: CGFloat = 0.75
    /// A row whose last ink is further in than this has no trailing
    /// control (a plain button row).
    private static let noTrailingControl: CGFloat = 40

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
    }

    /// Default Reader Settings: every row is one line tall. A toggle label
    /// that wraps on an iPhone ("Meaning by Apple Intelligence" did) makes
    /// its row taller than its neighbours, so keep labels short.
    func testReaderDefaultsRowsShareHeightAndTrailingEdge() {
        openSettingsPage("settings.readerDefaults", title: "Default Reader Settings")
        for (id, title) in [("allReaders", "All Readers"), ("manga", "Manga"), ("pdf", "PDF"), ("books", "Books")] {
            app.descendants(matching: .any)["readerDefaults.\(id)"].tap()
            sleep(1)
            checkRows(page: title)
            if UIDevice.current.userInterfaceIdiom == .pad {
                XCUIDevice.shared.orientation = .landscapeLeft
                addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
                sleep(2)
                checkRows(page: "\(title), landscape")
                XCUIDevice.shared.orientation = .portrait
                sleep(2)
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
        }
    }

    func testCustomizeHomeRowsShareHeightAndTrailingEdge() {
        openSettingsPage("settings.customizeHome", title: nil)
        checkRows(page: "Customize Home")
    }

    /// The last footer clears the tab bar when the page is scrolled to its end.
    func testCustomizeHomeEndsAboveTheBars() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The iPad menu floats; its page ends higher")
        openSettingsPage("settings.customizeHome", title: nil)
        let footer = app.staticTexts["For libraries that don't set their own."]
        for _ in 0..<10 { app.swipeUp() }
        sleep(1)
        XCTAssertTrue(footer.exists, "No last footer:\n\(app.debugDescription)")
        XCTAssertLessThanOrEqual(footer.frame.maxY, app.tabBars.firstMatch.frame.minY + 0.5, // pixel rounding
                                 "The last footer is under the tab bar")
    }

    /// Add Server: the segmented server type row, the Sync Reading Progress
    /// toggle (one line on every iPhone), the value rows and link rows.
    func testServerEditorRowsShareHeightAndTrailingEdge() {
        // The server list is its own page: Settings > Servers > Add Server.
        openSettingsPage("settings.servers", title: nil)
        let add = app.descendants(matching: .any)["settings.addServer"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "No Add Server row on the Servers page:\n\(app.debugDescription)")
        add.tap()
        sleep(1)
        // Server Type is a menu row on an iPhone in portrait, where six
        // segments don't fit (#161), and segments everywhere else.
        let typeRow: Kind = UIDevice.current.userInterfaceIdiom == .phone ? .picker : .segmented
        checkRows(page: "Add Server", needs: [.toggle, typeRow])
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
            sleep(2)
            checkRows(page: "Add Server, landscape", needs: [.toggle, .segmented])
        }
    }

    /// The Settings page itself: link rows end on the same line as the
    /// switches of the pages they open.
    func testSettingsLinkChevronsEndOnTheSwitchLine() {
        let settings = settingsTab()
        XCTAssertTrue(settings.waitForExistence(slow: 15), "No Settings tab")
        settings.tap()
        sleep(1)
        // Link rows with a chevron: a plain button row (Add Server) has
        // nothing near its trailing edge.
        let links = collectRows(page: "Settings").filter { row in
            guard row.kind == .link, let inset = row.trailingInset else { return false }
            return inset < Self.noTrailingControl
        }
        XCTAssertFalse(links.isEmpty, "Settings: no link rows found:\n\(app.debugDescription)")
        for _ in 0..<6 { app.swipeDown() }
        app.descendants(matching: .any)["settings.readerDefaults"].tap()
        app.descendants(matching: .any)["readerDefaults.manga"].tap()
        sleep(1)
        let toggles = collectRows(page: "Manga").filter { $0.kind == .toggle && $0.trailingInset != nil }
        guard let switchLine = toggles.first?.trailingInset else {
            XCTFail("Default Reader Settings: couldn't measure a switch")
            return
        }
        for link in links {
            XCTAssertEqual(link.trailingInset!, switchLine, accuracy: Self.edgeTolerance,
                           "Settings: \"\(link.name)\" ends \(link.trailingInset!) pt from its row's edge, switches end \(switchLine) pt from it")
        }
    }

    // MARK: Helpers

    private func openSettingsPage(_ identifier: String, title: String?) {
        let settings = settingsTab()
        XCTAssertTrue(settings.waitForExistence(slow: 15), "No Settings tab:\n\(app.debugDescription)")
        settings.tap()
        let row = app.descendants(matching: .any)[identifier]
        // The list builds its rows as they scroll in: a row below the
        // screen (Add Server on an iPhone, now that Downloads sits above
        // it) doesn't exist until then, so scroll for it before giving up.
        if !row.waitForExistence(slow: 5) {
            for _ in 0..<6 where !row.exists { app.swipeUp() }
        }
        XCTAssertTrue(row.waitForExistence(slow: 5), "No \(identifier) row:\n\(app.debugDescription)")
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        if let title {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(slow: 5), "\(title) didn't open")
        }
        sleep(1)
    }

    private func settingsTab() -> XCUIElement {
        let inBar = app.tabBars.buttons["Settings"]
        if inBar.waitForExistence(slow: 15) { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == 'Settings'")).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == 'Settings'")).firstMatch
    }

    private enum Kind: String {
        case toggle, picker, link, segmented
    }

    private struct Row {
        let name: String
        let kind: Kind
        let frame: CGRect
        /// From the last drawn pixel of the row's control to the cell's
        /// trailing edge, in points.
        let trailingInset: CGFloat?
    }

    /// Measures the rows on screen, scrolls, and measures again to the
    /// bottom of the page. Toggle, picker and segmented rows are as tall as
    /// the first toggle row; toggle and picker rows end on its line.
    /// Link rows aren't height-checked (server and profile rows have two
    /// lines).
    private func checkRows(page: String, needs: [Kind] = [.toggle, .picker],
                           file: StaticString = #filePath, line: UInt = #line) {
        let rows = collectRows(page: page)
        for kind in needs {
            XCTAssertTrue(rows.contains { $0.kind == kind }, "\(page): no \(kind.rawValue) rows found:\n\(app.debugDescription)",
                          file: file, line: line)
        }
        guard let reference = rows.first(where: { $0.kind == .toggle }) else { return }

        for row in rows where row.kind != .link {
            XCTAssertEqual(row.frame.height, reference.frame.height, accuracy: Self.heightTolerance,
                           "\(page): \"\(row.name)\" is \(row.frame.height) pt tall, \"\(reference.name)\" is \(reference.frame.height) pt",
                           file: file, line: line)
        }
        guard let referenceInset = reference.trailingInset else {
            XCTFail("\(page): couldn't measure the switch of \"\(reference.name)\"", file: file, line: line)
            return
        }
        // Link rows: see testSettingsLinkChevronsEndOnTheSwitchLine (a plain
        // button row such as Add Another Address has no trailing control).
        for row in rows where row.kind == .toggle || row.kind == .picker {
            guard let inset = row.trailingInset else {
                XCTFail("\(page): couldn't measure the trailing edge of \"\(row.name)\"", file: file, line: line)
                continue
            }
            XCTAssertEqual(inset, referenceInset, accuracy: Self.edgeTolerance,
                           "\(page): \"\(row.name)\" ends \(inset) pt from its row's edge, \"\(reference.name)\" ends \(referenceInset) pt from it",
                           file: file, line: line)
        }
    }

    private func collectRows(page: String) -> [Row] {
        var rows: [Row] = []
        var seen = Set<String>()
        var lastSignature = ""
        // From the top of the page.
        for _ in 0..<6 { app.swipeDown() }
        sleep(1)
        for _ in 0..<30 {
            let found = visibleRows()
            for row in found where !seen.contains(row.name) {
                seen.insert(row.name)
                rows.append(row)
            }
            let signature = found.map { "\($0.name)@\(Int($0.frame.minY))" }.joined(separator: ",")
            if signature == lastSignature { break }
            lastSignature = signature
            // A third of the window at a time: a full swipe on a short
            // iPhone (SE) went past Customize Home's value rows between
            // two looks, and the test found no picker rows there.
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
        }
        for row in rows {
            print("ROWLAYOUT \(page) | \(row.kind.rawValue) | \(row.name) | height \(row.frame.height) | trailing inset \(row.trailingInset.map { "\($0)" } ?? "?")")
        }
        return rows
    }

    /// The form cells fully on screen that hold one control: a switch
    /// (toggle row), a menu button with a value (picker row), a segmented
    /// picker, or a button without a value (link row).
    private func visibleRows() -> [Row] {
        guard let snap = try? app.windows.firstMatch.snapshot() else {
            XCTFail("No accessibility snapshot")
            return []
        }
        let window = snap.frame
        var cells: [XCUIElementSnapshot] = []
        Self.collect(snap, into: &cells) { $0.elementType == .cell }
        // The iPad menu floats over the rows' trailing end.
        var menu: [XCUIElementSnapshot] = []
        Self.collect(snap, into: &menu) { $0.identifier.hasPrefix("ipadMenu.tab") }
        let floor = menu.map(\.frame.minY).min() ?? window.maxY
        var named: [(name: String, kind: Kind, frame: CGRect)] = []
        for cell in cells {
            let frame = cell.frame
            // Fully on screen, clear of the bars. Smaller margins in a short
            // window (a windowed iPad mini is 589 pt tall in landscape),
            // where 120 + 100 pt hid the first row under the title.
            let top = min(120, window.height * 0.15), bottom = min(100, window.height * 0.12)
            guard frame.width > 100, frame.height > 20,
                  frame.minY >= window.minY + top, frame.maxY <= min(floor, window.maxY - bottom) else { continue }
            // Outermost controls only: a switch holds a switch and a menu
            // button holds a button in the accessibility tree.
            var controls: [XCUIElementSnapshot] = []
            Self.collect(cell, into: &controls, outermostOnly: true) {
                $0.elementType == .switch || $0.elementType == .button || $0.elementType == .popUpButton
                    || $0.elementType == .segmentedControl
            }
            guard controls.count == 1, let control = controls.first else { continue }
            let kind: Kind
            switch control.elementType {
            case .switch: kind = .toggle
            case .segmentedControl: kind = .segmented
            default:
                // A picker row's button carries the value; a link row's
                // button is the row itself (no value).
                kind = ((control.value as? String) ?? "").isEmpty ? .link : .picker
            }
            let name = control.label.isEmpty ? control.identifier : control.label
            named.append((name, kind, frame))
        }
        guard !named.isEmpty else { return [] }
        let shot = app.windows.firstMatch.screenshot().image
        return named.map { Row(name: $0.name, kind: $0.kind, frame: $0.frame,
                               trailingInset: Self.trailingInset(of: $0.frame, in: shot, window: window)) }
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

    /// Scans the middle band of a row (clear of its separator and rounded
    /// corners) from the trailing edge inward for the first column that
    /// isn't the row's background.
    private static func trailingInset(of frame: CGRect, in image: UIImage, window: CGRect) -> CGFloat? {
        guard let raw = image.cgImage, window.width > 0 else { return nil }
        // A landscape screenshot comes back in the panel's portrait pixels.
        let cg = (raw.width > raw.height) == (window.width > window.height) ? raw : (uprightInLandscape(raw) ?? raw)
        let scale = CGFloat(cg.width) / window.width
        let band = CGRect(x: frame.minX * scale, y: (frame.minY + frame.height * 0.3) * scale,
                          width: frame.width * scale, height: frame.height * 0.4 * scale).integral
        guard let crop = cg.cropping(to: band) else { return nil }
        let width = crop.width, height = crop.height
        guard width > 40, height > 2 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let i = (y * width + x) * 4
            return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
        }
        // The row's background: inside its trailing edge, clear of the
        // section's rounded corner (the first and last rows of a section
        // read 1 pt when the scan started at the edge). Controls end 18 pt
        // or more from the edge.
        let start = width - 1 - Int((8 * scale).rounded())
        let background = pixel(start, height / 2)
        for x in stride(from: start, through: 0, by: -1) {
            for y in 0..<height {
                let p = pixel(x, y)
                if abs(p.0 - background.0) + abs(p.1 - background.1) + abs(p.2 - background.2) > 24 {
                    return CGFloat(width - 1 - x) / scale
                }
            }
        }
        return nil
    }
}
