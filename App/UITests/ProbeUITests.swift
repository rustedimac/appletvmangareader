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

    func testDownFromTabBar() {
        var lines: [String] = []
        for probe in 1...5 {
            let app = XCUIApplication.launched(extra: ["-demoServers", "-demoManyTags", "-probeEntry", "\(probe)"])
            openFocusedPoster(app)
            _ = app.element("series.continue").waitForExistence(timeout: 10)
            lines.append("PROBE \(probe) open: " + trail(app, seconds: 2))
            for wait in [1.5, 0.0, 1.5] {
                for _ in 0..<9 where !app.tabBars.buttons["Home"].hasFocus {
                    remote.press(.up)
                    Thread.sleep(forTimeInterval: 0.5)
                }
                Thread.sleep(forTimeInterval: wait)
                remote.press(.down)
                lines.append("PROBE \(probe) down after \(wait): " + trail(app, seconds: 2))
                remote.press(.down)
                lines.append("PROBE \(probe) second down: " + trail(app, seconds: 1.5))
            }
            app.terminate()
        }
        print(lines.joined(separator: "\n"))
        XCTFail(lines.joined(separator: "\n"))
    }
}
