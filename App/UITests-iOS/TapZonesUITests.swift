import XCTest

/// Tap zone layouts and the zone overlay on iPhone and iPad (IOS-18,
/// IOS-19). The demo series reads right to left, so the paged reader's
/// zones are mirrored: in L-shape the left middle goes forward and the
/// right middle back; the top band always goes back, the bottom forward.
final class TapZonesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"] + extra
        app.launch()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// Reads the page number, showing the controls with a tap on a Menu
    /// zone (the centre, or the top third in Kindle) if a turn hid them.
    private func expectPage(_ text: String, menuAt menu: CGVector = CGVector(dx: 0.5, dy: 0.5),
                            file: StaticString = #filePath, line: UInt = #line) {
        // Two taps in a row could count as a double-tap.
        sleep(1)
        if !element("reader.chrome").exists { point(menu.dx, menu.dy).tap() }
        let label = element("reader.chrome.pageNumber")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    func testLShapeBandsAndSides() {
        launch(["-readerTapZones", "lShape"])
        expectPage("1 / 6")
        // Bottom band: forward.
        point(0.5, 0.9).tap()
        expectPage("2 / 6")
        // Left middle (right to left): forward.
        point(0.08, 0.5).tap()
        expectPage("3 / 6")
        // Top band (below the top bar): back.
        point(0.5, 0.22).tap()
        expectPage("2 / 6")
        // Right middle: back.
        point(0.92, 0.5).tap()
        expectPage("1 / 6")
    }

    func testKindleTopThirdIsMenu() {
        launch(["-readerTapZones", "kindle"])
        let top = CGVector(dx: 0.5, dy: 0.2)
        expectPage("1 / 6", menuAt: top)
        // Mirrored Kindle: below the top third, everything but the right
        // column goes forward.
        point(0.5, 0.6).tap()
        expectPage("2 / 6", menuAt: top)
        point(0.92, 0.6).tap()
        expectPage("1 / 6", menuAt: top)
        // The top third only toggles the controls.
        XCTAssertTrue(element("reader.chrome").exists)
        point(0.5, 0.25).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3), "Top third didn't hide the controls")
        expectPage("1 / 6", menuAt: top)
    }

    func testInvertVerticalSwapsTheBands() {
        launch(["-readerTapZones", "lShape", "-readerTapZoneInvert", "vertical"])
        expectPage("1 / 6")
        // Inverted, the top band goes forward and the bottom one back.
        point(0.5, 0.22).tap()
        expectPage("2 / 6")
        point(0.5, 0.9).tap()
        expectPage("1 / 6")
    }

    func testDisabledOnlyToggles() {
        launch(["-readerTapZones", "disabled"])
        expectPage("1 / 6")
        point(0.08, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3), "A tap should hide the controls")
        point(0.92, 0.9).tap()
        XCTAssertTrue(element("reader.chrome").waitForExistence(timeout: 3), "A tap should show the controls")
        expectPage("1 / 6")
    }

    /// The overlay shows at first open, labels each area, goes away by
    /// itself, and comes back when the layout changes.
    func testOverlayShowsAtFirstOpenAndOnChange() {
        launch(["-tapZoneOverlay", "-readerTapZones", "lShape"])
        let overlay = element("reader.tapZones.overlay")
        XCTAssertTrue(overlay.waitForExistence(timeout: 5), "No tap zone overlay at first open:\n\(app.debugDescription)")
        // L-shape: Previous twice, Menu, Next twice (as in Mihon).
        let labels = (0..<5).map { element("reader.tapZones.area.\($0)").label }
        XCTAssertEqual(labels, ["Previous", "Next", "Menu", "Previous", "Next"], "\(app.debugDescription)")
        XCTAssertFalse(element("reader.tapZones.area.5").exists)
        XCTAssertTrue(overlay.waitForNonExistence(timeout: 6), "The overlay didn't go away")

        // Change the layout from the options: the overlay shows Kindle.
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5), "Options didn't open")
        let row = element("reader.menu.tapZones")
        for _ in 0..<6 where !row.isHittable { element("reader.menu").swipeUp() }
        row.tap()
        let kindle = app.buttons["Kindle"].firstMatch
        XCTAssertTrue(kindle.waitForExistence(timeout: 3), "No pop-up menu:\n\(app.debugDescription)")
        kindle.tap()
        XCTAssertTrue(overlay.waitForExistence(timeout: 5), "No overlay after changing the layout")
        XCTAssertEqual(element("reader.tapZones.area.0").label, "Menu")
    }

    func testInvertRowShowsInOptions() {
        launch(["-readerTapZones", "lShape"])
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5), "Options didn't open")
        let row = element("reader.menu.tapZoneInvert")
        for _ in 0..<6 where !row.isHittable { element("reader.menu").swipeUp() }
        XCTAssertTrue(row.exists, "No Invert Tap Zones row:\n\(app.debugDescription)")
        XCTAssertEqual(app.buttons["reader.menu.tapZoneInvert"].value as? String, "None")
        row.tap()
        let both = app.buttons["Both"].firstMatch
        XCTAssertTrue(both.waitForExistence(timeout: 3), "No pop-up menu:\n\(app.debugDescription)")
        both.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Both'"),
                                                object: app.buttons["reader.menu.tapZoneInvert"])
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5), .completed, "Row didn't show Both")
    }
}
