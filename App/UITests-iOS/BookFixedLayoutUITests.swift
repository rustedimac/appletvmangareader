import XCTest

/// BOK-35 on iPhone and iPad: fixed-layout EPUBs in the WebKit book reader
/// (`BookFixedLayout`, `BookWebSection.fixed`). The demo Alice made fixed
/// (`-readerBookFixed`): three 600 × 800 pages, the first a right-hand
/// cover. Each page is one screen; in landscape pages 2 and 3 share the
/// screen as a spread and turn together; in portrait they come one at a
/// time. A pinch on a page lifts the whole page into the picture viewer.
/// Screenshots in both orientations, Light and Dark, are attached for the
/// visual check (page fits, spread pages meet in the middle).
final class BookFixedLayoutUITests: XCTestCase {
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
    private var page: XCUIElement { element("book.page") }

    private func launch(appearance: String = "light") {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookFixed",
                               "-uiTestingAppearance", appearance]
        app.launch()
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load:\n\(app.debugDescription)")
        wait(page, "value == '1.1'")
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    /// A text block VoiceOver reads on the page (`BookAccessibilityPage`),
    /// not the same words elsewhere (the contents list names chapters too).
    private func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'book.block.' AND label CONTAINS %@", words)).firstMatch
    }

    private func turnForward() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    private func shot(_ name: String) {
        let orientation = XCUIDevice.shared.orientation.isLandscape ? "landscape" : "portrait"
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(orientation)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Landscape: the cover alone, then pages 2 and 3 together; the next
    /// turn passes both and reaches the end card.
    func testLandscapeShowsSpreads() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        shot("fixed-cover")
        turnForward()
        wait(page, "value == '2.1'")
        XCTAssertTrue(text("Pool of Tears").waitForExistence(slow: 8), "Page 2 isn't on screen")
        XCTAssertTrue(text("Caucus-Race").waitForExistence(slow: 8), "Page 3 isn't beside it")
        shot("fixed-spread")
        turnForward()
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 8) || page.exists == false,
                      "The spread didn't turn as one:\n\(app.debugDescription)")
    }

    /// Portrait: one page at a time.
    func testPortraitShowsOnePage() {
        launch(appearance: "dark")
        shot("fixed-cover-dark")
        turnForward()
        wait(page, "value == '2.1'")
        XCTAssertTrue(text("Pool of Tears").waitForExistence(slow: 8), "Page 2 isn't on screen")
        XCTAssertFalse(text("Caucus-Race").exists, "Portrait showed a spread")
        shot("fixed-page-dark")
        turnForward()
        wait(page, "value == '3.1'")
    }

    /// A pinch on the page lifts the whole page into the viewer.
    func testPinchZoomsThePage() {
        launch()
        XCTAssertTrue(element("book.picture.0").waitForExistence(slow: 8), "The page isn't a zoomable picture")
        page.pinch(withScale: 2.5, velocity: 4)
        XCTAssertTrue(element("book.pictureViewer.image").waitForExistence(slow: 5), "The pinch didn't open the viewer")
        shot("fixed-zoomed")
    }
}
