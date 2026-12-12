import XCTest
import QuartzCore

/// Scrolls a big library grid (400 demo series) whose covers come from
/// `tools/demo_cover_server.py` on the Mac, and reports how smooth it was
/// and what the image pipeline did (docs/MEASURING.md): hitch time per
/// second of scrolling (`-frameTimingLog`), memory, and where each cover
/// came from and how big it was decoded (`-imageStatsLog`). Two launches:
/// the first starts with no covers on disk, the second finds them there.
/// Nothing is asserted about speed; `GRID-SPEED` lines are printed and
/// attached to compare runs on the same Mac. Skipped unless
/// `MR_COVER_BASE` (the server's URL) is set: pass `TEST_RUNNER_MR_COVER_BASE`.
/// Run on an iPad (13" in docs/MEASURING.md); the Apple TV twin is in UITests.
final class GridScrollSpeedUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func logPath(_ name: String) -> String {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/turn-timing")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("iOS-grid-\(name).log").path
        try? FileManager.default.removeItem(atPath: path)
        return path
    }

    private func openLibraryGrid() {
        let inBar = app.tabBars.buttons["Library"]
        let tab = inBar.exists ? inBar : app.buttons.matching(NSPredicate(format: "label == 'Library'")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "No Library tab:\n\(app.debugDescription)")
        tab.tap()
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 15), "No poster.1:\n\(app.debugDescription)")
    }

    /// One launch: open the grid, let the first screen load, then swipe up
    /// every `gap` seconds. Returns the scroll's time window.
    private func scroll(base: String, frames: String, images: String, swipes: Int, velocity: XCUIGestureVelocity,
                        gap: TimeInterval) -> (Double, Double) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoOneServer", "-demoSeriesCount", "400",
                               "-demoLatency", "20", "-demoCoverBase", base,
                               "-frameTimingLog", frames, "-imageStatsLog", images]
        app.launch()
        openLibraryGrid()
        Thread.sleep(forTimeInterval: 3)
        let start = CACurrentMediaTime()
        let grid = app.windows.firstMatch
        for _ in 0..<swipes {
            grid.swipeUp(velocity: velocity)
            Thread.sleep(forTimeInterval: gap)
        }
        let end = CACurrentMediaTime()
        Thread.sleep(forTimeInterval: 2)
        app.terminate()
        return (start, end)
    }

    private func run(_ name: String, swipes: Int, velocity: XCUIGestureVelocity, gap: TimeInterval) throws {
        guard let server = ProcessInfo.processInfo.environment["MR_COVER_BASE"] else {
            throw XCTSkip("Set TEST_RUNNER_MR_COVER_BASE to tools/demo_cover_server.py's URL")
        }
        // A new path per run, so the first launch finds no covers on disk.
        let base = server.hasSuffix("/") ? server : server + "/"
        let run = base + "run\(Int(Date().timeIntervalSince1970))/"
        var report = ""
        for launch in ["cold", "warm"] {
            let frames = logPath("\(name)-\(launch)-frames"), images = logPath("\(name)-\(launch)-images")
            let window = scroll(base: run, frames: frames, images: images, swipes: swipes, velocity: velocity, gap: gap)
            report += GridSpeedReport.summary(platform: "iOS", name: "\(name) \(launch)", window: window,
                                              frames: frames, images: images) + "\n"
        }
        print(report)
        let attachment = XCTAttachment(string: report)
        attachment.name = "grid speed \(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testScrollTheLibraryGrid() throws {
        try run("steady", swipes: 12, velocity: .slow, gap: 1.0)
    }

    func testScrollTheLibraryGridQuickly() throws {
        try run("quick", swipes: 12, velocity: .fast, gap: 0.5)
    }
}

/// Reads the app's frame and image logs into one `GRID-SPEED` line.
enum GridSpeedReport {
    static func summary(platform: String, name: String, window: (Double, Double), frames: String, images: String) -> String {
        func fields(_ line: Substring) -> [String: String] {
            Dictionary(line.split(separator: " ").compactMap { part -> (String, String)? in
                let kv = part.split(separator: "=", maxSplits: 1)
                return kv.count == 2 ? (String(kv[0]), String(kv[1])) : nil
            }, uniquingKeysWith: { a, _ in a })
        }
        let frameLines = ((try? String(contentsOfFile: frames, encoding: .utf8)) ?? "").split(separator: "\n").map(fields)
        let inWindow = frameLines.filter { Double($0["t"] ?? "") .map { $0 >= window.0 && $0 <= window.1 + 1 } ?? false }
        let hitches = inWindow.compactMap { Double($0["hitch_ms"] ?? "") }
        let seconds = max(0.001, window.1 + 1 - window.0)
        let memory = frameLines.compactMap { Double($0["mem_mb"] ?? "") }
        let imageLines = ((try? String(contentsOfFile: images, encoding: .utf8)) ?? "").split(separator: "\n").map(fields)
        var sources: [String: Int] = [:]
        for line in imageLines { sources[line["src", default: "?"], default: 0] += 1 }
        func area(_ s: String?) -> Double? {
            guard let p = s?.split(separator: "x"), p.count == 2, let w = Double(p[0]), let h = Double(p[1]) else { return nil }
            return w * h
        }
        // Decoded pixels per pixel asked for, over fresh decodes.
        let ratios = imageLines.filter { $0["src"] != "memory" }.compactMap { line -> Double? in
            guard let d = area(line["decoded"]), let t = area(line["target"]), t > 0 else { return nil }
            return d / t
        }.sorted()
        let originals = imageLines.compactMap { $0["orig"] }
        let sourceText = sources.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
        return String(format: "GRID-SPEED %@ %@: hitch %.1f ms/s (%d hitches, worst %.0f ms) mem peak %.0f MB end %.0f MB; "
                      + "covers %@; decoded/target px median %.2f max %.2f; originals e.g. %@",
                      platform, name, hitches.reduce(0, +) / seconds, hitches.count, hitches.max() ?? 0,
                      memory.max() ?? 0, memory.last ?? 0, sourceText,
                      ratios.isEmpty ? 0 : ratios[ratios.count / 2], ratios.last ?? 0,
                      Array(Set(originals)).sorted().prefix(3).joined(separator: ","))
    }
}
