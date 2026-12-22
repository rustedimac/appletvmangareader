import XCTest

/// TEMPORARY: what a held Down does, step by step.
final class ProbeUITests: XCTestCase {
    private let remote = XCUIRemote.shared

    func testHoldTraces() {
        var lines: [String] = []
        do {
            let app = XCUIApplication.launched(extra: ["-demoServers", "-demoLongSeries", "400", "-demoVolumes", 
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
            lines.append("HOLD " + app.element("series.chapterHoldTrace").label)
            app.terminate()
        }
        XCTFail(lines.joined(separator: "\n"))
    }
}
