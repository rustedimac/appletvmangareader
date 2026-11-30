import XCTest

/// IOS-25: sizes and targets John found wrong on a 13-inch iPad
/// (2026-11-29). Run on an iPhone, an iPad Pro 13-inch and an iPad mini.
///
/// - The welcome's column is centered, not at the leading side with a third
///   of the screen empty.
/// - The series page's "…" button is as tall as Favorite beside it.
/// - A chapter row's "…" target is the trailing end of the row: full row
///   height, at least 64 pt wide, out to the card's edge.
/// - The Sort & View sheet's tabs sit below the grabber, not over it.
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

    func testWelcomeColumnIsCentered() {
        launch(["-welcome"])
        let start = app.buttons["welcome.start"]
        let title = app.staticTexts["welcome.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "No welcome:\n\(app.debugDescription)")
        for _ in 0..<6 where !(start.exists && start.isHittable) { app.swipeUp() }
        XCTAssertTrue(start.exists, "No Start Reading:\n\(app.debugDescription)")
        let window: CGRect = app.windows.firstMatch.frame
        // A form button's frame is its whole row cell: the card's edges.
        let row: CGRect = start.frame
        let leading: CGFloat = row.minX - window.minX
        let trailing: CGFloat = window.maxX - row.maxX
        XCTAssertEqual(leading, trailing, accuracy: 2, "Welcome column isn't centered: \(row) in \(window)")
        XCTAssertGreaterThanOrEqual(leading, 16, "Welcome column at the screen edge: \(row)")
        XCTAssertLessThanOrEqual(row.width, 702, "Welcome column wider than the readable column: \(row)")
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
        let item = app.buttons["chapter.actions.read"]
        let other = app.buttons["chapter.actions.unread"]
        let opened = item.waitForExistence(timeout: 5) || other.exists
        XCTAssertTrue(opened, "A tap inside the options target didn't open the menu:\n\(app.debugDescription)")
    }

    func testSortAndViewTabsClearTheGrabber() {
        launch(["-demoServers"])
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 15), "No Library tab:\n\(app.debugDescription)")
        library.tap()
        let server = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Demo Kavita'")).firstMatch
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
        let sheet: CGRect = app.descendants(matching: .any)["libraryOptions.sheet"].firstMatch.frame
        // The grabber is 5 pt tall, 5 pt under the sheet's top edge.
        XCTAssertGreaterThanOrEqual(first.minY - sheet.minY, 14, "The tabs sit over the grabber: \(first) in \(sheet)")
        XCTAssertLessThanOrEqual(last.maxX, done.minX, "The tabs run under Done: \(last) \(done)")
        // Centered in the sheet.
        let mid: CGFloat = (first.minX + last.maxX) / 2
        XCTAssertEqual(mid, sheet.midX, accuracy: 2, "The tabs aren't centered: \(first) … \(last) in \(sheet)")
        app.buttons["libraryOptions.done"].tap()
        XCTAssertTrue(tabs.waitForNonExistence(timeout: 5), "Done didn't close the sheet")
    }
}
