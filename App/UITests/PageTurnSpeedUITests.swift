import XCTest

/// Times page turns on the demo reader with real scanned pages (the
/// tutorial's Pepper&Carrot pages, 1200×1660 JPEG, repeated to 21 pages):
/// from the press to the new page's image being set (`PageTurnTiming`,
/// docs/MEASURING.md). Steady reading (a press every 0.8 s, so preloading
/// keeps up) and quick presses (every 0.15 s). Nothing is asserted about
/// speed; the times are printed as `TURN-SPEED` lines and attached, to
/// compare runs on the same Mac. The iOS twin is in UITests-iOS.
final class PageTurnSpeedUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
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
        let path = dir.appendingPathComponent("tvOS-\(name).log").path
        try? FileManager.default.removeItem(atPath: path)
        return path
    }

    private func page(_ index: Int) -> XCUIElement { app.descendants(matching: .any)["reader.page.\(index)"] }

    private func waitShown(_ index: Int, timeout: TimeInterval = 10) {
        let shown = NSPredicate(format: "value BEGINSWITH 'loaded' OR value BEGINSWITH 'cropped'")
        let exp = XCTNSPredicateExpectation(predicate: shown, object: page(index))
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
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
            remote.press(.right)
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
        let summary = String(format: "TURN-SPEED tvOS %@: n=%d median=%.1fms p90=%.1fms max=%.1fms superseded=%d",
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

    /// Page turns in the real app, with Home and the series page alive
    /// behind the reader: late frames while turning (`TURN-FRAMES`). The
    /// turns save quietly, so it also checks that the series page has the
    /// new page once the reader closes.
    func testTurnsOverTheApp() {
        let log = logPath("over-the-app-frames")
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress", "-uiTestingSeed", "heavyReader",
                               "-uiTestingReaderMode", "paged", "-uiTestingBackdropMotion",
                               "-readerDirectionCueOff", "1", "-frameTimingLog", log]
        // Covers, so the series page has its backdrop (docs/MEASURING.md).
        if let covers = ProcessInfo.processInfo.environment["MR_COVER_BASE"] {
            app.launchArguments += ["-demoCoverBase", covers]
        }
        app.launch()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(timeout: 20), "No posters on Home:\n\(app.debugDescription)")
        for _ in 0..<6 where !poster.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        remote.press(.select)
        let start = app.buttons["series.continue"]
        XCTAssertTrue(start.waitForExistence(timeout: 15), "No Continue button:\n\(app.debugDescription)")
        // Chapter 3's row is below the screen until focus goes down to it.
        let row = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'chapter\\\\.[0-9]+-3'")).firstMatch
        let onPage6 = NSPredicate(format: "label CONTAINS 'Page 6 of 20'")
        func goToRow() {
            for _ in 0..<6 where !row.exists {
                remote.press(.down)
                Thread.sleep(forTimeInterval: 0.6)
            }
            XCTAssertTrue(row.exists, "No chapter 3 row:\n\(app.debugDescription)")
        }
        goToRow()
        XCTAssertTrue(onPage6.evaluate(with: row), "Chapter 3 isn't at page 6: \(row.label)")
        remote.press(.menu) // back to Continue
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(start.hasFocus, "Back didn't go to Continue:\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        remote.press(.select)
        let pages = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.page.'"))
        XCTAssertTrue(pages.firstMatch.waitForExistence(timeout: 15), "The reader didn't open:\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 2)
        let from = CACurrentMediaTime()
        for _ in 0..<6 {
            remote.press(.left)
            Thread.sleep(forTimeInterval: 0.8)
        }
        let to = CACurrentMediaTime()
        Thread.sleep(forTimeInterval: 1.5) // the log is written once a second
        let hitches = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { line -> Double? in
            let parts = line.split(separator: " ")
            guard parts.count == 2, let at = Double(parts[0].dropFirst(2)), at >= from, at <= to,
                  parts[1].hasPrefix("hitch_ms=") else { return nil }
            return Double(parts[1].dropFirst(9))
        }
        let summary = String(format: "TURN-FRAMES tvOS over-the-app: hitch %.1f ms/s (%d late frames, worst %.0f ms)",
                             hitches.reduce(0, +) / (to - from), hitches.count, hitches.max() ?? 0)
        print(summary)
        let attachment = XCTAttachment(string: summary)
        attachment.name = "turn frames"
        attachment.lifetime = .keepAlways
        add(attachment)

        for _ in 0..<3 where !start.exists || !start.isHittable {
            remote.press(.menu)
            Thread.sleep(forTimeInterval: 1.5)
        }
        XCTAssertTrue(start.exists, "The reader didn't close:\n\(app.debugDescription)")
        goToRow()
        let moved = XCTNSPredicateExpectation(predicate: NSCompoundPredicate(notPredicateWithSubpredicate: onPage6), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 10), .completed, "The series page still shows page 6 after reading")
    }

    func testSteadyTurnsCropBorders() {
        run("steady-crop", turns: 15, gap: 0.8, extra: ["-readerCrop", "1"])
    }
}
