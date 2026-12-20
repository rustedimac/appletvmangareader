import XCTest

/// BOK-33: vertical Japanese writing on iPhone and iPad. The demo's
/// Japanese opening (Aozora Bunko, with its ruby) says `vertical-rl` and
/// declares no page direction, as a Kavita book does: Book Writing's
/// Automatic sets it vertically and the pages turn right to left.
/// Screenshots in Light and Dark, both orientations, are kept for the
/// visual check on iPhone, iPad and iPad mini.
final class BookVerticalUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var page: XCUIElement { element("book.page") }

    private func open(_ appearance: String) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookJapanese", "-readerBookVertical",
                               "-uiTestingAppearance", appearance]
        app.launch()
        XCTAssertTrue(page.waitForExistence(timeout: 20), "The book didn't load")
    }

    private func shot(_ name: String) {
        let orientation = XCUIDevice.shared.orientation.isLandscape ? "landscape" : "portrait"
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(orientation)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Drags the options panel up by a few rows (as `BookTypographyUITests`).
    private func scrollPanel() {
        let win = app.windows.firstMatch.frame
        let visible = element("reader.options.panel").frame.intersection(win)
        guard !visible.isEmpty else { return }
        func point(_ y: CGFloat) -> XCUICoordinate {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: (visible.midX - win.minX) / win.width,
                                                                            dy: (y - win.minY) / win.height))
        }
        point(visible.maxY - 40).press(forDuration: 0.05, thenDragTo: point(max(visible.minY + 80, visible.maxY - 260)),
                                       withVelocity: .fast, thenHoldForDuration: 0.2)
        sleep(1)
    }

    private func tap(_ x: CGFloat) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
    }

    private func wait(_ format: String, _ message: String) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: page)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 8), .completed, "\(message): \(String(describing: page.value))")
    }

    /// Automatic reads the book vertically, and a tap on the left turns
    /// forward; the Writing row says it follows the default.
    func testAutomaticReadsVerticallyRightToLeft() {
        for appearance in ["light", "dark"] {
            open(appearance)
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                XCUIDevice.shared.orientation = orientation
                sleep(2)
                shot("book-vertical-\(appearance)")
            }
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
            wait("value == '1.1'", "The book didn't open on its first page")
            tap(0.1)
            // The next page, or the next chapter when the opening fits on
            // one screen.
            wait("value == '1.2' OR value BEGINSWITH '2.'", "A left tap didn't turn forward")
            tap(0.9)
            wait("value == '1.1'", "A right tap didn't turn back")
            app.terminate()
        }
    }

    /// iPad landscape: the demo's opening fits one screen, so the next
    /// page is the next chapter (no blank page after it).
    func testOpeningFitsOneLandscapePage() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        open("light")
        sleep(2)
        wait("value == '1.1'", "The book didn't open on its first page")
        tap(0.1)
        wait("value BEGINSWITH '2.'", "A blank second page came before the next chapter")
    }

    /// The reader's Writing row: Default follows Book Writing; Horizontal
    /// sets this series across, and Default goes back.
    func testWritingRowPerSeries() {
        open("light")
        let options = app.buttons["reader.chrome.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 10), "No options button")
        options.tap()
        let row = app.buttons["book.menu.writing"]
        for _ in 0..<4 where !row.isHittable { scrollPanel() }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "No Writing row")
        XCTAssertEqual(row.value as? String, "Default: Automatic")
        for choice in ["Horizontal", "Default: Automatic"] {
            row.tap()
            let button = app.buttons[choice].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), "No \(choice)")
            button.tap()
            let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", choice), object: row)
            XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed, "Writing isn't \(choice)")
            shot("book-writing-\(choice == "Horizontal" ? "horizontal" : "default")")
        }
    }
}
