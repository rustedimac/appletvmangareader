import XCTest

/// Poster grids fill from the top left, and a short last row starts in the
/// first column, not the last (John, 2026-12-13). The profile reads right
/// to left, which once flipped Library grids. Eleven series never fill a
/// whole number of rows on any iPhone or iPad width.
final class GridAlignmentUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testShortLastRowStartsOnTheLeftPortrait() {
        checkLastRow(.portrait)
    }

    func testShortLastRowStartsOnTheLeftLandscape() {
        checkLastRow(.landscapeLeft)
    }

    /// A folding iPhone held open wide: an even number of columns, with the
    /// fold in the gap between the middle two.
    func testNoCoverOnTheFold() {
        openLibrary(.landscapeLeft, extra: ["-uiTestingFold", "flat"])
        let fold = app.windows.firstMatch.frame.midX
        let covers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .allElementsBoundByIndex.map(\.frame).filter { $0.height > 0 }
        XCTAssertFalse(covers.isEmpty, "No posters")
        XCTAssertEqual(covers.filter { $0.minX < fold && $0.maxX > fold }, [], "a cover sits on the fold")
    }

    private func checkLastRow(_ orientation: UIDeviceOrientation) {
        openLibrary(orientation)

        let top = rows().first ?? []
        XCTAssertGreaterThan(top.count, 1, "one poster per row")
        let firstColumn = top.map(\.minX).min() ?? 0
        let window = app.windows.firstMatch
        for _ in 0..<4 { window.swipeUp() }
        sleep(1)
        guard let last = rows().last else { return XCTFail("No posters after scrolling") }
        XCTAssertLessThan(last.count, top.count, "the last row isn't short: \(last)")
        XCTAssertEqual(last.map(\.minX).min() ?? -1, firstColumn, accuracy: 2,
                       "the short last row doesn't start in the first column: \(last), first column \(firstColumn)")
    }

    private func openLibrary(_ orientation: UIDeviceOrientation, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoSeriesCount", "11"] + extra
        app.launch()
        XCUIDevice.shared.orientation = orientation
        let library = tab("Library")
        XCTAssertTrue(library.waitForExistence(slow: 15), "No Library tab")
        library.tap()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "No server list")
        server.tap()
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(slow: 10), "No posters")
        sleep(1)
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// The posters fully on screen, by row, top to bottom.
    private func rows() -> [[CGRect]] {
        let window = app.windows.firstMatch.frame
        let frames = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .map(\.frame).filter { $0.height > 0 && window.contains($0) }
        return Dictionary(grouping: frames) { Int($0.minY.rounded()) }.sorted { $0.key < $1.key }.map(\.value)
    }
}
