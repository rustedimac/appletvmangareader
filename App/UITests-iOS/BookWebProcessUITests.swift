import XCTest

/// The web book page when things go wrong. iOS may end WebKit's page
/// process while the app is in the background: the page then loads again
/// at the same place instead of staying blank
/// (`BookWebSection.onProcessEnded`; `-bookWebKillInBackground`, debug
/// builds, ends it whenever the app goes to the background). Without the
/// rules that block the web (`BookWebRules`), a book opens in the native
/// renderer instead of WebKit (`-bookWebRulesMissing`).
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

    func testPageComesBackAfterTheWebProcessEnds() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookLong", "-bookWebKillInBackground"]
        app.launch()
        let page = element("book.page")
        // The page's first block of text, as VoiceOver reads it.
        let first = element("book.block.0")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load:\n\(app.debugDescription)")
        wait(first, "label != ''")
        // Move a few pages in, so the place in the section is checked too.
        for _ in 0..<6 where (page.value as? String) != "1.3" {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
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
