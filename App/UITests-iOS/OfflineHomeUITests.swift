import XCTest

/// IOS-42: Home's offline mode and Keep Next Unread Downloaded
/// (docs/DOWNLOADS.md §1-2, §5) on the demo servers. `-downloadsDemo`
/// downloads draw pages on the device; `-downloadsDemoOfflineAfter 1`
/// makes the demo servers unreachable after one download;
/// `-downloadsDemoUnreachable` / `-downloadsDemoNoNetwork` start Home
/// offline after `-downloadsDemoStates` seeds downloads of Demo Kavita's
/// series 5, 2 and 3.
final class OfflineHomeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemoPageDelay", "20"] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var posters: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    private func expect(_ element: XCUIElement, label text: String, timeout: TimeInterval = 15,
                        file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "Expected \"\(text)\" in \"\(element.exists ? element.label : "<missing>")\"", file: file, line: line)
    }

    private func expectValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 20,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout), .completed,
                       "Expected \"\(value)\", got \"\(element.exists ? String(describing: element.value ?? "") : "<missing>")\"",
                       file: file, line: line)
    }

    /// Download a chapter; once the server is unreachable Home leads with
    /// a Downloaded row and says so, and the chapter opens from there.
    func testDownloadedRowOpensAChapterWithTheServerUnreachable() {
        launch(["-downloadsDemo", "-downloadsDemoOfflineAfter", "1"])
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 15), "No posters on Home")
        posters.firstMatch.tap()
        let control = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'")).firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 10))
        let chapterID = String(control.identifier.dropFirst("chapterDownload.".count))
        control.tap()
        expectValue(element("chapterDownload.\(chapterID)"), "downloaded")

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("shelf.downloaded").waitForExistence(timeout: 15), "No Downloaded row on Home")
        expect(element("home.offline"), label: "are offline")
        // The note comes first, then the Downloaded row.
        XCTAssertLessThan(element("home.offline").frame.minY, element("shelf.downloaded").frame.minY)
        XCTAssertEqual(posters.count, 1, "Only the downloaded series is on Home now")
        // The caption counts what's on the device, not the series' chapters.
        let seriesID = String(posters.firstMatch.identifier.dropFirst("poster.".count))
        // With several servers the caption adds the server name ("1 downloaded · Demo Kavita").
        let caption = element("poster.caption.\(seriesID)").label
        XCTAssertTrue(caption.hasPrefix("1 downloaded"), caption)

        posters.firstMatch.tap()
        expect(element("series.downloads"), label: "Offline")
        app.buttons["chapter.\(chapterID)"].tap()
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.page.'")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15), "The reader didn't open")
        expectValue(page, "loaded")
    }

    /// One server unreachable after the seeded downloads: the note names
    /// the servers; three downloaded series, newest first.
    func testUnreachableServersAreNamed() {
        launch(["-downloadsDemoStates", "-downloadsDemoUnreachable"])
        XCTAssertTrue(element("shelf.downloaded").waitForExistence(timeout: 15))
        expect(element("home.offline"), label: "Demo Kavita and Demo Suwayomi are offline")
        let three = app.buttons["poster.3"], two = app.buttons["poster.2"]
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        XCTAssertLessThan(three.frame.minX, two.frame.minX, "Newest first")
        // Captions count each series' complete downloads (series 5 has two
        // done of five queued).
        XCTAssertTrue(element("poster.caption.3").label.hasPrefix("1 downloaded"), element("poster.caption.3").label)
        XCTAssertTrue(element("poster.caption.2").label.hasPrefix("3 downloaded"), element("poster.caption.2").label)
        XCTAssertTrue(element("poster.caption.5").label.hasPrefix("2 downloaded"), element("poster.caption.5").label)
    }

    /// No network at all: the Downloaded row and the offline note.
    func testNoNetworkShowsTheOfflineNote() {
        launch(["-downloadsDemoStates", "-downloadsDemoNoNetwork"])
        XCTAssertTrue(element("shelf.downloaded").waitForExistence(timeout: 15))
        expect(element("home.offline"), label: "You're offline")
        XCTAssertFalse(element("shelf.recentlyUpdated").exists)
    }

    /// The series' Keep Next Unread: picking 3 downloads the next three
    /// unread chapters; Reset goes back to the profile default (Off).
    func testKeepNextUnreadDownloadsTheNextChapters() {
        launch(["-downloadsDemo"])
        XCTAssertTrue(posters.firstMatch.waitForExistence(timeout: 15))
        posters.firstMatch.tap()
        XCTAssertTrue(app.buttons["series.download"].waitForExistence(timeout: 10))
        app.buttons["series.download"].tap()
        let keep = app.buttons["series.download.keepNextUnread"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        XCTAssertTrue(keep.label.contains("Default (Off)"), keep.label)
        keep.tap()
        app.buttons["3"].firstMatch.tap()

        let controls = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'"))
        let downloaded = NSPredicate(format: "value == 'downloaded'")
        let three = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            controls.matching(downloaded).count == 3
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [three], timeout: 30), .completed,
                       "Expected 3 downloaded, got \(controls.matching(downloaded).count)")
        // The first three chapters, in order.
        let first3 = controls.allElementsBoundByIndex.prefix(3)
        XCTAssertTrue(first3.allSatisfy { ($0.value as? String) == "downloaded" })

        app.buttons["series.download"].tap()
        XCTAssertTrue(app.buttons["series.download.keepNextUnread"].label.contains("3"))
        app.buttons["series.download.keepNextUnread.reset"].tap()
        app.buttons["series.download"].tap()
        XCTAssertTrue(app.buttons["series.download.keepNextUnread"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["series.download.keepNextUnread"].label.contains("Default (Off)"))
    }
}
