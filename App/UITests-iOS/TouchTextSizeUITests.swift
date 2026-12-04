import XCTest

/// Settings text on iPhone and iPad is readable (docs/DESIGN_GUIDE.md "Text
/// sizes", TESTING_GUIDE IOS-55). John (2026-12-01): a server row's
/// subtitle and username, and the footers, were caption size (12 pt).
///
/// Every one-line text drawn in the Settings form is at least footnote
/// size (`TextStyle.fineDetail`, about 18 pt tall at the default text
/// size); caption (16 pt tall) and caption2 (13 pt) fail. Only the form is
/// measured (the iPhone tab bar's labels are the system's own). Screenshots
/// of each scroll position are attached ("Settings text, …"), portrait and
/// landscape.
final class TouchTextSizeUITests: XCTestCase {
    private var app: XCUIApplication!

    /// A footnote line is about 18 pt tall, caption 16, caption2 13.
    private static let minLineHeight: CGFloat = 17
    /// Taller than this is two lines or more (or not a line of text).
    private static let maxOneLine: CGFloat = 26

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers"]
        app.launch()
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testSettingsTextIsReadablePortrait() {
        openSettings()
        checkSettings(label: "portrait")
    }

    func testSettingsTextIsReadableLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        openSettings()
        checkSettings(label: "landscape")
    }

    private func openSettings() {
        let inBar = app.tabBars.buttons["Settings"]
        // iPhone: the tab bar. iPad landscape: a sidebar cell ("tab.settings").
        let sidebar = app.cells["tab.settings"]
        let settings: XCUIElement
        if inBar.waitForExistence(timeout: 15) {
            settings = inBar
        } else if sidebar.exists {
            settings = sidebar
        } else {
            settings = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == 'tab.settings' OR (elementType == %d AND label == 'Settings')",
                                      XCUIElement.ElementType.button.rawValue)).firstMatch
        }
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "No Settings tab:\n\(app.debugDescription)")
        settings.tap()
        sleep(1)
    }

    private func checkSettings(label: String) {
        var small: [String: CGFloat] = [:]
        var measured = 0
        let form = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        for step in 0..<8 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "Settings text, \(label), \(step)"
            shot.lifetime = .keepAlways
            add(shot)
            let window = app.windows.firstMatch.frame
            for text in form.staticTexts.allElementsBoundByIndex {
                let frame = text.frame
                guard !frame.isEmpty, frame.intersects(window), frame.height <= Self.maxOneLine else { continue }
                let name = text.label
                guard !name.isEmpty else { continue }
                measured += 1
                if frame.height < Self.minLineHeight { small[name] = frame.height }
            }
            app.swipeUp()
        }
        XCTAssertGreaterThan(measured, 10, "Settings, \(label): measured only \(measured) texts")
        let list = small.sorted { $0.key < $1.key }
            .map { "\"\($0.key)\" \(String(format: "%.1f", $0.value)) pt tall" }
            .joined(separator: "\n")
        XCTAssertTrue(small.isEmpty, "Settings, \(label): text under footnote size:\n\(list)")
    }
}
