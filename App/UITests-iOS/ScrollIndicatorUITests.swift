import XCTest

/// No vertical scroll indicator over the content (John 2026-11-30): browse
/// pages laid out with `screenMargins()` / `readableScrollColumn()` hide it
/// (UIKit insets it by the horizontal safe area, so it ran down the page
/// 16–40 pt inside the window edge, over the poster rows). Forms keep theirs,
/// beside the cards. Runs on an iPhone, an iPad Pro 13-inch and an iPad
/// mini, in portrait and landscape.
///
/// "Over the content" means the indicator's frame crosses a button, cell or
/// image of the page while scrolling. Only indicators in the trailing half
/// of the window count: the iPad sidebar has its own, beside its rows.
final class ScrollIndicatorUITests: XCTestCase {
    private var app: XCUIApplication!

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

    private var poster: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
    }

    /// Home and Settings (the control) must be checked; the other screens
    /// are checked when the demo data gets there.
    private func checkScreens(_ orientation: String) {
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home (\(orientation))")
        check("Home (\(orientation))")

        if open("Library") {
            let server = app.buttons["library.server.Demo Kavita"]
            if server.waitForExistence(timeout: 10) {
                check("Library servers (\(orientation))")
                server.tap()
                if poster.waitForExistence(timeout: 10) { check("Library grid (\(orientation))") }
            }
        }

        // Favorites, Bookmarks, History and Stats share the Collection tab.
        if open("Collection"), poster.waitForExistence(timeout: 10) {
            check("Collection (\(orientation))")
        }

        XCTAssertTrue(open("Settings"), "No Settings tab (\(orientation))")
        XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].waitForExistence(timeout: 10),
                      "No Settings rows (\(orientation))")
        // The control: a form keeps its indicator, so the probe must find
        // one here (or a pass above means nothing), clear of the cards.
        let found = check("Settings (\(orientation))")
        XCTAssertGreaterThan(found, 0, "Settings (\(orientation)): no vertical scroll indicator found, "
                                 + "so the probe can't see them")

        // After Settings: a pushed page can hide the tabs from `open`.
        if open("Home"), poster.waitForExistence(timeout: 10) {
            poster.tap()
            if app.buttons["series.favorite"].waitForExistence(timeout: 10) {
                check("Series page (\(orientation))")
                let back = app.navigationBars.buttons.element(boundBy: 0)
                if back.exists, back.isHittable { back.tap() }
            }
        }

        // Last: on iOS 26 an iPhone's Search tab takes over the tab bar, so
        // the other tabs can't be reached after it.
        if open("Search") { check("Search (\(orientation))") }
    }

    /// Scrolls a little (the indicator shows while scrolling), then, from
    /// one accessibility snapshot, fails for any vertical indicator in the
    /// trailing half that crosses the page's content. Returns how many
    /// indicators it saw there.
    @discardableResult
    private func check(_ screen: String) -> Int {
        app.swipeUp(velocity: .slow)
        defer { app.swipeDown(velocity: .fast) }
        guard let snap = try? app.windows.firstMatch.snapshot() else {
            XCTFail("\(screen): no accessibility snapshot")
            return 0
        }
        let window = snap.frame
        var bars: [CGRect] = []
        var content: [(String, CGRect)] = []
        Self.walk(snap) { element in
            let frame = element.frame
            guard frame.width > 0, frame.height > 0, frame.intersects(window) else { return }
            if element.label.hasPrefix("Vertical scroll bar") {
                if frame.midX > window.midX { bars.append(frame) }
            } else if [.button, .cell, .image].contains(element.elementType),
                      // The system's dimming layer over the page (iPad
                      // sidebar, iOS 26) isn't content.
                      !element.identifier.contains("DimmingOverlay"), !element.label.contains("DimmingOverlay") {
                content.append((element.identifier.isEmpty ? element.label : element.identifier, frame))
            }
        }
        for bar in bars {
            // UIKit's indicator element is a 30 pt wide hit area around a
            // 3 pt line on its trailing side; test the line.
            let line = CGRect(x: bar.maxX - 6, y: bar.minY, width: 6, height: bar.height)
            if let hit = content.first(where: { $0.1.intersects(line) && !$0.1.contains(window) }) {
                XCTFail("\(screen): a vertical scroll indicator at \(bar) crosses \(hit.0) at \(hit.1) "
                            + "(window \(window))")
            }
        }
        return bars.count
    }

    private static func walk(_ element: XCUIElementSnapshot, _ visit: (XCUIElementSnapshot) -> Void) {
        visit(element)
        for child in element.children { walk(child, visit) }
    }

    /// The tab in the bottom bar, the iPad top bar or the sidebar.
    @discardableResult
    private func open(_ title: String) -> Bool {
        let inBar = app.tabBars.buttons[title]
        let byLabel = NSPredicate(format: "label == %@", title)
        let button = app.buttons.matching(byLabel).firstMatch
        let cell = app.cells.matching(byLabel).firstMatch
        let target = inBar.waitForExistence(timeout: 3) ? inBar : (button.waitForExistence(timeout: 2) ? button : cell)
        guard target.waitForExistence(timeout: 5), target.isHittable else { return false }
        target.tap()
        sleep(1)
        return true
    }
}
