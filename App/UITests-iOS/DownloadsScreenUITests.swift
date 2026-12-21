import XCTest

/// IOS-41: the Downloads screen and Settings > Downloads (docs/DOWNLOADS.md
/// §1-2), with `-downloadsDemoStates`: Demo Kavita's series 5 has two
/// chapters downloaded, one at 45%, one queued and one failed; series 2
/// has three downloaded and series 3 one (the newest). The queue holds
/// still. Queue rows are `downloads.queue.<chapter id>` with their state as
/// the value; series rows `downloads.series.<series id>`.
final class DownloadsScreenUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemoStates"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// A menu item by identifier, or by the start of its title: iOS 27
    /// menus don't always carry identifiers through, and may not show
    /// items as buttons (as in OfflineDownloadsUITests).
    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, title)).firstMatch
    }

    /// Label and value together: an iOS 27 menu item may put a submenu's
    /// current choice in either.
    private func shown(_ element: XCUIElement) -> String {
        "\(element.label) \(element.value as? String ?? "")"
    }

    private func tab(_ title: String) {
        // iPhone tab bar, iPad top tab bar, or iPad sidebar row.
        let label = NSPredicate(format: "label == %@", title)
        let inBar = app.tabBars.buttons[title]
        let button = app.buttons.matching(label).firstMatch
        let cell = app.cells.matching(label).firstMatch
        _ = inBar.waitForExistence(slow: 5) || button.exists || cell.waitForExistence(slow: 2)
        if inBar.exists { inBar.tap() } else if button.exists { button.tap() } else { cell.tap() }
    }

    private func openDownloads() {
        tab("Collection")
        let pill = element("collection.section.downloads")
        XCTAssertTrue(pill.waitForExistence(slow: 10), "No Downloads section in Collection")
        // The last pill: on an iPhone the row scrolls to show it.
        if pill.frame.maxX > app.windows.firstMatch.frame.maxX { element("collection.sections").swipeLeft() }
        pill.tap()
        XCTAssertTrue(element("downloads.storage").waitForExistence(slow: 10), "The Downloads section didn't open")
    }

    private func expectGone(_ element: XCUIElement, timeout: TimeInterval = 5,
                            file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed, "\(element) is still there",
                       file: file, line: line)
    }

    private func expectValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 5,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "Expected \"\(value)\", got \"\(element.exists ? String(describing: element.value ?? "") : "<missing>")\"",
                       file: file, line: line)
    }

    /// Stats is an icon button on the Collection bar row, trailing, as
    /// tall as the bar's other controls (where Downloads was, John
    /// 2026-12-20); it opens the Stats page.
    func testStatsSitsInTheCollectionBar() {
        tab("Collection")
        let downloads = app.buttons["collection.stats"]
        XCTAssertTrue(downloads.waitForExistence(slow: 10))
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(downloads.frame.midX, window.midX, "Not on the trailing side of the bar")
        // A system bar button: 44 pt on iOS 18, a 36 pt glass button on
        // iOS 27 (its touch area reaches past it). As tall as the bar's
        // other buttons, whatever the system makes them.
        XCTAssertGreaterThanOrEqual(downloads.frame.height, 36 - 1, "Smaller than a bar button")
        let sections = element("collection.sections")
        XCTAssertTrue(sections.waitForExistence(slow: 5))
        // iPad: the section segments sit in the bar too; they aren't icons.
        let sectionsFrame: CGRect = sections.frame
        let siblings = app.navigationBars.firstMatch.buttons.allElementsBoundByIndex
            .filter { $0.identifier != "collection.stats" && $0.frame.height > 30 }
            .filter { !sectionsFrame.intersects($0.frame) }
        for sibling in siblings {
            XCTAssertEqual(downloads.frame.height, sibling.frame.height, accuracy: 1,
                           "Downloads is \(downloads.frame.height) pt, \(sibling.identifier) is \(sibling.frame.height) pt")
        }
        if UIDevice.current.userInterfaceIdiom != .pad {
            XCTAssertLessThan(downloads.frame.maxY, sectionsFrame.minY, "Not in the bar above the section tabs")
        }
        downloads.tap()
        XCTAssertTrue(element("stats.page.stats").waitForExistence(slow: 10), "Stats didn't open:\n\(app.debugDescription)")
    }

    /// Storage bar, the queue in order with each state, and the series,
    /// newest first, with "N chapters · size".
    func testListsQueueAndSeries() {
        openDownloads()
        expectValue(element("downloads.queue.5-3"), "downloading 45 percent")
        expectValue(element("downloads.queue.5-4"), "queued")
        expectValue(element("downloads.queue.5-5"), "failed")
        XCTAssertLessThan(element("downloads.queue.5-3").frame.minY, element("downloads.queue.5-5").frame.minY)

        let three = element("downloads.series.3"), two = element("downloads.series.2"), one = element("downloads.series.5")
        // A small sheet (iPad) builds rows below the fold only when scrolled to.
        let list = element("downloads.list")
        for _ in 0..<4 where !(one.exists && one.isHittable) { list.swipeUp() }
        XCTAssertTrue(three.waitForExistence(slow: 5))
        XCTAssertLessThan(three.frame.minY, two.frame.minY, "Newest first")
        XCTAssertLessThan(two.frame.minY, one.frame.minY)
        XCTAssertTrue(two.label.contains("3 chapters"), two.label)
        XCTAssertTrue(one.label.contains("2 chapters"), one.label)

        // A series opens its page.
        three.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 10), "The series page didn't open")
    }

    /// Pause All pauses the queue; Resume All starts it again; the ring
    /// retries a failed chapter.
    func testPauseResumeAndRetry() {
        openDownloads()
        app.buttons["downloads.pauseAll"].tap()
        expectValue(element("downloads.queue.5-3"), "paused")
        expectValue(element("downloads.queue.5-4"), "paused")
        XCTAssertTrue(app.buttons["downloads.resumeAll"].waitForExistence(slow: 5))
        app.buttons["downloads.resumeAll"].tap()
        expectValue(element("downloads.queue.5-3"), "queued")
        // The failed one wasn't paused; its ring retries it.
        expectValue(element("downloads.queue.5-5"), "failed")
        app.buttons["downloads.queue.toggle.5-5"].tap()
        expectValue(element("downloads.queue.5-5"), "queued")
    }

    /// Swipe deletes a series; Cancel removes queue rows; Edit deletes
    /// the rest; then the empty state shows its hint.
    func testSwipeDeleteEditDeleteAndEmptyState() {
        openDownloads()
        let three = element("downloads.series.3")
        XCTAssertTrue(three.waitForExistence(slow: 5))
        three.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        expectGone(three)

        for id in ["5-3", "5-4", "5-5"] {
            let row = element("downloads.queue.\(id)")
            row.swipeLeft()
            app.buttons["Cancel"].firstMatch.tap()
            expectGone(row)
        }

        app.buttons["downloads.edit"].tap()
        element("downloads.series.2").tap()
        element("downloads.series.5").tap()
        app.buttons["downloads.deleteSelected"].tap()
        // It asks first, with Cancel (audit 2026-12-04).
        let confirm = app.alerts.firstMatch
        XCTAssertTrue(confirm.waitForExistence(slow: 5), "Delete didn't ask first")
        XCTAssertTrue(confirm.buttons["Cancel"].exists, "No Cancel in the confirmation")
        confirm.buttons.matching(NSPredicate(format: "label == %@", "Delete")).firstMatch.tap()
        XCTAssertTrue(element("downloads.empty").waitForExistence(slow: 5), "No empty state")
        XCTAssertFalse(app.buttons["downloads.edit"].exists)
    }

    /// Settings > Downloads: a row with the reading settings opens the
    /// Downloads page; Remove After Reading's default shows on a series'
    /// Download menu; Delete All Downloads empties the screen.
    func testSettingsDownloadsGroup() {
        tab("Settings")
        let row = app.buttons["settings.downloads"]
        XCTAssertTrue(row.waitForExistence(slow: 5), "No Downloads row in Settings")
        XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].exists,
                      "Downloads isn't with the reading settings")
        XCTAssertFalse(app.switches["settings.downloads.cellular"].exists,
                       "Download settings are still inline on the Settings root")
        row.tap()
        let cellular = app.switches["settings.downloads.cellular"]
        XCTAssertTrue(cellular.waitForExistence(slow: 5), "No Downloads page")
        XCTAssertEqual(cellular.value as? String, "0")

        let remove = app.buttons["settings.downloads.removeAfterReading"]
        XCTAssertTrue(remove.exists)
        remove.tap()
        app.buttons["1 Day After"].firstMatch.tap()
        XCTAssertTrue(remove.label.contains("1 Day After") || (remove.value as? String ?? "").contains("1 Day After"),
                      "Remove After Reading didn't change: \(remove.label)")

        let deleteAll = app.buttons["settings.downloads.deleteAll"]
        // It sits above Remove After Reading, with the Look-Ahead Cache
        // section between them (#488). isHittable is true even while the
        // button sits under the translucent navigation bar, and a tap
        // there lands on the bar (scrolling the list to the top), so
        // drag the list in short, held steps until the whole button is
        // between the bars. A held drag doesn't coast, so the button is
        // still when it's tapped.
        let window = app.windows.firstMatch
        let nav = app.navigationBars.firstMatch
        let tabs = app.tabBars.firstMatch
        func clearArea() -> (top: CGFloat, bottom: CGFloat) {
            let top = nav.exists ? nav.frame.maxY : window.frame.minY
            let bottom = tabs.exists && tabs.frame.minY > top ? tabs.frame.minY : window.frame.maxY
            return (top, bottom)
        }
        for _ in 0..<8 {
            let area = clearArea()
            let frame = deleteAll.frame
            let above = frame.minY < area.top
            let below = frame.maxY > area.bottom
            guard deleteAll.exists, above || below else { break }
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = start.withOffset(CGVector(dx: 0, dy: above ? 160 : -160))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        let area = clearArea()
        XCTAssertTrue(deleteAll.isHittable && deleteAll.frame.minY >= area.top && deleteAll.frame.maxY <= area.bottom,
                      "Delete All Downloads isn't clear of the bars: \(deleteAll.frame), clear area \(area)")
        deleteAll.tap()
        let confirmAll = app.alerts.firstMatch
        XCTAssertTrue(confirmAll.waitForExistence(slow: 5), "Delete All Downloads didn't ask first")
        confirmAll.buttons.matching(NSPredicate(format: "label == %@", "Delete All Downloads")).firstMatch.tap()
        let storage = app.descendants(matching: .any)["settings.downloads.storage"]
        let emptied = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '0 KB used'"), object: storage)
        XCTAssertEqual(XCTWaiter().wait(for: [emptied], timeout: 5 * ciSlow), .completed, storage.label)

        // A series follows the new default.
        tab("Home")
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15))
        poster.tap()
        app.openDownloadSettings()
        let rule = menuItem("series.download.removeAfterReading", "Remove After Reading")
        XCTAssertTrue(rule.waitForExistence(slow: 5), "No Remove After Reading:\n\(app.debugDescription)")
        XCTAssertTrue(shown(rule).contains("Default (1 Day After)"), shown(rule))
    }
}
