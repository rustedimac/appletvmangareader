import XCTest

/// Double Tap to Zoom on iPhone and iPad (Off / Center Only / Everywhere,
/// IOS-34) and the grouped reader options (IOS-35), on the demo series,
/// which reads right to left: a left tap goes forward.
///
/// A double-tap gesture holds every tap under it back by the double-tap
/// interval. Center Only (the default) and Off have none over the sides, so
/// two quick side taps are two turns; Everywhere reads them as a zoom.
final class DoubleTapZoomUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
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

    /// Reads the page number, showing the controls first if a turn hid them.
    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        // Two taps in a row could count as a double tap.
        sleep(1)
        if !element("reader.chrome").exists { point(0.5, 0.5).tap() }
        let label = element("reader.chrome.pageNumber")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    private var zoomBadge: XCUIElement { element("reader.zoom") }

    /// Two taps on the left side, back to back. Close enough to count as a
    /// double tap (in Everywhere they zoom), but two touches: on iOS 27
    /// XCUITest's `doubleTap()` arrives as one touch with a tap count of 2,
    /// which a single-tap gesture sees once, so it can't count turns.
    private func quickSideTaps() {
        point(0.1, 0.5).tap()
        point(0.1, 0.5).tap()
    }

    // MARK: Center Only (the default)

    func testCenterOnlyZoomsInTheMiddleAndSidesTurnAtOnce() {
        launch()
        expectPage("1 / 6")
        // Two quick side taps are two turns, never a zoom.
        quickSideTaps()
        XCTAssertFalse(zoomBadge.waitForExistence(timeout: 1), "Two quick side taps zoomed")
        expectPage("3 / 6")
        point(0.1, 0.5).doubleTap()
        XCTAssertFalse(zoomBadge.waitForExistence(timeout: 1), "A side double tap zoomed")
        // The middle zooms in and back out.
        sleep(1)
        point(0.5, 0.5).doubleTap()
        XCTAssertTrue(zoomBadge.waitForExistence(timeout: 5), "A double tap in the middle didn't zoom")
        point(0.5, 0.5).doubleTap()
        XCTAssertTrue(zoomBadge.waitForNonExistence(timeout: 5), "A double tap didn't zoom back out")
    }

    // MARK: Off

    func testOffNeverZoomsOnADoubleTapAndPinchStillDoes() {
        launch(["-readerDoubleTap", "off"])
        expectPage("1 / 6")
        // The middle: two taps show and hide the controls, no zoom.
        sleep(1)
        point(0.5, 0.5).doubleTap()
        XCTAssertFalse(zoomBadge.waitForExistence(timeout: 1.5), "Double tap zoomed with the setting off")
        quickSideTaps()
        XCTAssertFalse(zoomBadge.waitForExistence(timeout: 1), "Two quick side taps zoomed with the setting off")
        expectPage("3 / 6")
        point(0.1, 0.5).doubleTap()
        XCTAssertFalse(zoomBadge.waitForExistence(timeout: 1), "A side double tap zoomed with the setting off")
        // Pinch always works.
        element("reader.paged").pinch(withScale: 2.5, velocity: 2)
        XCTAssertTrue(zoomBadge.waitForExistence(timeout: 5), "Pinch didn't zoom with double tap off")
        // Zoomed, a double tap still does nothing: pinch back out.
        sleep(1)
        point(0.5, 0.5).doubleTap()
        XCTAssertTrue(zoomBadge.waitForExistence(timeout: 2), "A double tap zoomed out with the setting off")
        // A pinch in starts with the fingers far apart, at the page's
        // corners: under the controls' bars when they show (edge to edge
        // on iOS 18), which take the touches. Hide them first.
        sleep(1)
        if element("reader.chrome").exists {
            point(0.5, 0.5).tap()
            XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3), "A tap didn't hide the controls")
        }
        element("reader.paged").pinch(withScale: 0.3, velocity: -2)
        XCTAssertTrue(zoomBadge.waitForNonExistence(timeout: 5), "Pinch didn't zoom back out")
    }

    // MARK: Everywhere

    func testEverywhereZoomsOnTheSidesToo() {
        launch(["-readerDoubleTap", "everywhere"])
        expectPage("1 / 6")
        sleep(1)
        point(0.1, 0.5).doubleTap()
        XCTAssertTrue(zoomBadge.waitForExistence(timeout: 5), "A side double tap didn't zoom")
        point(0.9, 0.5).doubleTap()
        XCTAssertTrue(zoomBadge.waitForNonExistence(timeout: 5), "A double tap didn't zoom back out")
        // The double tap wasn't also two turns.
        expectPage("1 / 6")
        // A single side tap still turns (after the double-tap interval).
        sleep(1)
        point(0.1, 0.5).tap()
        expectPage("2 / 6")
    }

    // MARK: How long a side tap takes

    /// Seconds from a side tap to the next page being on screen (the page
    /// view's own id, so the controls needn't show).
    private func turnTimes(_ arguments: [String], count: Int = 4) -> [TimeInterval] {
        launch(arguments + ["-readerLayout", "single"])
        var times: [TimeInterval] = []
        XCTAssertTrue(element("reader.page.0").waitForExistence(timeout: 10), "No first page")
        for turn in 1...count {
            sleep(1)
            let next = element("reader.page.\(turn)")
            let start = Date()
            point(0.1, 0.3).tap()
            // Poll at once and often: waitForExistence first looks about a
            // second after it's called, which hides a double-tap wait.
            var shown: Bool = next.exists
            while !shown, Date().timeIntervalSince(start) < 5 {
                shown = next.exists
            }
            XCTAssertTrue(shown, "No turn to page \(turn + 1)")
            times.append(Date().timeIntervalSince(start))
        }
        app.terminate()
        return times
    }

    /// A side tap in Center Only and Off doesn't wait for a second tap, so
    /// it is quicker than in Everywhere, which does. The numbers go in the
    /// test log and the failure message (they include the test runner's own
    /// overhead).
    ///
    /// Compared by the fastest of five turns (the demo book has six pages), not the median: a loaded CI
    /// runner adds hundreds of ms to some XCUITest queries at random
    /// (2026-11-30: Off's median came out above Everywhere's on CI), while
    /// Everywhere's double-tap wait is added to every one of its turns, so
    /// even its fastest turn carries it.
    func testSideTapsDontWaitUnlessEverywhere() {
        func median(_ values: [TimeInterval]) -> TimeInterval {
            let sorted = values.sorted()
            return sorted[sorted.count / 2]
        }
        let center = turnTimes([], count: 5)
        let off = turnTimes(["-readerDoubleTap", "off"], count: 5)
        let everywhere = turnTimes(["-readerDoubleTap", "everywhere"], count: 5)
        func text(_ values: [TimeInterval]) -> String {
            values.map { String(format: "%.0f", $0 * 1000) }.joined(separator: ", ")
        }
        func line(_ name: String, _ values: [TimeInterval]) -> String {
            let fastest: TimeInterval = values.min() ?? 0
            return "\(name): \(text(values)) (fastest \(text([fastest])), median \(text([median(values)])))"
        }
        let report = """
        Side tap to page shown, ms (test runner overhead included):
        \(line("Center Only", center))
        \(line("Off", off))
        \(line("Everywhere", everywhere))
        """
        print(report)
        let note = XCTAttachment(string: report)
        note.name = "side tap times"
        note.lifetime = .keepAlways
        add(note)
        let fastestCenter: TimeInterval = center.min() ?? 0
        let fastestOff: TimeInterval = off.min() ?? 0
        let fastestEverywhere: TimeInterval = everywhere.min() ?? 0
        XCTAssertLessThan(fastestCenter, fastestEverywhere,
                          "Center Only side taps should be quicker than Everywhere's\n\(report)")
        XCTAssertLessThan(fastestOff, fastestEverywhere,
                          "Off side taps should be quicker than Everywhere's\n\(report)")
    }

    // MARK: The options (IOS-35)

    private func openOptions() {
        if !element("reader.chrome.options").exists { point(0.5, 0.5).tap() }
        XCTAssertTrue(element("reader.chrome.options").waitForExistence(timeout: 5), "No options button")
        element("reader.chrome.options").tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(timeout: 5), "Options didn't open")
        sleep(1)
    }

    /// Drags the options up inside the part of the panel that's on screen.
    /// Not `swipeUp()`: on iPad mini with iOS 27 the popover's scroll view
    /// reports an empty visible frame and XCUITest refuses to swipe it.
    private func scrollTo(_ row: XCUIElement) {
        for _ in 0..<8 where !(row.exists && row.isHittable) {
            let win: CGRect = window.frame
            let panel: CGRect = element("reader.options.panel").frame.intersection(win)
            let x: CGFloat = (panel.midX - win.minX) / win.width
            let y0: CGFloat = (panel.maxY - 40 - win.minY) / win.height
            let y1: CGFloat = (panel.minY + 80 - win.minY) / win.height
            point(x, y0).press(forDuration: 0.05, thenDragTo: point(x, max(y1, y0 - 0.3)),
                               withVelocity: .slow, thenHoldForDuration: 0.3)
        }
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testDoubleTapRowChoicesAndZoomLevelFollowsIt() {
        launch()
        openOptions()
        let row = app.buttons["reader.menu.doubleTapZoom"]
        scrollTo(row)
        XCTAssertTrue(row.exists, "No Double Tap to Zoom row:\n\(app.debugDescription)")
        XCTAssertEqual(row.label, "Double Tap to Zoom")
        XCTAssertEqual(row.value as? String, "Center Only")
        let level = app.buttons["reader.menu.zoom"]
        XCTAssertTrue(level.exists, "No Zoom Level row under Double Tap to Zoom")
        XCTAssertEqual(level.label, "Zoom Level")
        // Zoom Level is the next row down.
        XCTAssertGreaterThan(level.frame.minY, row.frame.minY)
        attachScreenshot("taps and zoom")

        row.tap()
        for title in ["Off", "Center Only", "Everywhere"] {
            XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(timeout: 3), "No \(title) choice")
        }
        app.buttons["Off"].firstMatch.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Off'"), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5), .completed, "Row didn't show Off")
        // Nothing to set for a double tap that's off.
        XCTAssertTrue(level.waitForNonExistence(timeout: 3), "Zoom Level still shows with double tap off")
    }

    /// Reading, Page Display, Taps and Zoom, Picture: in that order, every
    /// title on one leading line, and each row under its own title.
    func testOptionsAreGroupedUnderTitlesOnOneLine() {
        launch()
        openOptions()
        let ids = ["reader.menu.section.reading", "reader.menu.section.display",
                   "reader.menu.section.touch", "reader.menu.picture"]
        let firstRows = ["reader.menu.mode", "reader.menu.cropBorders", "reader.menu.tapZones",
                         "reader.menu.picture.color"]
        var leading: CGFloat?
        var index = 0
        for (id, rowID) in zip(ids, firstRows) {
            let title = element(id)
            scrollTo(title)
            XCTAssertTrue(title.exists, "No \(id) title:\n\(app.debugDescription)")
            // As a share of the panel's width: on iPhone the sheet is drawn
            // a little smaller (inset) at its medium height than at full
            // height, so the same 20 pt margin is 19.2 pt on screen there.
            let panel: CGRect = element("reader.options.panel").frame
            let titleX: CGFloat = title.frame.minX
            let x: CGFloat = (titleX - panel.minX) / panel.width
            if let l = leading {
                XCTAssertEqual(x, l, accuracy: 0.002,
                               "\(id) starts at \(titleX) in a panel at \(panel.minX) wide \(panel.width): "
                               + "\(x) of its width, the first title at \(l)")
            } else {
                leading = x
            }
            let row = app.buttons[rowID]
            if row.exists, row.isHittable, title.isHittable {
                XCTAssertGreaterThan(row.frame.minY, title.frame.minY, "\(rowID) isn't under \(id)")
            }
            attachScreenshot("options \(index)")
            index += 1
        }
    }

    /// A new install shows the everyday rows only: the groups are closed
    /// until their title is tapped, and close again with another tap.
    func testGroupsStartClosedAndOpenInPlace() {
        launch(["-readerMenuGroups"])
        openOptions()
        XCTAssertTrue(element("reader.menu.mode").exists, "No Reading Mode on the first screen")
        XCTAssertTrue(element("reader.menu.fit").exists, "No Page Fit on the first screen")
        for row in ["reader.menu.cropBorders", "reader.menu.tapZones", "reader.menu.picture.color"] {
            XCTAssertFalse(element(row).exists, "\(row) shows before its group is opened")
        }
        let display = element("reader.menu.section.display")
        scrollTo(display)
        XCTAssertEqual(display.value as? String, "Closed")
        display.tap()
        XCTAssertTrue(element("reader.menu.cropBorders").waitForExistence(timeout: 3), "Page Display didn't open")
        XCTAssertEqual(display.value as? String, "Open")
        XCTAssertFalse(element("reader.menu.tapZones").exists, "Opening Page Display opened Taps and Zoom")
        attachScreenshot("options group open")
        scrollTo(display)
        display.tap()
        XCTAssertTrue(element("reader.menu.cropBorders").waitForNonExistence(timeout: 3), "Page Display didn't close")
    }
}
