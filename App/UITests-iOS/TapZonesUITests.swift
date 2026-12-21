import XCTest

/// Tap zone layouts and the zone overlay on iPhone and iPad (IOS-25,
/// IOS-26). The demo series reads right to left, so the paged reader's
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
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    /// Drags the options panel until `target` is on screen (iOS 27.2 can
    /// refuse `swipeUp()` on the options: "visible frame is empty").
    private func revealInOptions(_ target: XCUIElement, tries: Int = 10) {
        let panel = element("reader.options.panel").firstMatch
        for _ in 0..<tries where !(target.exists && target.isHittable) {
            let from = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            let to = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
    }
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
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    /// Closes the options like a person: drags the iPhone sheet down by its
    /// top edge, taps outside the iPad popover (as in ReaderTouchUITests).
    private func closeOptions() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            point(0.3, 0.6).tap()
            return
        }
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

    func testLShapeBandsAndSides() {
        launch(["-readerTapZones", "lShape"])
        expectPage("1 / 6")
        // Bottom band: forward (above the page bar, which is up with
        // the controls).
        point(0.5, 0.78).tap()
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
        point(0.5, 0.78).tap()
        expectPage("1 / 6")
    }

    func testDisabledOnlyToggles() {
        launch(["-readerTapZones", "disabled"])
        expectPage("1 / 6")
        point(0.08, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3), "A tap should hide the controls")
        sleep(1)
        point(0.92, 0.78).tap()
        XCTAssertTrue(element("reader.chrome").waitForExistence(slow: 3), "A tap should show the controls")
        expectPage("1 / 6")
    }

    /// The overlay shows at first open, labels each area, goes away by
    /// itself, and comes back when the layout changes.
    func testOverlayShowsAtFirstOpenAndOnChange() {
        launch(["-tapZoneOverlay", "-readerTapZones", "lShape"])
        let overlay = element("reader.tapZones.overlay")
        XCTAssertTrue(overlay.waitForExistence(slow: 5), "No tap zone overlay at first open:\n\(app.debugDescription)")
        // L-shape: Previous twice, Menu, Next twice (as in Mihon).
        let labels = (0..<5).map { element("reader.tapZones.area.\($0)").label }
        XCTAssertEqual(labels, ["Previous", "Next", "Menu", "Previous", "Next"], "\(app.debugDescription)")
        XCTAssertFalse(element("reader.tapZones.area.5").exists)
        XCTAssertTrue(overlay.waitForNonExistence(timeout: 12), "The overlay didn't go away")

        // Change the layout from the options: the overlay shows Kindle.
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        let row = element("reader.menu.tapZones")
        revealInOptions(row)
        row.tap()
        let kindle = app.buttons["Kindle"].firstMatch
        XCTAssertTrue(kindle.waitForExistence(slow: 3), "No pop-up menu:\n\(app.debugDescription)")
        kindle.tap()
        // Picking a layout closes the options by itself (John, 2026-11-30),
        // and the overlay shows the new zones over the whole page.
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Picking Tap Zones didn't close the options")
        XCTAssertTrue(overlay.waitForExistence(slow: 5), "No overlay after changing the layout")
        XCTAssertEqual(element("reader.tapZones.area.0").label, "Menu")
    }

    /// The zones draw under the bars, which stay on top and clear (John,
    /// 2026-12-21). Screenshots in Light and Dark for a look.
    func testOverlaySitsUnderTheBars() {
        for appearance in ["light", "dark"] {
            launch(["-tapZoneOverlay", "-readerTapZones", "lShape", "-uiTestingAppearance", appearance])
            XCTAssertTrue(element("reader.tapZones.overlay").waitForExistence(slow: 5), "No tap zone overlay")
            let close = element("reader.chrome.close")
            XCTAssertTrue(close.waitForExistence(slow: 5), "No bars at first open")
            XCTAssertTrue(close.isHittable, "The overlay covers the bars")
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                XCUIDevice.shared.orientation = orientation
                sleep(1)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "Tap zones, \(appearance), \(orientation == .portrait ? "portrait" : "landscape")"
                shot.lifetime = .keepAlways
                add(shot)
            }
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
    }

    /// A tap while the zones show only puts them away, at once: on a Next
    /// zone it doesn't turn the page, and the bars stay as they were
    /// (John, 2026-11-30). The next tap works as usual.
    func testATapPutsTheOverlayAwayAndDoesNothingElse() {
        launch(["-tapZoneOverlay", "-readerTapZones", "lShape"])
        let overlay = element("reader.tapZones.overlay")
        XCTAssertTrue(overlay.waitForExistence(slow: 5), "No tap zone overlay at first open")
        let barsUp = element("reader.chrome").exists
        // The bottom band goes forward in L-shape.
        point(0.5, 0.78).tap()
        XCTAssertTrue(overlay.waitForNonExistence(timeout: 2), "A tap didn't put the zones away")
        XCTAssertEqual(element("reader.chrome").exists, barsUp, "The tap also showed or hid the bars")
        expectPage("1 / 6")
        // Now the same zone turns.
        sleep(1)
        point(0.5, 0.78).tap()
        expectPage("2 / 6")
    }

    /// The zones show at the first reader open after each launch, not
    /// again for the next book in the same run, and again after a
    /// relaunch (John, 2026-12-04).
    func testOverlayShowsOncePerLaunch() {
        launch(["-tapZoneOverlay", "-readerDemoCover"])
        let overlay = element("reader.tapZones.overlay")
        XCTAssertTrue(overlay.waitForExistence(timeout: 5), "No tap zone overlay at the first open")
        point(0.5, 0.5).tap()
        XCTAssertTrue(overlay.waitForNonExistence(timeout: 2), "A tap didn't put the zones away")
        if !element("reader.chrome.close").exists { point(0.5, 0.5).tap() }
        XCTAssertTrue(element("reader.chrome.close").waitForExistence(timeout: 5))
        element("reader.chrome.close").tap()
        let open = element("demo.openReader")
        XCTAssertTrue(open.waitForExistence(timeout: 5), "Reader didn't close")
        open.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 10), "Reader didn't open again")
        sleep(2)
        XCTAssertFalse(overlay.exists, "The zones showed again in the same launch")

        app.terminate()
        launch(["-tapZoneOverlay", "-readerDemoCover"])
        XCTAssertTrue(overlay.waitForExistence(timeout: 5), "No tap zone overlay after a relaunch")
    }

    func testInvertRowShowsInOptions() {
        launch(["-readerTapZones", "lShape"])
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        let row = element("reader.menu.tapZoneInvert")
        revealInOptions(row)
        XCTAssertTrue(row.exists, "No Invert Tap Zones row:\n\(app.debugDescription)")
        XCTAssertEqual(app.buttons["reader.menu.tapZoneInvert"].value as? String, "None")
        row.tap()
        let both = app.buttons["Both"].firstMatch
        XCTAssertTrue(both.waitForExistence(slow: 3), "No pop-up menu:\n\(app.debugDescription)")
        both.tap()
        // Picking closes the options so the zones show on the page; the row
        // has the new value when they open again.
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Picking Invert didn't close the options")
        if !element("reader.chrome.options").exists { point(0.5, 0.5).tap() }
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open again")
        revealInOptions(row)
        XCTAssertEqual(app.buttons["reader.menu.tapZoneInvert"].value as? String, "Both")
    }

    /// No "Default" layout, and Invert Tap Zones greys out what would
    /// change nothing: Vertical and Both with Right and Left, Horizontal
    /// and Both with Edge; a layout change drops a direction it can't
    /// mirror (John, 2026-12-02).
    func testInvertGreysOutWhatChangesNothing() {
        launch(["-readerTapZones", "rightAndLeft", "-readerTapZoneInvert", "both"])
        func openRow(_ id: String) -> XCUIElement {
            if !element("reader.chrome.options").exists { point(0.5, 0.5).tap() }
            element("reader.chrome.options").tap()
            XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
            sleep(1)
            let row = app.buttons[id]
            // Drag the panel: iOS 27.2 can refuse swipeUp() on the options.
            let panel = element("reader.options.panel").firstMatch
            for _ in 0..<8 where !(row.exists && row.isHittable) {
                panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                    .press(forDuration: 0.05, thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            }
            XCTAssertTrue(row.isHittable, "\(id) isn't on screen:\n\(app.debugDescription)")
            return row
        }
        // Saved Both with Right and Left reads as Horizontal.
        let invert = openRow("reader.menu.tapZoneInvert")
        XCTAssertEqual(invert.value as? String, "Horizontal")
        invert.tap()
        let horizontal = app.buttons["Horizontal"].firstMatch
        XCTAssertTrue(horizontal.waitForExistence(slow: 3), "No pop-up menu:\n\(app.debugDescription)")
        XCTAssertTrue(horizontal.isEnabled)
        XCTAssertFalse(app.buttons["Vertical"].firstMatch.isEnabled, "Vertical does nothing with Right and Left")
        XCTAssertFalse(app.buttons["Both"].firstMatch.isEnabled, "Both is Horizontal with Right and Left")
        horizontal.tap()
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Picking Invert didn't close the options")

        // Tap Zones: no Default; Edge drops Horizontal.
        let zones = openRow("reader.menu.tapZones")
        zones.tap()
        let edge = app.buttons["Edge"].firstMatch
        XCTAssertTrue(edge.waitForExistence(slow: 3), "No pop-up menu:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["Default"].exists, "Default is the same as Right and Left")
        edge.tap()
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Picking Tap Zones didn't close the options")
        let again = openRow("reader.menu.tapZoneInvert")
        XCTAssertEqual(again.value as? String, "None")
        again.tap()
        let vertical = app.buttons["Vertical"].firstMatch
        XCTAssertTrue(vertical.waitForExistence(slow: 3), "No pop-up menu:\n\(app.debugDescription)")
        XCTAssertTrue(vertical.isEnabled)
        XCTAssertFalse(app.buttons["Horizontal"].firstMatch.isEnabled, "Horizontal does nothing with Edge")
        XCTAssertFalse(app.buttons["Both"].firstMatch.isEnabled, "Both is Vertical with Edge")
    }
}
