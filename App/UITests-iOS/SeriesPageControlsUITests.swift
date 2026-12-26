import XCTest

/// SER-13, IOS-21 and IOS-40 on iPhone and iPad (John, 2026-12-14): the
/// series page's description opens in place under a centred arrow, the
/// chapter order is one arrow that flips at a tap, newest first unless
/// Customize Home > Series Pages > Chapter Order says Oldest First, and the
/// round download button opens its whole menu. Demo Kavita's series 7 has
/// ten chapters and a description longer than its collapsed lines.
/// Screenshots in dark for the iPhone, iPad and iPad mini checks.
///
/// UI tests open chapters oldest first unless `-chaptersNewestFirst` is
/// passed (`UITestingSeed.chaptersStartOldestFirst`).
final class SeriesPageControlsUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ extra: [String] = [], series: String? = "series:Demo Kavita:7") {
        continueAfterFailure = false
        // A landscape test before this one can leave the simulator turned.
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingAppearance", "dark"]
            + (series.map { ["-uiTestingOpenLink", $0] } ?? []) + extra
        app.launch()
        if series != nil {
            XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
        }
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func expectValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 5,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "Expected \"\(value)\", got \"\(String(describing: element.value ?? ""))\"",
                       file: file, line: line)
    }

    /// A menu item by identifier, or by title: iOS 27 menus don't always
    /// carry identifiers through, and may not show items as buttons.
    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label == %@", identifier, title)).firstMatch
    }

    /// A picker inside a menu: iOS 27 puts its current choice after the
    /// title in the label ("Remove After Reading, Default (Never)").
    private func pickerItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, title)).firstMatch
    }

    /// Collapsed, the description shows its last line half cut with the
    /// down arrow centred under it; a tap on the arrow opens the rest in
    /// place (the top doesn't move) and the arrow turns up under the last
    /// line; a tap on the text closes it again.
    func testDescriptionOpensUnderItsArrow() {
        launch()
        let synopsis = app.staticTexts["series.synopsis"]
        XCTAssertTrue(synopsis.waitForExistence(slow: 10), "No description")
        let arrow = app.buttons["series.synopsis.more"]
        XCTAssertTrue(arrow.waitForExistence(slow: 5), "No arrow under a long description")
        XCTAssertEqual(synopsis.value as? String, "collapsed")
        XCTAssertEqual(arrow.label, "Show More")
        sleep(1)
        let closed: CGRect = synopsis.frame
        XCTAssertEqual(arrow.frame.midX, closed.midX, accuracy: 2, "The arrow isn't centred under the text")
        // The arrow's frame includes its tap area, which reaches a little
        // past the drawn arrow on every side, so its centre is checked.
        XCTAssertGreaterThanOrEqual(arrow.frame.midY, closed.maxY, "The arrow sits on the text")
        snapshot("description-collapsed-dark")

        arrow.tap()
        expectValue(synopsis, "expanded")
        sleep(1)
        let open: CGRect = synopsis.frame
        XCTAssertEqual(open.minY, closed.minY, accuracy: 1, "Opening moved the text")
        XCTAssertGreaterThan(open.height, closed.height + 10, "The arrow didn't open the description")
        XCTAssertEqual(arrow.label, "Show Less")
        XCTAssertEqual(arrow.frame.midX, open.midX, accuracy: 2, "The arrow isn't centred under the open text")
        XCTAssertGreaterThanOrEqual(arrow.frame.midY, open.maxY, "The arrow isn't under the last line")
        snapshot("description-expanded-dark")

        synopsis.tap()
        expectValue(synopsis, "collapsed")
        sleep(1)
        XCTAssertEqual(synopsis.frame.height, closed.height, accuracy: 1, "Closing didn't go back to the cut-off text")
        XCTAssertEqual(arrow.label, "Show More")

        // A tap on the text opens it too, in place: nothing scrolls or
        // shakes (John, 2026-12-20).
        synopsis.tap()
        expectValue(synopsis, "expanded")
        sleep(1)
        XCTAssertEqual(synopsis.frame.minY, closed.minY, accuracy: 1, "Opening scrolled the page")

        // Holding selects text to copy (John, 2026-12-20), with the text's
        // own menu, not the header's, and doesn't open or close it.
        synopsis.press(forDuration: 1.2)
        let copy = app.descendants(matching: .any).matching(identifier: "Copy").firstMatch
        XCTAssertTrue(copy.waitForExistence(slow: 5), "No Copy after holding the description")
        XCTAssertEqual(synopsis.value as? String, "expanded", "Holding toggled the description")
        snapshot("description-selected-dark")
    }

    /// Newest first by default; one tap on the arrow lists the oldest first,
    /// with no menu in between, and another tap turns it back.
    func testSortArrowFlipsTheOrder() {
        launch(["-chaptersNewestFirst"])
        let sort = app.buttons["series.sort"]
        XCTAssertTrue(sort.scrolledIntoView(in: app), "No chapter order arrow on the Chapters line")
        XCTAssertEqual(sort.label, "Chapter Order")
        XCTAssertEqual(sort.value as? String, "Newest First")
        let ten = app.buttons["chapter.7-10"], nine = app.buttons["chapter.7-9"]
        XCTAssertTrue(ten.waitForExistence(slow: 5) && nine.waitForExistence(slow: 5), "No newest chapters under the header")
        XCTAssertLessThan(ten.frame.minY, nine.frame.minY, "Not newest first")
        XCTAssertLessThan(sort.frame.maxY, ten.frame.minY + 1, "Chapter 10 isn't the first row")
        snapshot("chapters-newest-first-dark")

        sort.tap()
        expectValue(sort, "Oldest First")
        XCTAssertFalse(app.buttons["Newest First"].exists || app.buttons["Oldest First"].exists, "The arrow opened a menu")
        let one = app.buttons["chapter.7-1"], two = app.buttons["chapter.7-2"]
        XCTAssertTrue(one.waitForExistence(slow: 5) && two.waitForExistence(slow: 5), "No oldest chapters after the tap")
        XCTAssertLessThan(one.frame.minY, two.frame.minY, "Not oldest first")
        snapshot("chapters-oldest-first-dark")

        sort.tap()
        expectValue(sort, "Newest First")
    }

    /// Customize Home > Series Pages > Chapter Order: Oldest First makes the
    /// next series page open oldest first.
    func testChapterOrderSettingOpensOldestFirst() {
        launch(["-chaptersNewestFirst"], series: nil)
        let link = app.buttons["home.customize"]
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(slow: 15) || link.waitForExistence(slow: 1))
        for _ in 0..<8 where !(link.exists && link.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(link.isHittable, "Customize Home not reachable")
        link.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'browse.chapterOrder' OR label == 'Chapter Order'")).firstMatch
        XCTAssertTrue(row.scrolledIntoView(in: app, swipes: 10), "No Chapter Order row in Customize Home")
        XCTAssertEqual(row.value as? String, "Newest First")
        snapshot("chapter-order-setting-dark")
        row.tap()
        let oldest = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Oldest First'")).firstMatch
        XCTAssertTrue(oldest.waitForExistence(slow: 5), "No Oldest First choice")
        oldest.tap()
        expectValue(row, "Oldest First")

        app.backButton().tap()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        poster.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 10), "No series page")
        let sort = app.buttons["series.sort"]
        XCTAssertTrue(sort.scrolledIntoView(in: app), "No chapter order arrow")
        XCTAssertEqual(sort.value as? String, "Oldest First", "The setting didn't open the series oldest first")
    }

    /// Sideways: the arrow stays centred under the description, and the
    /// chapter order arrow sits on the Chapters line.
    func testSidewaysDescriptionAndSortArrow() {
        defer { XCUIDevice.shared.orientation = .portrait }
        launch(["-chaptersNewestFirst"])
        // Turn after launch: a launch resets the window to portrait.
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        let synopsis = app.staticTexts["series.synopsis"]
        let arrow = app.buttons["series.synopsis.more"]
        XCTAssertTrue(synopsis.waitForExistence(slow: 10), "No description")
        if arrow.exists {
            XCTAssertEqual(arrow.frame.midX, synopsis.frame.midX, accuracy: 2, "The arrow isn't centred under the text")
        }
        snapshot("series-sideways-dark")
        let sort = app.buttons["series.sort"]
        XCTAssertTrue(sort.scrolledIntoView(in: app), "No chapter order arrow")
        XCTAssertEqual(sort.value as? String, "Newest First")
        snapshot("series-sideways-chapters-dark")
    }

    /// The download menu shows whole, Delete Downloads in view, with the
    /// series' settings one level down.
    func testDownloadMenuFitsTheScreen() {
        launch(["-downloadsDemo"])
        app.openDownloadMenu()
        let delete = menuItem("series.download.delete", "Delete Downloads")
        XCTAssertTrue(delete.waitForExistence(slow: 5), "No Delete Downloads in the menu")
        XCTAssertTrue(delete.isHittable, "Delete Downloads is cut off")
        snapshot("download-menu-dark")
        let settings = menuItem("series.download.settings", "Download Settings")
        XCTAssertTrue(settings.waitForExistence(slow: 5), "No Download Settings in the menu")
        settings.tap()
        XCTAssertTrue(pickerItem("series.download.removeAfterReading", "Remove After Reading").waitForExistence(slow: 5),
                      "No Remove After Reading under Download Settings:\n\(app.debugDescription)")
        snapshot("download-settings-dark")
    }
}
