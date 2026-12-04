import XCTest

/// The whole poster cell opens the series on iPhone and iPad: the cover,
/// the title and the line under it, and the gap between them (John,
/// 2026-12-02: a tap on the title did nothing). Checked in both
/// orientations, on Home's rows and in the Collection grid.
final class PosterCellTapUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"]
        app.launch()
    }

    private var firstPoster: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
    }

    func testTitleOpensSeriesOnHomePortrait() {
        launch()
        checkTitleTapOpensSeries("Home, portrait")
    }

    func testTitleOpensSeriesOnHomeLandscape() {
        launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        checkTitleTapOpensSeries("Home, landscape")
    }

    func testTitleOpensSeriesInCollection() {
        launch()
        let collection = tab("Collection")
        XCTAssertTrue(collection.waitForExistence(timeout: 15), "No Collection tab")
        collection.tap()
        checkTitleTapOpensSeries("Collection")
    }

    /// The first poster's button reaches down over its title, and a tap on
    /// the title line (and on the gap right under the cover) opens the
    /// series.
    private func checkTitleTapOpensSeries(_ when: String) {
        let poster = firstPoster
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters (\(when)):\n\(app.debugDescription)")
        let frame = poster.frame
        let coverHeight = frame.width * 1.5
        // Two title lines at least sit under the cover inside the button.
        XCTAssertGreaterThan(frame.height, coverHeight + 24,
                             "The poster button stops at the cover (\(when)): \(frame)")
        for y in [coverHeight + 2, frame.height - 4] {
            let target = firstPoster
            XCTAssertTrue(target.waitForExistence(timeout: 10), "No posters (\(when))")
            target.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.width / 2, dy: y)).tap()
            XCTAssertTrue(app.descendants(matching: .any)["series.title"].waitForExistence(timeout: 10),
                          "A tap \(Int(y)) pt down the cell didn't open the series (\(when))")
            let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 5), "No back button (\(when))")
            back.tap()
            sleep(1)
        }
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }
}
