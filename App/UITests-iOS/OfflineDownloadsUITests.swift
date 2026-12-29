import Network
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

    /// iPhone tab bar or the iPad menu's button.
    private func tab(_ title: String) {
        let inBar = app.tabBars.buttons[title]
        let button = app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        _ = inBar.waitForExistence(slow: 5) || button.exists
        if inBar.exists { inBar.tap() } else { button.tap() }
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// A menu item by identifier, or by title: iOS 27 menus don't always
    /// carry identifiers through, and may not show items as buttons.
    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label == %@", identifier, title)).firstMatch
    }

    /// A picker inside a menu: iOS 27 puts its current choice after the
    /// title in the label ("Remove After Reading, Default (Never)").
    private func pickerItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, title)).firstMatch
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
    /// from the device; chapters that aren't downloaded can't open. Marked
    /// read and unread there, it stays so with no error.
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
        tab("Collection")  // opens on Favorites in UI tests
        openFirstSeries()
        expectLabel(containing: "Offline", element("series.downloads"))
        expectValue(element("chapterDownload.\(id)"), "downloaded")
        // A chapter that isn't downloaded is greyed out.
        let others = downloadControls.allElementsBoundByIndex.map(chapterID).filter { $0 != id }
        if let other = others.first {
            XCTAssertFalse(app.buttons["chapter.\(other)"].isEnabled, "An undownloaded chapter opens offline")
        }

        // Marks wait for the server.
        let row = app.buttons["chapter.\(id)"]
        XCTAssertTrue(row.scrolledIntoView(in: app), "No row for the downloaded chapter")
        for mark in ["read", "unread"] {
            row.fullSwipeRight()
            expectValue(row, mark)
            XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3 * ciSlow), "An error for a mark that is queued")
            expectValue(row, mark)
        }

        // The downloaded chapter reads from the device.
        row.tap()
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.page.'")).firstMatch
        XCTAssertTrue(page.waitForExistence(slow: 15), "The reader didn't open")
        expectValue(page, "loaded")
        XCTAssertFalse(element("reader.error").exists, "The chapter showed its error card")
    }

    /// Close is there while a chapter opens and leaves the reader.
    private func closeReader(_ message: String) {
        let close = app.buttons["reader.chrome.close"]
        XCTAssertTrue(close.waitForExistence(slow: 5), message)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5 * ciSlow), "Close didn't leave the reader")
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 5), "Not back on the series page")
    }

    /// The server doesn't say how a series reads: a chapter on the device
    /// opens anyway, and any other has Close while it waits.
    func testAChapterOpensWhileTheServerDoesNotAnswer() {
        launch(["-demoReadingStyleWait", "120000"])
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10))
        let id = chapterID(downloadControls.firstMatch)
        app.buttons["chapter.\(id)"].tap()
        closeReader("No Close while the chapter opens")

        element("chapterDownload.\(id)").tap()
        expectValue(element("chapterDownload.\(id)"), "downloaded")
        app.buttons["chapter.\(id)"].tap()
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.page.'")).firstMatch
        XCTAssertTrue(page.waitForExistence(slow: 15), "A downloaded chapter waited for the server")
        expectValue(page, "loaded")
    }

    /// The demo servers hand books out as files but can't open them unless
    /// they're downloaded: the page that says so has Close.
    func testABookThatCantOpenHasClose() {
        launch(["-downloadsDemoBooks"])
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10))
        app.buttons["chapter.\(chapterID(downloadControls.firstMatch))"].tap()
        XCTAssertTrue(element("book.unsupported").waitForExistence(slow: 10), "The book opened without a download")
        closeReader("No Close on the page of a book that can't open")
    }

    /// Pages already on the device (a CBZ from a Folder, OPDS or Calibre
    /// server) download with the real background session, which itself
    /// takes only web addresses. The test's files stand in for the
    /// unpacked comic.
    func testPagesOnTheDeviceDownloadWithTheBackgroundSession() throws {
        let host = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: host) }
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsBackgroundSession",
                               "-downloadsDemoPageHost", host.absoluteString]
        app.launch()
        openFirstSeries()
        let first = downloadControls.firstMatch
        XCTAssertTrue(first.waitForExistence(slow: 10), "No download button on the chapter rows")
        let id = chapterID(first)
        let folder = host.appendingPathComponent("page/\(id)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let picture = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 20, height: 30)).image {
            $0.fill(CGRect(x: 0, y: 0, width: 20, height: 30))
        }.pngData())
        for page in 0..<20 { try picture.write(to: folder.appendingPathComponent("\(page).png")) }
        first.tap()
        expectValue(element("chapterDownload.\(id)"), "downloaded")
    }

    /// Settings > Downloads, from any tab.
    private func openDownloadSettingsPage() {
        tab("Settings")
        let row = app.buttons["settings.downloads"]
        XCTAssertTrue(row.waitForExistence(slow: 5), "No Downloads row in Settings")
        row.tap()
    }

    /// Back on the series page from another tab. A tab that was out of
    /// sight for 10 seconds starts over (`NavigationReset`).
    private func backToTheSeries() {
        tab("Home")
        if !app.buttons["series.title"].waitForExistence(slow: 3) { openFirstSeries() }
    }

    /// Stopping a download also stops the pages iOS was still fetching for
    /// it, and downloading it again fetches what's missing. With the real
    /// background session and a server that takes its time.
    func testStoppingADownloadStopsItsTransfers() throws {
        let picture = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 20, height: 30)).image {
            $0.fill(CGRect(x: 0, y: 0, width: 20, height: 30))
        }.pngData())
        let server = try PageServer(picture: picture, delay: 2)
        defer { server.stop() }
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-downloadsBackgroundSession",
                               "-downloadsDemoPageHost", server.address]
        app.launch()
        openFirstSeries()
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10), "No download button on the chapter rows")
        let id = chapterID(downloadControls.firstMatch)
        let control = element("chapterDownload.\(id)")
        control.tap()
        let started = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in server.requests(for: id) > 0 }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [started], timeout: 30 * ciSlow), .completed, "No page was asked for")

        control.tap()
        expectValue(control, "not downloaded")
        Thread.sleep(forTimeInterval: 3) // the pages on their way
        let asked = server.requests(for: id)
        Thread.sleep(forTimeInterval: 8)
        XCTAssertEqual(server.requests(for: id), asked, "Pages of a stopped download were still fetched")

        server.delay = 0
        control.tap()
        expectValue(control, "downloaded", timeout: 60)
    }

    /// On cellular a download waits for Wi-Fi and the page says so; turning
    /// on Download over Cellular starts it.
    func testDownloadWaitsForWiFiUntilCellularIsAllowed() {
        launch(["-downloadsDemoCellular"])
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10))
        let id = chapterID(downloadControls.firstMatch)
        element("chapterDownload.\(id)").tap()
        expectValue(element("chapterDownload.\(id)"), "waiting for network")
        expectLabel(containing: "1 waiting for Wi-Fi", element("series.downloads"))

        openDownloadSettingsPage()
        let cellular = app.switches["settings.downloads.cellular"]
        XCTAssertTrue(cellular.waitForExistence(slow: 5), "No Downloads page")
        // The switch itself: a tap on the row's middle lands on its label.
        let control = cellular.switches.firstMatch.exists ? cellular.switches.firstMatch : cellular
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        expectValue(cellular, "1")
        backToTheSeries()
        expectValue(element("chapterDownload.\(id)"), "downloaded")
    }

    /// Remove After Reading: After Finishing takes the chapter once its
    /// reader closes, not when the app comes back with the reader open.
    func testAFinishedChapterStaysUntilItsReaderCloses() {
        launch()
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10))
        let id = chapterID(downloadControls.firstMatch)
        openDownloadSettingsPage()
        let remove = app.buttons["settings.downloads.removeAfterReading"]
        XCTAssertTrue(remove.waitForExistence(slow: 5), "No Remove After Reading")
        remove.tap()
        app.buttons["After Finishing"].firstMatch.tap()
        backToTheSeries()
        element("chapterDownload.\(id)").tap()
        expectValue(element("chapterDownload.\(id)"), "downloaded")

        // To the last page in one move, so the pages before it aren't in
        // memory. Right to left: the last page is at the slider's left end.
        app.buttons["chapter.\(id)"].tap()
        let slider = element("reader.chrome.slider")
        XCTAssertTrue(slider.waitForExistence(slow: 15), "The reader didn't open")
        let counter = element("reader.chrome.pageNumber")
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)))
        expectLabel(containing: "20 / 20", counter)

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(counter.waitForExistence(slow: 10), "The reader closed")
        // Five pages back, on the right edge.
        for page in (15...19).reversed() {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            expectLabel(containing: "\(page) / 20", counter)
        }
        expectValue(element("reader.page.14"), "loaded")

        // The rule was on: closing the reader takes the chapter.
        app.buttons["reader.chrome.close"].tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 10), "Not back on the series page")
        expectValue(element("chapterDownload.\(id)"), "not downloaded")
    }

    /// The row's download control downloads; the long-press menu deletes
    /// the download. (A row's swipe marks it read, `ChapterSwipeUITests`.)
    func testDownloadControlDownloadsAndMenuDeletes() {
        launch()
        let first = downloadControls.firstMatch
        XCTAssertTrue(first.waitForExistence(slow: 10))
        let id = chapterID(first)
        first.tap()
        expectValue(element("chapterDownload.\(id)"), "downloaded")
        XCTAssertTrue(app.buttons["series.title"].isHittable, "The download control also opened the chapter")

        app.buttons["chapter.\(id)"].press(forDuration: 1.2)
        let delete = menuItem("chapter.menu.deleteDownload", "Delete Download")
        XCTAssertTrue(delete.waitForExistence(slow: 5), "No Delete Download in the long-press menu")
        delete.tap()
        let confirm = app.buttons["chapter.deleteDownload.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(slow: 5), "Delete Download didn't ask first")
        XCTAssertEqual(element("chapterDownload.\(id)").value as? String, "downloaded", "Deleted before the answer")
        confirm.tap()
        expectValue(element("chapterDownload.\(id)"), "not downloaded")
        XCTAssertFalse(element("series.downloads").exists, "The downloaded line stayed after deleting")
    }

    /// A tap on the round download button always opens the choices and
    /// downloads nothing (John, 2026-12-14); the whole menu fits, Delete
    /// Downloads included, with the series' settings in one submenu.
    func testDownloadButtonTapOpensTheChoices() {
        launch()
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10))
        let button = app.buttons["series.download"]
        XCTAssertTrue(button.waitForExistence(slow: 10), "No download button beside Continue")
        XCTAssertEqual(button.value as? String, "not downloaded")
        button.tap()
        let next5 = menuItem("series.download.next5", "Next 5 Unread")
        XCTAssertTrue(next5.waitForExistence(slow: 5), "A tap didn't open the choices")
        let delete = menuItem("series.download.delete", "Delete Downloads")
        XCTAssertTrue(delete.waitForExistence(slow: 5), "No Delete Downloads in the menu")
        XCTAssertTrue(delete.isHittable, "Delete Downloads is cut off: the menu scrolls")
        let settings = menuItem("series.download.settings", "Download Settings")
        XCTAssertTrue(settings.exists, "No Download Settings submenu")
        // Nothing started: the tap only opened the menu.
        let started = NSPredicate(format: "value != 'not downloaded'")
        XCTAssertEqual(downloadControls.matching(started).count, 0, "A tap on the button started a download")

        // The series' settings are one level down.
        settings.tap()
        XCTAssertTrue(pickerItem("series.download.removeAfterReading", "Remove After Reading").waitForExistence(slow: 5),
                      "No Remove After Reading under Download Settings:\n\(app.debugDescription)")
        XCTAssertEqual(downloadControls.matching(started).count, 0, "Opening the settings started a download")
    }

    /// The first favorite asks to auto-download new chapters (once): Turn On
    /// sets the profile's switch, and a favorite's Download menu shows
    /// Auto-Download New Chapters in view, not in Download Settings.
    func testFirstFavoriteOffersAutoDownloadOnce() {
        // UI_APPEARANCE=dark (TEST_RUNNER_UI_APPEARANCE) for the Dark look.
        let appearance = ProcessInfo.processInfo.environment["UI_APPEARANCE"]
        launch(["-uiTestingAutoDownloadOffer"] + (appearance.map { ["-uiTestingAppearance", $0] } ?? []))
        // Visit another tab and come back (the series page stays): the
        // sheet has one presenter for every tab.
        tab("Collection")
        tab("Home")
        let favorite = app.buttons["series.favorite"]
        XCTAssertTrue(favorite.waitForExistence(slow: 10))
        favorite.tap()
        let turnOn = app.buttons["autoDownloadOffer.turnOn"]
        XCTAssertTrue(turnOn.waitForExistence(slow: 5), "No offer after the first favorite")
        XCTAssertTrue(app.buttons["autoDownloadOffer.notNow"].isHittable, "Not Now is cut off")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "auto-download-offer"
        shot.lifetime = .keepAlways
        add(shot)
        turnOn.tap()
        XCTAssertFalse(turnOn.waitForExistence(timeout: 2), "The offer stayed after Turn On")

        app.openDownloadMenu()
        let autoNew = pickerItem("series.download.autoNew", "Auto-Download New Chapters")
        XCTAssertTrue(autoNew.waitForExistence(slow: 5), "No Auto-Download New Chapters in the favorite's menu")
        expectLabel(containing: "Default (On)", autoNew)
        let menu = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        menu.name = "auto-download-menu"
        menu.lifetime = .keepAlways
        add(menu)
        // Left edge: on iPhone landscape the menu covers the right side.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertTrue(autoNew.waitForNonExistence(timeout: 5), "The menu stayed open")

        // Asked once: favoriting again doesn't ask.
        favorite.tap()
        favorite.tap()
        XCTAssertFalse(turnOn.waitForExistence(timeout: 3), "The offer came back")
    }

    /// The series page's download button: Next 5 Unread queues five chapters;
    /// Delete Downloads (confirmed) removes them all.
    func testDownloadMenuNextFiveThenDeleteAll() {
        launch()
        XCTAssertTrue(downloadControls.firstMatch.waitForExistence(slow: 10))
        let total = downloadControls.count
        app.openDownloadMenu()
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

        app.openDownloadMenu()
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

/// A web server on this Mac with one picture for every page. It answers
/// after `delay` and counts what it's asked for.
private final class PageServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "PageServer")
    private let picture: Data
    private var _delay: TimeInterval
    private var paths: [String] = []

    var delay: TimeInterval {
        get { queue.sync { _delay } }
        set { queue.sync { _delay = newValue } }
    }

    var address: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)" }

    init(picture: Data, delay: TimeInterval) throws {
        self.picture = picture
        _delay = delay
        listener = try NWListener(using: .tcp)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] in self?.answer($0) }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 10) == .success else { throw URLError(.cannotConnectToHost) }
    }

    func stop() { listener.cancel() }

    /// Requests for a chapter's pages. Not its first page, which is also
    /// the chapter's cover on the series page.
    func requests(for chapter: String) -> Int {
        queue.sync { paths.filter { $0.contains("/page/\(chapter)/") && !$0.contains("/0.png") }.count }
    }

    private func answer(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, _ in
            guard let self, let data, !data.isEmpty else { return connection.cancel() }
            // "GET /page/1-1/3.png HTTP/1.1"
            self.paths.append(String(decoding: data.prefix { $0 != 13 }, as: UTF8.self))
            let head = "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: \(self.picture.count)\r\nConnection: close\r\n\r\n"
            self.queue.asyncAfter(deadline: .now() + self._delay) {
                connection.send(content: Data(head.utf8) + self.picture, contentContext: .finalMessage, isComplete: true,
                                completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }
}
