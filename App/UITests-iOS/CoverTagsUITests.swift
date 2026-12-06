import XCTest

/// The format tag ("EPUB", "PDF") and the percentage read on a cover's
/// bottom edge never cover each other and stay on the cover (John,
/// 2026-12-05: on iPhone Home "EPUB" was cut off under "26%"). Every demo
/// cover carries both with `-demoCoverTags`. Checked on Home's Continue
/// Reading row and in the Library grid, in both orientations.
final class CoverTagsUITests: XCTestCase {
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
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress", "-demoCoverTags"]
        app.launch()
    }

    func testTagsApartOnHomePortrait() {
        launch()
        checkTags("Home, portrait")
    }

    func testTagsApartOnHomeLandscape() {
        launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        checkTags("Home, landscape")
    }

    func testTagsApartInLibraryPortrait() {
        launch()
        openServer("Demo Kavita")
        checkTags("Library, portrait")
    }

    func testTagsApartInLibraryLandscape() {
        launch()
        openServer("Demo Kavita")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        checkTags("Library, landscape")
    }

    // MARK: Helpers

    /// Every format tag and percentage on screen: no two overlap, each
    /// sits inside a poster's cover, a percentage is on its cover's
    /// trailing side and a format tag on its leading side, and both keep
    /// the cover's corner inset from the edge.
    private func checkTags(_ when: String) {
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'poster.coverPercent.'"))
            .firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15), "No percentages on the covers (\(when)):\n\(app.debugDescription)")
        sleep(1)
        let percents = drawn("poster.coverPercent.")
        let formats = drawn("poster.format.")
        XCTAssertFalse(percents.isEmpty, "No percentages on the covers (\(when)):\n\(app.debugDescription)")
        XCTAssertFalse(formats.isEmpty, "No format tags on the covers (\(when))")
        let covers = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            .map { poster -> CGRect in
                let frame: CGRect = poster.frame
                return CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.width * 1.5)
            }
        for format in formats {
            for percent in percents {
                XCTAssertFalse(format.intersects(percent),
                               "Format tag \(format) and percentage \(percent) overlap (\(when))")
            }
        }
        for (name, tags, leading) in [("Percentage", percents, false), ("Format tag", formats, true)] {
            for tag in tags {
                guard let cover = covers.first(where: { $0.insetBy(dx: -1, dy: -1).contains(tag) }) else {
                    XCTFail("\(name) \(tag) isn't inside a cover (\(when)): \(covers)")
                    continue
                }
                let inset = leading ? tag.minX - cover.minX : cover.maxX - tag.maxX
                XCTAssertEqual(inset, 6, accuracy: 1, "\(name) \(tag) isn't 6 pt from its cover's edge \(cover) (\(when))")
                XCTAssertGreaterThan(tag.midY, cover.midY, "\(name) \(tag) isn't on its cover's bottom half (\(when))")
            }
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Cover tags \(when)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The frames on screen of the elements whose identifier starts with
    /// `prefix`.
    private func drawn(_ prefix: String) -> [CGRect] {
        let window: CGRect = app.windows.firstMatch.frame
        return app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .allElementsBoundByIndex.map(\.frame)
            .filter { $0.width > 1 && $0.height > 1 && window.contains(CGPoint(x: $0.midX, y: $0.midY)) }
    }

    private func openServer(_ name: String) {
        let library = tab("Library")
        XCTAssertTrue(library.waitForExistence(timeout: 15), "No Library tab")
        library.tap()
        let server = app.buttons["library.server.\(name)"]
        XCTAssertTrue(server.waitForExistence(timeout: 10), "No server list:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(timeout: 10), "No posters")
        sleep(1)
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }
}
