import XCTest

/// iPhone and iPad: Collection > Updates (docs/COLLECTION.md, "New chapters
/// of favorites") with the four demo favorites of `-demoUpdates` (2, 3, 1
/// and 2 new chapters). Screenshots in Light and Dark.
final class UpdatesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(tab: String = "updates", appearance: String = "light", extra: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-demoUpdates", "-uiTestingTab", tab,
                               "-uiTestingAppearance", appearance] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func expect(_ format: String, _ value: String, _ element: XCUIElement,
                        file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 20 * ciSlow), .completed,
                       "Not \(value):\n\(app.debugDescription)", file: file, line: line)
    }

    /// The count, a row per series with its download mark, and Mark All as
    /// Read, which empties the page and is undone as one.
    func testRowsAndMarkAllInLightAndDark() {
        for appearance in ["light", "dark"] {
            launch(appearance: appearance)
            expect("label == %@", "8 new chapters in 4 series", element("updates.count"))
            for series in 1...4 {
                XCTAssertTrue(element("updates.\(series)").exists, "No row for series \(series)")
                XCTAssertTrue(element("updates.download.\(series)").exists, "No download mark for series \(series)")
            }
            expect("label CONTAINS %@", "Checked", element("updates.checked"))
            shot("updates-\(appearance)")
            element("updates.more").tap()
            let markAll = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@",
                                                           "updates.markAll", "Mark All as Read")).firstMatch
            XCTAssertTrue(markAll.waitForExistence(slow: 5))
            shot("updates-menu-\(appearance)")
            markAll.tap()
            XCTAssertTrue(app.staticTexts["You're up to date"].waitForExistence(slow: 20), app.debugDescription)
            XCTAssertTrue(app.buttons["undo.button"].waitForExistence(slow: 10), "No Undo")
            shot("updates-empty-\(appearance)")
            app.buttons["undo.button"].tap()
            expect("label == %@", "8 new chapters in 4 series", element("updates.count"))
        }
    }

    /// On its side and with the largest text, a row keeps clear of its
    /// download mark and the mark stays on screen.
    func testRowsFitOnTheSideAndWithTheLargestText() {
        let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        let cases: [(String, UIDeviceOrientation, [String])] = [("landscape", .landscapeLeft, []),
                                                                ("largest-text", .portrait, largest)]
        for (name, orientation, extra) in cases {
            XCUIDevice.shared.orientation = orientation
            launch(extra: extra)
            let mark = element("updates.download.1"), row = element("updates.1")
            XCTAssertTrue(mark.waitForExistence(slow: 20), app.debugDescription)
            shot("updates-\(name)")
            // Sideways only: with the largest text a row can run on below the screen.
            let window = app.windows.firstMatch.frame
            XCTAssertGreaterThanOrEqual(mark.frame.minX, window.minX, "\(name): mark off screen \(mark.frame)")
            XCTAssertLessThanOrEqual(mark.frame.maxX, window.maxX, "\(name): mark off screen \(mark.frame)")
            XCTAssertLessThanOrEqual(row.frame.maxX, mark.frame.minX + 1, "\(name): the row runs under its mark")
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// The mark downloads the row's new chapters, and only those.
    func testDownloadMark() {
        launch(extra: ["-downloadsDemo", "-downloadsDemoPageDelay", "20"])
        let mark = element("updates.download.1")
        XCTAssertTrue(mark.waitForExistence(slow: 20), app.debugDescription)
        expect("value == %@", "not downloaded", mark)
        mark.tap()
        expect("value == %@", "downloaded", mark)
        shot("updates-downloaded")
    }

    /// Home's chip counts the new chapters and opens Updates; a row opens
    /// the reader.
    func testHomeChipOpensUpdatesAndARowOpensTheReader() {
        for appearance in ["light", "dark"] {
            launch(tab: "home", appearance: appearance)
            // The chapters load once Collection (or a return to the app)
            // refreshes the favorites.
            XCTAssertTrue(app.staticTexts["browseBar.title"].firstMatch.waitForExistence(slow: 15), app.debugDescription)
            openTab("Collection")
            app.openCollectionSection("updates")
            XCTAssertTrue(element("updates.count").waitForExistence(slow: 20), app.debugDescription)
            openTab("Home")
            let chip = element("home.updates")
            XCTAssertTrue(chip.waitForExistence(slow: 15), "No chip on Home:\n\(app.debugDescription)")
            shot("updates-home-chip-\(appearance)")
            chip.tap()
            app.expectCollectionSection("updates")
        }
        element("updates.1").tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 20), app.debugDescription)
    }

    /// Stats > What You Read counts the 8 new chapters by week. They came in
    /// the last hours, so on a week's first day some are last week's.
    func testStatsCountsNewChaptersByWeek() {
        launch()
        expect("label == %@", "8 new chapters in 4 series", element("updates.count"))
        app.openCollectionStats()
        let page = app.buttons["stats.more.whatYouRead"], bars = element("stats.newChapters")
        XCTAssertTrue(page.waitForExistence(slow: 15), "Stats didn't open:\n\(app.debugDescription)")
        for _ in 0..<10 where !page.isHittable { app.swipeUp() }
        page.tap()
        XCTAssertTrue(bars.waitForExistence(slow: 10), "No New Chapters in Favorites:\n\(app.debugDescription)")
        let weeks = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'stats.split.newChapters.'")).allElementsBoundByIndex
        XCTAssertEqual(weeks.compactMap { Int($0.value as? String ?? "") }.reduce(0, +), 8, app.debugDescription)
        shot("stats-new-chapters")
    }

    /// FAV-34: with a chapter a week, the ongoing favorites (2 and 4) have a
    /// likely day under the new chapters, 4's first; a row opens the series.
    func testLikelyNextListsSteadyFavorites() {
        for appearance in ["light", "dark"] {
            launch(appearance: appearance, extra: ["-demoUpcoming", "-demoLongSeries", "12"])
            XCTAssertTrue(element("updates.count").waitForExistence(slow: 20), app.debugDescription)
            let first = element("updates.upcoming.4"), second = element("updates.upcoming.2")
            for _ in 0..<6 where !(second.exists && second.isHittable) { app.swipeUp() }
            XCTAssertTrue(first.exists && second.exists, "No Likely Next:\n\(app.debugDescription)")
            XCTAssertLessThan(first.frame.minY, second.frame.minY, "The soonest should be first")
            XCTAssertFalse(element("updates.upcoming.1").exists, "A finished series is listed")
            shot("updates-likely-next-\(appearance)")
        }
        element("updates.upcoming.2").tap()
        XCTAssertTrue(app.buttons["series.more"].waitForExistence(slow: 10), "The series didn't open:\n\(app.debugDescription)")
    }

    private func openTab(_ name: String) {
        let menuTab = app.buttons["ipadMenu.tab.\(name.lowercased())"]
        (menuTab.exists ? menuTab : app.tabBars.buttons[name]).tap()
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
