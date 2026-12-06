import XCTest

/// Times opening a chapter from the demo's "Open Reader" button to the
/// opening page set on screen (`ChapterOpenTiming`, docs/MEASURING.md), with
/// real scanned pages (the tutorial's Pepper&Carrot, 21 pages) and chapter
/// preloading on. Each run launches 3 times; per launch the first open is
/// cold (nothing cached) and two reopens are warm. `-readerDemoLatency`
/// gives the page list and every page a LAN-like delay. Nothing is asserted
/// about speed; `OPEN-SPEED` lines are printed and attached. The tvOS twin is
/// in UITests.
final class ChapterOpenSpeedUITests: XCTestCase {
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
        let path = dir.appendingPathComponent("iOS-open-\(name).log").path
        try? FileManager.default.removeItem(atPath: path)
        return path
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func waitShown(_ index: Int) {
        let shown = NSPredicate(format: "value BEGINSWITH 'loaded' OR value BEGINSWITH 'cropped'")
        let exp = XCTNSPredicateExpectation(predicate: shown, object: element("reader.page.\(index)"))
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 20 * ciSlow), .completed,
                       "Page \(index + 1) never showed:\n\(app.debugDescription)")
    }

    private func run(_ name: String, latency: Int, startPage: Int) {
        var cold: [Double] = [], warm: [Double] = [], lists: [Double] = []
        for _ in 0..<3 {
            let log = logPath(name)
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoCover", "-readerPreload",
                                   "-readerDirection", "leftToRight", "-readerLayout", "single",
                                   "-readerDirectionCueOff", "1", "-readerStartPage", "\(startPage)",
                                   "-readerDemoLatency", "\(latency)",
                                   "-readerDemoPageFiles", Self.pageFiles.joined(separator: ","),
                                   "-turnTimingLog", log]
            app.launch()
            XCTAssertTrue(element("demo.openReader").waitForExistence(slow: 15))
            for _ in 0..<3 {
                Thread.sleep(forTimeInterval: 1)
                element("demo.openReader").tap()
                waitShown(startPage)
                Thread.sleep(forTimeInterval: 1.5)
                let close = element("reader.chrome.close")
                if !close.exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
                XCTAssertTrue(close.waitForExistence(slow: 5))
                close.tap()
                XCTAssertTrue(element("demo.openReader").waitForExistence(slow: 10))
            }
            let opens = Self.opens(log)
            if let first = opens.first { cold.append(first.ms); lists.append(first.list) }
            warm += opens.dropFirst().map(\.ms)
            app.terminate()
        }
        report(name, cold: cold, warm: warm, lists: lists)
    }

    static func opens(_ path: String) -> [(ms: Double, list: Double)] {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").filter { $0.hasPrefix("open ") && $0.hasSuffix("shown") }.compactMap { line in
            func value(_ key: String) -> Double? {
                line.split(separator: " ").first { $0.hasPrefix(key + "=") }.flatMap { Double($0.dropFirst(key.count + 1)) }
            }
            guard let ms = value("ms") else { return nil }
            return (ms, value("list_ms") ?? 0)
        }
    }

    private func report(_ name: String, cold: [Double], warm: [Double], lists: [Double]) {
        func median(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.sorted()[v.count / 2] }
        let summary = String(format: "OPEN-SPEED iOS %@: cold median=%.0fms max=%.0fms (page list %.0fms) warm median=%.0fms max=%.0fms n=%d/%d",
                             name, median(cold), cold.max() ?? 0, median(lists), median(warm), warm.max() ?? 0,
                             cold.count, warm.count)
        print(summary)
        let attachment = XCTAttachment(string: summary + "\ncold \(cold)\nwarm \(warm)")
        attachment.name = "open timing \(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertEqual(cold.count, 3, "Not every cold open was timed")
    }

    func testOpenOnTheFirstPage() {
        run("first", latency: 0, startPage: 0)
    }

    func testOpenOnTheFirstPageLAN() {
        run("first-lan", latency: 40, startPage: 0)
    }

    func testResumeMidChapterLAN() {
        run("resume-lan", latency: 40, startPage: 10)
    }
}
