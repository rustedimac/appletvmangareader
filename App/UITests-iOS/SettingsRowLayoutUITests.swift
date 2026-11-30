import XCTest

/// Rows of an iPhone / iPad settings form share one height and one trailing
/// line (docs/DESIGN_GUIDE.md "Form rows: one height, one trailing edge"):
/// a row that picks a value is as tall as a toggle row beside it, and the
/// up/down chevron ends where the switches end. (Picker rows were 74 pt
/// beside 52 pt toggles, and the switches sat 2 pt right of the chevrons.)
///
/// Heights come from the accessibility frames of the form's cells. The
/// trailing line is measured in the pixels of each row: the last column of
/// the row's middle band that isn't the row's background.
final class SettingsRowLayoutUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let heightTolerance: CGFloat = 0.5
    private static let edgeTolerance: CGFloat = 0.75

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
    }

    func testReaderDefaultsRowsShareHeightAndTrailingEdge() {
        openSettingsPage("settings.readerDefaults", title: "Default Reader Settings")
        checkRows(page: "Default Reader Settings")
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
            sleep(2)
            checkRows(page: "Default Reader Settings, landscape")
        }
    }

    func testCustomizeHomeRowsShareHeightAndTrailingEdge() {
        openSettingsPage("settings.customizeHome", title: nil)
        checkRows(page: "Customize Home")
    }

    // MARK: Helpers

    private func openSettingsPage(_ identifier: String, title: String?) {
        let settings = settingsTab()
        XCTAssertTrue(settings.waitForExistence(timeout: 15), "No Settings tab:\n\(app.debugDescription)")
        settings.tap()
        let row = app.descendants(matching: .any)[identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No \(identifier) row:\n\(app.debugDescription)")
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        if let title {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), "\(title) didn't open")
        }
        sleep(1)
    }

    private func settingsTab() -> XCUIElement {
        let inBar = app.tabBars.buttons["Settings"]
        if inBar.waitForExistence(timeout: 15) { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == 'Settings'")).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == 'Settings'")).firstMatch
    }

    private struct Row {
        let name: String
        let isToggle: Bool
        let frame: CGRect
        /// From the last drawn pixel of the row's control to the cell's
        /// trailing edge, in points.
        let trailingInset: CGFloat?
    }

    /// Measures the toggle and picker rows on screen, scrolls, and measures
    /// again to the bottom of the page.
    private func checkRows(page: String, file: StaticString = #filePath, line: UInt = #line) {
        var rows: [Row] = []
        var seen = Set<String>()
        var lastSignature = ""
        // From the top of the page.
        for _ in 0..<6 { app.swipeDown() }
        sleep(1)
        for _ in 0..<10 {
            let found = visibleRows()
            for row in found where !seen.contains(row.name) {
                seen.insert(row.name)
                rows.append(row)
            }
            let signature = found.map { "\($0.name)@\(Int($0.frame.minY))" }.joined(separator: ",")
            if signature == lastSignature { break }
            lastSignature = signature
            app.swipeUp()
            sleep(1)
        }
        let toggles = rows.filter(\.isToggle)
        let pickers = rows.filter { !$0.isToggle }
        for row in rows {
            print("ROWLAYOUT \(page) | \(row.isToggle ? "toggle" : "picker") | \(row.name) | height \(row.frame.height) | trailing inset \(row.trailingInset.map { "\($0)" } ?? "?")")
        }
        XCTAssertFalse(toggles.isEmpty, "\(page): no toggle rows found:\n\(app.debugDescription)", file: file, line: line)
        XCTAssertFalse(pickers.isEmpty, "\(page): no picker rows found:\n\(app.debugDescription)", file: file, line: line)
        guard let reference = toggles.first else { return }

        for row in rows {
            XCTAssertEqual(row.frame.height, reference.frame.height, accuracy: Self.heightTolerance,
                           "\(page): \"\(row.name)\" is \(row.frame.height) pt tall, \"\(reference.name)\" is \(reference.frame.height) pt",
                           file: file, line: line)
        }
        guard let referenceInset = reference.trailingInset else {
            XCTFail("\(page): couldn't measure the switch of \"\(reference.name)\"", file: file, line: line)
            return
        }
        for row in rows {
            guard let inset = row.trailingInset else {
                XCTFail("\(page): couldn't measure the trailing edge of \"\(row.name)\"", file: file, line: line)
                continue
            }
            XCTAssertEqual(inset, referenceInset, accuracy: Self.edgeTolerance,
                           "\(page): \"\(row.name)\" ends \(inset) pt from its row's edge, \"\(reference.name)\" ends \(referenceInset) pt from it",
                           file: file, line: line)
        }
    }

    /// The form cells fully on screen that hold a switch (toggle row) or a
    /// menu button (picker row).
    private func visibleRows() -> [Row] {
        guard let snap = try? app.windows.firstMatch.snapshot() else {
            XCTFail("No accessibility snapshot")
            return []
        }
        let window = snap.frame
        var cells: [XCUIElementSnapshot] = []
        Self.collect(snap, into: &cells) { $0.elementType == .cell }
        var named: [(name: String, isToggle: Bool, frame: CGRect)] = []
        for cell in cells {
            let frame = cell.frame
            // Fully on screen, clear of the bars.
            guard frame.width > 100, frame.height > 20,
                  frame.minY >= window.minY + 120, frame.maxY <= window.maxY - 100 else { continue }
            // Outermost controls only: a switch holds a switch and a menu
            // button holds a button in the accessibility tree.
            var controls: [XCUIElementSnapshot] = []
            Self.collect(cell, into: &controls, outermostOnly: true) {
                $0.elementType == .switch || $0.elementType == .button || $0.elementType == .popUpButton
            }
            guard controls.count == 1, let control = controls.first else { continue }
            let isToggle = control.elementType == .switch
            // A picker row's button carries the value; a link row's button
            // is the row itself (no value).
            if !isToggle && ((control.value as? String) ?? "").isEmpty { continue }
            named.append((control.label, isToggle, frame))
        }
        guard !named.isEmpty else { return [] }
        let shot = app.windows.firstMatch.screenshot().image
        return named.map { Row(name: $0.name, isToggle: $0.isToggle, frame: $0.frame,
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
