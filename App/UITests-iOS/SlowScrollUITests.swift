import XCTest

/// Slow drags scroll the series page's chapter list every time (John,
/// 2026-12-01: on iPhone a slow drag over the chapters only moved the list
/// about every other time; fast flicks worked). The chapter rows' swipe for
/// Download used a SwiftUI drag that swallowed slow vertical drags; it's a
/// UIKit pan now that steps aside for anything but a leftward swipe
/// (`ChapterSwipeAction`, ChapterDownloadViews.swift).
final class SlowScrollUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // Demo series 11 has 14 chapters, the most of any demo series.
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemo",
                               "-uiTestingOpenLink", "series:Demo Kavita:11"]
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
    }

    private var chapters: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.' AND NOT (identifier BEGINSWITH 'chapter.menu')"))
    }

    /// The chapter row nearest the middle of the window, and where it is.
    private func middleChapter() -> (id: String, y: CGFloat)? {
        let window = app.windows.firstMatch.frame
        var best: (String, CGFloat, CGFloat)?
        for row in chapters.allElementsBoundByIndex where row.exists {
            let frame = row.frame
            guard frame.height > 0, frame.minY > window.minY + 80, frame.maxY < window.maxY - 120 else { continue }
            let distance = abs(frame.midY - window.midY)
            if best == nil || distance < best!.2 { best = (row.identifier, frame.minY, distance) }
        }
        return best.map { ($0.0, $0.1) }
    }

    /// Eight slow drags, down then up, each starting on a chapter row; every
    /// one moves the list by most of the finger's travel.
    func testSlowDragsOverChapterRowsAlwaysScroll() throws {
        let first = chapters.firstMatch
        XCTAssertTrue(first.waitForExistence(slow: 10), "No chapter rows")
        // Bring the chapter rows up to the middle of the screen.
        for _ in 0..<3 where middleChapter() == nil { app.swipeUp(velocity: .fast) }
        guard let probe = middleChapter() else {
            return XCTFail("No chapter row near the middle of the screen")
        }
        // On a big iPad every chapter can fit on screen, and then nothing
        // scrolls at all: a fast flick shows whether this page can.
        app.swipeUp(velocity: .fast)
        let flicked = abs(app.buttons[probe.id].frame.minY - probe.y)
        try XCTSkipIf(flicked < 20, "All chapters fit on this screen; the page doesn't scroll")

        let window = app.windows.firstMatch
        let travel: CGFloat = 0.12 // of the window height
        var missed: [String] = []
        for round in 0..<8 {
            guard let before = middleChapter() else { return XCTFail("Round \(round): no chapter row in the middle") }
            let row = app.buttons[before.id]
            // Down first: the flick above left the list near its end.
            let up = round % 2 == 1
            // Start on the row itself, a little left of centre (clear of the
            // download ring and the "…" target).
            let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            let distance = window.frame.height * travel
            let to = from.withOffset(CGVector(dx: 0, dy: up ? -distance : distance))
            // A slow, steady drag: ~120 pt/s, nothing like a flick.
            from.press(forDuration: 0.05, thenDragTo: to,
                       withVelocity: XCUIGestureVelocity(120), thenHoldForDuration: 0.2)
            let after = app.buttons[before.id].frame.minY
            let moved = abs(after - before.y)
            if moved < distance * 0.5 {
                missed.append("round \(round) (\(up ? "up" : "down")): moved \(Int(moved)) of \(Int(distance)) pt")
            }
            XCTAssertTrue(app.buttons["series.title"].exists, "A slow drag opened a chapter")
        }
        XCTAssertTrue(missed.isEmpty, "Slow drags that didn't scroll: \(missed.joined(separator: "; "))")
    }

    /// A slow leftward swipe on a row still slides it open, and its
    /// button downloads the chapter.
    func testSlowLeftSwipeStillDownloads() {
        let first = chapters.firstMatch
        XCTAssertTrue(first.waitForExistence(slow: 10), "No chapter rows")
        guard let target = middleChapter() else { return XCTFail("No chapter row in the middle") }
        let row = app.buttons[target.id]
        let chapterID = String(target.id.dropFirst("chapter.".count))
        let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        let to = row.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: XCUIGestureVelocity(200), thenHoldForDuration: 0.1)
        let action = app.buttons["chapterSwipe.action"]
        XCTAssertTrue(action.waitForExistence(slow: 5), "The slow swipe didn't show the row's button")
        action.tap()
        let state = app.descendants(matching: .any)["chapterDownload.\(chapterID)"]
        let done = NSPredicate(format: "value IN %@", ["queued", "downloaded"]) // or downloading…
        let running = NSPredicate(format: "value BEGINSWITH 'downloading'")
        let started = NSCompoundPredicate(orPredicateWithSubpredicates: [done, running])
        expectation(for: started, evaluatedWith: state)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.buttons["series.title"].exists, "The swipe also opened the chapter")
    }
}
