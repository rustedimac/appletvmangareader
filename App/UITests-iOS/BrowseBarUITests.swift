import XCTest

/// The browse bar (docs/DESIGN_GUIDE.md "Browse bar"): every browse screen
/// has its title at the leading edge of the bar row right under the status
/// bar, its actions as icons on the same row, the same bar on every tab,
/// and no empty band above the content. A server's library: the server
/// name and its actions (Sort, Filter & Display, "…") in the bar, the category
/// chips alone below; Filter & Display is a half-height sheet with the grid
/// still visible above it; Random reorders the grid.
final class BrowseBarUITests: XCTestCase {
    private var app: XCUIApplication!

    /// The first content must start within this of the status bar (it was
    /// 142 pt on Home with the large title, on every iPhone and iPad).
    private static let maxContentGap: CGFloat = 100
    private static let tolerance: CGFloat = 1

    override func setUp() {
        continueAfterFailure = true
        // Each test starts in portrait, whatever the last one left.
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"] + extra
        app.launch()
        XCTAssertTrue(tab("Home").waitForExistence(slow: 15), "No Home tab:\n\(app.debugDescription)")
        // iPad: a tap on the system bar just before the app's menu takes its
        // place opens nothing.
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertTrue(app.buttons["ipadMenu.tab.home"].waitForExistence(slow: 15), "No iPad menu")
        }
    }

    // MARK: Tab roots

    func testTitlesSitInTheBarRowOnEveryTab() {
        launch()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        sleep(1)
        // Home's title is the ato。 mark, read as "Ato Reader".
        let home = titleRow("Ato Reader")
        if let home {
            let gap: CGFloat = poster.frame.minY - home.statusBottom
            XCTAssertLessThanOrEqual(gap, Self.maxContentGap, "Home content starts \(gap) pt under the status bar")
        }
        var rows: [String: (title: CGRect, statusBottom: CGFloat)] = [:]
        rows["Home"] = home
        for name in ["Library", "Collection", "Search"] {
            open(name)
            sleep(1)
            if UIDevice.current.userInterfaceIdiom == .pad {
                // iPad: Search's field takes the bar row instead of a title.
                if name == "Search" { continue }
                // iPad: Collection has no title; its section tabs sit in the bar row.
                if name == "Collection", let home {
                    let tab = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'collection.section.'")).firstMatch
                    XCTAssertTrue(tab.waitForExistence(timeout: 5), "No Collection section tabs on iPad")
                    XCTAssertEqual(tab.frame.midY, home.title.midY, accuracy: 12,
                                   "Collection's section tabs aren't in the bar row: \(tab.frame)")
                    continue
                }
            }
            rows[name] = titleRow(name)
        }
        guard let reference = rows["Home"] else { return }
        for (name, row) in rows {
            // Same row, same size on every tab: switching tabs doesn't jump.
            XCTAssertEqual(row.title.minY, reference.title.minY, accuracy: Self.tolerance,
                           "\(name)'s title is at \(row.title.minY), Home's at \(reference.title.minY)")
            XCTAssertEqual(row.title.height, reference.title.height, accuracy: Self.tolerance,
                           "\(name)'s title is \(row.title.height) tall, Home's \(reference.title.height)")
            XCTAssertEqual(row.title.minX, reference.title.minX, accuracy: Self.tolerance,
                           "\(name)'s title starts at \(row.title.minX)")
        }
        // Search: the field is there without scrolling or pulling down.
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.exists && field.isHittable, "No search field on Search:\n\(app.debugDescription)")
    }

    func testHomeActionsAreInTheBar() {
        launch()
        let customize = app.buttons["home.customize"]
        XCTAssertTrue(customize.waitForExistence(slow: 10), "No Customize Home button")
        guard let bar = navigationBar(containing: customize) else {
            XCTFail("Customize Home isn't in the bar: \(customize.frame)")
            return
        }
        XCTAssertTrue(customize.isHittable)
        XCTAssertLessThanOrEqual(customize.frame.maxY, bar.maxY + Self.tolerance)
    }

    // MARK: Server library

    /// The bar's action icons: Sort and Filter & Display, then the server's
    /// lists and Choose Libraries as icons on iPad (in "…" on iPhone), and
    /// "…" last.
    private func barActionIDs() -> [String] {
        _ = app.buttons["library.more"].waitForExistence(slow: 5)
        let lists = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'library.collections.' OR identifier == 'library.chooseCategories'"))
        return ["library.sort.menu", "library.options"] + lists.allElementsBoundByIndex.map(\.identifier) + ["library.more"]
    }

    func testServerBarHoldsTheNameAndActionsChipsAloneBelow() {
        launch()
        openServer("Demo Kavita")
        let ids = barActionIDs()
        for id in ids {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(slow: 10), "No \(id) in the bar:\n\(app.debugDescription)")
        }
        let title = barTitle("Demo Kavita")
        XCTAssertTrue(title.exists, "The server name isn't in the bar:\n\(app.debugDescription)")
        checkBarRow(title: title, actions: ids)
        // The chips are the only thing below the bar: no Filter & Display,
        // collections or library chips in the strip.
        let chip = app.buttons["category.all"]
        XCTAssertTrue(chip.waitForExistence(slow: 5), "No category chip")
        let bar: CGRect = app.navigationBars.firstMatch.frame
        XCTAssertGreaterThanOrEqual(chip.frame.minY, bar.maxY - Self.tolerance, "The chips overlap the bar")
        XCTAssertLessThanOrEqual(chip.frame.minY - bar.maxY, 24, "A band between the bar and the chips")
        let stripRow = app.buttons.allElementsBoundByIndex.filter {
            abs($0.frame.midY - chip.frame.midY) < 4 && !$0.identifier.hasPrefix("category.") && $0.frame.width > 1
        }
        XCTAssertTrue(stripRow.isEmpty, "Other buttons share the chips' row: \(stripRow.map(\.identifier))")
    }

    /// Choose Libraries links to the server's content filters, where a
    /// library can be Not Tracked (John, 2026-12-21).
    func testChooseLibrariesLinksToContentFilters() {
        for appearance in ["light", "dark"] {
            launch(["-uiTestingAppearance", appearance])
            openServer("Demo Kavita")
            let choose = app.buttons["library.chooseCategories"]
            if !choose.waitForExistence(slow: 5) { app.buttons["library.more"].tap() }
            choose.tap()
            let link = app.buttons["categories.contentFilters"]
            XCTAssertTrue(app.buttons["categories.item.all"].waitForExistence(slow: 10), "The picker didn't open")
            XCTAssertTrue(link.isHittable, "No Content Filters row:\n\(app.debugDescription)")
            attachBothWays("Choose Libraries \(appearance)")
            link.tap()
            let level = app.descendants(matching: .any)["content.category.all"].firstMatch
            XCTAssertTrue(level.waitForExistence(slow: 10), "The server's content filters didn't open")
            attachBothWays("Content Filters \(appearance)")
            app.terminate()
        }
    }

    private func attachBothWays(_ name: String) {
        for (orientation, label) in [(UIDeviceOrientation.landscapeLeft, "landscape"), (.portrait, "portrait")] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "\(name) \(label)"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    /// A short server name shows in full beside the icons, in both
    /// orientations: the toolbar gave the leading title next to no width
    /// ("Demo Kavita" as "D…" on iPhone and iPad mini, 2026-11-30).
    func testShortServerNameShowsInFull() {
        launch()
        openServer("Demo Kavita")
        let needed = Self.titleWidth("Demo Kavita")
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            let ids = barActionIDs()
            let title = barTitle("Demo Kavita")
            let frame: CGRect = title.frame
            XCTAssertGreaterThanOrEqual(frame.width, needed - Self.tolerance,
                                        "\"Demo Kavita\" is cut short (\(orientation.rawValue)): \(frame), needs \(needed)")
            checkBarRow(title: title, actions: ids)
        }
    }

    /// A medium server name takes the free width beside the icons, keeping
    /// clear of them, when the library opens, after a page was pushed over
    /// it and popped (the toolbar resized the title then: it ran under the
    /// icons, John 2026-11-30), and after rotating.
    func testTitleKeepsItsRoomAfterGoingBack() {
        let name = "kavita-en.home"
        launch(["-demoKavitaName", name])
        openServer(name)
        checkTitleRoom(name, "on open")
        // Series → tag → results, then back twice.
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 10), "No posters")
        poster.tap()
        let tag = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.tag.'")).firstMatch
        XCTAssertTrue(tag.waitForExistence(slow: 10), "No tag chips:\n\(app.debugDescription)")
        tag.tap()
        sleep(2)
        for _ in 0..<2 {
            let back = app.backButton()
            XCTAssertTrue(back.exists, "No back button:\n\(app.debugDescription)")
            back.tap()
            sleep(1)
        }
        XCTAssertTrue(app.buttons["category.all"].waitForExistence(slow: 10), "Didn't get back to the library")
        checkTitleRoom(name, "after going back")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        checkTitleRoom(name, "in landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        checkTitleRoom(name, "back in portrait")
    }

    /// John's server names ("Kavita-EN", "Suwayomi") show in full, and
    /// the category chips sit wholly below the bar: on open, after
    /// scrolling back to the top and after coming back from a series
    /// (2026-12-01: "S…" and "K…", chips half under the bar).
    func testServerNamesShowInFullWithTheChipsBelowTheBar() {
        for name in ["Kavita-EN", "Suwayomi"] {
            app?.terminate()
            launch(["-demoKavitaName", name])
            openServer(name)
            checkTitleAndChips(name, "on open")
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3)))
            for _ in 0..<3 {
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3))
                    .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.9)))
            }
            sleep(2)
            checkTitleAndChips(name, "back at the top")
            let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            XCTAssertTrue(poster.waitForExistence(slow: 10), "No posters")
            poster.tap()
            XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(slow: 10), "No series page")
            app.backButton().tap()
            XCTAssertTrue(app.buttons["category.all"].waitForExistence(slow: 10), "Didn't get back to the library")
            sleep(1)
            checkTitleAndChips(name, "back from a series")
        }
    }

    /// The title isn't cut short (its frame holds its text) and the chips'
    /// top is at or below the bar's bottom. Attaches a screenshot.
    private func checkTitleAndChips(_ name: String, _ when: String) {
        let title = barTitle(name)
        let frame: CGRect = title.frame
        XCTAssertGreaterThanOrEqual(frame.width, Self.titleWidth(name) - Self.tolerance,
                                    "\(name) is cut short (\(when)): \(frame)")
        checkTitleRoom(name, when)
        let bar: CGRect = app.navigationBars.firstMatch.frame
        let chip: CGRect = app.buttons["category.all"].frame
        XCTAssertGreaterThanOrEqual(chip.minY, bar.maxY - Self.tolerance,
                                    "The chips sit under the bar (\(when)): chip \(chip), bar \(bar)")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "\(name) \(when)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The title ends at least 8 pt before the first bar icon, and isn't
    /// cut short when the free width holds it.
    private func checkTitleRoom(_ name: String, _ when: String) {
        let title = barTitle(name)
        let frame: CGRect = title.frame
        let icons = barActionIDs().map { app.buttons[$0].frame }.filter { $0.width > 0 }
        guard let first = icons.min(by: { $0.minX < $1.minX }) else {
            XCTFail("No bar icons (\(when)):\n\(app.debugDescription)")
            return
        }
        XCTAssertLessThanOrEqual(frame.maxX + 8, first.minX + Self.tolerance,
                                 "The title runs into the icons (\(when)): \(frame), first icon \(first)")
        // The icons' glass group starts about 5 pt before the first icon.
        let free = first.minX - 5 - 8 - frame.minX
        let needed = Self.titleWidth(name)
        if needed <= free - Self.titleSlack {
            XCTAssertGreaterThanOrEqual(frame.width, needed - Self.tolerance,
                                        "\(name) is cut short with room to spare (\(when)): \(frame), free \(free)")
        }
    }

    /// How much of the free width the bar's estimate may leave unused.
    private static let titleSlack: CGFloat = 12

    /// List layout: a full swipe left takes a favorite out, another puts it
    /// back, and the row's page doesn't open.
    func testSwipeLeftFavoritesAListRow() {
        launch()
        openServer("Demo Kavita")
        showList()
        let row = app.buttons["poster.1"]
        XCTAssertTrue(row.waitForExistence(slow: 10), "No rows:\n\(app.debugDescription)")
        for favorite in [false, true] {
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)),
                       withVelocity: .fast, thenHoldForDuration: 0)
            let value = NSPredicate(format: favorite ? "value CONTAINS 'Favorite'" : "NOT value CONTAINS 'Favorite'")
            wait(for: [expectation(for: value, evaluatedWith: row)], timeout: 5 * ciSlow)
            XCTAssertFalse(app.buttons["poster.swipe.favorite"].exists, "The swipe left its button showing")
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "library-list-swipe-\(favorite ? "favorite" : "unfavorite")"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    /// Touch the A–Z index in the List layout: a tap beside a letter (in
    /// the touch area, not on the letter), a letter with no titles, and a
    /// slide along the index each land on the first matching row.
    func testIndexJumpsInTheListLayoutByTouch() {
        launch()
        openServer("Demo Kavita")
        showList()
        let index = app.descendants(matching: .any)["library.jump"].firstMatch
        XCTAssertTrue(index.waitForExistence(slow: 5), "No A–Z index:\n\(app.debugDescription)")
        let m: CGRect = app.descendants(matching: .any)["library.jump.M"].firstMatch.frame
        // 7 pt left of the letter's centre: in the gap between the letters
        // and the grid, still in the touch area, off the glyph.
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: m.midX - 7, dy: m.midY)).tap()
        checkTopRow(startsWith: "Meadow", "tap beside M")
        // No N titles: the next letter's.
        indexPoint("N").tap()
        checkTopRow(startsWith: "Orbit", "tap N")
        // Slide from E to T (no T titles): Willow.
        indexPoint("E").press(forDuration: 0.1, thenDragTo: indexPoint("T"))
        checkTopRow(startsWith: "Willow", "slide E to T")
    }

    /// A point on an index letter, 2 pt left of its centre. On the iPad Pro
    /// 13" simulator (iOS 27.2, portrait) the letters' centre falls on
    /// window x = 1024, and a synthesized touch at exactly that x goes to
    /// the grid's scroll view whatever lies on top (a SwiftUI gesture or a
    /// UIKit view), while 1022 and 1026 reach the index (logged
    /// 2026-12-07). `XCUIElement.tap()` taps the exact centre.
    private func indexPoint(_ letter: String) -> XCUICoordinate {
        let frame: CGRect = app.descendants(matching: .any)["library.jump.\(letter)"].firstMatch.frame
        return app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - 2, dy: frame.midY))
    }

    /// The A–Z index in the default Grid layout: a tap beside a letter, a
    /// tap on an empty letter and a slide all land (John, 2026-12-01: the
    /// column registered no touch on his iPhone).
    /// The A–Z index starts below the category chips and takes the room
    /// they leave once they scroll away (the strip's bottom is followed
    /// only while it is on screen, so scrolling the grid stays light).
    func testIndexStartsBelowTheChipsAndRisesWhenTheyScrollAway() {
        launch()
        openServer("Demo Kavita")
        let index = app.descendants(matching: .any)["library.jump"].firstMatch
        XCTAssertTrue(index.waitForExistence(timeout: 5), "No A–Z index:\n\(app.debugDescription)")
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category.'")).firstMatch
        let before: CGRect = index.frame
        let chips: CGRect = chip.frame
        XCTAssertGreaterThanOrEqual(before.minY, chips.maxY - Self.tolerance, "The index \(before) starts over the chips \(chips)")
        app.windows.firstMatch.swipeUp()
        app.windows.firstMatch.swipeUp()
        sleep(1)
        let after: CGRect = index.frame
        XCTAssertLessThan(after.minY, before.minY - Self.tolerance, "The index didn't rise once the chips scrolled away: \(before) → \(after)")
    }

    func testIndexJumpsInTheGridLayoutByTouch() {
        launch()
        openServer("Demo Kavita")
        let index = app.descendants(matching: .any)["library.jump"].firstMatch
        XCTAssertTrue(index.waitForExistence(slow: 5), "No A–Z index:\n\(app.debugDescription)")
        // The touch area is the screen's edge strip: it never reaches over
        // the last poster column (John 2026-12-04: a 44 pt area caught
        // poster taps).
        let area: CGRect = index.frame
        let window: CGRect = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(area.width, 16 + Self.tolerance, "The A–Z touch area is too wide: \(area)")
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
        for i in 0..<min(poster.count, 12) {
            let frame: CGRect = poster.element(boundBy: i).frame
            guard frame.width > 0, frame.maxX <= window.maxX else { continue }
            XCTAssertLessThanOrEqual(frame.maxX, area.minX + Self.tolerance,
                                     "The A–Z touch area \(area) covers a poster \(frame)")
        }
        let m: CGRect = app.descendants(matching: .any)["library.jump.M"].firstMatch.frame
        // The letters keep clear of the screen edge (flush, they looked
        // cut off on an iPad mini).
        let width = app.windows.firstMatch.frame.width
        XCTAssertLessThanOrEqual(m.maxX, width - 2, "Letters touch the screen edge: \(m) in \(width)")
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: m.midX - 7, dy: m.midY)).tap()
        checkTopRow(startsWith: "Meadow", "grid, tap beside M")
        indexPoint("N").tap()
        checkTopRow(startsWith: "Orbit", "grid, tap N")
        indexPoint("E").press(forDuration: 0.1, thenDragTo: indexPoint("T"))
        checkTopRow(startsWith: "Willow", "grid, slide E to T")
    }

    /// Closes Filter & Display like a person, now that it has no Done (John,
    /// 2026-12-01): on iPhone drags the sheet down by its top edge, the
    /// grabber strip (a drag on the tabs or rows doesn't move the sheet);
    /// on iPad taps outside the sheet.
    private func closeOptionsSheet(_ tabs: XCUIElement) {
        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        if UIDevice.current.userInterfaceIdiom == .pad {
            origin.withOffset(CGVector(dx: 12, dy: window.frame.midY)).tap()
        } else {
            let sheet: CGRect = app.drawnFrame("libraryOptions.sheet")
            origin.withOffset(CGVector(dx: sheet.midX, dy: sheet.minY + 6))
                .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: sheet.midX, dy: window.frame.maxY - 10)))
        }
        XCTAssertTrue(tabs.waitForNonExistence(timeout: 5), "Filter & Display didn't close")
    }

    /// Display → List in Filter & Display.
    private func showList() {
        let options = app.buttons["library.options"]
        XCTAssertTrue(options.waitForExistence(slow: 10))
        options.tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(slow: 5), "Filter & Display didn't open")
        tabs.buttons["Display"].tap()
        let layout = app.segmentedControls["libraryOptions.layout"]
        XCTAssertTrue(layout.waitForExistence(slow: 5), "No Layout picker")
        layout.buttons["List"].tap()
        closeOptionsSheet(tabs)
        XCTAssertTrue(app.descendants(matching: .any)["series.list"].waitForExistence(slow: 5), "No list")
        sleep(1)
    }

    /// The first row fully below the bar starts with `word`.
    private func checkTopRow(startsWith word: String, _ when: String) {
        sleep(2)
        let bar: CGRect = app.navigationBars.firstMatch.frame
        let window: CGRect = app.windows.firstMatch.frame
        let posters: [XCUIElement] = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
        var rows: [(label: String, frame: CGRect)] = []
        for poster in posters {
            let frame: CGRect = poster.frame
            let below: Bool = frame.minY >= bar.maxY - 2
            let onScreen: Bool = frame.maxY <= window.maxY && frame.height > 0
            if below && onScreen { rows.append((label: poster.label, frame: frame)) }
        }
        rows.sort { (a: (label: String, frame: CGRect), b: (label: String, frame: CGRect)) -> Bool in
            a.frame.minY < b.frame.minY
        }
        guard let top = rows.first else {
            XCTFail("No rows on screen (\(when)):\n\(app.debugDescription)")
            return
        }
        // A grid row holds several posters; the jump's target is one of them.
        var row: [String] = []
        for entry in rows where entry.frame.minY <= top.frame.minY + 2 { row.append(entry.label) }
        let found: Bool = row.contains { (label: String) -> Bool in label.hasPrefix(word) }
        XCTAssertTrue(found, "The top row is \(row), not \(word)… (\(when))")
    }

    /// The bar title's width in its font (bold title 3).
    private static func titleWidth(_ title: String) -> CGFloat {
        let base = UIFont.preferredFont(forTextStyle: .title3)
        let font = UIFont(descriptor: base.fontDescriptor.withSymbolicTraits(.traitBold) ?? base.fontDescriptor,
                          size: base.pointSize)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width)
    }

    func testLongServerNamesTruncateAndKeepTheIcons() {
        let long = "My Very Long Kavita Server Name At Home"
        launch(["-demoKavitaName", long])
        openServer(long)
        let ids = barActionIDs()
        for id in ids {
            XCTAssertTrue(app.buttons[id].waitForExistence(slow: 10), "No \(id):\n\(app.debugDescription)")
        }
        let title = barTitle(long)
        XCTAssertTrue(title.exists, "No title:\n\(app.debugDescription)")
        checkBarRow(title: title, actions: ids)
        // Cut short, a tap shows all of it.
        guard title.frame.width < Self.titleWidth(long) - 8 else { return }
        title.tap()
        let whole = app.staticTexts["browseBar.fullTitle"]
        XCTAssertTrue(whole.waitForExistence(slow: 5), "A tap didn't show the whole name:\n\(app.debugDescription)")
        XCTAssertEqual(whole.label, long)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "library-whole-name"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testFilterAndDisplayIsAHalfSheetOverALiveGrid() {
        launch()
        openServer("Demo Kavita")
        let options = app.buttons["library.options"]
        XCTAssertTrue(options.waitForExistence(slow: 10))
        options.tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(slow: 5), "Filter & Display didn't open:\n\(app.debugDescription)")
        sleep(1)
        let window: CGRect = app.windows.firstMatch.frame
        // Not full height: the grid is still on screen above the sheet. An
        // iPhone opens it at half height; an iPad opens a 600 pt card centred
        // in the window, so on an iPad
        // mini's 1133 pt window its tabs sit a little higher.
        let floor: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 0.2 : 0.3
        XCTAssertGreaterThan(tabs.frame.minY, window.height * floor, "The sheet opened full height: \(tabs.frame)")
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.exists && poster.frame.minY < tabs.frame.minY, "No grid visible above the sheet")

        // Display → List: the library behind changes at once.
        tabs.buttons["Display"].tap()
        let layout = app.segmentedControls["libraryOptions.layout"]
        XCTAssertTrue(layout.waitForExistence(slow: 5), "No Layout picker:\n\(app.debugDescription)")
        layout.buttons["List"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["series.list"].waitForExistence(slow: 5),
                      "The library didn't switch to the list while the sheet is open")
        // The scope line sits under the tab's options, above Library Defaults.
        let displayScope = app.descendants(matching: .any)["libraryOptions.scope.display"]
        XCTAssertTrue(revealInSheet(displayScope), "No scope line under the Display options:\n\(app.debugDescription)")
        XCTAssertTrue(waitForValue(displayScope, "own"), "Scope reads \(String(describing: displayScope.value)), not own")
        let reset = app.buttons["libraryOptions.reset.display"]
        XCTAssertTrue(reset.waitForExistence(slow: 3), "No Reset to Default")
        XCTAssertLessThan(reset.frame.maxY, app.buttons["libraryOptions.defaults"].frame.minY,
                          "The scope line isn't above Library Defaults")
        reset.tap()
        XCTAssertTrue(waitForNonExistence(app.descendants(matching: .any)["series.list"], timeout: 5),
                      "Reset didn't bring the grid back")

        // Filter: choices are chips, the scope line says whose they are.
        tabs.buttons["Filter"].tap()
        let ongoing = app.buttons["libraryFilter.status.ongoing"]
        // The sheet may still be scrolled down from the Display tab.
        XCTAssertTrue(revealInSheet(ongoing, up: true), "No status filter:\n\(app.debugDescription)")
        let completed = app.buttons["libraryFilter.status.completed"]
        let before: CGRect = completed.frame
        XCTAssertEqual(app.buttons["libraryFilter.status.any"].frame.midY, ongoing.frame.midY, accuracy: 1,
                       "Any and Ongoing aren't chips on one line")
        ongoing.tap()
        XCTAssertEqual(ongoing.value as? String, "selected")
        XCTAssertEqual(completed.frame, before, "Picking a chip moved the next one")
        let comedy = app.buttons["libraryFilter.genre.Comedy"]
        XCTAssertTrue(revealInSheet(comedy), "No genre chips:\n\(app.debugDescription)")
        comedy.tap()
        XCTAssertEqual(comedy.value as? String, "selected")
        let scope = app.descendants(matching: .any)["libraryOptions.scope.filter"]
        XCTAssertTrue(revealInSheet(scope), "No scope line under the filters:\n\(app.debugDescription)")
        XCTAssertTrue(waitForValue(scope, "own"), "Scope reads \(String(describing: scope.value)), not own")
        app.buttons["libraryOptions.reset.filter"].tap()
        // The header redraws a moment after the tap.
        XCTAssertTrue(waitForValue(scope, "defaults"), "Scope reads \(String(describing: scope.value)) after Reset")
    }

    /// A new sort keeps the old grid until the new one is ready: no spinner
    /// in between (John, 2026-12-24).
    func testANewSortDoesNotBlink() {
        // Slow enough that the test looks while the new grid still loads.
        launch(["-demoLatency", "3000"])
        openServer("Demo Kavita")
        let first = app.buttons["poster.1"]
        XCTAssertTrue(first.waitForExistence(slow: 20), "No posters")
        app.buttons["library.sort.menu"].tap()
        let order = app.buttons["library.sort.direction"]
        XCTAssertTrue(order.waitForExistence(slow: 5), "No Sort panel")
        order.tap()
        XCTAssertFalse(app.activityIndicators.firstMatch.waitForExistence(timeout: 0.5), "The library blinked to a spinner")
        XCTAssertTrue(app.buttons["poster.88"].waitForExistence(slow: 10), "The grid didn't re-sort")
    }

    /// A tap on the grid above the half-height sheet closes the sheet and
    /// does nothing else: no series opens (John, 2026-11-30).
    func testFilterAndDisplayClosesOnATapOutside() {
        launch()
        openServer("Demo Kavita")
        let options = app.buttons["library.options"]
        XCTAssertTrue(options.waitForExistence(slow: 10))
        options.tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(slow: 5), "Filter & Display didn't open")
        sleep(1)
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        let sheet: CGRect = app.drawnFrame("libraryOptions.sheet")
        XCTAssertTrue(poster.exists && poster.frame.minY < sheet.minY, "No poster above the sheet")
        // Tap by coordinate (the dimmed grid behind the sheet isn't
        // hittable, so poster.tap() tries to scroll it first), on the part
        // of the poster above the sheet: on an iPad mini the centred card
        // covers the first poster's middle.
        let frame: CGRect = poster.frame
        let y: CGFloat = (frame.minY + min(frame.maxY, sheet.minY)) / 2
        poster.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (y - frame.minY) / frame.height)).tap()
        XCTAssertTrue(waitForNonExistence(tabs, timeout: 5), "A tap on the grid didn't close the sheet")
        XCTAssertTrue(options.waitForExistence(slow: 3), "The tap that closed the sheet also opened a series")
        XCTAssertTrue(options.isHittable, "The tap that closed the sheet also opened a series")
    }

    /// A category with English, Korean and Japanese titles gets one index
    /// with all three (John 2026-12-02), listing only the letters its
    /// titles start with (2026-12-03), and its letters jump.
    func testIndexCoversKoreanAndJapanese() {
        launch(["-demoMixedScripts"])
        openServer("Demo Kavita")
        for letter in ["E", "Z", "ㄱ", "ㄴ", "ㅎ", "あ", "さ"] {
            XCTAssertTrue(app.descendants(matching: .any)["library.jump.\(letter)"].firstMatch.waitForExistence(slow: 10),
                          "No \(letter) in the index")
        }
        // No titles start with these: not in the index.
        for letter in ["#", "A", "ㄹ", "わ"] {
            XCTAssertFalse(app.descendants(matching: .any)["library.jump.\(letter)"].firstMatch.exists,
                           "\(letter) has no titles but is in the index")
        }
        let index: CGRect = app.descendants(matching: .any)["library.jump"].firstMatch.frame
        let z: CGRect = app.descendants(matching: .any)["library.jump.Z"].firstMatch.frame
        let giyeok: CGRect = app.descendants(matching: .any)["library.jump.ㄱ"].firstMatch.frame
        let a: CGRect = app.descendants(matching: .any)["library.jump.あ"].firstMatch.frame
        XCTAssertLessThan(z.minY, giyeok.minY, "Korean comes after Latin")
        XCTAssertLessThan(giyeok.minY, a.minY, "Japanese comes after Korean")
        XCTAssertGreaterThanOrEqual(index.minY, 0)
        indexPoint("ㄴ").tap()
        let korean = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '나무 그늘'")).firstMatch
        XCTAssertTrue(korean.waitForExistence(slow: 10), "ㄴ didn't reach the ㄴ titles")
        sleep(1)
        XCTAssertTrue(korean.isHittable, "ㄴ didn't scroll to the ㄴ titles")
    }

    /// Sort > Random shuffles the library; Shuffle, in the order button's
    /// place, deals again; Use Default goes back to title order.
    func testRandomReordersTheLibrary() {
        launch()
        openServer("Demo Kavita")
        let sort = app.buttons["library.sort.menu"]
        XCTAssertTrue(sort.waitForExistence(slow: 10))
        XCTAssertTrue(app.buttons["library.jump.#"].waitForExistence(slow: 10), "No A–Z index in title order")
        let titleOrder = posterIDs()
        sort.tap()
        let random = app.buttons["library.sort.random"]
        XCTAssertTrue(random.waitForExistence(slow: 5), "No Random in the sort panel:\n\(app.debugDescription)")
        random.tap()
        let shuffle = app.buttons["library.sort.shuffle"]
        XCTAssertTrue(shuffle.waitForExistence(slow: 5), "Random has no Shuffle")
        XCTAssertFalse(app.buttons["library.sort.direction"].exists, "Random has an order button")
        app.closePopover(random)
        XCTAssertTrue(waitForNonExistence(app.buttons["library.jump.#"], timeout: 10),
                      "The A–Z index stays in Random order")
        sleep(2)
        let shuffled = posterIDs()
        XCTAssertFalse(shuffled.isEmpty)
        XCTAssertNotEqual(shuffled, titleOrder, "Random didn't change the order")
        sort.tap()
        XCTAssertTrue(shuffle.waitForExistence(slow: 5))
        shuffle.tap()
        app.closePopover(random)
        sleep(2)
        XCTAssertNotEqual(posterIDs(), shuffled, "Shuffle didn't deal a new order")
        sort.tap()
        app.buttons["library.sort.default"].tap()
        XCTAssertTrue(app.buttons["library.sort.default"].waitForNonExistence(timeout: 5), "Use Default stays")
        app.closePopover(random)
        XCTAssertTrue(app.buttons["library.jump.#"].waitForExistence(slow: 10), "Use Default didn't bring titles back")
    }

    // MARK: Category chips and the A–Z index

    /// The chips start at the content margin, on the title's and the
    /// grid's leading edge, even when they all fit (never centered); the
    /// A–Z index sits in the trailing margin without pushing the grid
    /// (equal space on both sides of the posters).
    func testChipsStartAtTheMarginAndTheIndexKeepsToIt() {
        launch()
        openServer("Demo Kavita")
        sleep(1)
        let window: CGRect = app.windows.firstMatch.frame
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category.'")).allElementsBoundByIndex
        XCTAssertEqual(chips.count, 2, "Expected the demo's two categories")
        guard let first = chips.first?.frame, let last = chips.last?.frame else { return }
        XCTAssertLessThan(last.maxX, window.maxX, "Two chips should fit")
        let title = barTitle("Demo Kavita")
        let margin: CGFloat = window.width >= 414 ? 20 : 16
        XCTAssertEqual(first.minX - window.minX, margin, accuracy: 1, "The chips don't start at the margin: \(first)")

        let letter = app.buttons["library.jump.#"]
        XCTAssertTrue(letter.waitForExistence(slow: 10), "No A–Z index")
        let posters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .map(\.frame).filter { $0.width > 1 && $0.minY > first.maxY }
        guard let top = posters.map(\.minY).min() else {
            XCTFail("No posters")
            return
        }
        let row = posters.filter { abs($0.minY - top) < 2 }
        let gridLeading: CGFloat = (row.map(\.minX).min() ?? 0) - window.minX
        let gridTrailing: CGFloat = window.maxX - (row.map(\.maxX).max() ?? 0)
        XCTAssertEqual(gridLeading, gridTrailing, accuracy: 2,
                       "The index pushed the grid: \(gridLeading) pt before, \(gridTrailing) pt after")
        XCTAssertEqual(gridLeading, first.minX - window.minX, accuracy: 1, "Grid and chips don't share an edge")
        _ = title
        XCTAssertGreaterThanOrEqual(letter.frame.minX, (row.map(\.maxX).max() ?? 0) - Self.tolerance,
                                    "The index covers the grid")
        XCTAssertLessThanOrEqual(letter.frame.maxX, window.maxX + Self.tolerance)
        XCTAssertGreaterThanOrEqual(letter.frame.minY, first.maxY - Self.tolerance, "The index covers the chips")
    }

    /// More categories than fit: they start at the margin, under the title,
    /// and run off the trailing edge (the sign the strip scrolls).
    func testManyChipsScrollFromTheMargin() {
        launch(["-demoManyCategories"])
        openServer("Demo Kavita")
        sleep(1)
        let window: CGRect = app.windows.firstMatch.frame
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category.'")).allElementsBoundByIndex
        XCTAssertGreaterThan(chips.count, 5)
        guard let first = chips.first?.frame else { return }
        let margin: CGFloat = window.width >= 414 ? 20 : 16
        XCTAssertEqual(first.minX - window.minX, margin, accuracy: 1, "The first chip isn't at the margin: \(first)")
        XCTAssertGreaterThan(chips.map(\.frame.maxX).max() ?? 0, window.maxX, "Many chips but nothing to scroll")
    }

    // MARK: Helpers

    private func tab(_ title: String) -> XCUIElement {
        let inMenu = app.buttons["ipadMenu.tab.\(title.lowercased())"]
        if inMenu.exists { return inMenu }
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func open(_ title: String) {
        let button = tab(title)
        XCTAssertTrue(button.waitForExistence(slow: 5), "No \(title) tab")
        button.tap()
    }

    private func openServer(_ name: String) {
        open("Library")
        let server = app.buttons["library.server.\(name)"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "No server list:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.buttons["category.all"].waitForExistence(slow: 10), "Library didn't open")
    }

    /// The title text in the bar and the status bar's bottom (the bar's top).
    private func titleRow(_ title: String) -> (title: CGRect, statusBottom: CGFloat)? {
        let bar = app.navigationBars.firstMatch
        // Tab roots draw their own title (browseBar.title); iOS 18 also
        // keeps the hidden system title under the same label, so prefer ours.
        let ours = bar.staticTexts.matching(NSPredicate(format: "label == %@ AND identifier == 'browseBar.title'", title))
            .firstMatch
        let text = ours.exists ? ours : bar.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
        guard bar.exists, text.waitForExistence(slow: 5) else {
            XCTFail("No \(title) title in the bar:\n\(app.debugDescription)")
            return nil
        }
        let frame: CGRect = text.frame
        let barFrame: CGRect = bar.frame
        XCTAssertLessThanOrEqual(frame.maxY, barFrame.minY + 60,
                                 "\(title)'s title isn't in the bar row: \(frame), bar \(barFrame)")
        return (frame, barFrame.minY)
    }

    private func navigationBar(containing element: XCUIElement) -> CGRect? {
        let bars = app.navigationBars.allElementsBoundByIndex.map(\.frame)
        return bars.first { $0.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) }
    }

    /// A pushed page's title, drawn as the bar's leading item. iOS 18 also
    /// keeps the system's (hidden) navigation title in the accessibility
    /// tree under the same label, so query ours by identifier, and fail if
    /// a second copy is actually drawn on screen.
    private func barTitle(_ name: String) -> XCUIElement {
        let title = app.navigationBars.staticTexts.matching(identifier: "browseBar.title").firstMatch
        XCTAssertTrue(title.waitForExistence(slow: 5), "No bar title:\n\(app.debugDescription)")
        XCTAssertEqual(title.label, name)
        let drawn = app.navigationBars.staticTexts.matching(NSPredicate(format: "label == %@", name))
            .allElementsBoundByIndex
            .filter { $0.identifier != "browseBar.title" && $0.frame.width > 1 && $0.isHittable }
        XCTAssertTrue(drawn.isEmpty, "\(name) is drawn twice in the bar: \(drawn.map(\.frame))")
        return title
    }

    /// Title and action icons on one row, nothing overlapping or clipped.
    private func checkBarRow(title: XCUIElement, actions: [String]) {
        let window: CGRect = app.windows.firstMatch.frame
        let titleFrame: CGRect = title.frame
        var previous = titleFrame.maxX
        for id in actions {
            let frame: CGRect = app.buttons[id].frame
            XCTAssertEqual(frame.midY, titleFrame.midY, accuracy: 12, "\(id) isn't on the title's row: \(frame)")
            XCTAssertGreaterThanOrEqual(frame.minX, previous - Self.tolerance, "\(id) overlaps what's before it")
            XCTAssertLessThanOrEqual(frame.maxX, window.maxX + Self.tolerance, "\(id) is clipped: \(frame)")
            previous = frame.maxX
        }
        XCTAssertGreaterThanOrEqual(titleFrame.minX, window.minX, "Title off screen: \(titleFrame)")
    }

    /// Scrolls the half-height Filter & Display sheet (down, or back `up`) until
    /// `element` is on screen (the scope line is under the tab's options).
    /// Scrolls the sheet's rows until `element` is on screen. The drag
    /// stays inside the sheet (a few rows under its tabs): on iPad the
    /// sheet doesn't reach the window's bottom, and a drag from there
    /// scrolled the grid behind it instead.
    private func revealInSheet(_ element: XCUIElement, up: Bool = false) -> Bool {
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        for _ in 0..<6 {
            if element.waitForExistence(slow: 1) && element.isHittable && isBelowTabs(element) { return true }
            let low = tabs.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 7))
            let high = tabs.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 2))
            if up {
                high.press(forDuration: 0.05, thenDragTo: low)
            } else {
                low.press(forDuration: 0.05, thenDragTo: high)
            }
        }
        return element.exists && element.isHittable && isBelowTabs(element)
    }

    /// Rows scroll under the sheet's tabs (a tab opens where the last one
    /// was scrolled to), and iOS 18 still calls a row there hittable: a
    /// tap on it lands on the header.
    private func isBelowTabs(_ element: XCUIElement) -> Bool {
        let tabs: CGRect = app.segmentedControls["libraryOptions.tabs"].buttons.element(boundBy: 0).frame
        let frame: CGRect = element.frame
        return frame.minY >= tabs.maxY
    }

    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 5) -> Bool {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        return XCTWaiter.wait(for: [match], timeout: timeout * ciSlow) == .completed
    }

    private func posterIDs() -> [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .prefix(6).map(\.identifier)
    }

    private func waitForNonExistence(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout * ciSlow) == .completed
    }
}
