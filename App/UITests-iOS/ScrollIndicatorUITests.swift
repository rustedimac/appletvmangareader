import XCTest

/// No vertical scroll indicator over the content (John 2026-11-30): browse
/// pages laid out with `screenMargins()` / `readableScrollColumn()` hide it
/// (UIKit insets it by the horizontal safe area, so it ran down the page
/// 16–40 pt inside the window edge, over the poster rows). Forms keep theirs
/// at the window edge. Runs on an iPhone, an iPad Pro 13-inch and an iPad
/// mini, in portrait and landscape.
final class ScrollIndicatorUITests: XCTestCase {
    private var app: XCUIApplication!
    /// How close to the window's trailing edge an indicator may sit and
    /// still count as "at the edge" (UIKit draws it 3 pt in, 3 pt wide).
    private static let edgeAllowance: CGFloat = 10

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"]
        app.launch()
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testNoScrollIndicatorOverContentPortrait() {
        XCUIDevice.shared.orientation = .portrait
        checkScreens("portrait")
    }

    func testNoScrollIndicatorOverContentLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        checkScreens("landscape")
    }

    private func checkScreens(_ orientation: String) {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home")
        checkWhileScrolling("Home (\(orientation))")

        poster.tap()
        if app.buttons["series.favorite"].waitForExistence(timeout: 10) {
            checkWhileScrolling("Series page (\(orientation))")
        } else {
            XCTFail("No series page (\(orientation))")
        }

        open("Library")
        let server = app.buttons["library.server.Demo Kavita"]
        if server.waitForExistence(timeout: 10) {
            checkWhileScrolling("Library servers (\(orientation))")
            server.tap()
            if poster.waitForExistence(timeout: 10) {
                checkWhileScrolling("Library grid (\(orientation))")
            } else {
                XCTFail("No library grid (\(orientation))")
            }
        } else {
            XCTFail("No Library server list (\(orientation))")
        }

        open("Favorites")
        if poster.waitForExistence(timeout: 10) {
            checkWhileScrolling("Favorites (\(orientation))")
        }

        open("Search")
        checkWhileScrolling("Search (\(orientation))")

        open("Settings")
        XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].waitForExistence(timeout: 10),
                      "No Settings rows")
        // The control: a form keeps its indicator at the window edge, so
        // the probe must find one here (or a pass above means nothing).
        let found = checkWhileScrolling("Settings (\(orientation))")
        XCTAssertGreaterThan(found, 0, "Settings (\(orientation)): no vertical scroll indicator found, "
                                 + "so the probe can't see them:\n\(app.debugDescription)")
    }

    /// Scrolls a little (the indicator shows while scrolling) and checks
    /// every vertical indicator on screen sits at the window's trailing
    /// edge, not inside the page.
    /// Returns how many indicators it saw.
    @discardableResult
    private func checkWhileScrolling(_ screen: String) -> Int {
        let window = app.windows.firstMatch.frame
        app.swipeUp(velocity: .slow)
        let bars = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Vertical scroll bar'"))
            .allElementsBoundByIndex
        var seen = 0
        for bar in bars where bar.exists {
            let frame = bar.frame
            guard frame.width > 0, frame.height > 0, frame.intersects(window) else { continue }
            seen += 1
            XCTAssertGreaterThanOrEqual(frame.maxX, window.maxX - Self.edgeAllowance,
                                        "\(screen): a vertical scroll indicator sits inside the page at \(frame) "
                                            + "(window \(window))")
        }
        app.swipeDown(velocity: .fast)
        return seen
    }

    /// The tab in the bottom bar, the iPad top bar or the sidebar.
    private func open(_ title: String) {
        let inBar = app.tabBars.buttons[title]
        let target = inBar.waitForExistence(timeout: 5)
            ? inBar : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        guard target.waitForExistence(timeout: 5) else {
            XCTFail("No \(title) tab:\n\(app.debugDescription)")
            return
        }
        target.tap()
        sleep(1)
    }
}
