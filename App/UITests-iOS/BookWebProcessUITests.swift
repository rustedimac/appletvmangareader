import XCTest

/// The web book page when things go wrong. iOS may end WebKit's page
/// process while the app is in the background: the page then loads again
/// at the same place instead of staying blank, or at the next turn when it
/// doesn't load at once (`BookWebSection.onProcessEnded`;
/// `-bookWebKillInBackground`, debug builds, ends it whenever the app goes
/// to the background). Without the rules that block the web
/// (`BookWebRules`), a book opens in the native renderer instead of WebKit
/// (`-bookWebRulesMissing`).
final class BookWebProcessUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 10,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private func turnForward() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    /// The long demo book, a few pages in, so the place in the section is
    /// checked too.
    private func openAFewPagesIn(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookLong", "-bookWebKillInBackground"] + extra
        app.launch()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load:\n\(app.debugDescription)")
        // The page's first block of text, as VoiceOver reads it.
        wait(element("book.block.0"), "label != ''")
        for _ in 0..<6 where (page.value as? String) != "1.3" {
            turnForward()
            Thread.sleep(forTimeInterval: 0.6)
        }
    }

    func testPageComesBackAfterTheWebProcessEnds() {
        openAFewPagesIn()
        let page = element("book.page")
        let first = element("book.block.0")
        let value = page.value as? String
        let text = first.label
        XCTAssertFalse(text.isEmpty, "No page text before the background")

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()

        // A new page process starts first: seconds on a busy test Mac.
        XCTAssertTrue(page.waitForExistence(slow: 30), "The page didn't come back:\n\(app.debugDescription)")
        wait(first, "label != ''", timeout: 15)
        XCTAssertEqual(page.value as? String, value, "The page moved after its process ended")
        XCTAssertEqual(first.label, text, "A different page came back after its process ended")
    }

    /// The page didn't load again either: a turn asks for it and stays at
    /// the same place instead of going on to the next section.
    func testATurnLoadsThePageThatDidNotComeBack() {
        // The first section loads once, then fails 6 times.
        openAFewPagesIn(["-readerPageFaults", "book.0.page=fail6after1"])
        let page = element("book.page")
        XCTAssertEqual(page.value as? String, "1.3")

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()

        XCTAssertTrue(page.waitForNonExistence(timeout: 15 * ciSlow), "The page is still there")
        var told = false
        for _ in 0..<20 where !page.exists {
            turnForward()
            if element("reader.notice").exists { told = true }
        }
        XCTAssertTrue(page.waitForExistence(slow: 15), "The page didn't come back:\n\(app.debugDescription)")
        // A tap just as the page comes back turns it.
        wait(page, "value IN {'1.3', '1.4'}")
        XCTAssertTrue(told, "Nothing said the page didn't load")
    }

    func testBookOpensNativelyWithoutWebRules() {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/turn-timing")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let log = dir.appendingPathComponent("iOS-book-rules-missing.log").path
        try? FileManager.default.removeItem(atPath: log)
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-bookWebRulesMissing", "-turnTimingLog", log]
        app.launch()
        let page = element("book.page")
        // The page's first block of text, as VoiceOver reads it.
        let first = element("book.block.0")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load:\n\(app.debugDescription)")
        wait(first, "label != ''")
        let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        XCTAssertTrue(text.contains("book-open engine=native"), "The book didn't open natively:\n\(text)")
        XCTAssertFalse(text.contains("engine=webkit"), "The book opened in WebKit without the rules:\n\(text)")
    }
}
