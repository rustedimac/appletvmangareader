import XCTest

/// The reader growing out of the On Deck bar as a card and going back
/// into it, as Music's player does with its mini player (docs/ON_DECK.md,
/// "Opening from and closing into the bar"; TESTING_GUIDE IOS-72). The
/// card's motion runs ten times slower and starts a second and a half after
/// each tap, once the tap has returned (`-slowOnDeckZoom`), and the frames
/// are kept as screenshots for a look by eye beside Music's (Screenshots on
/// request, docs/CI.md); the tests check that the reader opens, closes and
/// the bar takes a tap after.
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

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress", "-slowOnDeckZoom"] + extra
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
    /// reader so the series is On Deck: a first close, with no bar yet to
    /// say where it lands. `folded` (iPhone): the tabs are folded first.
    private func putASeriesOnDeck(folded: Bool = false) {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home:\n\(app.debugDescription)")
        poster.tap()
        let read = element("series.continue")
        XCTAssertTrue(read.waitForExistence(slow: 10), "No Continue button:\n\(app.debugDescription)")
        if folded {
            // Dragged, not `swipeUp`: on iOS 27.2 that starts in the top bar
            // in iPhone landscape. More than once: a drag goes nowhere while
            // the page still loads.
            let settings = app.tabBars.buttons["Settings"]
            let window = app.windows.firstMatch
            for _ in 1...4 where settings.exists {
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
                    .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
                _ = settings.waitForNonExistence(timeout: 2 * ciSlow)
            }
            XCTAssertFalse(settings.exists, "The tabs didn't fold")
            sleep(1)
            let chapters = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.'"))
            // One clear of the bars: a row under them counts as hittable too.
            let screen = window.frame
            let row = chapters.allElementsBoundByIndex.first {
                $0.isHittable && $0.frame.minY > screen.height * 0.25 && $0.frame.maxY < screen.height * 0.8
            }
            XCTAssertNotNil(row, "No chapter row clear of the bars")
            row?.tap()
        } else {
            read.tap()
        }
        XCTAssertTrue(reader.waitForExistence(slow: 15), "Reader didn't open")
        tapClose()
        checkLanding()
    }

    /// The slowed card on its way goes where the bar then is. The bar sits
    /// over the series page, as Music's sits over a page; the card lands on
    /// it about 5.5 s after the Close.
    private func checkLanding(file: StaticString = #filePath, line: UInt = #line) {
        let card = element("onDeck.closing")
        XCTAssertTrue(card.waitForExistence(slow: 10), "The reader didn't shrink into the bar", file: file, line: line)
        let landing = NSCoder.cgRect(for: card.value as? String ?? "")
        XCTAssertTrue(bar.waitForExistence(slow: 10), "No On Deck bar:\n\(app.debugDescription)", file: file, line: line)
        sleep(8)
        let place = element("onDeck").frame
        for (landed, there) in [(landing.minX, place.minX), (landing.minY, place.minY), (landing.maxX, place.maxX), (landing.maxY, place.maxY)] {
            XCTAssertEqual(landed, there, accuracy: 2, "The card landed at \(landing), the bar is at \(place)", file: file, line: line)
        }
    }

    /// Taps Close, bringing the bars up first if they're hidden; with
    /// `tapping` false only brings them up.
    private func tapClose(tapping: Bool = true) {
        let close = element("reader.chrome.close")
        if !close.waitForExistence(slow: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No Close button")
        if tapping { close.tap() }
    }

    /// Screenshots every 0.3 s through the pause and the slowed card (about
    /// 4.5 s at a tenth of the speed).
    private func keepFrames(_ name: String, count: Int = 24) {
        for frame in 1...count {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = String(format: "%@ %02d", name, frame)
            shot.lifetime = .keepAlways
            add(shot)
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    /// Taps the bar: the reader grows out of it.
    private func openFromTheBar(_ name: String) {
        bar.tap()
        XCTAssertTrue(element("onDeck.opening").waitForExistence(slow: 10), "The page and bars don't come up with the card")
        keepFrames("\(name), open")
        XCTAssertTrue(reader.waitForExistence(slow: 20), "The reader didn't open from the bar")
    }

    private func checkClosedIntoTheBar() {
        XCTAssertTrue(reader.waitForNonExistence(timeout: 20), "The reader is still open")
        XCTAssertTrue(bar.waitForExistence(slow: 5), "No On Deck bar after the card:\n\(app.debugDescription)")
        // The slowed card lands on the bar about 5.5 s after the Close.
        sleep(8)
        bar.tap()
        XCTAssertTrue(reader.waitForExistence(slow: 20), "The bar didn't take a tap after the card")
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

    /// iPhone: a series' first close while the tabs are folded goes between
    /// them, where its bar then shows.
    func testFirstCloseLandsBetweenTheFoldedTabs() throws {
        try XCTSkipIf(isPad, "The iPad menu never folds")
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            launch(["-demoLongSeries", "40"])
            putASeriesOnDeck(folded: true)
            app.terminate()
        }
    }

    /// A swipe down that closes: the card carries on into the bar from where
    /// the finger let it go, with no pause, spring back or slide off first.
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

    /// Escape while the reader is still opening: the same card turns around
    /// and goes back into the bar.
    func testEscapeDuringTheOpeningGoesBackIntoTheBar() {
        launch()
        putASeriesOnDeck()
        bar.tap()
        // It is built under the slowed card, seconds before the card is full.
        XCTAssertTrue(reader.waitForExistence(slow: 20), "The reader didn't open from the bar")
        app.typeKey("\u{241B}", modifierFlags: [])
        keepFrames("On Deck zoom, \(device) Escape while opening")
        checkClosedIntoTheBar()
    }

    /// The screen turns while the reader is still opening: the card, now the
    /// wrong size, gives way to the reader at once.
    func testTurningTheScreenDuringTheOpeningShowsTheReader() {
        launch()
        putASeriesOnDeck()
        bar.tap()
        XCTAssertTrue(reader.waitForExistence(slow: 20), "The reader didn't open from the bar")
        XCUIDevice.shared.orientation = .landscapeLeft
        keepFrames("On Deck zoom, \(device) turned while opening", count: 8)
        tapClose()
        checkClosedIntoTheBar()
    }

    /// A reader opened from the series page, not the bar, goes into the
    /// bar as the same card (John, 2026-12-19), also from a swipe and while
    /// annotating. The frames are for a look by eye.
    func testReaderOpenedElsewhereClosesIntoTheBar() {
        launch()
        putASeriesOnDeck()
        for way in ["Close", "swipe down", "annotating"] {
            let name = "On Deck zoom, \(device) from the series page, \(way)"
            let read = element("series.continue")
            XCTAssertTrue(read.waitForExistence(slow: 10), "No Continue button:\n\(app.debugDescription)")
            read.tap()
            XCTAssertTrue(reader.waitForExistence(slow: 15), "Reader didn't open")
            sleep(3)
            switch way {
            case "swipe down":
                let start = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                let end = start.withOffset(CGVector(dx: 0, dy: app.windows.firstMatch.frame.height * 0.4))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
            case "annotating":
                tapClose(tapping: false)
                let annotate = element("reader.chrome.annotate")
                XCTAssertTrue(annotate.waitForExistence(slow: 5), "No Annotate button")
                annotate.tap()
                // A stroke on the page, then Annotate off (Close is off the
                // bar while annotating): the ink stays over the page's ground.
                let from = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 120, dy: 40)))
                annotate.tap()
                sleep(1)
                tapClose()
            default:
                tapClose()
            }
            XCTAssertTrue(element("onDeck.closing").waitForExistence(slow: 5),
                          "The reader didn't shrink into the bar (\(way))")
            keepFrames(name)
            XCTAssertTrue(reader.waitForNonExistence(timeout: 20), "The reader is still open")
            XCTAssertTrue(bar.waitForExistence(slow: 5), "No On Deck bar after the card")
        }
    }

    /// A swipe down that isn't far enough: the card springs back, and the
    /// reader is there again, bars and all.
    func testShortSwipeDownSpringsBack() {
        launch()
        putASeriesOnDeck()
        bar.tap()
        XCTAssertTrue(reader.waitForExistence(slow: 20), "The reader didn't open from the bar")
        sleep(6)
        tapClose(tapping: false)
        let start = reader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 60)),
                    withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(element("reader.card").waitForNonExistence(timeout: 15), "The card didn't go back")
        XCTAssertTrue(reader.exists, "A short swipe closed the reader")
        // A tap where Close is has to close. By place: XCTest can go on
        // calling Close covered for seconds after the reader shows again.
        let close = element("reader.chrome.close")
        XCTAssertTrue(close.waitForExistence(slow: 5), "The bars didn't come back with the reader")
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        checkClosedIntoTheBar()
    }

    /// A pinch on the page zooms the page, never closes the reader.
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
