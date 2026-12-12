import XCTest

/// Times page turns on the demo reader with real scanned pages (the
/// tutorial's Pepper&Carrot pages, 1200×1660 JPEG, repeated to 21 pages):
/// from the tap to the new page's image being set (`PageTurnTiming`,
/// docs/MEASURING.md). Steady reading (a tap every 0.8 s, so preloading
/// keeps up) and quick taps (0.15 s after each tap, which itself takes
/// XCUITest a few hundred ms). Nothing is asserted about speed; the times
/// are printed as `TURN-SPEED` lines and attached, to compare runs on the
/// same Mac. The tvOS twin is in UITests.
final class PageTurnSpeedUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private static let pageFiles: [String] = {
        let tutorial = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Tutorial")
        let three = (1...3).map { tutorial.appendingPathComponent("tutorial-pepper-carrot-e01p0\($0).jpg").path }
        return Array(repeating: three, count: 7).flatMap { $0 }
    }()

    private func logPath(_ name: String) -> String {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/turn-timing")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("iOS-\(name).log").path
        try? FileManager.default.removeItem(atPath: path)
        return path
    }

    private func page(_ index: Int) -> XCUIElement { app.descendants(matching: .any)["reader.page.\(index)"] }

    private func waitShown(_ index: Int, timeout: TimeInterval = 10) {
        let shown = NSPredicate(format: "value BEGINSWITH 'loaded' OR value BEGINSWITH 'cropped'")
        let exp = XCTNSPredicateExpectation(predicate: shown, object: page(index))
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "Page \(index + 1) never showed:\n\(app.debugDescription)")
    }

    private func run(_ name: String, turns: Int, gap: TimeInterval, extra: [String] = []) {
        let log = logPath(name)
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDirection", "leftToRight",
                               "-readerLayout", "single", "-readerDirectionCueOff", "1",
                               "-readerDemoPageFiles", Self.pageFiles.joined(separator: ","),
                               "-turnTimingLog", log] + extra
        app.launch()
        waitShown(0, timeout: 20)
        Thread.sleep(forTimeInterval: 2) // let the first preloads finish
        for _ in 0..<turns {
            // A right-side tap turns forward on a left-to-right book.
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: gap)
        }
        waitShown(turns)
        Thread.sleep(forTimeInterval: 0.5)
        report(name, log: log)
        app.terminate()
    }

    private func report(_ name: String, log: String) {
        let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        let shown = text.split(separator: "\n").filter { $0.hasSuffix("shown") }
            .compactMap { line in line.split(separator: " ").first { $0.hasPrefix("ms=") }.flatMap { Double($0.dropFirst(3)) } }
            .sorted()
        let superseded = text.split(separator: "\n").filter { $0.hasSuffix("superseded") }.count
        func pct(_ p: Double) -> Double { shown.isEmpty ? 0 : shown[min(shown.count - 1, Int(Double(shown.count) * p))] }
        let summary = String(format: "TURN-SPEED iOS %@: n=%d median=%.1fms p90=%.1fms max=%.1fms superseded=%d",
                             name, shown.count, pct(0.5), pct(0.9), shown.last ?? 0, superseded)
        print(summary)
        let attachment = XCTAttachment(string: summary + "\n\n" + text)
        attachment.name = "turn timing \(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertFalse(shown.isEmpty, "No timed turns in \(log)")
    }

    func testSteadyTurns() {
        run("steady", turns: 15, gap: 0.8)
    }

    func testQuickTurns() {
        run("quick", turns: 15, gap: 0.15)
    }

    /// With a heavy reader's saved state: every turn records the page,
    /// which saves the whole state.
    func testSteadyTurnsHeavyState() {
        run("steady-heavy", turns: 15, gap: 0.8, extra: ["-uiTestingSeed", "heavyReader"])
    }

    func testSteadyTurnsCropBorders() {
        run("steady-crop", turns: 15, gap: 0.8, extra: ["-readerCrop", "1"])
    }
}
