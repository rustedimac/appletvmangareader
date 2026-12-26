import XCTest

/// The paged reader on a folding iPhone held open wide (`FoldLine`), with
/// the fold faked in the middle of any window (`-uiTestingFold`): Two Pages
/// is a printed book, one page per half, joined at the fold while it's flat
/// and a little apart while it's bent.
final class ReaderFoldUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    /// The demo reads right to left. Returns the frames of `pages`.
    private func open(_ fold: String, pages: [Int], extra: [String] = []) -> [CGRect] {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDirectionCueOff", "1", "-readerLayout", "double",
                               "-readerStartPage", "\(pages[0])", "-uiTestingFold", fold] + extra
        app.launch()
        let frames = pages.map { page in
            let element = app.descendants(matching: .any)["reader.page.\(page)"]
            XCTAssertTrue(element.waitForExistence(slow: 15), "No page \(page):\n\(app.debugDescription)")
            let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH 'loaded'"), object: element)
            XCTAssertEqual(XCTWaiter().wait(for: [loaded], timeout: 5 * ciSlow), .completed, "Page \(page) didn't load")
            return element.frame
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "fold \(fold) pages \(pages) \(extra.last ?? "")"
        shot.lifetime = .keepAlways
        add(shot)
        return frames
    }

    /// Mid-swipe one page stands up at the fold; the page beside it stays.
    func testSwipeTurnsOnePageAtTheFold() {
        let rest = open("flat", pages: [1, 2])
        app.terminate()
        for hold in [-150, -600] {
            // Right to left: a swipe to the left goes back to the front page
            // (the next one is a wide picture, which slides). Page 1 turns.
            let page = open("flat", pages: [2], extra: ["-uiTestingSwipeHold", "\(hold)"])[0]
            XCTAssertTrue(app.descendants(matching: .any)["reader.slot.neighbor"].exists)
            XCTAssertEqual(page.minX, rest[1].minX, accuracy: 0.5, "The resting page moved, hold \(hold)")
            app.terminate()
        }
    }

    private func frame(_ id: String) -> CGRect {
        let element = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(element.waitForExistence(slow: 10), "No \(id):\n\(app.debugDescription)")
        return element.frame
    }

    /// The bars sit on one half, the right unless Left-handed is on, with
    /// Close and Options at the outer edge.
    func testBarsKeepToOneHalf() {
        // 20 pt clear of the fold while it's bent.
        for (left, fold, clear) in [(false, "flat", 16.0), (true, "bent", 20.0)] {
            _ = open(fold, pages: [1], extra: ["-reader.leftHanded", left ? "YES" : "NO"])
            let window = app.windows.firstMatch.frame
            let close = frame("reader.chrome.close"), bookmark = frame("reader.chrome.bookmark")
            let play = frame("reader.chrome.play"), options = frame("reader.chrome.options")
            for (name, bar) in [("Close", close), ("bookmark", bookmark), ("Play", play), ("Options", options)] {
                if left { XCTAssertLessThanOrEqual(bar.maxX, window.midX - clear, name) }
                else { XCTAssertGreaterThanOrEqual(bar.minX, window.midX + clear, name) }
            }
            XCTAssertEqual(close.midX < bookmark.midX, left, "Close isn't at the outer edge")
            XCTAssertEqual(options.midX < play.midX, left, "Options isn't at the outer edge")
            app.terminate()
        }
    }

    private var middle: CGFloat { app.windows.firstMatch.frame.midX }

    func testTwoPagesMeetAtTheFold() {
        for (fold, gap) in [("flat", 0.0), ("bent", 24.0)] {
            let pages = open(fold, pages: [1, 2])
            XCTAssertEqual(pages[1].maxX, middle - gap / 2, accuracy: 0.5, fold)
            XCTAssertEqual(pages[0].minX, middle + gap / 2, accuracy: 0.5, fold)
            app.terminate()
        }
    }

    /// The first page is a front page (the left half, right to left); a
    /// wide picture spans both halves.
    func testPagesAlone() {
        XCTAssertEqual(open("flat", pages: [0])[0].maxX, middle, accuracy: 0.5)
        app.terminate()
        XCTAssertEqual(open("bent", pages: [3])[0].midX, middle, accuracy: 0.5)
    }
}
