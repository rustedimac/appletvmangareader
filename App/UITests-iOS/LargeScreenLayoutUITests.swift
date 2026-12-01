import XCTest

/// IOS-31: sizes and targets John found wrong on a 13-inch iPad
/// (2026-11-29). Run on an iPhone, an iPad Pro 13-inch and an iPad mini.
///
/// - The welcome's column is centered, not at the leading side with a third
///   of the screen empty.
/// - The series page's "…" button is as tall as Favorite beside it.
/// - A chapter row's "…" target is the trailing end of the row: full row
///   height, at least 64 pt wide, out to the card's edge.
/// - The Sort & View sheet's tabs sit below the grabber, not over it.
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
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home")
        poster.tap()
        XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(timeout: 10), "No series page")
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    /// The Library tab in the bottom bar, the iPad top bar or the sidebar.
    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.waitForExistence(timeout: 15) { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    func testWelcomeColumnIsCenteredInBothOrientations() {
        XCUIDevice.shared.orientation = .portrait
        launch(["-welcome"])
        let title = app.staticTexts["welcome.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "No welcome:\n\(app.debugDescription)")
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

    func testSeriesMoreButtonMatchesItsNeighbours() {
        openSeries()
        let favorite: CGRect = app.buttons["series.favorite"].frame
        let more = app.buttons["series.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "No More button:\n\(app.debugDescription)")
        let frame: CGRect = more.frame
        XCTAssertEqual(frame.height, favorite.height, accuracy: 0.5,
                       "More is \(frame.height) pt tall beside Favorite at \(favorite.height) pt")
        XCTAssertEqual(frame.midY, favorite.midY, accuracy: 0.5, "More isn't on Favorite's line")
        XCTAssertGreaterThanOrEqual(frame.width, frame.height, "More is narrower than it is tall: \(frame)")
    }

    func testChapterOptionsTargetIsTheRowsTrailingEnd() {
        openSeries()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No chapter rows:\n\(app.debugDescription)")
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        let chapterID = String(row.identifier.dropFirst("chapter.".count))
        let options = app.descendants(matching: .any)["chapterOptions.\(chapterID)"]
        XCTAssertTrue(options.exists, "No options button for \(chapterID):\n\(app.debugDescription)")
        let rowFrame: CGRect = row.frame
        let target: CGRect = options.frame
        XCTAssertGreaterThanOrEqual(target.width, 64, "Options target too narrow: \(target)")
        XCTAssertGreaterThanOrEqual(target.height, 44, "Options target too short: \(target)")
        XCTAssertEqual(target.height, rowFrame.height, accuracy: 1, "Options target isn't the row's height: \(target) vs \(rowFrame)")
        // Side by side, no overlap: a tap on the row's text still opens the
        // chapter.
        XCTAssertLessThanOrEqual(rowFrame.maxX, target.minX + 0.5, "The row and its options overlap: \(rowFrame) \(target)")

        // A tap well away from the glyph, near the target's leading edge,
        // still opens the menu.
        options.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.15)).tap()
        let item = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.actions.' OR label == 'Mark as Read'")).firstMatch
        let opened: Bool = item.waitForExistence(timeout: 5)
        XCTAssertTrue(opened, "A tap inside the options target didn't open the menu:\n\(app.debugDescription)")
    }

    func testSortAndViewTabsClearTheGrabber() {
        launch(["-demoServers"])
        let library = tab("Library")
        XCTAssertTrue(library.waitForExistence(timeout: 15), "No Library tab:\n\(app.debugDescription)")
        library.tap()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10), "No Demo Kavita:\n\(app.debugDescription)")
        server.tap()
        let open = app.buttons["library.options"]
        XCTAssertTrue(open.waitForExistence(timeout: 10), "No Sort & View button:\n\(app.debugDescription)")
        open.tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 5), "Sort & View didn't open:\n\(app.debugDescription)")
        sleep(1)
        let done: CGRect = app.buttons["libraryOptions.done"].frame
        // The segments show where the track is (iOS 18 reports odd frames
        // for the control itself).
        let first: CGRect = tabs.buttons.element(boundBy: 0).frame
        let last: CGRect = tabs.buttons.element(boundBy: tabs.buttons.count - 1).frame
        // The sheet's own frame: on iOS 26 the header is a safe-area bar
        // with no background, so its frame is only the tabs and Done.
        let sheet: CGRect = app.descendants(matching: .any)["libraryOptions.sheet"].firstMatch.frame
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Sort & View sheet"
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
        // The Sort tab's options start right under the tabs, with no
        // scope card in between (it sat on an island, John 2026-11-30).
        let firstSort: CGRect = app.buttons["libraryOptions.sort.titleAscending"].frame
        XCTAssertLessThanOrEqual(firstSort.minY - first.maxY, 90, "Space between the tabs and Sort By: \(first) \(firstSort)")
        XCTAssertLessThanOrEqual(last.maxX, done.minX, "The tabs run under Done: \(last) \(done)")
        XCTAssertEqual(done.midY, first.midY, accuracy: 2, "Done isn't on the tabs' line: \(done) \(first)")
        // Centered in the sheet.
        let mid: CGFloat = (first.minX + last.maxX) / 2
        XCTAssertEqual(mid, sheet.midX, accuracy: 2, "The tabs aren't centered: \(first) … \(last) in \(sheet)")
        app.buttons["libraryOptions.done"].tap()
        XCTAssertTrue(tabs.waitForNonExistence(timeout: 5), "Done didn't close the sheet")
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
            XCTAssertTrue(library.waitForExistence(timeout: 15), "No Library tab:\n\(app.debugDescription)")
            library.tap()
            let server = app.buttons["library.server.Demo Kavita"]
            XCTAssertTrue(server.waitForExistence(timeout: 10), "No Demo Kavita:\n\(app.debugDescription)")
            server.tap()
            let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters in the library")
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
        let frames: [CGRect] = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .allElementsBoundByIndex.map(\.frame)
            .filter { $0.width > 0 && $0.minY >= window.minY && $0.maxY <= window.maxY }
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
        XCTAssertTrue(library.waitForExistence(timeout: 15), "No Library tab:\n\(app.debugDescription)")
        library.tap()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10), "No Demo Kavita:\n\(app.debugDescription)")
        server.tap()
        let link = app.descendants(matching: .any)["library.collections.readingList"].firstMatch
        let more = app.descendants(matching: .any)["library.more"].firstMatch
        if !link.waitForExistence(timeout: 3), more.exists { more.tap() }
        XCTAssertTrue(link.waitForExistence(timeout: 5), "No Reading Lists link:\n\(app.debugDescription)")
        link.tap()
        let list = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'collection.'")).firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10), "No reading lists:\n\(app.debugDescription)")
        list.tap()
        let entry = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'readingList.entry.'")).firstMatch
        let series = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'readingList.series.'")).firstMatch
        XCTAssertTrue(series.waitForExistence(timeout: 10), "No reading-list entries:\n\(app.debugDescription)")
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
        XCTAssertTrue(app.buttons["series.favorite"].waitForExistence(timeout: 5), "The \"…\" didn't open the series")
    }
}
