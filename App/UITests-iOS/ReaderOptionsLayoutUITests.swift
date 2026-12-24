import XCTest

/// The reader options on iPhone (sheet) and iPad (popover): every row keeps
/// the iOS form margin from the panel's edges, and no section leaves a big
/// blank gap before the next (John, 2026-11-28: rows touched the edges and
/// the Controls legend left a large empty space).
final class ReaderOptionsLayoutUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private static let minSideInset: CGFloat = 16
    private static let maxGap: CGFloat = 44

    private func openOptions(_ extra: [String], panel id: String) -> XCUIElement {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        let options = app.buttons["reader.chrome.options"]
        XCTAssertTrue(options.waitForExistence(slow: 15), "No options button:\n\(app.debugDescription)")
        options.tap()
        let panel = app.descendants(matching: .any)[id]
        XCTAssertTrue(panel.waitForExistence(slow: 5), "Options didn't open")
        sleep(1)  // let the sheet / popover settle
        return panel
    }

    /// Checks what's on screen, scrolls, and checks again to the bottom.
    private func checkLayout(of panel: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        // The sheet / popover's own edges (a container's accessibility frame
        // is only the union of its children).
        let edges = app.descendants(matching: .any)["reader.options.panel"]
        XCTAssertTrue(edges.waitForExistence(slow: 5), "No panel marker", file: file, line: line)
        // The panel itself fits the screen (a too-wide panel pushed rows
        // past the sheet's left edge, where the inset check can't see it).
        let window: CGRect = app.windows.firstMatch.frame
        let marker: CGRect = edges.frame
        XCTAssertGreaterThanOrEqual(marker.minX, window.minX, "Panel starts left of the screen: \(marker)", file: file, line: line)
        XCTAssertLessThanOrEqual(marker.maxX, window.maxX, "Panel ends right of the screen: \(marker)", file: file, line: line)
        var lastSignature = ""
        for _ in 0..<10 {
            let bounds: CGRect = edges.frame
            let elements: [XCUIElement] = panel.buttons.allElementsBoundByIndex + panel.staticTexts.allElementsBoundByIndex
            let frames: [CGRect] = elements.filter { $0.exists }.map { $0.frame }.filter { (f: CGRect) -> Bool in
                guard f.width > 1, f.height > 1 else { return false }
                return bounds.intersection(f).height >= f.height * 0.9
            }
            for f in frames {
                XCTAssertGreaterThanOrEqual(f.minX - bounds.minX, Self.minSideInset,
                                            "Element at \(f) is \(f.minX - bounds.minX) pt from the panel's leading edge", file: file, line: line)
                XCTAssertGreaterThanOrEqual(bounds.maxX - f.maxX, Self.minSideInset,
                                            "Element at \(f) is \(bounds.maxX - f.maxX) pt from the panel's trailing edge", file: file, line: line)
            }
            // Vertical gaps between consecutive rows of content.
            let rows = frames.sorted { $0.minY < $1.minY }
            var bottom: CGFloat?
            for f in rows {
                if let b = bottom, f.minY > b {
                    XCTAssertLessThanOrEqual(f.minY - b, Self.maxGap,
                                             "Blank gap of \(f.minY - b) pt above the element at \(f)", file: file, line: line)
                }
                bottom = max(bottom ?? f.maxY, f.maxY)
            }
            let signature = rows.map { "\(Int($0.minY))" }.joined(separator: ",")
            if signature == lastSignature { break }  // reached the bottom
            lastSignature = signature
            scrollUp(inside: edges)
            sleep(1)
        }
    }

    /// Drags up inside the part of the panel that's on screen. Not
    /// `swipeUp()`: on iPad mini with iOS 27 the popover reports an empty
    /// visible frame and XCUITest refuses to swipe it.
    private func scrollUp(inside edges: XCUIElement) {
        let win: CGRect = app.windows.firstMatch.frame
        let visible: CGRect = edges.frame.intersection(win)
        func point(_ y: CGFloat) -> XCUICoordinate {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: (visible.midX - win.minX) / win.width,
                                                                            dy: (y - win.minY) / win.height))
        }
        let start: CGFloat = visible.maxY - 40
        let end: CGFloat = max(visible.minY + 80, start - win.height * 0.35)
        point(start).press(forDuration: 0.05, thenDragTo: point(end), withVelocity: .fast, thenHoldForDuration: 0.2)
    }

    /// A group that opens in place (Page Display, Taps and Zoom) has its
    /// icon on the edge and its title, rows and help text on one text line
    /// 30 pt in; the rows still end on the header's trailing line, and the
    /// always-open Reading rows stay on the edge (DESIGN_GUIDE, "Two
    /// leading lines"; John, 2026-12-15).
    func testGroupRowsOnTheTextLine() {
        _ = openOptions([], panel: "reader.menu")
        let edges = app.descendants(matching: .any)["reader.options.panel"]
        func reveal(_ id: String) -> XCUIElement {
            let element = app.descendants(matching: .any)[id]
            let window: CGRect = app.windows.firstMatch.frame
            for _ in 0..<12 {
                if element.exists, window.intersection(element.frame).height >= element.frame.height { return element }
                scrollUp(inside: edges)
                sleep(1)
            }
            XCTFail("\(id) never came into view")
            return element
        }
        let readingX: CGFloat = reveal("reader.menu.section.reading").frame.minX
        let header: CGRect = reveal("reader.menu.section.display").frame
        let edge: CGFloat = header.minX
        XCTAssertEqual(readingX, edge, accuracy: 1, "Reading's title starts on the edge")
        // The text line is 30 pt in; an upright iPhone draws its medium
        // sheet a little smaller (about 96%), so allow 28 to 31 on screen.
        let row: CGRect = reveal("reader.menu.cropBorders").frame
        let textLine: CGFloat = row.minX - edge
        XCTAssertTrue((28...31).contains(textLine), "a group's rows start \(textLine) pt in, not on the 30 pt text line")
        XCTAssertEqual(row.maxX, header.maxX, accuracy: 1, "a group's rows end on the header's trailing line")
        let hint = reveal("reader.menu.doubleTapZoom.hint")
        XCTAssertEqual(hint.frame.minX, edge + textLine, accuracy: 1, "help text in a group starts on the rows' text line")
    }

    func testPagedOptionsLayout() {
        checkLayout(of: openOptions([], panel: "reader.menu"))
    }

    func testVerticalOptionsLayout() {
        checkLayout(of: openOptions(["-readerMode", "webtoon"], panel: "reader.menu"))
    }

    func testBookOptionsLayout() {
        checkLayout(of: openOptions(["-readerBook"], panel: "book.menu"))
    }

    /// A series' first 4-koma page zooms by itself and says so; Turn off
    /// shows the whole page again, and the options' first row turns it on.
    func testPanelByPanelPillAndSwitch() throws {
        let page = FileManager.default.temporaryDirectory.appendingPathComponent("koma.png")
        try UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1200)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 1200))
            UIColor.darkGray.setFill()
            for panel in 0..<8 {
                context.fill(CGRect(x: panel < 4 ? 420 : 60, y: 50 + panel % 4 * 280, width: 320, height: 250))
            }
        }.write(to: page)
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerHints", "-readerDemoPageFiles", page.path]
        app.launch()
        let off = app.buttons["reader.komaPill.off"]
        XCTAssertTrue(off.waitForExistence(slow: 15), "No pill:\n\(app.debugDescription)")
        off.tap()
        XCTAssertTrue(off.waitForNonExistence(timeout: 5 * ciSlow))
        app.buttons["reader.chrome.options"].tap()
        let row = app.descendants(matching: .any)["reader.menu.fourKoma"]
        XCTAssertTrue(row.waitForExistence(slow: 5), "No Panel by Panel row:\n\(app.debugDescription)")
        XCTAssertLessThan(row.frame.minY, app.descendants(matching: .any)["reader.menu.mode"].frame.minY)
        let was = "\(row.value ?? "")"
        row.tap()
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", was), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [on], timeout: 5 * ciSlow), .completed, "The switch didn't turn on")
    }
}
