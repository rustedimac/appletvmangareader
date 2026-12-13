import XCTest

/// The reader opening out of and closing into the On Deck bar as one card,
/// like Music's mini player (docs/ON_DECK.md, "Opening from and closing into
/// the bar"; TESTING_GUIDE IOS-72). The card runs eight times slower here
/// (`-slowOnDeckMorph`) and its frames are kept as screenshots for a look
/// by eye (CI's ios-screenshots artifact); the test checks that the bar is
/// there and takes taps once it ends.
final class OnDeckMorphUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress", "-slowOnDeckMorph"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    private var device: String { isPad ? "iPad" : "iPhone" }

    /// Each tab draws its own bar; the one on screen.
    private var bar: XCUIElement {
        let all = app.descendants(matching: .any).matching(identifier: "onDeck.open")
        return all.allElementsBoundByIndex.first { $0.exists && $0.isHittable } ?? all.firstMatch
    }

    /// Opens Home's first poster and reads from Continue, with the bars up.
    private func openReader() {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home:\n\(app.debugDescription)")
        poster.tap()
        let read = element("series.continue")
        XCTAssertTrue(read.waitForExistence(slow: 10), "No Continue button:\n\(app.debugDescription)")
        read.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "Reader didn't open")
    }

    /// Screenshots every 0.4 s through the slowed card (6 s at 8×).
    private func keepFrames(_ name: String) {
        for frame in 1...15 {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "\(name) \(frame)"
            shot.lifetime = .keepAlways
            add(shot)
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    private func checkBarTakesTaps() {
        XCTAssertTrue(bar.waitForExistence(slow: 5), "No On Deck bar after the morph:\n\(app.debugDescription)")
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 5), "The reader is still open")
        bar.tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "The bar didn't take a tap after the morph")
    }

    func testCloseButtonMorphsIntoTheBar() {
        launch()
        openReader()
        let close = element("reader.chrome.close")
        if !close.waitForExistence(slow: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No Close button")
        close.tap()
        keepFrames("On Deck morph, Close, \(device) portrait")
        checkBarTakesTaps()
    }

    func testCloseButtonMorphsIntoTheBarInLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        openReader()
        let close = element("reader.chrome.close")
        if !close.waitForExistence(slow: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No Close button")
        close.tap()
        keepFrames("On Deck morph, Close, \(device) landscape")
        checkBarTakesTaps()
    }

    /// A swipe down that closes: the morph starts where the finger left the
    /// reader, with no slide off the screen first.
    func testSwipeDownMorphsFromWhereItWasLet() {
        launch()
        openReader()
        sleep(1)
        let start = element("reader.paged").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: app.windows.firstMatch.frame.height * 0.45))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        keepFrames("On Deck morph, swipe down, \(device) portrait")
        checkBarTakesTaps()
    }

    /// A tap on the bar grows the reader out of it: frames kept, then the
    /// reader takes taps (its chrome shows).
    func testTapOnTheBarGrowsTheReaderOutOfIt() {
        launch()
        openReader()
        let close = element("reader.chrome.close")
        if !close.waitForExistence(slow: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No Close button")
        close.tap()
        XCTAssertTrue(bar.waitForExistence(slow: 10), "No On Deck bar:\n\(app.debugDescription)")
        sleep(7)
        bar.tap()
        keepFrames("On Deck card, open, \(device) portrait")
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 10), "The reader didn't open from the bar")
        XCTAssertTrue(element("reader.paged").isHittable, "The reader isn't on screen after growing out of the bar")
    }
}
