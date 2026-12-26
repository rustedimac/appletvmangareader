import XCTest

/// BOK-38: Apple TV books laid out with TextKit 2 against TextKit 1
/// (`-bookTextKit1 YES`): no word lost, repeated or moved at a page break,
/// and a long chapter opens faster. Screenshots of the same pages from
/// both engines are kept to compare by eye.
final class BookTextKit2UITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private var page: XCUIElement { app.descendants(matching: .any)["book.page"] }
    private var edge: XCUIElement { app.descendants(matching: .any)["book.edge"] }

    private func launch(textKit1: Bool, _ extra: [String], timeout: TimeInterval = 15) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"] + extra + (textKit1 ? ["-bookTextKit1", "YES"] : [])
        app.launch()
        XCTAssertTrue(page.waitForExistence(timeout: timeout), "The book didn't open")
    }

    /// Turns through Part One and returns its words without the spaces.
    private func read(_ name: String, textKit1: Bool, _ extra: [String]) -> String {
        launch(textKit1: textKit1, extra)
        var text = ""
        var pages = 0
        while !edge.exists, pages < 30 {
            pages += 1
            let at = page.value as? String ?? ""
            text += page.label
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "\(name)-\(at)-textkit\(textKit1 ? 1 : 2)"
            shot.lifetime = .keepAlways
            add(shot)
            remote.press(.right)
            let turned = NSPredicate { [self] _, _ in edge.exists || (page.value as? String ?? "") != at }
            wait(for: [XCTNSPredicateExpectation(predicate: turned, object: nil)], timeout: 10)
        }
        XCTAssertTrue(edge.exists, "Never reached the end of Part One")
        return text.filter { !$0.isWhitespace }
    }

    func testSameWordsAsTextKit1() {
        let extra = ["-readerBookImages"]
        XCTAssertEqual(read("alice", textKit1: false, extra), read("alice", textKit1: true, extra))
    }

    func testSameWordsInJapaneseWithFurigana() {
        let extra = ["-readerBookJapanese", "-readerBookVertical"]
        XCTAssertEqual(read("neko", textKit1: false, extra), read("neko", textKit1: true, extra))
    }

    /// Opens a long chapter (about 200,000 characters) with both engines
    /// on the same machine (`BookOpenTiming`). Times the layout alone: how
    /// long the chapter takes to arrive has nothing to do with the engine.
    func testLongChapterOpensFasterThanTextKit1() throws {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("tvOS-book-open.log")
        try? FileManager.default.removeItem(at: log)
        for textKit1 in [false, true] {
            launch(textKit1: textKit1, ["-readerBookLong", "-turnTimingLog", log.path], timeout: 60)
            app.terminate()
        }
        let text = try String(contentsOf: log, encoding: .utf8)
        print("BOOK-OPEN tvOS (TextKit 2, then 1):\n\(text)")
        let times = text.split(separator: "\n").filter { $0.hasPrefix("book-open ") }
            .compactMap { line -> Double? in
                let steps = line.split(separator: " ")
                func ms(_ name: String) -> Double? {
                    steps.first { $0.hasPrefix("\(name)=") }.flatMap { Double($0.dropFirst(name.count + 1)) }
                }
                guard let shown = ms("ms"), let text = ms("text_ms") else { return nil }
                return shown - text
            }
        XCTAssertEqual(times.count, 2, text)
        XCTAssertLessThan(times[0], times[1] / 2, "TextKit 2 isn't twice as fast: \(text)")
    }
}
