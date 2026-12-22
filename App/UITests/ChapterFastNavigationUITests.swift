import XCTest

/// Long chapter lists on Apple TV (docs/CONTROLS.md, "Chapter list"):
/// holding Down speeds up, then after about 30 rows Up and Down jump 10
/// chapters at a time until the remote rests. `-demoLongSeries 400` gives
/// every demo series 400 chapters.
final class ChapterFastNavigationUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private var focusedChapter: XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'chapter.'"))
            .firstMatch
    }

    /// The chapter number of the focused row ("chapter.<series>-<number>"),
    /// once focus has stopped moving (a far move walks there in hops).
    private func focusedNumber(file: StaticString = #filePath, line: UInt = #line) -> Int {
        var last = readFocusedNumber(file: file, line: line)
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            let now = readFocusedNumber(file: file, line: line)
            if now == last { return now }
            last = now
        }
        return last
    }

    private func readFocusedNumber(file: StaticString, line: UInt) -> Int {
        let row = focusedChapter
        XCTAssertTrue(row.waitForExistence(timeout: 3), "no chapter row has focus: \(focusedDescription())",
                      file: file, line: line)
        let id = row.identifier
        guard let dash = id.lastIndex(of: "-"), let n = Int(id[id.index(after: dash)...]) else {
            XCTFail("can't read a chapter number from \(id)", file: file, line: line)
            return 0
        }
        return n
    }

    /// What the chapter list's fast navigation did (UI testing only).
    private var trace: String {
        let t = app.element("series.chapterHoldTrace")
        return t.exists ? t.label : "<no trace>"
    }

    private func openLongSeries() {
        app = XCUIApplication.launched(extra: ["-demoServers", "-demoLongSeries", "400"])
        openFocusedPoster(app)
        XCTAssertTrue(app.element("series.continue").waitForExistence(timeout: 10))
        for _ in 0..<12 where !focusedChapter.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(focusedChapter.exists, "Down never reached a chapter row: \(focusedDescription())")
    }

    func testHoldingDownSwitchesToTenChapterJumps() {
        openLongSeries()
        let start = focusedNumber()
        let badge = app.element("series.chapterJump")
        XCTAssertFalse(badge.exists)

        // The focus engine repeats the rows, then jumps: past 30 rows the
        // badge shows. Held well past that, as a loaded test Mac repeats
        // late; jumps keep going while held, and 400 rows leave room below.
        remote.press(.down, forDuration: 12.0)
        XCTAssertTrue(badge.waitForExistence(timeout: 3), "no jump badge after a long hold; trace: \(trace)")
        let afterHold = focusedNumber()
        XCTAssertGreaterThanOrEqual(abs(afterHold - start), 30, "hold moved \(start) -> \(afterHold); trace: \(trace)")

        // While the badge shows, one press moves exactly 10 chapters.
        XCTAssertTrue(badge.exists, "jump mode ended before the press; trace: \(trace)")
        remote.press(.down)
        let afterJump = focusedNumber()
        XCTAssertEqual(abs(afterJump - afterHold), 10, "jump moved \(afterHold) -> \(afterJump); trace: \(trace)")
        remote.press(.up)
        XCTAssertEqual(focusedNumber(), afterHold)

        // Resting ends jump mode: the badge goes and a press moves one row.
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: badge)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 9), .completed, "jump badge never went away")
        remote.press(.down)
        XCTAssertEqual(abs(focusedNumber() - afterHold), 1)
    }

    func testShortPressesStillMoveOneRow() {
        openLongSeries()
        let start = focusedNumber()
        remote.press(.down)
        let next = focusedNumber()
        XCTAssertEqual(abs(next - start), 1)
        remote.press(.up)
        XCTAssertEqual(focusedNumber(), start)
        XCTAssertFalse(app.element("series.chapterJump").exists)
    }

    /// Group by Volume puts a header between two rows, here after every
    /// second one: the jumps used to stop at one, with the badge counting on
    /// and focus staying (John, 2026-12-22).
    func testJumpsCrossVolumeHeaders() {
        app = XCUIApplication.launched(extra: ["-demoServers", "-demoLongSeries", "400", "-demoVolumes",
                                               "-uiTestingOpenLink", "series:Demo Kavita:7"])
        XCTAssertTrue(app.element("series.continue").waitForExistence(timeout: 15))
        for _ in 0..<12 where !focusedChapter.exists {
            remote.press(.down)
            Thread.sleep(forTimeInterval: 0.5)
        }
        let start = focusedNumber()
        remote.press(.down, forDuration: 12.0)
        let badge = app.element("series.chapterJump")
        XCTAssertTrue(badge.waitForExistence(timeout: 3), "no jump badge after a long hold; trace: \(trace)")
        var at = focusedNumber()
        XCTAssertGreaterThanOrEqual(abs(at - start), 30, "hold moved \(start) -> \(at); trace: \(trace)")
        for button in [XCUIRemote.Button.down, .down, .up, .down] {
            remote.press(button)
            let next = focusedNumber()
            XCTAssertEqual(abs(next - at), 10, "jump moved \(at) -> \(next); trace: \(trace)")
            at = next
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "jumping across volumes"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
