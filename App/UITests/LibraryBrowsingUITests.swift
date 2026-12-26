import XCTest

/// Big-library browsing against the offline demo servers: sort options,
/// the A–Z jump bar, right-to-left grids, poster size, a library's reading
/// direction, and the customizable Home (hide/reorder rows, remove from
/// Continue Reading, Up to Date). Demo titles cycle through eight words, so
/// in title order the grid holds every "Ember" series, then "Harbor", and
/// so on (see `SampleLibraryServer`).
final class LibraryBrowsingUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"] + extra
        app.launch()
    }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "\(element) never matched \(format). Focus: \(focusedDescription())", file: file, line: line)
    }

    /// Moves focus toward `element` by comparing frames, like a person
    /// would with the remote.
    @discardableResult
    private func moveFocus(to element: XCUIElement, maxPresses: Int = 40,
                           file: StaticString = #filePath, line: UInt = #line) -> Bool {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) doesn't exist", file: file, line: line)
        var last: (id: String, frame: CGRect)?
        var stuck = 0
        for _ in 0..<maxPresses {
            Thread.sleep(forTimeInterval: 0.3)
            if isFocused(element) { return true }
            let current = focused
            guard current.exists else { continue }
            let a = current.frame, b = element.frame
            // A row below the visible part of a List can report a stale
            // frame level with the focused row, so sideways presses go
            // nowhere. When focus hasn't moved, scroll down instead. Same
            // poster, not just the same frame: an Apple TV grid centres
            // each row Up or Down reaches, so a new poster can sit where
            // the last one was (`GridFocusFollow`).
            stuck = last?.id == current.identifier && last?.frame == a ? stuck + 1 : 0
            last = (current.identifier, a)
            // A List row that isn't on screen yet reports an empty frame;
            // keep scrolling down to it.
            if b.width == 0 || b.height == 0 { remote.press(.down) }
            else if stuck >= 2 { remote.press(.down) }
            else if b.midY > a.maxY { remote.press(.down) }
            else if b.midY < a.minY { remote.press(.up) }
            else if b.midX > a.midX { remote.press(.right) }
            else { remote.press(.left) }
        }
        let ok = isFocused(element)
        XCTAssertTrue(ok, "Couldn't focus \(element). Focus: \(focusedDescription())", file: file, line: line)
        return ok
    }

    private func selectTab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        let anyTab = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<8 where !anyTab.exists {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(anyTab.exists, "tab bar never took focus")
        moveFocus(to: tab, maxPresses: 8)
    }

    /// Library tab → Demo Kavita → its grid.
    private func openKavitaLibrary() {
        selectTab("Library")
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        moveFocus(to: server)
        remote.press(.select)
        XCTAssertTrue(app.buttons["category.all"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 10))
    }

    /// Opens the Sort & View drawer for the selected category.
    private func openOptions() {
        let options = app.buttons["library.options"]
        moveFocus(to: options)
        remote.press(.select)
        XCTAssertTrue(app.element("libraryOptions").waitForExistence(timeout: 10), "Sort & View didn't open")
    }

    /// Opens a tab of the Sort & View drawer.
    private func openOptionsTab(_ tab: String) {
        let button = app.buttons["libraryOptions.tab.\(tab)"]
        moveFocus(to: button)
        remote.press(.select)
        wait(button, "selected == true")
    }

    /// Menu closes the drawer; the library is back.
    private func closeOptions() {
        remote.press(.menu)
        wait(app.element("libraryOptions"), "exists == false")
        XCTAssertTrue(app.buttons["category.all"].waitForExistence(timeout: 10))
    }

    /// The drawer tab a row is on.
    private func optionsTab(for row: String) -> String {
        if row.hasPrefix("libraryFilter.") || row.hasPrefix("genreFilter") || row == "libraryOptions.filter" { return "filter" }
        if row == "libraryOptions.sort" || row == "libraryOptions.gridOrder" { return "sort" }
        return "display"
    }

    /// Opens "Sort & View" for the selected category, opens the row's
    /// choices and picks `id` (`<row>.<choice>`), then closes the drawer.
    /// Filters are any-of-many: their list stays open until Menu.
    private func pickOption(_ id: String) {
        openOptions()
        let row = String(id[..<id.lastIndex(of: ".")!])
        openOptionsTab(optionsTab(for: row))
        if id == "libraryOptions.filter.default" {
            let button = app.buttons[id]
            moveFocus(to: button)
            remote.press(.select)
            wait(button, "enabled == false")
            closeOptions()
            return
        }
        let rowButton = app.buttons[row]
        moveFocus(to: rowButton)
        remote.press(.select)
        let choice = app.buttons[id]
        XCTAssertTrue(choice.waitForExistence(timeout: 10), "\(id) isn't among the choices")
        moveFocus(to: choice)
        remote.press(.select)
        if row == "libraryFilter.status" {
            wait(choice, "value == 'selected'")
            remote.press(.menu) // closes the list, the drawer stays
        }
        wait(choice, "exists == false")
        wait(rowButton, "hasFocus == true")
        closeOptions()
    }

    /// Sort & View > Sort > Order: switches the picked field's order.
    private func flipSortOrder() {
        openOptions()
        openOptionsTab("sort")
        let order = app.buttons["libraryOptions.sort.direction"]
        moveFocus(to: order)
        let before = order.value as? String ?? ""
        remote.press(.select)
        wait(order, "value != '\(before)'")
        closeOptions()
    }

    /// From the grid, presses right until a letter of the jump bar has
    /// focus, then moves to `letter` and clicks it.
    private func jump(to letter: String) {
        let anyLetter = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library.jump.' AND hasFocus == true")).firstMatch
        for _ in 0..<10 where !anyLetter.exists {
            remote.press(.right)
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(anyLetter.exists, "jump bar never took focus. Focus: \(focusedDescription())")
        let target = app.buttons["library.jump.\(letter)"]
        for _ in 0..<30 where !target.hasFocus {
            remote.press(target.frame.midY > focused.frame.midY ? .down : .up)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "couldn't focus letter \(letter)")
        remote.press(.select)
    }

    private func focusGrid() {
        moveFocus(to: app.buttons["poster.1"])
    }

    /// Presses down until `element` exists (rows further down a lazy
    /// stack only exist once scrolled near).
    private func scrollDown(until element: XCUIElement, maxPresses: Int = 15) {
        for _ in 0..<maxPresses where !element.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(element.exists, "\(element) never appeared. Focus: \(focusedDescription())")
    }

    private var focusedPoster: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
    }

    /// Presses `direction` until focus stops moving (the end of a row).
    private func pressUntilFocusStops(_ direction: XCUIRemote.Button, maxPresses: Int = 60) {
        var last = ""
        for _ in 0..<maxPresses {
            remote.press(direction)
            Thread.sleep(forTimeInterval: 0.4)
            let current = focused
            let now = "\(current.identifier)|\(current.frame)"
            if now == last { return }
            last = now
        }
    }

    /// Settings → Customize Home.
    private func openCustomizeHome() {
        selectTab("Settings")
        // Still open from last time: the Settings tab keeps its place.
        if app.buttons["homeLayout.toggle.continueReading"].waitForExistence(timeout: 2) { return }
        let link = app.buttons["settings.customizeHome"]
        moveFocus(to: link)
        remote.press(.select)
        XCTAssertTrue(app.buttons["homeLayout.toggle.continueReading"].waitForExistence(timeout: 10))
    }

    // MARK: Library

    func testJumpBarLoadsLaterPagesAndFocusesTheLetter() {
        launch()
        openKavitaLibrary()
        focusGrid()
        // "Willow" starts at item 68, on the second page of 48.
        jump(to: "W")
        let willow = app.buttons["poster.7"]
        let posters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        XCTAssertTrue(willow.waitForExistence(timeout: 15),
                      "Willow Chronicles 7 never loaded. Posters: \(posters.allElementsBoundByIndex.map(\.identifier)). Focus: \(focusedDescription())")
        wait(willow, "hasFocus == true", timeout: 15)

        // Back to the top with "#" (no titles start with a digit, so the first).
        jump(to: "#")
        wait(app.buttons["poster.1"], "hasFocus == true", timeout: 15)
    }

    func testSortByTitleDescendingAndRecentlyAdded() {
        launch()
        openKavitaLibrary()
        flipSortOrder()
        // Z–A: "Zephyr Chronicles 88" comes first.
        let first = app.buttons["poster.88"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["library.jump.A"].exists, "title sorts keep the jump bar")
        moveFocus(to: first)
        jump(to: "M")
        wait(app.buttons["poster.84"], "hasFocus == true", timeout: 15)

        pickOption("libraryOptions.sort.recentlyAdded")
        XCTAssertTrue(app.buttons["poster.90"].waitForExistence(timeout: 10), "newest first")
        flipSortOrder()
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 10), "oldest first")
        XCTAssertFalse(app.buttons["library.jump.A"].exists, "no A–Z bar unless sorted by title")
    }

    /// John, 2026-11-29: the options are icons on the server name's row,
    /// above the libraries (never in their row), the libraries start at the
    /// leading margin, the grid has equal margins on both sides, and the
    /// A–Z bar sits in the trailing margin instead of pushing the grid left.
    func testLibraryRowsAndCenteredGrid() {
        launch()
        openKavitaLibrary()
        let options = app.buttons["library.options"]
        let category = app.buttons["category.all"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(options.frame.maxY, category.frame.minY, "options share the libraries' row")
        // The options are icons at the trailing end of the server's row.
        let heading = app.staticTexts["Demo Kavita"]
        XCTAssertTrue(heading.exists)
        XCTAssertLessThan(abs(options.frame.midY - heading.frame.maxY), options.frame.height,
                          "options aren't on the server name's row")
        let choose = app.buttons["library.chooseCategories"]
        XCTAssertTrue(choose.exists)
        XCTAssertLessThan(options.frame.width, 200, "options should be icon-only")
        // Focusing one names it beside the icons.
        moveFocus(to: options)
        wait(app.staticTexts["library.optionName"], "label == 'Sort & View'")
        // The libraries start at the leading margin, under the server name.
        XCTAssertEqual(category.frame.minX, heading.frame.minX, accuracy: 4, "library row isn't left-aligned")

        let first = app.buttons["poster.1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        let posters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
        let top = posters.map(\.frame).filter { $0.height > 0 }.map(\.minY).min() ?? 0
        let row = posters.map(\.frame).filter { abs($0.minY - top) < 2 }
        let left = row.map(\.minX).min() ?? 0, right = row.map(\.maxX).max() ?? 0
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(row.count, 6, "a full first row")
        XCTAssertEqual(left - screen.minX, screen.maxX - right, accuracy: 6,
                       "grid margins: \(left - screen.minX) left, \(screen.maxX - right) right")

        let letter = app.buttons["library.jump.M"]
        XCTAssertTrue(letter.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(letter.frame.minX, right, "the A–Z bar overlaps the grid")
        XCTAssertLessThan(letter.frame.maxX, screen.maxX, "the A–Z bar runs off the screen")
        // Centred in the margin, so neither a focused letter nor a focused
        // edge poster runs into the other, and clear of the option icons.
        XCTAssertEqual(letter.frame.midX, (right + screen.maxX) / 2, accuracy: 4,
                       "the A–Z letters aren't centred in the margin: \(letter.frame)")
        XCTAssertGreaterThan(letter.frame.minX, app.buttons["library.chooseCategories"].frame.maxX + 8,
                             "the A–Z bar runs under the option icons")
    }

    /// Sort & View is a drawer on the right: the grid stays in view beside
    /// it and changes as options are picked (John, 2026-11-29). The
    /// filters have their own tab, say once where they come from, and
    /// show a circle per status (any-of-many).
    func testSortAndViewDrawerUpdatesTheGridLive() {
        launch()
        openKavitaLibrary()
        openOptions()
        let drawer = app.element("libraryOptions")
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.exists)
        // The grid's left side stays in view. Which end the first series
        // sits at follows Shelf Direction, so look at the leftmost poster,
        // not poster 1.
        let posters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .map(\.frame).filter { $0.width > 0 }
        let leftmost = posters.min { $0.minX < $1.minX } ?? .zero
        XCTAssertGreaterThan(leftmost.width, 0, "no posters beside the drawer")
        XCTAssertLessThan(leftmost.maxX, drawer.frame.minX, "the grid stays visible beside the drawer: \(leftmost), drawer \(drawer.frame)")

        // Nothing sits over the drawer: the tab bar hides while it's open.
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "the tab bar covers the drawer")

        // Filter tab first, with where the filters come from on its own line.
        XCTAssertTrue(app.buttons["libraryOptions.tab.filter"].isSelected)
        let scope = app.element("libraryOptions.filter.scope")
        XCTAssertTrue(scope.waitForExistence(timeout: 5))
        XCTAssertTrue(scope.label.hasPrefix("Filters: Library Defaults"), scope.label)
        XCTAssertFalse(app.buttons["libraryOptions.filter.default"].isEnabled)

        // Sort while the drawer is open: the grid behind reorders.
        openOptionsTab("sort")
        let sortRow = app.buttons["libraryOptions.sort"]
        moveFocus(to: sortRow)
        remote.press(.select)
        let title = app.buttons["libraryOptions.sort.titleAscending"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["libraryOptions.sort.titleDescending"].exists, "one entry per field")
        moveFocus(to: title)
        remote.press(.select)
        wait(title, "exists == false")
        XCTAssertTrue(drawer.exists, "picking a sort keeps the drawer open")
        wait(sortRow, "value == 'Title'")
        // Order, right under Sort By, switches the direction in place.
        let order = app.buttons["libraryOptions.sort.direction"]
        moveFocus(to: order)
        remote.press(.select)
        wait(order, "value == 'Z to A'")
        XCTAssertTrue(app.buttons["poster.88"].waitForExistence(timeout: 10), "the grid re-sorted behind the drawer")
        XCTAssertTrue(app.buttons["libraryOptions.reset"].isEnabled)

        // A status filter is a circle that fills; the list stays open.
        openOptionsTab("filter")
        let statusRow = app.buttons["libraryFilter.status"]
        moveFocus(to: statusRow)
        remote.press(.select)
        let hiatus = app.buttons["libraryFilter.status.hiatus"]
        XCTAssertTrue(hiatus.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["libraryFilter.status.any"].value as? String, "selected")
        moveFocus(to: hiatus)
        remote.press(.select)
        wait(hiatus, "value == 'selected'")
        XCTAssertNotEqual(app.buttons["libraryFilter.status.any"].value as? String, "selected")
        remote.press(.menu) // the list closes, the drawer stays
        wait(hiatus, "exists == false")
        XCTAssertTrue(drawer.exists)
        wait(scope, "label == \"Filters: this library's own\"")
        closeOptions()
        wait(app.buttons["library.options"], "value == '1 filter'")
    }

    /// Status and read-progress filters narrow the grid, the Sort & View
    /// button shows how many are on, an empty result offers Show
    /// Everything, and Library Defaults applies to libraries without their
    /// own filters. Demo statuses: every fifth series is on hiatus (unless
    /// a multiple of 7), see `SampleLibraryServer.status(for:)`.
    func testStatusFilterAndLibraryDefaults() {
        launch()
        openKavitaLibrary()
        pickOption("libraryFilter.status.hiatus")
        let options = app.buttons["library.options"]
        wait(options, "value == '1 filter'")
        XCTAssertTrue(app.buttons["poster.5"].waitForExistence(timeout: 10), "on hiatus")
        XCTAssertFalse(app.buttons["poster.1"].exists, "completed series are filtered out")
        XCTAssertFalse(app.buttons["poster.2"].exists, "ongoing series are filtered out")

        // Hiatus series 5 is unread, so "Finished" leaves nothing.
        pickOption("libraryFilter.read.read")
        wait(options, "value == '2 filters'")
        let clear = app.buttons["library.clearFilters"]
        XCTAssertTrue(clear.waitForExistence(timeout: 10))
        moveFocus(to: clear)
        remote.press(.select)
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 10), "Show Everything clears this library's filters")
        wait(options, "value == ''")

        // Back to the default, then set the default to Ongoing in Library Defaults.
        pickOption("libraryOptions.filter.default")
        openOptions()
        let defaultsLink = app.buttons["libraryOptions.defaults"]
        XCTAssertTrue(defaultsLink.waitForExistence(timeout: 10))
        moveFocus(to: defaultsLink)
        remote.press(.select)
        let ongoing = app.buttons["libraryFilter.status.ongoing"]
        XCTAssertTrue(ongoing.waitForExistence(timeout: 10))
        moveFocus(to: ongoing)
        remote.press(.select)
        wait(ongoing, "value == 'selected'")
        remote.press(.menu)
        XCTAssertTrue(app.buttons["libraryOptions.defaults"].waitForExistence(timeout: 10), "back in the drawer")
        closeOptions()
        XCTAssertTrue(app.buttons["poster.2"].waitForExistence(timeout: 10), "the default filter shows ongoing series")
        XCTAssertFalse(app.buttons["poster.1"].exists)
        wait(options, "value == '1 filter'")
    }

    func testRightToLeftGridAndLargePosters() {
        launch()
        openKavitaLibrary()
        let first = app.buttons["poster.1"], second = app.buttons["poster.9"]
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        // Left to Right by default, though the profile reads right to left
        // (John, 2026-12-13).
        XCTAssertLessThan(first.frame.minX, second.frame.minX, "first series at the top left by default")
        let standardWidth = first.frame.width

        pickOption("libraryOptions.gridOrder.rightToLeft")
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(first.frame.minX, second.frame.minX, "first series at the top right")

        // Match Reading follows the profile, which reads right to left.
        pickOption("libraryOptions.gridOrder.automatic")
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(first.frame.minX, second.frame.minX, "Match Reading reads right to left here")

        pickOption("libraryOptions.gridOrder.leftToRight")
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCTAssertLessThan(first.frame.minX, second.frame.minX, "first series at the top left")

        // Grid is the smallest poster size now (Small became List).
        pickOption("libraryOptions.density.large")
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(first.frame.width, standardWidth * 1.1, "large posters")
    }

    /// A short last row starts in the first column, not the last
    /// (John, 2026-12-13). Eleven series never fill a whole number of rows.
    func testShortLastRowStartsOnTheLeft() {
        launch(["-demoSeriesCount", "11"])
        openKavitaLibrary()
        XCTAssertTrue(app.buttons["poster.11"].waitForExistence(timeout: 10))
        let frames = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .map(\.frame).filter { $0.height > 0 }
        let rows = Dictionary(grouping: frames) { Int($0.minY.rounded()) }.sorted { $0.key < $1.key }.map(\.value)
        XCTAssertGreaterThan(rows.count, 1, "eleven posters in one row: \(frames)")
        guard let top = rows.first, let last = rows.last else { return }
        XCTAssertLessThan(last.count, top.count, "the last row isn't short: \(frames)")
        XCTAssertEqual(last.map(\.minX).min()!, top.map(\.minX).min()!, accuracy: 2,
                       "the short last row doesn't start in the first column")
    }

    // MARK: Shuffle button and List layout

    /// The ids of the posters or list rows on screen, in reading order.
    private func visibleSeriesIDs() -> [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .map { (id: $0.identifier, frame: $0.frame) }
            .filter { $0.frame.height > 0 }
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            .map(\.id)
    }

    /// Random is its own icon button on the server's row, before Sort &
    /// View (John, 2026-11-29): a click shuffles the library, another
    /// reshuffles, and focus stays on the button.
    func testShuffleButtonReordersTheLibrary() {
        launch()
        openKavitaLibrary()
        let random = app.buttons["library.random"]
        let options = app.buttons["library.options"]
        XCTAssertTrue(random.waitForExistence(timeout: 10), "no shuffle button")
        // One of the icons: same box, same line, one icon gap before Sort & View.
        XCTAssertEqual(random.frame.midY, options.frame.midY, accuracy: 1, "shuffle isn't on the icons' line")
        XCTAssertEqual(random.frame.width, options.frame.width, accuracy: 1, "shuffle isn't the icons' width")
        XCTAssertEqual(random.frame.height, options.frame.height, accuracy: 1, "shuffle isn't the icons' height")
        XCTAssertEqual(options.frame.minX - random.frame.maxX, 40, accuracy: 2, "gap between shuffle and Sort & View")
        let choose = app.buttons["library.chooseCategories"]
        XCTAssertLessThan(random.frame.maxX, choose.frame.minX, "shuffle comes first")
        XCTAssertLessThanOrEqual(random.frame.maxY, app.buttons["category.all"].frame.minY,
                                 "shuffle shares the libraries' row")

        XCTAssertTrue(app.buttons["library.jump.M"].waitForExistence(timeout: 10), "no A–Z bar in title order")
        let titleOrder = visibleSeriesIDs()
        XCTAssertFalse(titleOrder.isEmpty)

        moveFocus(to: random)
        wait(app.staticTexts["library.optionName"], "label == 'Random Order'")
        remote.press(.select)
        wait(random, "value == 'on'")
        wait(app.staticTexts["library.optionName"], "label == 'Shuffle Again'")
        wait(app.buttons["library.jump.M"], "exists == false")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(timeout: 10), "the shuffled grid never loaded")
        Thread.sleep(forTimeInterval: 1)
        let shuffled = visibleSeriesIDs()
        XCTAssertFalse(shuffled.isEmpty)
        XCTAssertNotEqual(shuffled, titleOrder, "the shuffle button didn't change the order")
        XCTAssertTrue(isFocused(random), "focus left the shuffle button. Focus: \(focusedDescription())")

        remote.press(.select)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(timeout: 10))
        XCTAssertNotEqual(visibleSeriesIDs(), shuffled, "a second click didn't reshuffle")
        XCTAssertTrue(isFocused(random), "focus left the shuffle button. Focus: \(focusedDescription())")
    }

    /// Layout → List: two columns of rows from margin to margin, on the
    /// lines of the server name (leading) and the option icons (trailing),
    /// every row the same size, the A–Z bar still in the margin.
    func testListLayoutRowsAndMargins() {
        launch()
        openKavitaLibrary()
        pickOption("libraryOptions.density.list")
        XCTAssertTrue(app.element("series.list").waitForExistence(timeout: 10), "the library didn't switch to the list")
        let first = app.buttons["poster.1"], second = app.buttons["poster.9"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)

        let screen = app.windows.firstMatch.frame
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .map(\.frame).filter { $0.height > 0 && $0.maxY <= screen.maxY }
        XCTAssertGreaterThanOrEqual(rows.count, 6, "rows on screen: \(rows)")
        let lefts = Set(rows.map { Int($0.minX.rounded()) }).sorted()
        XCTAssertEqual(lefts.count, 2, "two columns, got starts at \(lefts)")
        let leftColumn = rows.filter { Int($0.minX.rounded()) == lefts[0] }.sorted { $0.minY < $1.minY }
        let rightColumn = rows.filter { Int($0.minX.rounded()) == lefts[1] }.sorted { $0.minY < $1.minY }
        let left = leftColumn[0].minX, right = rightColumn[0].maxX

        // Margin lines: the server name's leading edge, the icons' trailing
        // edge, and the same distance from both screen edges.
        let heading = app.staticTexts["Demo Kavita"]
        XCTAssertEqual(left, heading.frame.minX, accuracy: 2, "list isn't on the server name's leading line")
        XCTAssertEqual(right, app.buttons["library.chooseCategories"].frame.maxX, accuracy: 2,
                       "list doesn't end on the option icons' trailing line")
        XCTAssertEqual(left - screen.minX, screen.maxX - right, accuracy: 2,
                       "list margins: \(left - screen.minX) left, \(screen.maxX - right) right")

        // Equal columns one focus gap apart; every row the same size.
        XCTAssertEqual(rightColumn[0].minX - leftColumn[0].maxX, 40, accuracy: 2, "gap between the columns")
        for row in rows {
            XCTAssertEqual(row.width, rows[0].width, accuracy: 1, "row widths differ: \(rows)")
            XCTAssertEqual(row.height, rows[0].height, accuracy: 1, "row heights differ: \(rows)")
        }
        XCTAssertGreaterThanOrEqual(rows[0].height, 66, "rows are below the minimum target height")
        for column in [leftColumn, rightColumn] {
            for (upper, lower) in zip(column, column.dropFirst()) {
                XCTAssertEqual(lower.minY - upper.maxY, 24, accuracy: 2, "space between rows: \(column)")
            }
        }
        XCTAssertEqual(leftColumn[0].minY, rightColumn[0].minY, accuracy: 1, "columns start at different heights")

        // Read across, then down, from the left column by default
        // (John, 2026-12-13).
        XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 1)
        XCTAssertLessThan(first.frame.minX, second.frame.minX, "first series in the left column by default")

        // The A–Z bar keeps its place in the margin.
        let letter = app.buttons["library.jump.M"]
        XCTAssertTrue(letter.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(letter.frame.minX, right, "the A–Z bar overlaps the list")
        XCTAssertLessThan(letter.frame.maxX, screen.maxX, "the A–Z bar runs off the screen")

        // A row takes focus and opens its series.
        moveFocus(to: first)
        remote.press(.select)
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10), "a list row didn't open its series")
        remote.press(.menu)
        XCTAssertTrue(first.waitForExistence(timeout: 10))

        // Right-to-left grid order starts the list in the right column.
        pickOption("libraryOptions.gridOrder.rightToLeft")
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(first.frame.minX, second.frame.minX, "first series in the right column")
        XCTAssertEqual(second.frame.minX, left, accuracy: 2, "left column moved")
    }

    // MARK: Under the posters

    /// Only the title under a poster (John, 2026-11-30): no count, pages
    /// or progress bar line, and no "Under Each Poster" choice. The unread
    /// count stays in the corner, progress on the cover.
    func testPostersShowOnlyTheTitle() {
        launch(["-demoProgress"])
        openKavitaLibrary()
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["poster.title.1"].exists, "no title under the poster")
        Thread.sleep(forTimeInterval: 1) // counts fill in
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.caption.'")).count, 0,
                       "a count line under the posters")
        XCTAssertEqual(app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.titleProgress.'")).count, 0,
                       "a progress bar under the title")
        openOptions()
        openOptionsTab("display")
        XCTAssertTrue(app.buttons["libraryOptions.showsPercent"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["libraryOptions.caption"].exists, "Under Each Poster is still offered")
        closeOptions()
    }

    // MARK: Progress percentage

    private var coverPercent: XCUIElement { app.staticTexts["poster.coverPercent.1"] }

    /// Flips "Show Percentage Read" in Sort & View.
    private func toggleShowsPercent() {
        openOptions()
        openOptionsTab("display")
        let toggle = app.buttons["libraryOptions.showsPercent"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        moveFocus(to: toggle)
        let before = "\(toggle.value ?? "")"
        remote.press(.select)
        wait(toggle, "value != '\(before)'")
        closeOptions()
    }

    /// Show Percentage Read (off by default) puts the number in the cover's
    /// bottom right corner, above the bar on the cover, inside the poster.
    func testPercentageBadgeOnTheCover() {
        launch(["-demoProgress"])
        openKavitaLibrary()
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertFalse(coverPercent.exists, "the percentage shows before it's turned on")
        toggleShowsPercent()
        XCTAssertTrue(coverPercent.waitForExistence(timeout: 10), "no percentage on a started series' cover")
        XCTAssertEqual(coverPercent.label, "50%")
        let poster: CGRect = app.buttons["poster.1"].frame
        let badge: CGRect = coverPercent.frame
        XCTAssertTrue(poster.contains(badge), "the badge isn't on the cover: \(badge) \(poster)")
        XCTAssertGreaterThan(badge.midX, poster.midX, "the badge isn't on the trailing side")
        XCTAssertGreaterThan(badge.midY, poster.midY, "the badge isn't at the bottom")
        toggleShowsPercent()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertFalse(coverPercent.exists, "the setting off hides the number")
    }

    /// John, 2026-11-26: "after reading, it does not get reflected on the
    /// progress bar". With -demoProgress, series 1 (4 chapters) starts
    /// with 2 read and chapter 3 at page 6.
    func testProgressBarUpdatesAfterReading() {
        launch(["-demoProgress"])
        openKavitaLibrary()
        toggleShowsPercent() // off by default
        XCTAssertTrue(coverPercent.waitForExistence(timeout: 10))
        XCTAssertEqual(coverPercent.label, "50%")

        let poster = app.buttons["poster.1"]
        moveFocus(to: poster)
        remote.press(.select)
        let resume = app.buttons["series.continue"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        // The series page says how far along it is (John, 2026-11-26).
        // On the detail line with the chapter count: "2 of 4 read (56%)",
        // chapter 3's six pages counting (John, 2026-12-08).
        let meta = app.staticTexts["series.meta"]
        XCTAssertTrue(meta.waitForExistence(timeout: 10))
        XCTAssertTrue(meta.label.hasSuffix("(56%)"), meta.label)
        moveFocus(to: resume)
        remote.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["reader.paged"].waitForExistence(timeout: 15))
        // Read to the end of chapter 3 (right to left: Left turns forward).
        let transition = app.descendants(matching: .any)["reader.transition"]
        for _ in 0..<20 where !transition.exists {
            remote.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(transition.waitForExistence(timeout: 5), "never reached the end of chapter 3")
        remote.press(.menu) // close the reader
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10))
        // The chapter list is current on the first return, not the next
        // one (John, 2026-11-26: it lagged one reader visit behind).
        let chapter3 = app.buttons["chapter.1-3"]
        // The lazy list builds only the rows near the screen: with the
        // header as tall as it is now, chapter 3 sits just below the edge
        // until chapter 2 has focus.
        if !chapter3.waitForExistence(timeout: 3) { moveFocus(to: app.buttons["chapter.1-2"]) }
        XCTAssertTrue(chapter3.waitForExistence(timeout: 10))
        wait(chapter3, "value == 'read'", timeout: 10)
        // Chapter 4's row sits below the screen while focus is on Continue,
        // and the lazy list builds it only once it scrolls near: focus
        // chapter 3 to bring it in, then go back to Continue.
        XCTAssertTrue(moveFocus(to: chapter3))
        let chapter4 = app.buttons["chapter.1-4"]
        XCTAssertTrue(chapter4.waitForExistence(timeout: 10))
        XCTAssertEqual(chapter4.value as? String, "unread")
        wait(meta, "label ENDSWITH '(75%)'")
        XCTAssertTrue(moveFocus(to: resume))
        remote.press(.menu) // back to the grid
        XCTAssertTrue(poster.waitForExistence(timeout: 10))
        wait(coverPercent, "label == '75%'", timeout: 15)
    }

    /// John, 2026-12-08: a series never read before got no bar after
    /// reading its first pages; posters counted finished chapters only.
    /// Nothing is read at launch here; a few pages of chapter 1 show.
    func testFirstReadShowsProgressBar() {
        launch()
        openKavitaLibrary()
        toggleShowsPercent()
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertFalse(coverPercent.exists, "a series never read has no bar")
        moveFocus(to: poster)
        remote.press(.select)
        let start = app.buttons["series.continue"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        moveFocus(to: start)
        remote.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["reader.paged"].waitForExistence(timeout: 15))
        // Five pages into chapter 1 (right to left: Left turns forward).
        for _ in 0..<5 {
            remote.press(.left)
            Thread.sleep(forTimeInterval: 0.6)
        }
        remote.press(.menu) // close the reader
        let meta = app.staticTexts["series.meta"]
        XCTAssertTrue(meta.waitForExistence(timeout: 10))
        wait(meta, "NOT label ENDSWITH '(0%)' AND label ENDSWITH '%)'", timeout: 10)
        remote.press(.menu) // back to the grid
        XCTAssertTrue(poster.waitForExistence(timeout: 10))
        XCTAssertTrue(coverPercent.waitForExistence(timeout: 15), "no bar after reading a series for the first time")
        XCTAssertNotEqual(coverPercent.label, "0%")
    }

    func testLibraryReadingDirectionOpensSeriesThatWay() {
        launch()
        openKavitaLibrary()
        // The profile default is right to left; this library reads left to right.
        pickOption("libraryOptions.style.leftToRight")
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(timeout: 10))
        moveFocus(to: poster)
        remote.press(.select)
        let start = app.buttons["series.continue"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        moveFocus(to: start)
        remote.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["reader.paged"].waitForExistence(timeout: 15))
        remote.holdPlayPause()
        let direction = app.descendants(matching: .any)["reader.menu.direction"]
        XCTAssertTrue(direction.waitForExistence(timeout: 10), "reader menu didn't open")
        XCTAssertEqual(direction.value as? String, "Left to Right", "series opened with the library's direction")
    }

    // MARK: Home

    /// Customize Home: the Home Rows block (show/hide button and its two
    /// arrows) spans the same leading and trailing lines as the value rows
    /// below it. Measured on rows that aren't focused (a focused row grows).
    func testHomeRowsSpanTheRowLines() {
        launch()
        openCustomizeHome()
        let row = app.buttons["browse.showsPercent"]
        XCTAssertTrue(row.exists)
        XCTAssertEqual(app.staticTexts["homeLayout.hint"].frame.minX, row.frame.minX + 30, accuracy: 0.5,
                       "the Home Rows hint starts on the rows' text line")
        for kind in ["recentlyUpdated", "newlyAdded"] {
            XCTAssertEqual(app.buttons["homeLayout.toggle.\(kind)"].frame.minX, row.frame.minX, accuracy: 0.5,
                           "\(kind) starts on the rows' leading line")
            XCTAssertEqual(app.buttons["homeLayout.down.\(kind)"].frame.maxX, row.frame.maxX, accuracy: 0.5,
                           "\(kind)'s arrows end on the rows' trailing line")
        }
    }

    /// Home's At a Glance row (HOM-16): one focusable line, at most half
    /// the Continue Reading card's height, that opens Stats.
    func testHomeGlanceRow() {
        launch(["-demoContinueReading", "-demoHistory", "-demoGoals", "-yearInReview"])
        let glance = app.buttons["home.glance"]
        XCTAssertTrue(glance.waitForExistence(timeout: 15), "No At a Glance row on Home:\n\(app.debugDescription)")
        let card = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'continueCard\\\\.[0-9]+'")).firstMatch
        XCTAssertTrue(card.exists, "No Continue Reading card")
        XCTAssertLessThanOrEqual(glance.frame.height, card.frame.height / 2, "Taller than half a card")
        XCTAssertGreaterThan(glance.frame.minY, card.frame.maxY, "Should sit under Continue Reading")
        // Under the posters' titles too, not just the shorter wide card.
        let captions = app.descendants(matching: .any)["shelfRow.continueReading"].staticTexts.allElementsBoundByIndex
        // Cells the lazy row hasn't laid out report an infinite frame.
        let captionsEnd = captions.map(\.frame).filter { !$0.isInfinite && !$0.isNull }.map(\.maxY).max() ?? 0
        XCTAssertGreaterThan(glance.frame.minY, captionsEnd, "Over the Continue Reading posters' titles")
        // In a recap's season the recap sits beside it.
        let recap = app.buttons["home.recap"]
        XCTAssertTrue(recap.exists, "No recap beside At a Glance")
        XCTAssertEqual(recap.frame.midY, glance.frame.midY, accuracy: 2, "The recap is off the glance's line")
        XCTAssertTrue(moveFocus(to: recap), "The recap never took focus")
        XCTAssertTrue(moveFocus(to: glance), "At a Glance never took focus")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "tv-home-glance"
        shot.lifetime = .keepAlways
        add(shot)
        remote.press(.select)
        XCTAssertTrue(app.descendants(matching: .any)["stats.goals.daily"].waitForExistence(timeout: 10),
                      "At a Glance didn't open Stats")
    }

    func testHideAndReorderHomeRows() {
        launch()
        let updated = app.staticTexts["shelf.recentlyUpdated"]
        let added = app.staticTexts["shelf.newlyAdded"]
        XCTAssertTrue(updated.waitForExistence(timeout: 15), "Recently Updated is the first row with content")

        openCustomizeHome()
        let up = app.buttons["homeLayout.up.newlyAdded"]
        moveFocus(to: up)
        remote.press(.select)
        Thread.sleep(forTimeInterval: 0.5)
        moveFocus(to: up)
        remote.press(.select)
        Thread.sleep(forTimeInterval: 0.5)

        selectTab("Home")
        XCTAssertTrue(added.waitForExistence(timeout: 10), "Newly Added moved to the top")
        if updated.exists {
            XCTAssertLessThan(added.frame.minY, updated.frame.minY, "Newly Added above Recently Updated")
        }

        openCustomizeHome()
        let toggle = app.buttons["homeLayout.toggle.newlyAdded"]
        moveFocus(to: toggle)
        remote.press(.select)
        wait(toggle, "value == 'hidden'")

        selectTab("Home")
        XCTAssertTrue(updated.waitForExistence(timeout: 10))
        XCTAssertFalse(added.exists, "hidden row is gone")
    }

    func testRemoveFromContinueReading() {
        launch()
        // Read something so Continue Reading has a row.
        openKavitaLibrary()
        let poster = app.buttons["poster.1"]
        moveFocus(to: poster)
        remote.press(.select)
        let start = app.buttons["series.continue"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        moveFocus(to: start)
        remote.press(.select)
        let reader = app.descendants(matching: .any)["reader.paged"]
        XCTAssertTrue(reader.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1)
        remote.press(.menu)
        wait(reader, "exists == false")
        remote.press(.menu)

        selectTab("Home")
        let row = app.staticTexts["shelf.continueReading"]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "Continue Reading never showed")
        // Continue Reading is the first row, so the first item down from
        // the tab bar is the series just read: the row's card.
        let focusedPoster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'continueCard.' AND hasFocus == true")).firstMatch
        var path: [String] = []
        for _ in 0..<4 where !focusedPoster.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.4)
            path.append(focused.exists ? "\(focused.identifier) \(focused.frame)" : "nothing")
        }
        XCTAssertEqual(focusedPoster.identifier, "continueCard.1",
                       "Down from the tab bar went: \(path). Continue Reading: \(app.element("shelfRow.continueReading").frame)")
        remote.press(.select, forDuration: 1.5)
        // The menu item may come through as a button, a cell or a menu item.
        let remove = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'poster.menu.removeFromContinueReading' OR label == 'Remove from Continue Reading'")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5),
                      "no long-press menu. Focus: \(focusedDescription()). Tree: \(app.debugDescription.prefix(3000))")
        // The card's menu starts with Open Series.
        _ = moveFocus(to: remove)
        remote.press(.select)
        wait(row, "exists == false")
    }

    func testCaughtUpShowsFinishedSeries() {
        launch(["-demoFinished", "1"])
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        // Opening the finished series notices it's caught up.
        openKavitaLibrary()
        let poster = app.buttons["poster.1"]
        moveFocus(to: poster)
        remote.press(.select)
        let again = app.buttons["series.continue"]
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        XCTAssertEqual(again.label, "Read Again")
        remote.press(.menu)

        selectTab("Home")
        // Up to Date is the last row by default.
        scrollDown(until: app.staticTexts["shelf.caughtUp"])
    }

    /// Series left 70 and 100 days ago get a Pick Up Again row under the
    /// server rows that come before it; one read 30 days ago isn't in it.
    /// A poster's menu takes its series out of the row.
    func testPickUpAgainShowsSeriesLeftSixtyDaysAgo() {
        launch(["-demoPickUpAgain"])
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        let shelf = app.staticTexts["shelf.pickUpAgain"]
        scrollDown(until: shelf)
        XCTAssertLessThan(shelf.frame.minY, app.staticTexts["shelf.recentlyUpdated"].frame.minY,
                          "Pick Up Again comes before Recently Updated by default")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "home-pick-up-again"
        shot.lifetime = .keepAlways
        add(shot)

        // Hold > Remove from Pick Up Again: at once, and only that series.
        let row = app.element("shelfRow.pickUpAgain")
        let poster = row.buttons["poster.6"]
        moveFocus(to: poster)
        remote.press(.select, forDuration: 1.5)
        let remove = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'poster.menu.removeFromPickUpAgain' OR label == 'Remove from Pick Up Again'")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5),
                      "no long-press menu. Focus: \(focusedDescription()). Tree: \(app.debugDescription.prefix(3000))")
        let menu = XCTAttachment(screenshot: app.screenshot())
        menu.name = "home-pick-up-again-menu"
        menu.lifetime = .keepAlways
        add(menu)
        moveFocus(to: remove)
        remote.press(.select)
        wait(poster, "exists == false")
        XCTAssertTrue(row.buttons["poster.7"].exists, "The other series left too")
    }

    func testDownFromAnyPosterInLastRowReachesCustomizeHome() {
        launch()
        XCTAssertTrue(app.staticTexts["shelf.recentlyUpdated"].waitForExistence(timeout: 15))
        let customize = app.buttons["home.customize"]
        scrollDown(until: customize, maxPresses: 20)
        moveFocus(to: customize)

        // Up lands in the last row. Its first poster sits far left of the
        // centered button, its last item far right: Down must work from both.
        // A long row ends with the See All tile (#425), so the last item
        // can be that tile instead of a poster.
        let focusedRowItem = app.buttons.matching(NSPredicate(
            format: "(identifier BEGINSWITH 'poster.' OR identifier BEGINSWITH 'shelf.seeAll.') AND hasFocus == true")).firstMatch
        for edge in [XCUIRemote.Button.left, .right] {
            remote.press(.up)
            wait(focusedPoster, "exists == true")
            pressUntilFocusStops(edge)
            let item = focusedRowItem
            XCTAssertTrue(item.exists, "focus left the row. Focus: \(focusedDescription())")
            let frame = item.frame
            XCTAssertTrue(frame.maxX < customize.frame.minX || frame.minX > customize.frame.maxX,
                          "\(edge == .left ? "first" : "last") item \(frame) should not sit above the button \(customize.frame)")
            remote.press(.down)
            wait(customize, "hasFocus == true")
        }
    }

    // MARK: Search

    func testSearchShowsDictationHint() {
        launch()
        selectTab("Search")
        XCTAssertTrue(app.staticTexts["Search your servers"].waitForExistence(timeout: 10))
    }
}
