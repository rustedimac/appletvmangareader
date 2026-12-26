import XCTest

/// IOS-80 and IOS-81, selecting several (John, 2026-12-14; docs/IOS.md
/// "Selecting several"): Select in a poster's or chapter's long-press menu
/// starts selecting with that item picked; taps and slides pick more; the
/// top bar has Select All and Done; the bottom bar's actions work on every
/// picked item and end the selection. Dark-mode screenshots of both pages
/// while selecting, for the iPhone and iPad checks.
final class MultiSelectUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        // A landscape test before this one can leave the simulator turned.
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: Library (IOS-80)

    /// Select from the menu, tap another, Favorite: both become favorites
    /// and the selection ends.
    func testSelectSeriesThenFavorite() {
        launchLibrary(["-uiTestingAppearance", "dark"])
        startSelecting(app.buttons["poster.1"], menuItem: "poster.menu.select")
        expectValue(app.buttons["poster.1"], "Selected")
        XCTAssertTrue(app.buttons["select.done"].exists, "No Done in the top bar")
        XCTAssertTrue(app.buttons["select.all"].exists, "No Select All in the top bar")
        XCTAssertTrue(app.buttons["select.favorite"].waitForExistence(slow: 5), "No action bar at the bottom")

        // A tap picks and unpicks; nothing opens.
        let other = app.buttons["poster.9"]
        XCTAssertTrue(other.exists, "Series 9 isn't on screen:\n\(app.debugDescription)")
        other.tap()
        expectValue(other, "Selected")
        other.tap()
        expectValue(other, "Not Selected")
        other.tap()
        expectValue(other, "Selected")
        XCTAssertFalse(app.buttons["series.title"].exists, "A tap opened the series")
        snapshot("library-selecting-dark")

        app.buttons["select.favorite"].tap()
        XCTAssertTrue(app.buttons["select.done"].waitForNonExistence(timeout: 5 * ciSlow), "The selection didn't end")
        for id in ["poster.1", "poster.9"] {
            let poster = app.buttons[id]
            let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH 'Favorite'"), object: poster)
            XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                           "\(id) isn't a favorite: \(String(describing: poster.value))")
        }
    }

    /// Select All picks every series; Add to List puts them in a list.
    func testSelectAllThenAddToList() {
        launchLibrary(["-demoLists"])
        startSelecting(app.buttons["poster.1"], menuItem: "poster.menu.select")
        app.buttons["select.all"].tap()
        expectValue(app.buttons["poster.9"], "Selected")
        XCTAssertTrue(app.buttons["select.all"].label == "Deselect All", "Select All didn't turn into Deselect All")

        app.buttons["select.addToList"].tap()
        let list = app.buttons["select.list.Try Next"]
        XCTAssertTrue(list.waitForExistence(slow: 5), "No Try Next in Add to List:\n\(app.debugDescription)")
        list.tap()
        XCTAssertTrue(app.buttons["select.done"].waitForNonExistence(timeout: 5 * ciSlow), "The selection didn't end")

        // Series 9 is in the list now: its own menu shows the check. A
        // long-press menu's submenu drops its items' identifiers and
        // values, so this goes by the names and the checkmark (as
        // OnDeckUITests does for Add to List).
        app.buttons["poster.9"].press(forDuration: 1.0)
        let menu = app.buttons.matching(NSPredicate(format: "identifier == 'listMenu' OR label == 'Add to List'")).firstMatch
        XCTAssertTrue(menu.waitForExistence(slow: 5), "No Add to List in the poster's menu")
        menu.tap()
        let entry = app.buttons["Try Next"].firstMatch
        XCTAssertTrue(entry.waitForExistence(slow: 5), "No Try Next in the poster's menu:\n\(app.debugDescription)")
        XCTAssertTrue(entry.images["checkmark"].exists, "Series 9 wasn't added to Try Next")
    }

    /// A sideways slide from one poster to another picks every poster on
    /// the way, in the grid's order; Done ends it.
    func testSlideAcrossPostersPicksThem() {
        launchLibrary()
        startSelecting(app.buttons["poster.1"], menuItem: "poster.menu.select")
        let row = firstRowPosters()
        XCTAssertGreaterThanOrEqual(row.count, 3, "Fewer than three posters on the first row: \(row)")
        // Start on a poster that isn't picked yet (a slide from a picked
        // one unpicks), and end on the row's last.
        guard let start = row.firstIndex(where: { $0 != "poster.1" }) else { return XCTFail("No poster to start on") }
        let end = row.count - 1
        XCTAssertLessThan(start, end, "No room to slide on the first row: \(row)")
        app.buttons[row[start]].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05,
                   thenDragTo: app.buttons[row[end]].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        for id in row[start...end] + ["poster.1"] {
            expectValue(app.buttons[id], "Selected")
        }
        app.buttons["select.done"].tap()
        XCTAssertTrue(app.buttons["select.done"].waitForNonExistence(timeout: 5 * ciSlow), "Done didn't end the selection")
        XCTAssertNotEqual(app.buttons["poster.1"].value as? String, "Selected", "Done left series 1 picked")
    }

    // MARK: Chapters (IOS-81)

    /// Select a chapter, tap two more, Mark as Read from More: all three
    /// read and the selection ends.
    func testSelectChaptersThenMarkRead() {
        launchSeries(["-uiTestingAppearance", "dark"])
        let first = chaptersOnScreen()
        startSelecting(first, menuItem: "chapter.menu.select")
        expectValue(first, "Selected")
        for id in ["chapter.7-2", "chapter.7-3"] {
            app.buttons[id].tap()
            expectValue(app.buttons[id], "Selected")
        }
        XCTAssertEqual(app.staticTexts["select.title"].label, "3 Selected")
        XCTAssertTrue(app.buttons["select.more"].exists, "No More in the action bar")
        snapshot("chapters-selecting-dark")

        app.buttons["select.more"].tap()
        let read = app.buttons["select.read"]
        XCTAssertTrue(read.waitForExistence(slow: 5), "No Mark as Read under More")
        read.tap()
        XCTAssertTrue(app.buttons["select.done"].waitForNonExistence(timeout: 5 * ciSlow), "The selection didn't end")
        for id in ["chapter.7-1", "chapter.7-2", "chapter.7-3"] {
            expectValue(app.buttons[id], "read")
        }
    }

    /// The bar while selecting: Select All leads, the count sits between,
    /// Done trails, none touching (John, 2026-12-20: the three were
    /// cramped together on the right). Grid of chapters, started from the
    /// menu, both ways up, Light and Dark; the first shot is taken as the
    /// menu closes, where the picked cover's ring was cut.
    func testSelectBarStandsApartOnChapterGrid() {
        for appearance in ["light", "dark"] {
            launchSeries(["-uiTestingAppearance", appearance])
            let layout = app.buttons["series.chapterLayout"]
            XCTAssertTrue(layout.waitForExistence(slow: 10), "No Chapter Layout button")
            if layout.value as? String != "Grid" { layout.tap() }
            let first = chaptersOnScreen()
            first.press(forDuration: 1.0)
            let select = app.buttons["chapter.menu.select"]
            XCTAssertTrue(select.waitForExistence(slow: 5), "No Select in the menu")
            select.tap()
            snapshot("chapter-grid-menu-closing-\(appearance)")
            XCTAssertTrue(app.buttons["select.done"].waitForExistence(slow: 5), "Select didn't start selecting")
            expectValue(first, "Selected")
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                XCUIDevice.shared.orientation = orientation
                sleep(1)
                assertBarStandsApart()
                snapshot("chapter-grid-selecting-\(appearance)-\(orientation == .portrait ? "portrait" : "landscape")")
            }
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
    }

    /// The library's "…" menu starts selecting with nothing picked.
    func testSelectFromTheLibraryMenu() {
        launchLibrary()
        app.buttons["library.more"].tap()
        let select = app.buttons["library.select"]
        XCTAssertTrue(select.waitForExistence(slow: 5), "No Select in the menu:\n\(app.debugDescription)")
        snapshot("library-menu")
        select.tap()
        XCTAssertTrue(app.buttons["select.done"].waitForExistence(slow: 5), "Select didn't start selecting")
        XCTAssertEqual(app.staticTexts["select.title"].label, "Select Items")
        app.buttons["poster.1"].tap()
        expectValue(app.buttons["poster.1"], "Selected")
        snapshot("library-menu-selecting")
    }

    /// The library's bar while selecting, both ways up.
    func testSelectBarStandsApartInLibrary() {
        launchLibrary(["-uiTestingAppearance", "dark"])
        startSelecting(app.buttons["poster.1"], menuItem: "poster.menu.select")
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(1)
            assertBarStandsApart()
            snapshot("library-selecting-dark-\(orientation == .portrait ? "portrait" : "landscape")")
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// Up or down along the checkboxes picks every row the finger passes.
    func testSlideDownTheCheckboxesPicksRows() {
        launchSeries()
        let first = chaptersOnScreen()
        startSelecting(first, menuItem: "chapter.menu.select")
        let two = app.buttons["chapter.7-2"], four = app.buttons["chapter.7-4"]
        XCTAssertTrue(four.waitForExistence(slow: 5), "No chapter 4")
        two.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: four.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        for id in ["chapter.7-1", "chapter.7-2", "chapter.7-3", "chapter.7-4"] {
            expectValue(app.buttons[id], "Selected")
        }
        XCTAssertNotEqual(app.buttons["chapter.7-5"].value as? String, "Selected", "The slide went past chapter 4")
    }

    // MARK: Helpers

    private func launchLibrary(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "library"] + extra
        app.launch()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 15), "No server list:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(slow: 10), "No posters:\n\(app.debugDescription)")
        sleep(1)
    }

    /// Demo Kavita's series 7: ten chapters, all unread.
    private func launchSeries(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
    }

    /// Scrolls chapters 1 to 4 (oldest first) on screen; returns chapter 1.
    private func chaptersOnScreen(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(app.buttons["chapter.7-4"].scrolledIntoView(in: app), "No chapter 4", file: file, line: line)
        let first = app.buttons["chapter.7-1"]
        XCTAssertTrue(first.isHittable, "Chapter 1 is off screen", file: file, line: line)
        return first
    }

    /// Touch and hold `item`, then the menu's Select.
    private func startSelecting(_ item: XCUIElement, menuItem: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        item.press(forDuration: 1.0)
        let select = app.buttons[menuItem]
        XCTAssertTrue(select.waitForExistence(slow: 5), "No Select in the menu:\n\(app.debugDescription)",
                      file: file, line: line)
        select.tap()
        XCTAssertTrue(app.buttons["select.done"].waitForExistence(slow: 5), "Select didn't start selecting",
                      file: file, line: line)
    }

    /// Select All, the count and Done on one line, left to right, with
    /// clear space between them, and no back button or ✕.
    private func assertBarStandsApart(file: StaticString = #filePath, line: UInt = #line) {
        let all = app.buttons["select.all"].frame, title = app.staticTexts["select.title"].frame,
            done = app.buttons["select.done"].frame
        XCTAssertGreaterThanOrEqual(title.minX - all.maxX, 8, "Select All runs into the count", file: file, line: line)
        XCTAssertGreaterThanOrEqual(done.minX - title.maxX, 8, "The count runs into Done", file: file, line: line)
        XCTAssertEqual(all.midY, done.midY, accuracy: 2, "Select All and Done aren't on one line", file: file, line: line)
        XCTAssertFalse(app.navigationBars.buttons["BackButton"].exists, "The back button stayed beside Select All",
                       file: file, line: line)
        XCTAssertFalse(app.buttons["deepLink.close"].exists, "A linked page's ✕ stayed beside Select All",
                       file: file, line: line)
    }

    private func expectValue(_ item: XCUIElement, _ value: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: item)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "\(item.identifier): expected \"\(value)\", got \"\(String(describing: item.value ?? ""))\"",
                       file: file, line: line)
    }

    /// The posters on series 1's row, left to right, from one snapshot.
    private func firstRowPosters() -> [String] {
        guard let root = try? app.snapshot() else { return [] }
        var posters: [(id: String, frame: CGRect)] = []
        var stack: [XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            let id = node.identifier
            if node.elementType == .button, id.hasPrefix("poster."), Int(id.dropFirst("poster.".count)) != nil {
                posters.append((id, node.frame))
            }
            stack.append(contentsOf: node.children)
        }
        guard let one = posters.first(where: { $0.id == "poster.1" }) else { return [] }
        return posters.filter { abs($0.frame.minY - one.frame.minY) < 2 }
            .sorted { $0.frame.minX < $1.frame.minX }
            .map(\.id)
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
