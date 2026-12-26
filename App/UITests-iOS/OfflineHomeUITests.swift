import XCTest

/// IOS-42: Home's offline mode and Keep Next Chapters Downloaded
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
        // Failures count from launch (no settling time), so a server is
        // shown as unreachable once its quiet recheck fails too (`ServerHealth`).
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsDemoPageDelay", "20",
                               "-serverSettleSeconds", "0"] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// A menu item by identifier, or by the start of its title: iOS 27
    /// menus don't always carry identifiers through, and may not show
    /// items as buttons (as in OfflineDownloadsUITests).
    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, title)).firstMatch
    }

    /// Label and value together: an iOS 27 menu item may put a submenu's
    /// current choice in either.
    private func shown(_ element: XCUIElement) -> String {
        "\(element.label) \(element.value as? String ?? "")"
    }
    private var posters: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
    }

    private func expect(_ element: XCUIElement, label text: String, timeout: TimeInterval = 15,
                        file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "Expected \"\(text)\" in \"\(element.exists ? element.label : "<missing>")\"", file: file, line: line)
    }

    private func expectValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 20,
                             file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "Expected \"\(value)\", got \"\(element.exists ? String(describing: element.value ?? "") : "<missing>")\"",
                       file: file, line: line)
    }

    /// Download a chapter; once the server is unreachable Home leads with
    /// a Downloaded row and says so, and the chapter opens from there.
    func testDownloadedRowOpensAChapterWithTheServerUnreachable() {
        launch(["-downloadsDemo", "-downloadsDemoOfflineAfter", "1"])
        XCTAssertTrue(posters.firstMatch.waitForExistence(slow: 15), "No posters on Home")
        posters.firstMatch.tap()
        let control = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'")).firstMatch
        XCTAssertTrue(control.waitForExistence(slow: 10))
        let chapterID = String(control.identifier.dropFirst("chapterDownload.".count))
        control.tap()
        expectValue(element("chapterDownload.\(chapterID)"), "downloaded")

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("shelf.downloaded").waitForExistence(slow: 15), "No Downloaded row on Home")
        expect(element("home.offline"), label: "are offline")
        // The note comes first, then the Downloaded row.
        XCTAssertLessThan(element("home.offline").frame.minY, element("shelf.downloaded").frame.minY)
        XCTAssertEqual(posters.count, 1, "Only the downloaded series is on Home now")
        // The caption counts what's on the device, not the series' chapters.
        let seriesID = String(posters.firstMatch.identifier.dropFirst("poster.".count))
        // With several servers the caption adds the server name ("1 downloaded · Demo Kavita").
        // The caption is inside the poster's button (the whole cell opens
        // the series), so VoiceOver reads it after the title.
        let caption = app.buttons["poster.\(seriesID)"].label
        XCTAssertTrue(caption.contains(", 1 downloaded"), caption)

        posters.firstMatch.tap()
        expect(element("series.downloads"), label: "Offline")
        app.buttons["chapter.\(chapterID)"].tap()
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.page.'")).firstMatch
        XCTAssertTrue(page.waitForExistence(slow: 15), "The reader didn't open")
        expectValue(page, "loaded")
    }

    /// One server unreachable after the seeded downloads: the note names
    /// the servers; three downloaded series, newest first.
    func testUnreachableServersAreNamed() {
        launch(["-downloadsDemoStates", "-downloadsDemoUnreachable"])
        XCTAssertTrue(element("shelf.downloaded").waitForExistence(slow: 15))
        expect(element("home.offline"), label: "Demo Kavita and Demo Suwayomi are offline")
        let three = app.buttons["poster.3"], two = app.buttons["poster.2"]
        XCTAssertTrue(three.waitForExistence(slow: 5))
        XCTAssertLessThan(three.frame.minX, two.frame.minX, "Newest first")
        // Captions count each series' complete downloads (series 5 has two
        // done of five queued).
        // (The caption is part of the poster button's label.)
        XCTAssertTrue(three.label.contains(", 1 downloaded"), three.label)
        XCTAssertTrue(two.label.contains(", 3 downloaded"), two.label)
        XCTAssertTrue(app.buttons["poster.5"].label.contains(", 2 downloaded"), app.buttons["poster.5"].label)
    }

    /// No network at all: the Downloaded row and the offline note.
    func testNoNetworkShowsTheOfflineNote() {
        launch(["-downloadsDemoStates", "-downloadsDemoNoNetwork"])
        XCTAssertTrue(element("shelf.downloaded").waitForExistence(slow: 15))
        expect(element("home.offline"), label: "You're offline")
        // The servers' rows stay until their recheck confirms they're gone.
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                             object: element("shelf.recentlyUpdated"))
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 15 * ciSlow), .completed, "The servers' rows stayed")
        // Library flags the servers as soon as the note shows, not after a
        // recheck (John 2026-12-21).
        let inBar = app.tabBars.buttons["Library"]
        (inBar.exists ? inBar : app.buttons.matching(NSPredicate(format: "label == 'Library'")).firstMatch).tap()
        let row = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(row.waitForExistence(slow: 10), "No Demo Kavita row in Library:\n\(app.debugDescription)")
        XCTAssertTrue((row.value as? String)?.hasPrefix("Can't connect") == true,
                      "The row doesn't flag the server: \(row.value ?? "nil")")
    }

    /// The series' Keep Next Chapters Downloaded: picking 3 downloads the next three
    /// unread chapters; Reset goes back to the profile default (Off).
    func testKeepNextUnreadDownloadsTheNextChapters() {
        launch(["-downloadsDemo"])
        XCTAssertTrue(posters.firstMatch.waitForExistence(slow: 15))
        posters.firstMatch.tap()
        XCTAssertTrue(app.buttons["series.download"].waitForExistence(slow: 10))
        app.openDownloadSettings()
        let keep = menuItem("series.download.keepNextUnread", "Keep Next Chapters Downloaded")
        XCTAssertTrue(keep.waitForExistence(slow: 5), "No Keep Next Chapters Downloaded:\n\(app.debugDescription)")
        XCTAssertTrue(shown(keep).contains("Default (Off)"), shown(keep))
        keep.tap()
        let pickThree = app.descendants(matching: .any).matching(NSPredicate(format: "label == '3'")).firstMatch
        XCTAssertTrue(pickThree.waitForExistence(slow: 5), "No 3 in Keep Next Chapters Downloaded:\n\(app.debugDescription)")
        pickThree.tap()

        let controls = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'"))
        let downloaded = NSPredicate(format: "value == 'downloaded'")
        let three = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            controls.matching(downloaded).count == 3
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [three], timeout: 30 * ciSlow), .completed,
                       "Expected 3 downloaded, got \(controls.matching(downloaded).count)")
        // The first three chapters, in order.
        let first3 = controls.allElementsBoundByIndex.prefix(3)
        XCTAssertTrue(first3.allSatisfy { ($0.value as? String) == "downloaded" })

        app.openDownloadSettings()
        let kept = menuItem("series.download.keepNextUnread", "Keep Next Chapters Downloaded")
        XCTAssertTrue(kept.waitForExistence(slow: 5), "No Keep Next Chapters Downloaded:\n\(app.debugDescription)")
        XCTAssertTrue(shown(kept).contains("3"), shown(kept))
        menuItem("series.download.keepNextUnread.reset", "Reset Keep Next Chapters Downloaded").tap()
        app.openDownloadSettings()
        let reset = menuItem("series.download.keepNextUnread", "Keep Next Chapters Downloaded")
        XCTAssertTrue(reset.waitForExistence(slow: 5), "No Keep Next Chapters Downloaded:\n\(app.debugDescription)")
        XCTAssertTrue(shown(reset).contains("Default (Off)"), shown(reset))
    }
}
