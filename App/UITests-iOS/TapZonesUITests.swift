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
    /// Drags the options panel until all of `target` is on screen (iOS 27.2 can
    /// refuse `swipeUp()` on the options: "visible frame is empty"). A sliver
    /// at the bottom counts as hittable, but a tap there closes the sheet.
    private func revealInOptions(_ target: XCUIElement, tries: Int = 10) {
        let panel = element("reader.options.panel").firstMatch
        for _ in 0..<tries where !(target.exists && target.isHittable && target.frame.maxY < window.frame.maxY - 34) {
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
        let kindle = element("tapZones.layout.kindle")
        XCTAssertTrue(kindle.waitForExistence(slow: 5), "No Tap Zones page:\n\(app.debugDescription)")
        kindle.tap()
        // Once the options close, the overlay shows the new zones over the
        // whole page.
        closeOptions()
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Options didn't close")
        XCTAssertTrue(overlay.waitForExistence(slow: 5), "No overlay after changing the layout")
        XCTAssertEqual(element("reader.tapZones.area.0").label, "Menu")
    }

    /// Taps a choice on the Tap Zones page, first scrolling the choices
    /// under the pinned diagram until it's in view (the iPhone's
    /// half-height options sheet shows only the first rows).
    private func tapChoice(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id)
        // The choices sit between the preview and the bottom of the options
        // panel (or the screen in Settings), above the home indicator. Drag
        // only there, and tap only once the whole choice is in view: a sliver
        // at the edge counts as hittable, but the tap lands below the sheet
        // and closes it.
        let panel = element("reader.options.panel").firstMatch
        let area = (panel.exists ? panel : window).frame
        let top = max(element("tapZones.preview.note").frame.maxY, element("tapZones.diagram").frame.maxY) + 8
        let bottom = min(area.maxY, window.frame.maxY - 34)
        let origin = window.coordinate(withNormalizedOffset: .zero)
        func drag(_ from: CGPoint, _ to: CGPoint) {
            origin.withOffset(CGVector(dx: from.x, dy: from.y))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: to.x, dy: to.y)),
                       withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        let high = top + (bottom - top) * 0.25, low = top + (bottom - top) * 0.75
        for _ in 0..<6 {
            let frame = target.frame
            if frame.maxY > bottom {
                drag(CGPoint(x: area.midX, y: low), CGPoint(x: area.midX, y: high))
            } else if frame.minY < top {
                drag(CGPoint(x: area.midX, y: high), CGPoint(x: area.midX, y: low))
            } else if frame.maxX > area.maxX {
                // A layout card past the right edge: slide the cards along.
                drag(CGPoint(x: area.maxX - 40, y: frame.midY), CGPoint(x: area.minX + 60, y: frame.midY))
            } else {
                break
            }
        }
        XCTAssertTrue(target.isHittable, "\(id) isn't on screen:\n\(app.debugDescription)", file: file, line: line)
        target.tap()
    }

    private func labels(_ count: Int) -> [String] {
        (0..<count).map { element("tapZones.diagram.area.\($0)").label }
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The Tap Zones page (John, 2026-12-21): one diagram that follows
    /// Preview as, the layout cards and Invert at once; the line under
    /// Preview as stays one line, so nothing below it moves; this series'
    /// line offers Use Default once it has its own zones.
    func testEditorDiagramFollowsTheChoices() {
        launch(["-readerTapZones", "lShape"])
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        let row = element("reader.menu.tapZones")
        revealInOptions(row)
        XCTAssertEqual(row.value as? String, "L-Shape")
        row.tap()
        XCTAssertTrue(element("tapZones.diagram").waitForExistence(slow: 5), "No Tap Zones page:\n\(app.debugDescription)")

        // The demo reads right to left, so the preview starts mirrored.
        XCTAssertEqual(labels(5), ["Previous", "Next", "Menu", "Previous", "Next"])
        let kindle = element("tapZones.layout.kindle")
        let cardTop = kindle.frame.minY
        shoot("Tap Zones page, right to left")
        element("tapZones.preview.leftToRight").tap()
        sleep(1)
        XCTAssertEqual(labels(5), ["Previous", "Previous", "Menu", "Next", "Next"])
        element("tapZones.preview.vertical").tap()
        sleep(1)
        XCTAssertEqual(labels(5), ["Previous", "Previous", "Menu", "Next", "Next"])
        XCTAssertEqual(kindle.frame.minY, cardTop, accuracy: 0.5, "The note under Preview as moved the layout cards")
        element("tapZones.preview.rightToLeft").tap()

        // Kindle: the top third is Menu; Invert redraws at once.
        kindle.tap()
        sleep(1)
        XCTAssertEqual(element("tapZones.diagram.area.0").label, "Menu")
        XCTAssertEqual(element("tapZones.series").label, "This series uses its own tap zones.")
        tapChoice("tapZones.invert.vertical")
        sleep(1)
        XCTAssertNotEqual(element("tapZones.diagram.area.0").label, "Menu", "Invert didn't redraw the diagram")
        shoot("Tap Zones page, Kindle inverted")
        // Edge is the same mirrored left to right: Horizontal greys out.
        tapChoice("tapZones.layout.edge")
        XCTAssertFalse(element("tapZones.invert.horizontal").isEnabled, "Horizontal should be greyed out for Edge")
        // Disabled: nothing to invert.
        tapChoice("tapZones.layout.disabled")
        XCTAssertTrue(element("tapZones.invert.none").waitForNonExistence(timeout: 3), "Invert should go for Disabled")
        tapChoice("tapZones.useDefault")
        XCTAssertEqual(element("tapZones.series").label, "This series follows Default Reader Settings.")
    }

    /// Opening Tap Zones makes room for all of it (the iPhone's sheet rises
    /// to full height, the iPad's popover grows): every choice shows without
    /// scrolling, and Back puts the height back (John, 2026-12-25). Screenshots in Light and Dark (sideways on iPad) for a look.
    func testEditorOpensAtFullHeight() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        for appearance in ["light", "dark"] {
            if appearance == "dark", UIDevice.current.userInterfaceIdiom == .pad {
                XCUIDevice.shared.orientation = .landscapeLeft
            }
            launch(["-readerTapZones", "lShape", "-uiTestingAppearance", appearance])
            element("reader.chrome.options").tap()
            XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
            let panel = element("reader.options.panel").firstMatch
            let row = element("reader.menu.tapZones")
            revealInOptions(row)
            let before = panel.frame
            row.tap()
            let series = element("tapZones.series")
            XCTAssertTrue(series.waitForExistence(slow: 5), "No Tap Zones page:\n\(app.debugDescription)")
            sleep(1)
            shoot("Tap Zones in the reader, \(appearance)")
            if UIDevice.current.userInterfaceIdiom == .phone {
                XCTAssertGreaterThan(before.minY, window.frame.height * 0.4, "The options opened over the page")
                XCTAssertLessThan(panel.frame.minY, window.frame.height * 0.2, "Tap Zones didn't raise the sheet")
            }
            let bottom = min(panel.frame.maxY, window.frame.maxY - 20)
            XCTAssertLessThan(series.frame.maxY, bottom, "The last line is cut off: \(series.frame)")
            let last = element("tapZones.layout.disabled").frame
            XCTAssertLessThan(last.maxX, panel.frame.maxX, "The last layout is cut off: \(last)")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(row.waitForExistence(slow: 5), "Back didn't return to the options")
            sleep(1)
            XCTAssertEqual(panel.frame.minY, before.minY, accuracy: 2, "Back didn't put the height back")
            shoot("Options after Tap Zones, \(appearance)")
            app.terminate()
        }
    }

    /// Settings > Default Reader Settings > All Readers > Tap Zones: the page sets the
    /// default, with its diagram beside the choices on iPad. Screenshots in
    /// Light and Dark, upright and sideways, for a look.
    func testEditorInSettings() {
        for appearance in ["light", "dark"] {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-uiTestingAppearance", appearance]
            app.launch()
            let tab = app.tabBars.buttons["Settings"].exists ? app.tabBars.buttons["Settings"] : app.buttons["Settings"].firstMatch
            XCTAssertTrue(tab.waitForExistence(slow: 10), "No Settings tab")
            tab.tap()
            let readerDefaults = element("settings.readerDefaults")
            XCTAssertTrue(readerDefaults.waitForExistence(slow: 10), "No Default Reader Settings row")
            readerDefaults.tap()
            element("readerDefaults.allReaders").tap()
            let row = element("readerDefaults.tapZones")
            for _ in 0..<10 where !(row.exists && row.isHittable) { app.swipeUp() }
            XCTAssertTrue(row.exists, "No Tap Zones row:\n\(app.debugDescription)")
            XCTAssertFalse(element("readerDefaults.tapZoneInvert").exists, "Invert has its own row again")
            row.tap()
            XCTAssertTrue(element("tapZones.diagram").waitForExistence(slow: 5), "No Tap Zones page:\n\(app.debugDescription)")
            XCTAssertFalse(element("tapZones.series").exists, "The default has no series line")
            element("tapZones.layout.lShape").tap()
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                XCUIDevice.shared.orientation = orientation
                sleep(1)
                XCTAssertTrue(element("tapZones.layout.kindle").isHittable, "Layout cards out of reach")
                shoot("Tap Zones in Settings, \(appearance), \(orientation == .portrait ? "portrait" : "landscape")")
            }
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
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

    /// The zones don't hold a swipe back: down still closes the reader
    /// (John, 2026-12-23).
    func testSwipeDownClosesWhileTheOverlayShows() {
        launch(["-tapZoneOverlay", "-readerDemoCover"])
        XCTAssertTrue(element("reader.tapZones.overlay").waitForExistence(slow: 5), "No tap zone overlay at first open")
        point(0.5, 0.35).press(forDuration: 0.05, thenDragTo: point(0.5, 0.85))
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 5 * ciSlow), "The swipe down didn't close the reader")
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

    /// The Tap Zones row's value names Invert, and the page's Invert
    /// greys out what would change nothing: Vertical and Both with Right
    /// and Left, Horizontal and Both with Edge; a layout change drops a
    /// direction it can't mirror; there's no "Default" layout (John,
    /// 2026-12-02).
    func testInvertGreysOutWhatChangesNothing() {
        launch(["-readerTapZones", "rightAndLeft", "-readerTapZoneInvert", "both"])
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        let row = element("reader.menu.tapZones")
        revealInOptions(row)
        // Saved Both with Right and Left mirrors only left and right.
        XCTAssertEqual(row.value as? String, "Right and Left, Inverted")
        row.tap()
        let horizontal = element("tapZones.invert.horizontal")
        XCTAssertTrue(horizontal.waitForExistence(slow: 5), "No Tap Zones page:\n\(app.debugDescription)")
        XCTAssertTrue(horizontal.isSelected, "Both should read as Horizontal with Right and Left")
        XCTAssertFalse(element("tapZones.invert.vertical").isEnabled, "Vertical does nothing with Right and Left")
        XCTAssertFalse(element("tapZones.invert.both").isEnabled, "Both is Horizontal with Right and Left")
        XCTAssertFalse(element("tapZones.layout.default").exists, "Default is the same as Right and Left")
        tapChoice("tapZones.invert.horizontal")
        tapChoice("tapZones.layout.edge")
        XCTAssertTrue(element("tapZones.invert.none").isSelected, "Edge should drop Horizontal")
        XCTAssertTrue(element("tapZones.invert.vertical").isEnabled)
        XCTAssertFalse(horizontal.isEnabled, "Horizontal does nothing with Edge")
        XCTAssertFalse(element("tapZones.invert.both").isEnabled, "Both is Vertical with Edge")
    }
}
