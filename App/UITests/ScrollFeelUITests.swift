import XCTest
import QuartzCore

/// How Apple TV scrolling feels under quick remote presses (John,
/// 2026-12-08): the library grid ("it has to finish the sliding animation
/// before it lets me press down to the next row") and the vertical reader
/// ("it skips around as I scroll down"). Each test prints a line to compare
/// runs on the same Mac (docs/MEASURING.md) and asserts only loose bounds.
final class ScrollFeelUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func logPath(_ name: String) -> String {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/turn-timing")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("tvOS-feel-\(name).log").path
        try? FileManager.default.removeItem(atPath: path)
        return path
    }

    private var focused: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    /// Opens the Library tab and moves focus onto the grid's first row.
    private func openLibraryGrid() {
        let tab = app.tabBars.buttons["Library"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "No Library tab:\n\(app.debugDescription)")
        let anyTab = app.tabBars.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        for _ in 0..<8 where !anyTab.exists {
            remote.press(.up)
            Thread.sleep(forTimeInterval: 0.35)
        }
        for _ in 0..<8 where !tab.hasFocus {
            remote.press(focused.frame.midX < tab.frame.midX ? .right : .left)
            Thread.sleep(forTimeInterval: 0.35)
        }
        // Any poster: a sort other than by title starts elsewhere than poster.1.
        let firstPoster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(firstPoster.waitForExistence(timeout: 15), "No posters:\n\(app.debugDescription)")
        let anyPoster = app.buttons.matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'poster.'")).firstMatch
        for _ in 0..<6 where !anyPoster.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(anyPoster.exists, "No poster took focus:\n\(app.debugDescription)")
    }

    private func launchLibrary(log: String, extra: [String] = []) {
        app = XCUIApplication()
        // `TEST_RUNNER_MR_APPEARANCE=light|dark` pins the look (screenshots).
        let look = ProcessInfo.processInfo.environment["MR_APPEARANCE"].map { ["-uiTestingAppearance", $0] } ?? []
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoOneServer", "-demoSeriesCount", "400",
                               "-demoLatency", "20", "-frameTimingLog", log] + look + extra
        app.launch()
        openLibraryGrid()
        Thread.sleep(forTimeInterval: 2)
    }

    /// Focus lines (`t=… focus=… cols=…`) the grid wrote to the log.
    private func focusLines(_ path: String) -> [(t: Double, index: Int, cols: Int)] {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { line in
            var t: Double?, index: Int?, cols: Int?
            for part in line.split(separator: " ") {
                let kv = part.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { continue }
                switch kv[0] {
                case "t": t = Double(kv[1])
                case "focus": index = Int(kv[1])
                case "cols": cols = Int(kv[1])
                default: break
                }
            }
            guard let t, let index, let cols else { return nil }
            return (t, index, cols)
        }
    }

    /// Presses Down (or Up) `count` times, `gap` seconds apart, and reports
    /// how many rows focus actually moved and how long each move took after
    /// its press.
    private func pressRows(_ button: XCUIRemote.Button, count: Int, gap: TimeInterval, log: String) -> (rows: Int, report: String) {
        let startLines = focusLines(log)
        var presses: [Double] = []
        for _ in 0..<count {
            presses.append(CACurrentMediaTime())
            remote.press(button)
            Thread.sleep(forTimeInterval: gap)
        }
        // The log is written once a second.
        Thread.sleep(forTimeInterval: 2.5)
        let lines = focusLines(log).filter { $0.t >= presses[0] - 0.05 }
        let startIndex = (startLines.last ?? lines.first)?.index ?? 0
        let cols = max(1, lines.last?.cols ?? startLines.last?.cols ?? 1)
        let endIndex = lines.last?.index ?? startIndex
        let rows = abs(endIndex - startIndex) / cols
        // Each press's move: the first focus change after it.
        let latencies = presses.compactMap { p in lines.first { $0.t >= p }.map { ($0.t - p) * 1000 } }.sorted()
        let median = latencies.isEmpty ? 0 : latencies[latencies.count / 2]
        let report = String(format: "presses=%d gap=%.2f rows=%d moves=%d latency median %.0f ms max %.0f ms",
                            count, gap, rows, lines.count, median, latencies.last ?? 0)
        return (rows, report)
    }

    /// Quick Down presses each move a row, and Up comes back as quickly.
    func testGridKeepsUpWithQuickPresses() {
        let log = logPath("grid-press")
        launchLibrary(log: log)
        var report = ""
        let down = pressRows(.down, count: 12, gap: 0.18, log: log)
        report += "GRID-PRESS tvOS down: \(down.report)\n"
        let up = pressRows(.up, count: 8, gap: 0.18, log: log)
        report += "GRID-PRESS tvOS up: \(up.report)\n"
        let slow = pressRows(.down, count: 6, gap: 0.6, log: log)
        report += "GRID-PRESS tvOS down slow: \(slow.report)"
        print(report)
        let attachment = XCTAttachment(string: report)
        attachment.name = "grid presses"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
        XCTAssertGreaterThan(slow.rows, 4, "Slow presses didn't move focus a row each:\n\(report)")
    }

    /// Holds Down for `seconds` and returns how many rows focus moved.
    private func holdDown(seconds: TimeInterval, log: String) -> Int {
        let before = focusLines(log).last
        let start = CACurrentMediaTime()
        remote.press(.down, forDuration: seconds)
        Thread.sleep(forTimeInterval: 2.5)
        let lines = focusLines(log).filter { $0.t >= start - 0.05 }
        guard let last = lines.last else { return 0 }
        let from = before?.index ?? 0
        return abs(last.index - from) / max(1, last.cols)
    }

    /// Holding Down for a few seconds starts the fast slide on a sort that
    /// isn't by title (John, 2026-12-08, "similar to how Plex does"); in
    /// title order (which has the A–Z bar) a hold moves as it always did.
    func testHoldingDownSlidesFastExceptInTitleOrder() {
        let fastLog = logPath("grid-hold-fast")
        launchLibrary(log: fastLog, extra: ["-uiTestingLibrarySort", "recentlyAdded"])
        let fast = holdDown(seconds: 6, log: fastLog)
        let badgeGone = !app.descendants(matching: .any)["library.fastSlide"].exists
        app.terminate()

        let titleLog = logPath("grid-hold-title")
        launchLibrary(log: titleLog)
        let plain = holdDown(seconds: 6, log: titleLog)
        app.terminate()

        let report = "GRID-HOLD tvOS 6 s: recentlyAdded rows=\(fast) title rows=\(plain)"
        print(report)
        let attachment = XCTAttachment(string: report)
        attachment.name = "grid hold"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(badgeGone, "The Fast Scroll badge stayed after letting go")
        XCTAssertGreaterThan(fast, plain + 8, "The fast slide didn't go faster than a plain hold:\n\(report)")
    }

    /// The vertical reader under the remote: quick clicks (each one lands
    /// mid-glide), then a long hold. The meter counts late frames and jumps
    /// in speed (`jumps=`).
    func testWebtoonRemoteScrollIsSmooth() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerMode", "webtoon", "-frameMeter", "1"]
        app.launch()
        let strip = app.descendants(matching: .any)["reader.webtoon.strip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 15), "Reader did not appear:\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 2)
        for _ in 0..<8 {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.15)
        }
        Thread.sleep(forTimeInterval: 1)
        remote.press(.down, forDuration: 3)
        Thread.sleep(forTimeInterval: 1)
        remote.press(.up, forDuration: 2)
        Thread.sleep(forTimeInterval: 1.5)
        // The meter plate carries the report as its value; the strip's value
        // repeats it after "meter: " where the platform exposes it.
        let plate = app.descendants(matching: .any)["reader.frameMeter"]
        let value = strip.value as? String ?? ""
        let report = (plate.exists ? plate.value as? String : nil).flatMap { $0.isEmpty ? nil : $0 }
            ?? value.range(of: "meter: ").map { String(value[$0.upperBound...]) } ?? ""
        print("FRAME METER (tv remote): \(report)")
        let attachment = XCTAttachment(string: report)
        attachment.name = "Frame meter, remote"
        attachment.lifetime = .keepAlways
        add(attachment)
        let frames = report.split(separator: " ").first { $0.hasPrefix("frames=") }
            .flatMap { Int($0.dropFirst("frames=".count)) } ?? 0
        XCTAssertGreaterThan(frames, 30, "The meter measured nothing: \(report)\n\(app.debugDescription)")
    }
}
