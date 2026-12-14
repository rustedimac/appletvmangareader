import XCTest

/// The reader zooming out of the On Deck bar and back into it, as Music's
/// player does with its mini player, with Apple's zoom transition
/// (docs/ON_DECK.md, "Opening from and closing into the bar"; TESTING_GUIDE
/// IOS-72). From the first tap on the bar the app's animations run ten
/// times slower and start a second and a half after each tap, once the tap
/// has returned (`-slowOnDeckZoom`), and the frames are kept as screenshots
/// for a look by eye beside Music's (Screenshots on request, docs/CI.md);
/// the tests check that the reader opens, closes and the bar takes a tap
/// after.
final class OnDeckZoomUITests: XCTestCase {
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
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress", "-slowOnDeckZoom"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    private var device: String { isPad ? "iPad" : "iPhone" }
    private var reader: XCUIElement { element("reader.paged") }

    /// Each tab draws its own bar; the one on screen.
    private var bar: XCUIElement {
        let all = app.descendants(matching: .any).matching(identifier: "onDeck.open")
        return all.allElementsBoundByIndex.first { $0.exists && $0.isHittable } ?? all.firstMatch
    }

    /// Opens Home's first poster and reads from Continue, then closes the
    /// reader (at normal speed) so the series is On Deck.
    private func putASeriesOnDeck() {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home:\n\(app.debugDescription)")
        poster.tap()
        let read = element("series.continue")
        XCTAssertTrue(read.waitForExistence(slow: 10), "No Continue button:\n\(app.debugDescription)")
        read.tap()
        XCTAssertTrue(reader.waitForExistence(slow: 15), "Reader didn't open")
        tapClose()
        XCTAssertTrue(bar.waitForExistence(slow: 10), "No On Deck bar:\n\(app.debugDescription)")
        // The bar now sits over the series page, as Music's sits over a page.
        sleep(2)
    }

    private func tapClose() {
        let close = element("reader.chrome.close")
        if !close.waitForExistence(slow: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No Close button")
        close.tap()
    }

    /// Screenshots every 0.3 s through the pause and the slowed zoom
    /// (about 4 s at a tenth of the speed).
    private func keepFrames(_ name: String, count: Int = 24) {
        for frame in 1...count {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = String(format: "%@ %02d", name, frame)
            shot.lifetime = .keepAlways
            add(shot)
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    /// Taps the bar: the reader zooms out of it.
    private func openFromTheBar(_ name: String) {
        bar.tap()
        keepFrames("\(name), open")
        XCTAssertTrue(reader.waitForExistence(slow: 20), "The reader didn't open from the bar")
    }

    private func checkClosedIntoTheBar() {
        XCTAssertTrue(reader.waitForNonExistence(timeout: 20), "The reader is still open")
        XCTAssertTrue(bar.waitForExistence(slow: 5), "No On Deck bar after the zoom:\n\(app.debugDescription)")
        sleep(3)
        bar.tap()
        XCTAssertTrue(reader.waitForExistence(slow: 20), "The bar didn't take a tap after the zoom")
    }

    func testReaderZoomsOutOfTheBarAndBackIn() {
        launch()
        putASeriesOnDeck()
        let name = "On Deck zoom, \(device) portrait"
        openFromTheBar(name)
        sleep(6)
        tapClose()
        keepFrames("\(name), Close")
        checkClosedIntoTheBar()
    }

    func testReaderZoomsOutOfTheBarAndBackInLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        putASeriesOnDeck()
        let name = "On Deck zoom, \(device) landscape"
        openFromTheBar(name)
        sleep(6)
        tapClose()
        keepFrames("\(name), Close")
        checkClosedIntoTheBar()
    }

    /// A swipe down that closes: the zoom takes the reader from where the
    /// finger let go, with no slide off the screen first.
    func testSwipeDownZoomsBackIntoTheBar() {
        launch()
        putASeriesOnDeck()
        let name = "On Deck zoom, \(device) swipe down"
        openFromTheBar(name)
        sleep(6)
        let start = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        let end = start.withOffset(CGVector(dx: 0, dy: app.windows.firstMatch.frame.height * 0.4))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        keepFrames("\(name), close")
        checkClosedIntoTheBar()
    }

    /// A pinch on the page zooms the page, never closes the reader (the
    /// system's own swipe and pinch to dismiss the zoom are off).
    func testPinchKeepsTheReaderOpen() {
        launch()
        putASeriesOnDeck()
        bar.tap()
        XCTAssertTrue(reader.waitForExistence(slow: 20), "The reader didn't open from the bar")
        sleep(6)
        reader.pinch(withScale: 0.5, velocity: -1)
        sleep(6)
        XCTAssertTrue(reader.exists, "A pinch closed the reader")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "On Deck zoom, \(device) after a pinch in"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
