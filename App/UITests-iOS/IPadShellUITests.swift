import XCTest

/// The iPad shell (docs/DESIGN_GUIDE.md "The iPad shell", TESTING_GUIDE
/// IOS-54): on iPad, pages that read as one column (Settings and its pages,
/// the series page) sit on a centered column of 700 pt, or the window less
/// 80 pt on an iPad mini in portrait (664 pt); Home's shelves end in half a
/// poster at the trailing edge, never a sliver; the reader's bars and the
/// Return to page button sit on the same column. Both orientations.
final class IPadShellUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let tolerance: CGFloat = 1

    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private let orientations: [UIDeviceOrientation] = [.portrait, .landscapeLeft]

    /// `IPadShellLayout.columnWidth` / `columnInset` for a window.
    private static func column(in window: CGRect) -> (width: CGFloat, inset: CGFloat) {
        let width = max(0, min(700, window.width - 80))
        return (width, ((window.width - width) / 2).rounded(.down))
    }

    private func launch(_ arguments: [String]) {
        app.launchArguments = ["-uiTesting"] + arguments
        app.launch()
    }

    private func tabButton(_ value: String) -> XCUIElement { app.buttons["ipadMenu.tab.\(value)"] }

    // MARK: Reading column

    func testSettingsSitsOnTheCenteredColumn() {
        launch(["-demoServers"])
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            let settings = tabButton("settings")
            XCTAssertTrue(settings.waitForExistence(timeout: 15), "No Settings tab:\n\(app.debugDescription)")
            settings.tap()
            let readerDefaults = app.descendants(matching: .any)["settings.readerDefaults"]
            XCTAssertTrue(readerDefaults.waitForExistence(timeout: 10), "No Settings rows")
            checkFormColumn("Settings \(orientation.rawValue)")
            readerDefaults.tap()
            XCTAssertTrue(app.navigationBars["Default Reader Settings"].waitForExistence(timeout: 5))
            checkFormColumn("Default Reader Settings \(orientation.rawValue)")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    /// Every form card is the column's width and centered in the window.
    private func checkFormColumn(_ page: String, file: StaticString = #filePath, line: UInt = #line) {
        sleep(1)
        let window: CGRect = app.windows.firstMatch.frame
        let expected = Self.column(in: window)
        let cell = app.cells.allElementsBoundByIndex.first { $0.frame.width > 1 && $0.isHittable }
        guard let card = cell?.frame else {
            XCTFail("No form rows on \(page)", file: file, line: line)
            return
        }
        XCTAssertEqual(card.minX - window.minX, expected.inset, accuracy: Self.tolerance,
                       "\(page): the card starts at \(card.minX), the column at \(expected.inset)", file: file, line: line)
        XCTAssertEqual(card.width, expected.width, accuracy: Self.tolerance,
                       "\(page): the card is \(card.width) wide, the column \(expected.width)", file: file, line: line)
    }

    func testSeriesPageSitsOnTheColumn() {
        launch(["-demoServers"])
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            if !app.descendants(matching: .any)["series.cover"].exists {
                let library = tabButton("library")
                XCTAssertTrue(library.waitForExistence(timeout: 15))
                library.tap()
                let server = app.buttons["library.server.Demo Kavita"]
                XCTAssertTrue(server.waitForExistence(timeout: 10), "No server list")
                server.tap()
                let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
                XCTAssertTrue(poster.waitForExistence(timeout: 10), "No posters")
                poster.tap()
            }
            let cover = app.descendants(matching: .any)["series.cover"].firstMatch
            XCTAssertTrue(cover.waitForExistence(timeout: 10), "No series page:\n\(app.debugDescription)")
            sleep(1)
            let window: CGRect = app.windows.firstMatch.frame
            let expected = Self.column(in: window)
            XCTAssertEqual(cover.frame.minX - window.minX, expected.inset, accuracy: Self.tolerance,
                           "\(orientation.rawValue): the cover starts at \(cover.frame.minX), the column at \(expected.inset)")
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), "No chapter rows")
            XCTAssertLessThanOrEqual(row.frame.maxX, window.minX + expected.inset + expected.width + Self.tolerance,
                                     "\(orientation.rawValue): a chapter row runs past the column: \(row.frame)")
        }
    }

    /// The search field, what is under it and the hint share the column, also
    /// while typing.
    func testSearchSitsOnTheColumn() {
        launch(["-demoServers", "-uiTestingTab", "search"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "No search field")
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            checkSearchField(field, "browse-\(orientation.rawValue)")
            let hint = app.descendants(matching: .any)["search.hint"].firstMatch
            // Below the screen's edge it isn't built.
            if hint.exists {
                XCTAssertEqual(hint.frame.midX, app.windows.firstMatch.frame.midX, accuracy: Self.tolerance)
            }
        }
        // A page pushed over Search keeps its own bar, and Back brings the
        // field to the column again.
        let chip = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'discover.chip.'")).firstMatch
        chip.tap()
        let back = app.backButton()
        XCTAssertTrue(back.waitForExistence(timeout: 10), "No page for the chip")
        sleep(2)
        attach("search-pushed")
        back.tap()
        sleep(2)
        checkSearchField(field, "back")
        field.tap()
        field.typeText("Harbor")
        sleep(2)
        checkSearchField(field, "suggestions")
        field.typeText("\n")
        sleep(3)
        checkSearchField(field, "results")
        field.buttons.firstMatch.tap() // Clear text
        sleep(1)
        checkSearchField(field, "recents")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func checkSearchField(_ field: XCUIElement, _ step: String) {
        attach("search-\(step)")
        let window: CGRect = app.windows.firstMatch.frame
        let expected = Self.column(in: window)
        XCTAssertEqual(field.frame.minX - window.minX, expected.inset, accuracy: Self.tolerance,
                       "\(step): the field is \(field.frame)")
        XCTAssertEqual(field.frame.width, expected.width, accuracy: Self.tolerance,
                       "\(step): the field is \(field.frame)")
    }

    /// A page opened from Stats keeps Stats' column.
    func testStatsDaySitsOnTheColumn() {
        launch(["-demoServers", "-demoHistory", "-uiTestingTab", "stats"])
        let day = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stats.day.2'")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 15), "No day with reading:\n\(app.debugDescription)")
        day.tap()
        let totals = app.descendants(matching: .any)["stats.day.totals"].firstMatch
        XCTAssertTrue(totals.waitForExistence(timeout: 10), "The day didn't open")
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            attach("stats-day-\(orientation.rawValue)")
            let window: CGRect = app.windows.firstMatch.frame
            let start = totals.frame.minX - window.minX - Self.column(in: window).inset
            XCTAssertTrue((-1...24).contains(start), "\(orientation.rawValue): the text starts \(start) pt from the column's edge")
        }
    }

    // MARK: Home shelves

    func testHomeShelvesEndInHalfAPoster() {
        launch(["-demoServers", "-demoFavorites"])
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home")
            sleep(1)
            let window: CGRect = app.windows.firstMatch.frame
            // The first shelf: its posters share the first poster's top.
            let top: CGFloat = poster.frame.minY
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
                .map(\.frame)
                .filter { abs($0.minY - top) < 2 && $0.width > 1 }
                .sorted { $0.minX < $1.minX }
            guard let cut = row.first(where: { $0.minX < window.maxX && $0.maxX > window.maxX + 1 }) else {
                // A short shelf ends before the edge: nothing to peek.
                XCTAssertTrue(row.allSatisfy { $0.maxX <= window.maxX + 1 }, "\(orientation.rawValue): \(row)")
                continue
            }
            let peek: CGFloat = window.maxX - cut.minX
            let visible = row.filter { $0.maxX <= window.maxX + 1 }.count
            XCTAssertGreaterThanOrEqual(peek, 40, "\(orientation.rawValue): a \(peek) pt sliver of the next poster")
            XCTAssertEqual(peek, cut.width / 2, accuracy: CGFloat(visible + 1),
                           "\(orientation.rawValue): the next poster peeks \(peek) pt of \(cut.width)")
        }
    }

    // MARK: Reader

    func testReturnToPageSitsOnTheColumn() {
        launch(["-readerDemo", "-readerDemoLongChapter", "30", "-readerLayout", "single",
                "-readerDirection", "leftToRight"])
        XCTAssertTrue(app.descendants(matching: .any)["reader.paged"].waitForExistence(timeout: 15))
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            if !app.descendants(matching: .any)["reader.chrome"].exists {
                app.descendants(matching: .any)["reader.paged"].tap()
            }
            let slider = app.descendants(matching: .any)["reader.chrome.slider"]
            XCTAssertTrue(slider.waitForExistence(timeout: 5), "No page slider")
            let back = app.descendants(matching: .any)["reader.chrome.pageReturn"]
            if !back.exists {
                slider.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
                    .press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
            }
            XCTAssertTrue(back.waitForExistence(timeout: 5), "No way back after the jump")
            let window: CGRect = app.windows.firstMatch.frame
            let large = window.width >= 1000
            if !large {
                // A large canvas keeps its wider bars (820 pt).
                let expected = Self.column(in: window)
                XCTAssertEqual(back.frame.minX - window.minX, expected.inset, accuracy: Self.tolerance,
                               "\(orientation.rawValue): Return to page starts at \(back.frame.minX), the column at \(expected.inset)")
            }
            let play: CGRect = app.descendants(matching: .any)["reader.chrome.play"].frame
            XCTAssertLessThan(abs(back.frame.minX - play.minX), 8, "\(orientation.rawValue): not on the page bar's edge")
        }
    }
}
