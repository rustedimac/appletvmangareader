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

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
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
        launch(["-readerBookLong"] + extra)
        let page = element("book.page")
        for _ in 0..<6 where (page.value as? String) != "1.3" {
            turnForward()
            Thread.sleep(forTimeInterval: 0.6)
        }
    }

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-bookWebKillInBackground"] + extra
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 15), "The book didn't load:\n\(app.debugDescription)")
        // The page's first block of text, as VoiceOver reads it.
        wait(element("book.block.0"), "label != ''")
    }

    private func goToTheBackgroundAndBack() {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
    }

    /// The words in a text block VoiceOver reads on the page.
    private func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'book.block.' AND label CONTAINS %@", words)).firstMatch
    }

    private func checkBothPagesShow(_ when: String) {
        XCTAssertTrue(text("Pool of Tears").waitForExistence(slow: 30), "No page 2 \(when):\n\(app.debugDescription)")
        XCTAssertTrue(text("Caucus-Race").waitForExistence(slow: 15), "No page 3 \(when):\n\(app.debugDescription)")
    }

    /// Both pages of a fixed-layout spread come back.
    func testBothPagesOfASpreadComeBack() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(["-readerBookFixed"])
        turnForward()
        checkBothPagesShow("in the spread")
        goToTheBackgroundAndBack()
        checkBothPagesShow("after the background")
    }

    /// Upright only one page is on screen; the other one comes when the
    /// screen turns.
    func testTheOtherPageOfASpreadComesWhenTheScreenTurns() {
        launch(["-readerBookFixed"])
        turnForward()
        wait(element("book.page"), "value == '2.1'")
        goToTheBackgroundAndBack()
        XCTAssertTrue(text("Pool of Tears").waitForExistence(slow: 30), "Page 2 didn't come back:\n\(app.debugDescription)")
        XCUIDevice.shared.orientation = .landscapeLeft
        checkBothPagesShow("after the screen turned")
    }

    /// The page doesn't load at once and the screen turns meanwhile: it
    /// comes back at the same place in the text, not at the same number.
    /// Here a turn brings it back.
    func testThePlaceIsKeptWhenTheScreenTurnsBeforeThePageIsBack() throws {
        try checkThePlaceIsKept(faults: "book.0.page=fail6after1")
    }

    /// The same when turning the screen brings it back.
    func testThePlaceIsKeptWhenTurningTheScreenBringsThePageBack() throws {
        try checkThePlaceIsKept(faults: "book.0.page=fail1after1")
    }

    private func checkThePlaceIsKept(faults: String) throws {
        launch(["-readerBookLong", "-readerPageFaults", faults])
        let page = element("book.page"), slider = element("book.bar.slider")
        XCTAssertTrue(slider.waitForExistence(slow: 5), "No slider")
        // By coordinates, as in BookPageBarUITests: the slider is the app's own.
        func point(_ x: CGFloat) -> XCUICoordinate { slider.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)) }
        func number() throws -> Int { try XCTUnwrap((page.value as? String)?.split(separator: ".").last.flatMap { Int($0) }) }
        // Each of the three sections is a third of the slider. A drag while
        // the book is still settling can be lost: drag again.
        for _ in 0..<3 where try number() < 10 {
            point(0.02).press(forDuration: 0.05, thenDragTo: point(0.2))
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertGreaterThan(try number(), 10, "The slider didn't move")
        // " · Page 22 of 37": the page and how many the section has.
        let label = element("reader.chrome.timeLeft")
        func place() throws -> (page: Double, of: Double) {
            let numbers = label.label.split { !$0.isNumber }.compactMap { Double($0) }
            return try XCTUnwrap(numbers.count >= 2 ? (numbers[0], numbers[1]) : nil,
                                 "No page number in the top bar: \(label.label)")
        }
        let upright = try place()

        goToTheBackgroundAndBack()
        XCTAssertTrue(page.waitForNonExistence(timeout: 15 * ciSlow), "The page is still there")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2)
        for _ in 0..<20 where !page.exists { turnForward() }
        XCTAssertTrue(page.waitForExistence(slow: 15), "The page didn't come back:\n\(app.debugDescription)")
        // Sideways the section has another number of pages: about twice as many on an iPhone.
        let sideways = try place()
        XCTAssertNotEqual(sideways.of, upright.of, "As many pages sideways: nothing was tested")
        XCTAssertEqual(sideways.page / sideways.of, upright.page / upright.of, accuracy: 0.05,
                       "Page \(upright.page) of \(upright.of) came back as \(sideways.page) of \(sideways.of)")
    }

    func testPageComesBackAfterTheWebProcessEnds() {
        openAFewPagesIn()
        let page = element("book.page")
        let first = element("book.block.0")
        let value = page.value as? String
        let text = first.label
        XCTAssertFalse(text.isEmpty, "No page text before the background")

        goToTheBackgroundAndBack()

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

        goToTheBackgroundAndBack()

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

    /// A book closed while it opens lets go of its web view once: the next
    /// book, which may have it by then, keeps its own pages.
    func testABookClosedWhileItOpensLeavesTheNextOneAlone() throws {
        app = XCUIApplication()
        // Each page takes this many more seconds to lay out.
        let slow = 6 * ciSlow
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoCover", "-readerBook", "-bookWebSlowLayout", "\(slow)"]
        app.launch()
        let close = element("reader.chrome.close")
        XCTAssertTrue(close.waitForExistence(slow: 15), "No Close while the book opens:\n\(app.debugDescription)")
        try XCTSkipIf(element("book.page").exists, "The book opened before it could be closed")
        close.tap()
        let open = element("demo.openReader")
        XCTAssertTrue(open.waitForExistence(slow: 10), "The book didn't close")
        open.tap()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 30), "The book didn't open:\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: slow + 2) // the next section is fetched ahead by now
        turnForward()
        wait(page, "value == '1.2'")
        wait(element("book.block.0"), "label != ''")
        XCTAssertFalse(text("Pool of Tears").exists, "The next section's text is on this page:\n\(app.debugDescription)")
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
