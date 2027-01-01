import XCTest

/// IOS-31: sizes and targets John found wrong on a 13-inch iPad
/// (2026-11-29). Run on an iPhone, an iPad Pro 13-inch and an iPad mini.
///
/// - The welcome's column is centered, not at the leading side with a third
///   of the screen empty.
/// - The series page's "…" button is as tall as Favorite beside it.
/// - A chapter row's "…" target is the trailing end of the row: full row
///   height, at least 64 pt wide, out to the card's edge.
/// - The Filter & Display sheet's tabs sit below the grabber, not over it.
/// - The reader's Pages strip (2026-11-30) fits between the bars in both
///   orientations, lines up with them, and a tap outside closes it.
/// - Poster grids keep the spacing token between posters (2026-11-30).
final class LargeScreenLayoutUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ arguments: [String]) {
        app.launchArguments = ["-uiTesting"] + arguments
        app.launch()
    }

    private func openSeries() {
        launch(["-demoServers"])
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        poster.tap()
        XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(slow: 10), "No series page")
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    /// The Library tab in the bottom bar, the iPad top bar or the sidebar.
    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabInBar(title)
        if inBar.waitForExistence(slow: 15) { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    func testWelcomeColumnIsCenteredInBothOrientations() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-welcome"])
        let title = app.staticTexts["welcome.title"]
        XCTAssertTrue(title.waitForExistence(slow: 15), "No welcome:\n\(app.debugDescription)")
        checkWelcomeColumn("portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        checkWelcomeColumn("landscape")
    }

    /// The collection rows' card: equal space on both sides, at most the
    /// readable column wide, at least the margin from the edges.
    private func checkWelcomeColumn(_ orientation: String) {
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'welcome.collection.'")).firstMatch
        for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeDown() }
        XCTAssertTrue(row.exists, "No collection rows (\(orientation)):\n\(app.debugDescription)")
        // The row's cell is the card's width; the button alone may report
        // only its label.
        let cell = app.cells.containing(.button, identifier: row.identifier).firstMatch
        let card: CGRect = cell.exists ? cell.frame : row.frame
        let window: CGRect = app.windows.firstMatch.frame
        let leading: CGFloat = card.minX - window.minX
        let trailing: CGFloat = window.maxX - card.maxX
        XCTAssertGreaterThanOrEqual(leading, 16, "Welcome column at the edge (\(orientation)): \(card) in \(window)")
        // At most the 700 pt column. A window only a little wider than the
        // column plus its margins (iPhone Pro landscape, whose window width
        // includes 62 pt safe areas; iPad mini portrait, 744 pt)
        // keeps the form's plain insets (`Layout.centeredColumnInset`), so
        // there the card may be up to 40 pt wider; any wider window must
        // center the column.
        XCTAssertLessThan(card.width, 740, "Welcome column wider than the readable column (\(orientation)): \(card)")
        XCTAssertEqual(leading, trailing, accuracy: 2,
                       "Welcome column isn't centered (\(orientation)): \(card) in \(window)")
    }

    /// The series page's buttons (John, 2026-12-04): the heart and "…" in
    /// the top bar on one line; under them Continue and the round download
    /// button, both 44 pt tall on one line, the circle as wide as tall.
    func testSeriesActionsLineUp() {
        openSeries()
        let favorite: CGRect = app.buttons["series.favorite"].frame
        let more = app.buttons["series.more"]
        XCTAssertTrue(more.waitForExistence(slow: 10), "No More button:\n\(app.debugDescription)")
        XCTAssertEqual(more.frame.midY, favorite.midY, accuracy: 1, "More isn't on Favorite's line")
        XCTAssertGreaterThan(more.frame.minX, favorite.maxX - 1, "More should follow the heart")

        let start = app.buttons["series.continue"]
        let download = app.buttons["series.download"]
        XCTAssertTrue(start.waitForExistence(slow: 10), "No Continue button:\n\(app.debugDescription)")
        XCTAssertTrue(download.exists, "No download button beside Continue")
        let a: CGRect = start.frame, b: CGRect = download.frame
        XCTAssertGreaterThan(a.minY, favorite.maxY, "Continue should be on the page, under the top bar")
        XCTAssertEqual(a.height, 44, accuracy: 0.5, "Continue is \(a.height) pt tall")
        XCTAssertEqual(b.height, a.height, accuracy: 0.5, "The download button is \(b.height) pt tall beside Continue at \(a.height) pt")
        XCTAssertEqual(b.width, b.height, accuracy: 0.5, "The download button isn't round: \(b)")
        XCTAssertEqual(b.midY, a.midY, accuracy: 0.5, "The download button isn't on Continue's line")
        XCTAssertEqual(b.minX - a.maxX, 12, accuracy: 0.5, "Gap between Continue and the download button")
        // The tags share one line, beside the cover on a phone.
        let tags = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.tag.'"))
        XCTAssertGreaterThan(tags.count, 1, "No tags on the demo series")
        let first: CGRect = tags.element(boundBy: 0).frame
        for index in 1..<tags.count {
            XCTAssertEqual(tags.element(boundBy: index).frame.midY, first.midY, accuracy: 0.5, "Tags aren't on one line")
        }
        let cover: CGRect = app.buttons["series.cover"].frame
        XCTAssertGreaterThan(first.minX, cover.maxX, "Tags should sit beside the cover")
        XCTAssertLessThan(first.maxY, a.minY, "Tags should sit above Continue")
    }

    /// iPhone in landscape: the cover's column holds the title, tags,
    /// Continue and the description, Continue ending on the cover's bottom
    /// line, so the description sits above the floating tab bar when the
    /// page opens (stacked, it ran under it).
    func testSeriesLandscapeDescriptionClearsTheTabBar() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone only: iPad keeps the cover-beside layout") }
        launch(["-demoServers"])
        XCUIDevice.shared.orientation = .landscapeLeft
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        poster.tap()
        let synopsis = app.staticTexts["series.synopsis"]
        XCTAssertTrue(synopsis.waitForExistence(slow: 10), "No description:\n\(app.debugDescription)")
        sleep(1)
        let cover: CGRect = app.buttons.matching(identifier: "series.cover").firstMatch.frame
        let start: CGRect = app.buttons.matching(identifier: "series.continue").firstMatch.frame
        let text: CGRect = synopsis.frame
        XCTAssertGreaterThan(start.minX, cover.maxX, "Continue should be beside the cover in landscape")
        XCTAssertEqual(start.maxY, cover.maxY, accuracy: 1, "Continue should end on the cover's bottom line")
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.exists, "No tab bar")
        XCTAssertLessThanOrEqual(text.maxY, bar.frame.minY, "The tab bar covers the description: \(text) vs \(bar.frame)")
    }

    /// More than three tags: three show (or as many as fit), then "+N"
    /// brings in the rest and "Less" puts them away.
    func testSeriesTagsCollapseToThree() {
        launch(["-demoServers", "-demoManyTags"])
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        poster.tap()
        let more = app.buttons["series.tags.more"]
        XCTAssertTrue(more.waitForExistence(slow: 10), "No +N after the tags:\n\(app.debugDescription)")
        let tags = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.tag.'"))
        let shown = tags.count
        XCTAssertLessThanOrEqual(shown, 3, "More than three tags before +N")
        XCTAssertGreaterThanOrEqual(shown, 1)
        XCTAssertTrue(more.label.hasSuffix("more tags"), more.label)
        XCTAssertEqual(more.frame.midY, tags.element(boundBy: 0).frame.midY, accuracy: 0.5, "+N isn't on the tags' line")
        let window: CGRect = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(more.frame.maxX, window.maxX - 16 + 0.5, "+N runs past the page margin: \(more.frame)")
        more.tap()
        let less = app.buttons["series.tags.less"]
        XCTAssertTrue(less.waitForExistence(slow: 5), "+N didn't show the rest")
        XCTAssertGreaterThan(tags.count, shown, "No more tags after +N")
        less.tap()
        XCTAssertTrue(more.waitForExistence(slow: 5), "Less didn't put the tags away")
        XCTAssertEqual(tags.count, shown)
    }

    /// The location line under the title shows only the server until
    /// tapped (John, 2026-12-21), then is a link to that server's library
    /// page, opened on the series' library (John, 2026-12-05).
    func testSeriesLocationOpensItsLibrary() {
        launch(["-demoServers"])
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        poster.tap()
        let location = app.buttons["series.location"]
        XCTAssertTrue(location.waitForExistence(slow: 10), "The location isn't a button:\n\(app.debugDescription)")
        XCTAssertTrue(location.label.hasPrefix("Demo "), location.label)
        XCTAssertFalse(location.label.contains("·"), "Starts with only the server: \(location.label)")
        location.tap()
        XCTAssertTrue(location.label.contains("·"), "Tap didn't show the library: \(location.label)")
        location.tap()
        let library = app.buttons["category.all"]
        XCTAssertTrue(library.waitForExistence(slow: 10), "The location didn't open the library:\n\(app.debugDescription)")
        XCTAssertEqual(library.value as? String, "selected")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(location.waitForExistence(slow: 5), "Back didn't return to the series")
    }

    /// The series page's Bookmarks start collapsed to their header (with
    /// the count); the whole 44 pt header opens and closes them.
    func testSeriesBookmarksCollapse() {
        launch(["-demoServers", "-demoFavorites", "-uiTestingTab", "favorites"])
        let poster = app.buttons["poster.1"]
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No favorite posters:\n\(app.debugDescription)")
        poster.tap()
        let header = app.descendants(matching: .any)["series.bookmarks"]
        XCTAssertTrue(header.waitForExistence(slow: 10), "No Bookmarks header:\n\(app.debugDescription)")
        let card = app.descendants(matching: .any)["series.bookmark.1-2.4"]
        XCTAssertFalse(card.exists, "Bookmarks should start collapsed")
        XCTAssertTrue(String(describing: header.value ?? "").hasPrefix("Collapsed"), "Header value: \(String(describing: header.value))")
        XCTAssertGreaterThanOrEqual(header.frame.height, 44, "Header target too short: \(header.frame)")
        header.tap()
        XCTAssertTrue(card.waitForExistence(slow: 5), "Tapping the header didn't show the bookmarks")
        XCTAssertEqual(header.value as? String, "Expanded")
        header.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: card)
        waitForExpectations(timeout: 5)
    }

    /// Chapter rows have no "…" (the long-press menu has every item); the
    /// download control holds the row's trailing end instead, its target
    /// the row's full height and at least 64 pt wide, beside the row's
    /// open button, never over it.
    func testChapterDownloadTargetIsTheRowsTrailingEnd() {
        launch(["-demoServers", "-downloadsDemo"])
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        poster.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.'")).firstMatch
        XCTAssertTrue(row.scrolledIntoView(in: app), "No chapter rows:\n\(app.debugDescription)")
        let chapterID = String(row.identifier.dropFirst("chapter.".count))
        XCTAssertFalse(app.descendants(matching: .any)["chapterOptions.\(chapterID)"].exists,
                       "Chapter rows still have a \"…\" button")
        let download = app.descendants(matching: .any).matching(identifier: "chapterDownload.\(chapterID)").firstMatch
        XCTAssertTrue(download.exists, "No download control for \(chapterID):\n\(app.debugDescription)")
        let rowFrame: CGRect = row.frame
        let target: CGRect = download.frame
        XCTAssertGreaterThanOrEqual(target.width, 64, "Download target too narrow: \(target)")
        XCTAssertEqual(target.height, rowFrame.height, accuracy: 1, "Download target isn't the row's height: \(target) vs \(rowFrame)")
        XCTAssertLessThanOrEqual(rowFrame.maxX, target.minX + 0.5, "The row and its download control overlap: \(rowFrame) \(target)")

        // The long press has the items the "…" had.
        row.press(forDuration: 1.2)
        let item = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.menu.' OR label == 'Mark as Read'")).firstMatch
        XCTAssertTrue(item.waitForExistence(slow: 5), "No long-press menu on a chapter row:\n\(app.debugDescription)")
    }

    func testFilterAndDisplayTabsClearTheGrabber() {
        launch(["-demoServers"])
        let library = tab("Library")
        XCTAssertTrue(library.waitForExistence(slow: 15), "No Library tab:\n\(app.debugDescription)")
        library.tap()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "No Demo Kavita:\n\(app.debugDescription)")
        server.tap()
        let open = app.buttons["library.options"]
        XCTAssertTrue(open.waitForExistence(slow: 10), "No Filter & Display button:\n\(app.debugDescription)")
        open.tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(slow: 5), "Filter & Display didn't open:\n\(app.debugDescription)")
        sleep(1)
        XCTAssertFalse(app.buttons["libraryOptions.done"].exists, "Filter & Display has no Done (John, 2026-12-01)")
        // The segments show where the track is (iOS 18 reports odd frames
        // for the control itself).
        let first: CGRect = tabs.buttons.element(boundBy: 0).frame
        let last: CGRect = tabs.buttons.element(boundBy: tabs.buttons.count - 1).frame
        // The sheet's own frame: on iOS 26 the header is a safe-area bar
        // with no background, so its frame is only the tabs.
        let sheet: CGRect = app.drawnFrame("libraryOptions.sheet")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Filter & Display sheet"
        shot.lifetime = .keepAlways
        add(shot)
        // The grabber is 5 pt tall, 5 pt under the sheet's top edge, and the
        // tabs keep clear headroom below it (they touched it at 20 pt, John
        // 2026-11-30).
        XCTAssertGreaterThanOrEqual(first.minY - sheet.minY, 26, "The tabs crowd the grabber: \(first) in \(sheet)")
        let grabber = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'grabber'")).firstMatch
        if grabber.exists {
            let g: CGRect = grabber.frame
            XCTAssertGreaterThanOrEqual(first.minY - g.maxY, 12, "No headroom under the grabber: \(g) \(first)")
        }
        // The first tab's options start right under the tabs, with no
        // scope card in between (it sat on an island, John 2026-11-30).
        let firstOption: CGRect = app.buttons["libraryFilter.status.any"].frame
        XCTAssertLessThanOrEqual(firstOption.minY - first.maxY, 90, "Space between the tabs and Status: \(first) \(firstOption)")
        // Centered in the sheet.
        let mid: CGFloat = (first.minX + last.maxX) / 2
        XCTAssertEqual(mid, sheet.midX, accuracy: 2, "The tabs aren't centered: \(first) … \(last) in \(sheet)")
        closeOptionsSheet(tabs)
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
    func testPagesStripFitsBetweenTheBarsInBothOrientations() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-readerDemo"])
        XCTAssertTrue(app.descendants(matching: .any)["reader.paged"].waitForExistence(slow: 15), "No reader")
        checkPagesStrip("portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        checkPagesStrip("landscape")
    }

    private func checkPagesStrip(_ orientation: String) {
        let window: CGRect = app.windows.firstMatch.frame
        let pages = app.buttons["reader.chrome.pages"]
        if !pages.exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(pages.waitForExistence(slow: 5), "No Pages button (\(orientation))")
        pages.tap()
        let panelElement = app.descendants(matching: .any)["reader.pagesPanel"].firstMatch
        let thumb = app.descendants(matching: .any)["reader.scrubber.page.0"]
        XCTAssertTrue(thumb.waitForExistence(slow: 5), "Pages didn't open (\(orientation))")
        sleep(1)
        let panel: CGRect = panelElement.frame
        // The panel element's frame takes in thumbnails scrolled off the
        // screen, so its sides come from the strip's scroll view, which
        // spans the panel's glass edge to edge.
        let strip: CGRect = panelElement.scrollViews.firstMatch.frame
        let top: CGRect = app.descendants(matching: .any)["reader.chrome"].firstMatch.frame
        let button: CGRect = pages.frame
        let first: CGRect = thumb.frame
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "pages-strip-\(orientation)"
        shot.lifetime = .keepAlways
        add(shot)
        // Between the bars, inside the window.
        XCTAssertGreaterThanOrEqual(panel.minY, top.maxY, "Pages runs under the top bar (\(orientation)): \(panel) \(top)")
        XCTAssertLessThanOrEqual(panel.maxY, button.minY, "Pages covers the page bar (\(orientation)): \(panel)")
        // Centered, at least the content margin from each edge (the line
        // the glass bars sit on), no wider than the bars' column on iPad.
        XCTAssertEqual(strip.minX - window.minX, window.maxX - strip.maxX, accuracy: 1,
                       "Pages isn't centered (\(orientation)): \(strip) in \(window)")
        XCTAssertGreaterThanOrEqual(strip.minX - window.minX, 16, "Pages runs into the edge (\(orientation)): \(strip)")
        // No wider than the bars' column: at most 700 pt on iPad (820 pt on
        // a window at least 1000 pt wide), between the safe areas on a
        // sideways iPhone (710 pt on a 17 Pro, so the iPad cap doesn't apply
        // there). The top bar's element frame is its contents (Close, the
        // title's words, any buttons), not its glass, so the column comes
        // from Close: the bars are centred and Close sits 2 pt inside the
        // column's start; the slack covers that and rounding.
        let close: CGRect = app.buttons["reader.chrome.close"].firstMatch.frame
        let barColumn = 2 * (window.midX - close.minX) + 6
        let iPadCap: CGFloat = window.width >= 1000 ? 821 : 701
        let column: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? min(barColumn, iPadCap) : barColumn
        XCTAssertLessThanOrEqual(strip.width, column,
                                 "Pages is wider than the bars' column (\(orientation)): \(strip) \(top)")
        // The current page's thumbnail is whole and inside the panel (half a
        // point for frame rounding: 309.0 vs 308.99999 on an iPhone 17 Pro).
        XCTAssertTrue(thumb.isHittable, "Current page isn't on screen (\(orientation))")
        XCTAssertGreaterThanOrEqual(first.minY, panel.minY - 0.5, "Thumbnail sticks out of the top (\(orientation))")
        XCTAssertLessThanOrEqual(first.maxY, panel.maxY + 0.5, "Thumbnail sticks out of the bottom (\(orientation))")
        XCTAssertGreaterThanOrEqual(first.minX, strip.minX - 0.5, "Thumbnail clipped (\(orientation)): \(first) \(strip)")
        XCTAssertLessThanOrEqual(first.maxX, strip.maxX + 0.5, "Thumbnail clipped (\(orientation)): \(first) \(strip)")
        XCTAssertLessThanOrEqual(strip.maxX, window.maxX)
        // A tap on the page above it closes it, the bars stay.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: (top.maxY + panel.minY) / 2)).tap()
        XCTAssertTrue(thumb.waitForNonExistence(timeout: 5), "A tap outside didn't close Pages (\(orientation))")
        XCTAssertTrue(pages.exists, "The tap that closed Pages also hid the bars (\(orientation))")
    }

    /// A library's poster grid: posters grow to fill the row, so the gap
    /// between them stays the spacing token (12 pt, Large 16 pt) instead of
    /// taking the spare width (a 70 pt gap between two Large posters on a
    /// 402 pt iPhone, John 2026-11-30), and the last column ends at the
    /// margin. Both poster sizes, both orientations.
    func testPosterGridGapsStayTheSpacing() {
        for large in [false, true] {
            XCUIDevice.shared.orientation = .portrait
            launch(["-demoServers"] + (large ? ["-largePosters"] : []))
            let library = tab("Library")
            XCTAssertTrue(library.waitForExistence(slow: 15), "No Library tab:\n\(app.debugDescription)")
            library.tap()
            let server = app.buttons["library.server.Demo Kavita"]
            XCTAssertTrue(server.waitForExistence(slow: 10), "No Demo Kavita:\n\(app.debugDescription)")
            server.tap()
            let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters in the library")
            checkPosterRow(large: large, orientation: "portrait")
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            checkPosterRow(large: large, orientation: "landscape")
            app.terminate()
        }
    }

    private func checkPosterRow(large: Bool, orientation: String) {
        sleep(1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Library grid \(large ? "Large" : "Grid") \(orientation)"
        shot.lifetime = .keepAlways
        add(shot)
        let window: CGRect = app.windows.firstMatch.frame
        let frames: [CGRect] = app.frames(withIdentifierPrefix: "poster.", type: .button)
            // The cover on screen: the button also holds the title under it
            // (the whole cell opens the series), which can run below the
            // window in iPhone landscape with Large posters.
            .filter { $0.width > 0 && $0.minY >= window.minY && $0.minY + $0.width * 1.5 <= window.maxY }
        guard let top = frames.map(\.minY).min() else { return XCTFail("No visible posters (\(orientation))") }
        let row = frames.filter { abs($0.minY - top) < 2 }.sorted { $0.minX < $1.minX }
        guard row.count > 1 else { return XCTFail("One poster per row (\(orientation)): \(row)") }
        let spacing: CGFloat = large ? 16 : 12
        for (a, b) in zip(row, row.dropFirst()) {
            let gap: CGFloat = b.minX - a.maxX
            XCTAssertGreaterThanOrEqual(gap, spacing - 1, "Posters overlap or touch (\(orientation)): \(a) \(b)")
            XCTAssertLessThanOrEqual(gap, spacing + 3, "Gap of \(gap) pt between posters (\(orientation)): \(a) \(b)")
            XCTAssertEqual(a.width, b.width, accuracy: 0.5, "Posters differ in width (\(orientation))")
        }
        // The last column ends at the side margin (16-20 pt), not inside it
        // (landscape adds the safe area on a phone, so only the floor).
        let trailing: CGFloat = window.maxX - row.last!.maxX
        XCTAssertGreaterThanOrEqual(trailing, 15, "The last column runs into the margin (\(orientation)): \(row.last!)")
        if orientation == "portrait" {
            XCTAssertLessThanOrEqual(trailing, 21, "Spare width after the last column (\(orientation)): \(trailing) pt")
        }
    }

    /// A reading-list entry's "…" (go to the series): the row's trailing
    /// end, full height, out to the card's edge, on a row that fills its
    /// card (a capped row left the "…" mid-card on an iPad).
    func testReadingListOptionsTargetReachesTheCardEdge() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers"])
        let library = tab("Library")
        XCTAssertTrue(library.waitForExistence(slow: 15), "No Library tab:\n\(app.debugDescription)")
        library.tap()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "No Demo Kavita:\n\(app.debugDescription)")
        server.tap()
        let link = app.descendants(matching: .any)["library.collections.readingList"].firstMatch
        let more = app.descendants(matching: .any)["library.more"].firstMatch
        // By coordinate: iOS 18 can't bring the bar's "…" menu button into
        // view for a tap ("failed to scroll to visible"), though it is.
        if !link.waitForExistence(slow: 3), more.exists {
            more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(link.waitForExistence(slow: 5), "No Reading Lists link:\n\(app.debugDescription)")
        link.tap()
        let list = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'collection.'")).firstMatch
        XCTAssertTrue(list.waitForExistence(slow: 10), "No reading lists:\n\(app.debugDescription)")
        list.tap()
        let entry = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'readingList.entry.'")).firstMatch
        let series = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'readingList.series.'")).firstMatch
        XCTAssertTrue(series.waitForExistence(slow: 10), "No reading-list entries:\n\(app.debugDescription)")
        let row: CGRect = entry.frame
        let target: CGRect = series.frame
        let window: CGRect = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(target.width, 64, "Target too narrow: \(target)")
        XCTAssertEqual(target.height, row.height, accuracy: 1, "Target isn't the row's height: \(target) vs \(row)")
        XCTAssertLessThanOrEqual(row.maxX, target.minX + 0.5, "The entry and its \"…\" overlap: \(row) \(target)")
        // The card's edge is the screen margin (16 or 20 pt).
        XCTAssertGreaterThanOrEqual(target.maxX, window.maxX - 20.5, "Target stops short of the card's edge: \(target) in \(window)")
        // A tap near the far corner goes to the series.
        series.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)).tap()
        XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(slow: 5), "The \"…\" didn't open the series")
    }

    // MARK: Large canvas (a window at least 1000 pt wide, LargeCanvas)

    /// The window is a large canvas: a 13-inch iPad either way up, an iPad
    /// mini in landscape.
    private var isLargeCanvas: Bool { app.windows.firstMatch.frame.width >= 1000 }

    /// On a large canvas the series page's chapter rows keep to the 700 pt
    /// form column on the content margin, like Settings' forms (rows were
    /// 888 pt on a 13-inch iPad).
    func testSeriesChaptersKeepToTheFormColumnOnALargeCanvas() {
        XCUIDevice.shared.orientation = .portrait
        openSeries()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(slow: 10), "No chapter rows:\n\(app.debugDescription)")
        let frame: CGRect = row.frame
        let cover: CGRect = app.descendants(matching: .any)["series.cover"].firstMatch.frame
        // The rows sit on the content margin, the cover's edge.
        XCTAssertEqual(frame.minX, cover.minX, accuracy: 1, "The chapter rows aren't on the content margin: \(frame), cover \(cover)")
        if isLargeCanvas {
            XCTAssertLessThanOrEqual(frame.maxX - frame.minX, 701, "The chapter rows are wider than the form column: \(frame)")
        }
    }

    /// The library's sort panel shows every field without scrolling, each a
    /// 44 pt target inside the window; on iPad the Filter & Display tabs are
    /// at least 36 pt tall.
    func testSortPanelShowsEveryField() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers"])
        tab("Library").tap()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "No Demo Kavita:\n\(app.debugDescription)")
        server.tap()
        let sort = app.buttons["library.sort.menu"]
        XCTAssertTrue(sort.waitForExistence(slow: 10))
        sort.tap()
        let window: CGRect = app.windows.firstMatch.frame
        for key in ["titleAscending", "authorAscending", "recentlyUpdated", "recentlyAdded", "recentlyRead", "random"] {
            let field = app.buttons["library.sort.\(key)"]
            XCTAssertTrue(field.waitForExistence(slow: 5), "No \(key):\n\(app.debugDescription)")
            XCTAssertTrue(field.isHittable, "\(key) needs a scroll to reach")
            XCTAssertGreaterThanOrEqual(field.frame.height, 44 - 0.01, "\(key) is a short target: \(field.frame)")
            XCTAssertTrue(window.contains(field.frame), "\(key) leaves the window: \(field.frame)")
        }
        app.closePopover(app.buttons["library.sort.random"])
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        app.buttons["library.options"].tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(slow: 5), "Filter & Display didn't open")
        sleep(1)
        let segment: CGRect = tabs.buttons.element(boundBy: 0).frame
        XCTAssertGreaterThanOrEqual(segment.height, 36, "The tabs are short on iPad: \(segment)")
    }

    /// Small controls take a 44 pt tall touch: the Sort icon in
    /// Collection's bar, and a series' tag chips (34 pt).
    func testSmallControlsAreFullTargets() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoFavorites"])
        tab("Collection").tap()
        let sort = app.buttons["favorites.sort.menu"]
        XCTAssertTrue(sort.waitForExistence(slow: 10), "No Sort:\n\(app.debugDescription)")
        // Alone in the bar (iPhone) Sort is the system's own button, whose
        // frame is 36 pt but whose touch is larger (docs/DESIGN_GUIDE.md).
        sort.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: 20)).tap()
        XCTAssertTrue(app.buttons["Random"].firstMatch.waitForExistence(slow: 5), "Sort is a short target: \(sort.frame)")
        app.terminate()
        openSeries()
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'series.tag.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(slow: 10), "No tag chips")
        XCTAssertGreaterThanOrEqual(chip.frame.height, 44 - 0.01, "A tag chip's touch is short: \(chip.frame)")
    }

    /// Between two lines of poster title at footnote and at caption size.
    /// Titles draw in Pretendard (`AppFont`), whose line is 1.19 em: two
    /// lines of footnote (13 pt) are about 31.5 pt, two of caption (12 pt)
    /// about 29 pt. (It was 32 for SF, whose lines are taller.)
    private static let titleStepHeight: CGFloat = 30

    /// On a large canvas the default Grid's posters are at least 175 pt wide
    /// and their titles a step larger; elsewhere they don't change.
    func testLargeCanvasPostersAndTitles() {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(1)
            launch(["-demoServers", "-demoFavorites"])
            let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
            sleep(1)
            let title = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.title.'")).firstMatch
            let posterFrame: CGRect = poster.frame
            let titleFrame: CGRect = title.frame
            if isLargeCanvas {
                XCTAssertGreaterThanOrEqual(posterFrame.width, 175, "Default posters are small (\(orientation.rawValue)): \(posterFrame)")
                XCTAssertGreaterThan(titleFrame.height, Self.titleStepHeight, "Poster titles didn't step up (\(orientation.rawValue)): \(titleFrame)")
            } else {
                XCTAssertLessThanOrEqual(titleFrame.height, Self.titleStepHeight, "Poster titles grew on a small window (\(orientation.rawValue)): \(titleFrame)")
            }
            app.terminate()
        }
    }

    /// Home's Pick Up Again row: series left 70 and 100 days ago, on the
    /// other rows' leading line, and Customize Home can hide it.
    func testPickUpAgainRowOnHome() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoPickUpAgain"])
        let shelf = app.staticTexts["shelf.pickUpAgain"], updated = app.staticTexts["shelf.recentlyUpdated"]
        XCTAssertTrue(updated.waitForExistence(slow: 15), "Home never loaded")
        XCTAssertTrue(shelf.exists, "No Pick Up Again row:\n\(app.debugDescription)")
        XCTAssertLessThan(shelf.frame.minY, updated.frame.minY, "Pick Up Again should come before Recently Updated")
        XCTAssertEqual(shelf.frame.minX, updated.frame.minX, accuracy: 0.5, "Pick Up Again is off the rows' leading line")
        keep("home-pick-up-again-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        keep("home-pick-up-again-landscape")
        XCUIDevice.shared.orientation = .portrait
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private var todayKey: String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: Date())
    }

    /// Collection > Stats (2026-12-06): the range tabs start on the tiles'
    /// leading line; a day with reading opens that day's titles in the
    /// order they were read, and a title opens its series. -demoHistory
    /// reads series 1 and then 2 today.
    func testStatsCalendarOpensADay() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoHistory", "-uiTestingTab", "stats"])
        let any = app.descendants(matching: .any)
        let week = any["stats.range.week"]
        XCTAssertTrue(week.waitForExistence(slow: 15), "No range tabs on Stats:\n\(app.debugDescription)")
        keep("stats-month-portrait")
        let tiles: CGRect = any["stats.today"].frame
        let ranges: CGRect = any["stats.ranges"].frame
        XCTAssertEqual(ranges.minX, tiles.minX, accuracy: 1, "Range tabs off the tiles' leading line: \(ranges) vs \(tiles)")

        week.tap()
        let today = app.buttons["stats.day.\(todayKey)"]
        XCTAssertTrue(today.waitForExistence(slow: 5), "Today isn't a button on the calendar:\n\(app.debugDescription)")
        app.swipeUp()
        keep("stats-week-calendar-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        keep("stats-week-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)

        // Clear of the iPad tab menu too: on an iPad mini the week's last
        // days sit under its trailing end, where a tap opens Home.
        let menu = app.descendants(matching: .any)["ipadMenu.tabs"]
        for _ in 0..<8 where !today.isHittable || (menu.exists && today.frame.maxY > menu.frame.minY) { app.swipeUp() }
        keep("stats-week-days-portrait")
        today.tap()
        let first = any["stats.day.series.1"], second = any["stats.day.series.2"]
        XCTAssertTrue(first.waitForExistence(slow: 8), "Series 1 isn't listed for today:\n\(app.debugDescription)")
        XCTAssertTrue(second.exists, "Series 2 isn't listed for today")
        XCTAssertLessThan(first.frame.minY, second.frame.minY, "Titles aren't in the order they were read")
        XCTAssertTrue(any["stats.day.totals"].exists, "No totals line on the day")
        keep("stats-day-portrait")
        first.tap()
        XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(slow: 10), "The title didn't open its series")
    }

    /// Settings > History and Privacy > Clear History & Stats: opens with only History List on
    /// over All Time; Clear asks with Cancel, then History is empty and the
    /// reading time is still there.
    func testClearHistoryKeepsReadingTimeByDefault() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoHistory", "-uiTestingTab", "settings"])
        let any = app.descendants(matching: .any)
        // The row is on Settings > History and Privacy.
        let page = any["settings.historyPrivacy"]
        _ = page.waitForExistence(timeout: 15)
        for _ in 0..<12 where !page.exists || !page.isHittable { app.swipeUp() }
        XCTAssertTrue(page.exists, "No History and Privacy row in Settings:\n\(app.debugDescription)")
        page.tap()
        let row = any["settings.clearHistory"]
        _ = row.waitForExistence(timeout: 8)
        for _ in 0..<12 where !row.exists || !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.exists, "No Clear History & Stats row in Settings:\n\(app.debugDescription)")
        row.tap()

        let history = app.switches["clearHistory.history"], time = app.switches["clearHistory.readingTime"]
        XCTAssertTrue(history.waitForExistence(timeout: 8), "Clear History & Stats didn't open:\n\(app.debugDescription)")
        XCTAssertEqual(history.value as? String, "1", "History List should start on")
        XCTAssertEqual(time.value as? String, "0", "Reading Time should start off")
        XCTAssertTrue(app.staticTexts["All Time"].exists, "Time Range should start on All Time")
        keep("clear-history-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        keep("clear-history-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)

        any["clearHistory.clear"].tap()
        let confirm = app.alerts.firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Clear didn't ask first")
        XCTAssertTrue(confirm.buttons["Cancel"].exists, "No Cancel in the confirmation")
        keep("clear-history-confirm")
        confirm.buttons.matching(NSPredicate(format: "label == %@", "Clear")).firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Not back on History and Privacy after clearing")

        tab("Collection").tap()
        app.openCollectionSection("history")
        sleep(1)
        XCTAssertFalse(any["history.1"].exists, "History still lists series 1")
        keep("clear-history-after")
        app.openCollectionStats()
        let read = any["stats.range.time"]
        XCTAssertTrue(read.waitForExistence(timeout: 8), "No Time Read tile:\n\(app.debugDescription)")
        XCTAssertFalse(read.label.contains("0 min"), "Reading time was cleared too: \(read.label)")
    }

    /// Home's At a Glance row (HOM-16): one line under Continue Reading, on
    /// the rows' leading line, at most half a Continue Reading card tall
    /// (John, 2026-12-20), and it opens Stats.
    func testHomeGlanceRow() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoContinueReading", "-demoHistory", "-demoGoals", "-continueReadingStyle", "card"])
        let any = app.descendants(matching: .any)
        let glance = app.buttons["home.glance"]
        XCTAssertTrue(glance.waitForExistence(slow: 15), "No At a Glance row on Home:\n\(app.debugDescription)")
        XCTAssertTrue(glance.label.contains("of 30 min today"), "The daily goal is missing: \(glance.label)")
        let card = any.matching(NSPredicate(format: "identifier MATCHES 'continueCard\\\\.[0-9]+'")).firstMatch
        XCTAssertTrue(card.exists, "No Continue Reading card")
        XCTAssertLessThanOrEqual(glance.frame.height, card.frame.height / 2, "Taller than half a card")
        XCTAssertGreaterThan(glance.frame.minY, card.frame.maxY, "Should sit under Continue Reading")
        XCTAssertEqual(glance.frame.minX, app.staticTexts["shelf.continueReading"].frame.minX, accuracy: 1,
                       "Off the rows' leading line")
        keep("home-glance-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        keep("home-glance-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        glance.tap()
        XCTAssertTrue(any["stats.goals.daily"].waitForExistence(slow: 8), "At a Glance didn't open Stats")
    }

    /// HOM-16: in a recap's season the At a Glance row adds the recap as a
    /// second chip on the glance's line, and it opens the recap page.
    func testHomeRecapChip() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoContinueReading", "-demoHistory", "-demoGoals", "-yearInReview",
                "-continueReadingStyle", "card"])
        let any = app.descendants(matching: .any)
        let glance = app.buttons["home.glance"], recap = app.buttons["home.recap"]
        XCTAssertTrue(recap.waitForExistence(slow: 15), "No recap chip on Home:\n\(app.debugDescription)")
        XCTAssertTrue(glance.exists, "No At a Glance chip")
        XCTAssertEqual(recap.frame.midY, glance.frame.midY, accuracy: 1, "The recap is off the glance's line")
        XCTAssertGreaterThan(recap.frame.minX, glance.frame.maxX, "The recap should follow the glance")
        keep("home-recap")
        recap.tap()
        XCTAssertTrue(any["stats.year.time"].waitForExistence(slow: 8), "The recap chip didn't open the recap")
    }

    /// Reading goals (FAV-15): the cards sit under the first tiles on
    /// their leading line, in both orientations.
    func testStatsGoals() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoHistory", "-demoGoals", "-uiTestingTab", "stats"])
        let any = app.descendants(matching: .any)
        let daily = any["stats.goals.daily"], yearly = any["stats.goals.yearly"]
        XCTAssertTrue(daily.waitForExistence(slow: 15), "No daily goal card on Stats:\n\(app.debugDescription)")
        XCTAssertTrue(yearly.exists, "No yearly goal card")
        XCTAssertEqual(daily.frame.minX, any["stats.footnote"].frame.minX, accuracy: 1, "Goals off the page's leading line")
        XCTAssertLessThan(daily.frame.maxY, any["stats.range.week"].frame.minY, "Goals should be above the range tabs")
        keep("stats-goals-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        keep("stats-goals-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)

        // Goals page (FAV-28): the cards, this year's path and the weeks,
        // on the cards' leading line, then the row to change them.
        openMoreStats("goals")
        let path = any["stats.goals.path"], weeks = any["stats.goals.weeks"]
        XCTAssertTrue(path.waitForExistence(slow: 8), "No yearly path on Goals:\n\(app.debugDescription)")
        XCTAssertTrue(weeks.exists, "No weeks chart on Goals")
        XCTAssertLessThan(path.frame.maxY, weeks.frame.minY, "The weeks should be under the path")
        XCTAssertEqual(path.frame.minX, any["stats.goals.daily"].frame.minX, accuracy: 1, "Path off the cards' leading line")
        keep("stats-goals-page-portrait")
        let change = app.buttons["stats.goals.change"]
        for _ in 0..<6 where !change.isHittable { app.swipeUp() }
        change.tap()
        XCTAssertTrue(app.descendants(matching: .any)["goals.daily"].waitForExistence(slow: 8), "Change Goals didn't open the goals")
    }

    /// Achievements (FAV-27) behind More Stats: a card per ladder, Time
    /// Read first with its first step reached by the demo's reading; under
    /// them the hidden stats reached as Secret (FAV-16), on the cards'
    /// leading line: Marathon, Webtoon Distance and Time Traveler are reached
    /// by the demo's long sitting; Night Owl isn't, so it isn't there at all, and
    /// Stats itself has no Hidden Stats.
    func testStatsAchievements() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoHistory", "-demoHiddenStats", "-uiTestingTab", "stats"])
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["stats.more"].waitForExistence(slow: 15), "No More Stats on Stats:\n\(app.debugDescription)")
        XCTAssertFalse(any["stats.hiddenStats"].exists, "Hidden Stats should be on Achievements")
        openMoreStats("achievements")
        let time = any["stats.achievement.timeRead"], hidden = any["stats.hiddenStats"]
        XCTAssertTrue(time.waitForExistence(slow: 8), "No Time Read ladder:\n\(app.debugDescription)")
        XCTAssertTrue(time.label.contains("Time Read") && time.label.contains("1h"), "Time Read should show its first step: \(time.label)")
        XCTAssertTrue(any["stats.achievement.streak"].exists, "No Days in a Row ladder")
        keep("stats-achievements-portrait")
        XCTAssertTrue(hidden.exists, "No Secret group:\n\(app.debugDescription)")
        XCTAssertEqual(hidden.frame.minX, time.frame.minX, accuracy: 1, "Secret off the cards' leading line")
        XCTAssertLessThan(time.frame.maxY, hidden.frame.minY, "Secret should be under the ladders")
        let cardWidth = time.frame.width
        // Firsts: manga and comics and three languages in the demo reading.
        let firsts = any["stats.firsts"]
        for _ in 0..<4 where !firsts.isHittable { app.swipeUp() }
        XCTAssertTrue(firsts.label.contains("Manga and Comics") && firsts.label.contains("Korean"),
                      "Firsts should list the format and the languages: \(firsts.label)")
        XCTAssertEqual(firsts.frame.width, cardWidth, accuracy: 1, "Firsts isn't as wide as the ladders")
        keep("stats-firsts-portrait")
        // Up until the tiles are in the upper half (they are drawn lazily).
        for _ in 0..<8 where hidden.frame.minY > app.frame.height / 2 { app.swipeUp() }
        let marathon = any["stats.hidden.marathon"], nightOwl = any["stats.hidden.nightOwl"]
        XCTAssertTrue(marathon.waitForExistence(slow: 5), "No Marathon tile")
        XCTAssertTrue(marathon.label.contains("Marathon"), "Marathon should be unlocked: \(marathon.label)")
        XCTAssertFalse(nightOwl.exists, "Night Owl shows before it is reached")
        let distance = any["stats.hidden.webtoonDistance"]
        XCTAssertTrue(distance.exists && distance.label.contains("Webtoon Distance"), "No Webtoon Distance tile")
        let traveler = any["stats.hidden.timeTraveler"]
        XCTAssertTrue(traveler.exists && traveler.label.contains("years"), "No Time Traveler tile")
        keep("stats-hidden-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        keep("stats-achievements-landscape")
        XCUIDevice.shared.orientation = .portrait
    }

    /// More Stats (FAV-26): the rows sit under Most Read, and Reading
    /// Patterns opens on its own page, on the range tabs' leading line:
    /// Days of the Week and Time of Day (the demo reading is at 9 and 12).
    func testStatsReadingPatterns() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoHistory", "-uiTestingTab", "stats"])
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["stats.more"].waitForExistence(slow: 15), "No More Stats on Stats:\n\(app.debugDescription)")
        XCTAssertLessThan(any["stats.mostRead"].frame.maxY, any["stats.more"].frame.minY, "More Stats should be under Most Read")
        XCTAssertFalse(any["stats.weekdays"].exists, "Reading Patterns should be behind More Stats")
        for _ in 0..<8 where !app.buttons["stats.more.allTime"].isHittable { app.swipeUp() }
        keep("stats-more-portrait")
        openMoreStats("patterns")
        let weekdays = any["stats.weekdays"], ranges = any["stats.ranges"]
        XCTAssertTrue(weekdays.waitForExistence(slow: 8), "No Days of the Week:\n\(app.debugDescription)")
        XCTAssertEqual(weekdays.frame.minX, ranges.frame.minX, accuracy: 1, "Days of the Week off the range tabs' leading line")
        XCTAssertLessThan(ranges.frame.maxY, weekdays.frame.minY, "Days of the Week should be under the range tabs")
        XCTAssertTrue(any["stats.books.wordsPace"].exists, "No Words a Minute in Books")
        keep("stats-patterns-books")
        XCTAssertTrue(any["stats.dayParts"].exists, "No Time of Day")
        XCTAssertTrue(any["stats.pattern.morning"].exists, "No Morning bar")
        let hours = any["stats.weekdayHours"]
        XCTAssertTrue(hours.exists, "No Weekday by Hour")
        XCTAssertEqual(hours.frame.minX, ranges.frame.minX, accuracy: 1, "Weekday by Hour off the leading line")
        XCTAssertLessThan(any["stats.dayParts"].frame.maxY, hours.frame.minY, "Weekday by Hour should be under the lists")
        // Up until the lists are in the upper half, for the screenshots.
        for _ in 0..<8 where weekdays.frame.minY > app.frame.height / 2 { app.swipeUp() }
        keep("stats-patterns-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        for _ in 0..<8 where weekdays.frame.minY > app.frame.height / 2 { app.swipeUp() }
        keep("stats-patterns-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        // Weekday by Hour whole on screen, for its hour labels.
        for _ in 0..<8 where hours.frame.maxY > app.frame.height * 0.75 { app.swipeUp() }
        keep("stats-weekday-hours")
    }

    /// What You Read (FAV-14, FAV-26), behind More Stats: Authors under
    /// Genres on the same leading line.
    func testStatsWhatYouRead() {
        XCUIDevice.shared.orientation = .portrait
        // Hidden stats' sitting 45 days ago gives the log enough weeks for a pace.
        launch(["-demoServers", "-demoHistory", "-demoHiddenStats", "-demoAuthors", "-uiTestingTab", "stats"])
        let any = app.descendants(matching: .any)
        openMoreStats("whatYouRead")
        // All: a calendar month can start after the demo's two weeks.
        app.buttons["stats.range.all"].tap()
        let authors = any["stats.authors"], genres = any["stats.genres"]
        XCTAssertTrue(authors.waitForExistence(slow: 8), "No Authors on What You Read:\n\(app.debugDescription)")
        XCTAssertEqual(authors.frame.minX, genres.frame.minX, accuracy: 1, "Authors off Genres' leading line")
        XCTAssertLessThan(genres.frame.maxY, authors.frame.minY, "Authors should be under Genres")
        // Series Read, Time on Top 1 and Time on Top 3 over them.
        let topSeries = any["stats.variety.top1"], topThree = any["stats.variety.top3"]
        XCTAssertTrue(any["stats.variety.series"].label.contains("5"), "Series Read should count the demo's five")
        XCTAssertTrue(topSeries.exists && topThree.exists, "No Time on Top 1 or Time on Top 3")
        XCTAssertLessThan(topThree.frame.maxY, genres.frame.minY, "Time on Top 3 should be over Genres")
        keep("stats-variety")
        // This Week vs Last Week, only while the range is this week
        // (today's reading is always this week's).
        let compare = any["stats.weekCompare"], ranges = any["stats.ranges"]
        XCTAssertFalse(compare.exists, "This Week vs Last Week shows under All")
        app.buttons["stats.range.week"].tap()
        XCTAssertTrue(compare.waitForExistence(slow: 5), "No This Week vs Last Week")
        XCTAssertEqual(compare.frame.minX, ranges.frame.minX, accuracy: 1, "This Week vs Last Week off the leading line")
        XCTAssertLessThan(ranges.frame.maxY, compare.frame.minY, "This Week vs Last Week should sit under the range tabs")
        keep("stats-week-compare")
        app.buttons["stats.range.all"].tap()
        // Status and Release Years over Authors.
        let statuses = any["stats.statuses"], decades = any["stats.decades"]
        XCTAssertTrue(statuses.exists && decades.exists, "No Status or Release Years")
        XCTAssertLessThan(statuses.frame.maxY, decades.frame.minY, "Release Years should be under Status")
        XCTAssertLessThan(decades.frame.maxY, authors.frame.minY, "Authors should be under Release Years")
        for _ in 0..<8 where statuses.frame.minY > app.frame.height / 2 { app.swipeUp() }
        keep("stats-release")
        // The Reading tile, under the lists, lists its series last read first.
        let reading = app.buttons["stats.reading"]
        for _ in 0..<12 where !reading.isHittable { app.swipeUp() }
        XCTAssertLessThan(authors.frame.maxY, reading.frame.minY, "The Reading tile should be under the lists")
        // Finished by Library under the tiles: series 6 of the 90.
        let library = any["stats.finishedByLibrary"], all = any.matching(NSPredicate(format: "identifier BEGINSWITH 'stats.split.finished.' AND identifier ENDSWITH '.all'")).firstMatch
        XCTAssertTrue(library.waitForExistence(slow: 8), "No Finished by Library")
        XCTAssertEqual(all.value as? String, "1 of 90", "All should count one finished series of 90")
        XCTAssertLessThan(reading.frame.maxY, library.frame.minY, "Finished by Library should be under the tiles")
        for _ in 0..<6 where library.frame.maxY > app.frame.height * 0.85 { app.swipeUp() }
        keep("stats-all-your-series")
        for _ in 0..<6 where !reading.isHittable { app.swipeDown() }
        reading.tap()
        XCTAssertTrue(any["stats.state.reading"].waitForExistence(slow: 8), "Reading didn't open its list")
        let rows = any.matching(NSPredicate(format: "identifier BEGINSWITH 'stats.state.series.'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(slow: 5), "No series under Reading")
        let backlog = any["stats.state.backlog"]
        XCTAssertTrue(backlog.exists && backlog.label.contains("At your usual pace"), "No chapters left over the list")
        XCTAssertLessThan(backlog.frame.maxY, rows.firstMatch.frame.minY, "Chapters left should be over the list")
        keep("stats-state-reading")
        // % Read puts series 4 (6 of 7 chapters) over series 1 (3 of 4).
        let first = any["stats.state.series.1"], fourth = any["stats.state.series.4"]
        XCTAssertLessThan(first.frame.minY, fourth.frame.minY, "The list should start last read first")
        app.buttons["stats.state.order.percentRead"].tap()
        for _ in 0..<10 where fourth.frame.minY > first.frame.minY { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertLessThan(fourth.frame.minY, first.frame.minY, "% Read didn't sort most read first")
        keep("stats-state-percent-read")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(authors.waitForExistence(slow: 8), "Back didn't return to What You Read")
        // Up until the list is in the upper half, for the screenshots.
        for _ in 0..<8 where authors.frame.minY > app.frame.height / 2 { app.swipeUp() }
        keep("stats-what-you-read-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        for _ in 0..<8 where authors.frame.minY > app.frame.height / 2 { app.swipeUp() }
        keep("stats-what-you-read-landscape")
        XCUIDevice.shared.orientation = .portrait
    }

    /// The same screens in Dark, for the screenshots; the month's calendar
    /// sits over Most Read and All has only bars, What You Read keeps All, and a
    /// Most Read row opens a series. All, because a calendar year or month
    /// can start after the demo's two weeks of reading.
    func testStatsAllInDark() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-demoServers", "-demoHistory", "-uiTestingTab", "stats", "-uiTestingAppearance", "dark"])
        let any = app.descendants(matching: .any)
        let all = any["stats.range.all"]
        XCTAssertTrue(all.waitForExistence(slow: 15), "No range tabs on Stats:\n\(app.debugDescription)")
        let today = app.buttons["stats.day.\(todayKey)"]
        XCTAssertTrue(today.exists, "Today isn't on the month's calendar")
        XCTAssertLessThan(today.frame.maxY, any["stats.mostRead"].frame.minY, "The calendar should be over Most Read")
        XCTAssertLessThan(any["stats.more"].frame.maxY, any["stats.footnote"].frame.minY, "The footnote should be last")
        keep("stats-month-dark")
        app.swipeUp()
        keep("stats-month-days-dark")
        all.tap()
        XCTAssertTrue(today.waitForNonExistence(timeout: 8), "All still shows a calendar")
        XCTAssertTrue(any["stats.chart"].exists, "No bars under All")
        keep("stats-all-dark")
        // Most Read, under the chart: over All series 2 (120 min)
        // leads series 1 (67 min); a row opens its series.
        let top = any["stats.mostRead.2"], next = any["stats.mostRead.1"]
        XCTAssertTrue(top.waitForExistence(slow: 5), "Series 2 isn't under Most Read:\n\(app.debugDescription)")
        XCTAssertLessThan(top.frame.minY, next.frame.minY, "Most Read isn't most time first")
        let more: CGRect = any["stats.more"].frame
        XCTAssertLessThan(any["stats.mostRead"].frame.maxY, more.minY, "More Stats should be under Most Read")
        XCTAssertEqual(more.minX, any["stats.mostRead"].frame.minX, accuracy: 1, "More Stats off Most Read's leading line")
        for _ in 0..<12 where !top.isHittable { app.swipeUp() }
        keep("stats-most-read-dark")

        // What You Read opens on All: Mystery (series 2 and 5, 152
        // min) leads Comedy (series 1 and 4, 112 min).
        openMoreStats("whatYouRead")
        XCTAssertTrue(any["stats.range.all"].isSelected, "What You Read should open on the range picked last")
        let mystery = any["stats.facet.genre.mystery"], comedy = any["stats.facet.genre.comedy"]
        XCTAssertTrue(mystery.waitForExistence(slow: 8), "Mystery isn't under Genres:\n\(app.debugDescription)")
        XCTAssertLessThan(mystery.frame.minY, comedy.frame.minY, "Genres aren't most time first")
        XCTAssertTrue(any["stats.facet.tag.demo"].exists, "Demo isn't under Tags")
        keep("stats-what-you-read-dark")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(top.waitForExistence(slow: 8), "Back didn't return to Stats")
        for _ in 0..<12 where !top.isHittable { app.swipeUp() }
        top.tap()
        XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(slow: 10), "Most Read didn't open the series")
    }

    /// Scrolls Collection > Stats to a More Stats row and opens its page.
    private func openMoreStats(_ page: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons["stats.more.\(page)"]
        XCTAssertTrue(row.waitForExistence(slow: 15), "No \(page) row under More Stats:\n\(app.debugDescription)",
                      file: file, line: line)
        // How far down it is depends on the day: early in a month it sat under
        // the tab bar, which got the tap.
        row.scrolledIntoView(in: app)
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["stats.page.\(page)"].waitForExistence(slow: 8),
                      "The \(page) page didn't open", file: file, line: line)
    }
}
