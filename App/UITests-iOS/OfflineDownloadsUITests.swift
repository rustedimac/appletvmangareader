import XCTest

/// IOS-40: offline downloads on the series page (docs/DOWNLOADS.md), with
/// the demo servers and `-downloadsDemo` (pages drawn on the device;
/// `-downloadsDemoOfflineAfter 1` makes the demo servers stop answering
/// once one chapter has downloaded). Each chapter row has `chapterDownload.<chapter id>` whose
/// value is its state ("not downloaded", "queued", "downloading 45
/// percent", "downloaded", "failed").
final class OfflineDownloadsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemo", "-downloadsDemoPageDelay", "20"] + extra
        app.launch()
        openFirstSeries()
    }

    private func openFirstSeries() {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home")
        poster.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 10), "No series page")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// A menu item by identifier, or by title: iOS 27 menus don't always
    /// carry identifiers through, and may not show items as buttons.
    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label == %@", identifier, title)).firstMatch
    }

    /// Opens the round download button's choices. While there are unread
    /// chapters to fetch a tap downloads them, so the choices take a
    /// touch and hold; otherwise a tap opens them.
    private func openDownloadMenu(file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["series.download"]
        XCTAssertTrue(button.waitForExistence(slow: 10), "No download button on the series page", file: file, line: line)
        if (button.value as? String) == "Next 5 Unread" {
            button.press(forDuration: 1.0)
        } else {
            button.tap()
        }
    }

    /// The download controls in list order, and their chapter ids.
    private var downloadControls: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'"))
    }

    private func chapterID(_ control: XCUIElement) -> String {
        String(control.identifier.dropFirst("chapterDownload.".count))
    }

    private func expectValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 20,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "Expected \"\(value)\", got \"\(element.exists ? String(describing: element.value ?? "") : "<missing>")\"",
                       file: file, line: line)
    }

    private func expectLabel(containing text: String, _ element: XCUIElement, timeout: TimeInterval = 10,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "Expected a label with \"\(text)\", got \"\(element.exists ? element.label : "<missing>")\"",
                       file: file, line: line)
    }

    /// Download a chapter with its row button: the ring runs, the check
    /// shows with "1 chapter downloaded", and with the server unreachable
    /// the series page opens from its saved copy and the chapter reads
    /// from the device; chapters that aren't downloaded can't open.
    func testDownloadedChapterOpensWithTheServerUnreachable() {
        launch(["-downloadsDemoOfflineAfter", "1"])
        let first = downloadControls.firstMatch
        XCTAssertTrue(first.waitForExistence(slow: 10), "No download button on the chapter rows")
        expectValue(first, "not downloaded")
        let id = chapterID(first)
        // Favorited, so the series stays reachable from local data once
        // the server is gone (Home's offline row comes in a later PR).
        app.buttons["series.favorite"].tap()
        first.tap()
        let control = element("chapterDownload.\(id)")
        expectValue(control, "downloaded")
        expectLabel(containing: "1 chapter downloaded", element("series.downloads"))

        // The server has gone away; the page comes back from the saved copy.
        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["Collection"].firstMatch.tap()  // opens on Favorites in UI tests
        openFirstSeries()
        expectLabel(containing: "Offline", element("series.downloads"))
        expectValue(element("chapterDownload.\(id)"), "downloaded")
        // A chapter that isn't downloaded is greyed out.
        let others = downloadControls.allElementsBoundByIndex.map(chapterID).filter { $0 != id }
        if let other = others.first {
            XCTAssertFalse(app.buttons["chapter.\(other)"].isEnabled, "An undownloaded chapter opens offline")
        }

        // The downloaded chapter reads from the device.
        app.buttons["chapter.\(id)"].tap()
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.page.'")).firstMatch
        XCTAssertTrue(page.waitForExistence(slow: 15), "The reader didn't open")
        expectValue(page, "loaded")
        XCTAssertFalse(element("reader.error").exists, "The chapter showed its error card")
    }

    /// Swipe left shows a Download button and downloads nothing by itself;
    /// a tap on the open row closes it; a tap on the button downloads. The
    /// long-press menu deletes the download.
    func testSwipeDownloadsAndMenuDeletes() {
        launch()
        let first = downloadControls.firstMatch
        XCTAssertTrue(first.waitForExistence(slow: 10))
        let id = chapterID(first)
        let row = app.buttons["chapter.\(id)"]
        let action = app.buttons["chapterSwipe.action"]

        row.swipeLeft()
        XCTAssertTrue(action.waitForExistence(slow: 5), "The swipe didn't show its button")
        XCTAssertEqual(action.label, "Download")
        XCTAssertEqual(element("chapterDownload.\(id)").value as? String, "not downloaded",
                       "The swipe alone started the download")
        XCTAssertTrue(app.buttons["series.title"].isHittable, "The swipe also opened the chapter")

        // A tap on the open row only closes it.
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        XCTAssertTrue(action.waitForNonExistence(timeout: 5), "A tap on the open row didn't close it")
        XCTAssertTrue(app.buttons["series.title"].isHittable, "Closing the row opened the chapter")
        XCTAssertEqual(element("chapterDownload.\(id)").value as? String, "not downloaded")

        row.swipeLeft()
        XCTAssertTrue(action.waitForExistence(slow: 5))
        action.tap()
        expectValue(element("chapterDownload.\(id)"), "downloaded")
        XCTAssertTrue(action.waitForNonExistence(timeout: 5), "The row stayed open after its button")
        XCTAssertTrue(app.buttons["series.title"].isHittable, "The button also opened the chapter")

        app.buttons["chapter.\(id)"].press(forDuration: 1.2)
        let delete = menuItem("chapter.menu.deleteDownload", "Delete Download")
        XCTAssertTrue(delete.waitForExistence(slow: 5), "No Delete Download in the long-press menu")
        delete.tap()
        expectValue(element("chapterDownload.\(id)"), "not downloaded")
        XCTAssertFalse(element("series.downloads").exists, "The downloaded line stayed after deleting")
    }

    /// A tap on the round download button downloads the next unread
    /// chapters; it then shows the check and a tap opens the choices
    /// (John, 2026-12-04).
    func testDownloadButtonTapDownloadsNextUnread() {
        launch()
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10))
        let total = downloadControls.count
        let button = app.buttons["series.download"]
        XCTAssertTrue(button.waitForExistence(slow: 10), "No download button beside Continue")
        XCTAssertEqual(button.value as? String, "Next 5 Unread")
        button.tap()
        let wanted = min(5, total)
        let downloaded = NSPredicate(format: "value == 'downloaded'")
        let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.downloadControls.matching(downloaded).count == wanted
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 60), .completed,
                       "Expected \(wanted) downloaded, got \(downloadControls.matching(downloaded).count)")
        expectValue(button, "downloaded")
        button.tap()
        XCTAssertTrue(menuItem("series.download.delete", "Delete Downloads").waitForExistence(slow: 5),
                      "A tap on the check didn't open the choices")
    }

    /// The series page's download button: Next 5 Unread queues five chapters;
    /// Delete Downloads (confirmed) removes them all.
    func testDownloadMenuNextFiveThenDeleteAll() {
        launch()
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10))
        let total = downloadControls.count
        openDownloadMenu()
        let next5 = menuItem("series.download.next5", "Next 5 Unread")
        XCTAssertTrue(next5.waitForExistence(slow: 5), "No Next 5 Unread in the Download menu")
        next5.tap()
        let wanted = min(5, total)
        // Counted from the series page's "5 chapters downloaded" line: on
        // iOS 27 the accessibility tree lists only the chapter rows near the
        // screen, so the fifth row's control can be missing on a small iPhone.
        let downloaded = NSPredicate(format: "value == 'downloaded'")
        let summary = element("series.downloads")
        let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            summary.exists && summary.label.contains("\(wanted) chapters downloaded")
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 60 * ciSlow), .completed,
                       "Expected \(wanted) downloaded: \(summary.exists ? summary.label : "no downloaded line")")
        expectLabel(containing: "\(wanted) chapters downloaded", summary)

        openDownloadMenu()
        menuItem("series.download.delete", "Delete Downloads").tap()
        let confirm = app.buttons.matching(identifier: "series.download.deleteConfirm").firstMatch
        XCTAssertTrue(confirm.waitForExistence(slow: 5))
        confirm.tap()
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.downloadControls.matching(downloaded).count == 0
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [cleared], timeout: 10 * ciSlow), .completed)
    }
}
