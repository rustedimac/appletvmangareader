import XCTest

/// TEMPORARY: where Down from the tab bar goes, per focus set-up.
final class ProbeUITests: XCTestCase {
    private let remote = XCUIRemote.shared

    private func trail(_ app: XCUIApplication, seconds: Double) -> String {
        let start = Date()
        var out: [String] = []
        while Date().timeIntervalSince(start) < seconds {
            let now = focusedDescription()
            if out.last?.hasSuffix(now) != true { out.append(String(format: "%.1fs ", Date().timeIntervalSince(start)) + now) }
        }
        return out.joined(separator: " | ")
    }

    /// Down 0.05 to 0.4 s after focus reaches the tab bar, from a series
    /// page (two set-ups), Home and the Library.
    func testQuickDownFromTabBar() {
        var lines: [String] = []
        for (name, extra) in [("series1", ["-probeEntry", "1"]), ("series5", ["-probeEntry", "5"]), ("home", []), ("library", ["-uiTestingTab", "library"])] {
            let app = XCUIApplication.launched(extra: ["-demoServers", "-demoManyTags"] + extra)
            if name.hasPrefix("series") {
                openFocusedPoster(app)
                _ = app.element("series.continue").waitForExistence(timeout: 10)
            } else {
                _ = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch.waitForExistence(timeout: 15)
                remote.press(.down)
            }
            Thread.sleep(forTimeInterval: 1)
            let tab = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            for wait in [0.0, 0.1, 0.25, 0.4, 0.8] {
                for _ in 0..<12 where !tab.exists { remote.press(.up) }
                Thread.sleep(forTimeInterval: wait)
                remote.press(.down)
                lines.append("QUICK \(name) \(wait): " + trail(app, seconds: 1.5))
            }
            app.terminate()
        }
        XCTFail(lines.joined(separator: "\n"))
    }

    func testHoldTraces() {
        var lines: [String] = []
        for block in ["0", "1"] {
            let app = XCUIApplication.launched(extra: ["-demoServers", "-demoLongSeries", "400", "-demoVolumes", "-probeBlock", block,
                                                       "-uiTestingOpenLink", "series:Demo Kavita:7"])
            _ = app.element("series.continue").waitForExistence(timeout: 15)
            let row = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'chapter.'")).firstMatch
            for _ in 0..<12 where !row.exists {
                remote.press(.down)
                Thread.sleep(forTimeInterval: 0.5)
            }
            remote.press(.down)
            Thread.sleep(forTimeInterval: 1)
            remote.press(.down, forDuration: 9)
            Thread.sleep(forTimeInterval: 1)
            remote.press(.down)
            Thread.sleep(forTimeInterval: 2)
            lines.append("HOLD block \(block): " + app.element("series.chapterHoldTrace").label)
            app.terminate()
        }
        XCTFail(lines.joined(separator: "\n"))
    }
}
