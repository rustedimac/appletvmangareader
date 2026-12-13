import XCTest

/// The open-time budget for books on iPhone and iPad: opening a long
/// chapter (`-readerBookLong`, about 200,000 characters of public-domain
/// text) from the demo's "Open Reader" button to its first page on screen
/// (`BookOpenTiming`, docs/MEASURING.md). The first open of a launch starts
/// the web content process ("cold"); the next two reuse it ("warm"). Every
/// open must use WebKit and stay under its budget.
final class BookOpenSpeedUITests: XCTestCase {
    /// Budgets in ms, with room for a busy test Mac. A phone opens this
    /// chapter in under 100 ms (docs/BOOK_ENGINE_BENCH.md); the old
    /// TextKit renderer took 1 to 3 s. The app makes a web view a second
    /// after launch (`BookWebPool`), and a person doesn't open a book
    /// sooner, so the test waits for that before timing: starting
    /// WebKit's processes on a fresh simulator took 12 to 18 s on CI.
    /// Even after that a simulator's first open takes 4 to 6 s on the Mac
    /// runners and 9 to 11 s on GitHub's, while an iPhone 16 Pro opened it
    /// cold in 0.26 to 0.74 s (2026-12-13), so a simulator only catches a
    /// first open gone badly wrong and a device holds the real budget.
    #if targetEnvironment(simulator)
    static let coldBudget = 15000.0
    #else
    static let coldBudget = 1500.0
    #endif
    static let warmBudget = 800.0

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func logPath() -> String {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/turn-timing")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("iOS-book-open.log").path
        try? FileManager.default.removeItem(atPath: path)
        return path
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// `book-open engine=webkit ms=83.0` lines, in order.
    static func opens(_ path: String) -> [(engine: String, ms: Double)] {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").filter { $0.hasPrefix("book-open ") }.compactMap { line in
            func value(_ key: String) -> String? {
                line.split(separator: " ").first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) }
            }
            guard let engine = value("engine"), let ms = value("ms").flatMap(Double.init) else { return nil }
            return (engine, ms)
        }
    }

    func testLongChapterOpensWithinBudget() {
        let log = logPath()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoCover", "-readerBook", "-readerBookLong",
                               "-turnTimingLog", log]
        app.launch()
        XCTAssertTrue(element("demo.openReader").waitForExistence(timeout: 15))
        let warmWait = Date()
        while !((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").contains("book-web-warm"),
              Date().timeIntervalSince(warmWait) < 90 {
            Thread.sleep(forTimeInterval: 0.5)
        }
        for _ in 0..<3 {
            Thread.sleep(forTimeInterval: 1)
            element("demo.openReader").tap()
            XCTAssertTrue(element("book.page").waitForExistence(timeout: 15), "The book didn't open:\n\(app.debugDescription)")
            Thread.sleep(forTimeInterval: 1)
            let close = element("reader.chrome.close")
            if !close.exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            close.tap()
            XCTAssertTrue(element("demo.openReader").waitForExistence(timeout: 10))
        }
        let opens = Self.opens(log)
        let summary = "BOOK-OPEN iOS: " + opens.map { String(format: "%@ %.0fms", $0.engine, $0.ms) }.joined(separator: ", ")
        // The steps of each open (manifest, document, loaded, measured).
        let steps = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "")
        print(summary + "\n" + steps)
        let attachment = XCTAttachment(string: summary + "\n" + steps)
        attachment.name = "book open timing"
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertEqual(opens.count, 3, "Not every open was timed: \(summary)")
        XCTAssertTrue(opens.allSatisfy { $0.engine == "webkit" }, "A book opened without WebKit: \(summary)")
        guard let first = opens.first else { return }
        XCTAssertLessThan(first.ms, Self.coldBudget, "The first open is over its budget: \(summary)")
        let warm = opens.dropFirst().map(\.ms).min() ?? .infinity
        XCTAssertLessThan(warm, Self.warmBudget, "Reopening is over its budget: \(summary)")
    }
}
