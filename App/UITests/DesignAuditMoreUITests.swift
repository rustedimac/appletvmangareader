import XCTest

/// Design audit captures on Apple TV (never merged): every screen that
/// isn't in DesignAuditShotsUITests. Nothing is checked.
final class DesignAuditMoreUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared
    private var tag = "light"

    override func setUp() { continueAfterFailure = true }

    private func launch(_ args: [String], _ look: String, _ seconds: TimeInterval = 6) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingAppearance", look] + args
        app.launch(); Thread.sleep(forTimeInterval: seconds)
    }
    private func note(_ t: String) { let a = XCTAttachment(string: t); a.name = "note-\(tag)-\(t.prefix(40))"; a.lifetime = .keepAlways; add(a) }
    private func snap(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        let a = XCTAttachment(data: XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.88) ?? Data(),
                              uniformTypeIdentifier: "public.jpeg")
        a.name = "\(name)-\(tag)"; a.lifetime = .keepAlways; add(a)
        guard tag == "light" else { return }
        let t = XCTAttachment(string: app.debugDescription); t.name = "\(name)-\(tag)-frames"; t.lifetime = .keepAlways; add(t)
    }
    private func press(_ b: XCUIRemote.Button, _ n: Int = 1) { for _ in 0..<n { remote.press(b); Thread.sleep(forTimeInterval: 0.45) } }
    private func find(_ id: String, _ first: XCUIRemote.Button = .down, _ max: Int = 20) -> Bool {
        let e = app.element(id)
        for d in [first, first == .down ? .up : first == .up ? .down : first == .left ? .right : .left] as [XCUIRemote.Button] {
            for _ in 0..<max { if e.exists, isFocused(e) { return true }; press(d) }
        }
        note("no focus on \(id): \(focusedDescription())"); return false
    }
    private func open(_ id: String, _ first: XCUIRemote.Button = .down, _ max: Int = 20) -> Bool {
        guard find(id, first, max) else { return false }
        press(.select); Thread.sleep(forTimeInterval: 1.5); return true
    }
    private func looks(_ body: (String) -> Void) { for l in ["light", "dark"] { tag = l; body(l) } }
    private func at(_ tab: String) -> [String] { ["-demoServers", "-uiTestingTab", tab] }
    private let full = ["-demoFavorites", "-demoLists", "-demoHistory", "-demoUpdates", "-demoProgress", "-demoGoals", "-demoRatings"]

    func testStart() {
        looks { l in
            launch(["-welcome"], l); snap("start-1welcome"); press(.down, 6); snap("start-2welcome-end")
            if open("welcome.addServer", .up) { snap("start-3add-server"); press(.down, 6); snap("start-4add-server-end") }
            launch(["-uiTestingSeed", "profiles"], l); snap("start-5whos-reading")
            launch(["-uiTestingSeed", "pins"], l); press(.select); Thread.sleep(forTimeInterval: 1.5); snap("start-6pin")
            guard l == "light" else { return }
            launch(["-uiTestingSeed", "buttonPIN"], l); press(.select); Thread.sleep(forTimeInterval: 1.5); press(.up, 2); snap("start-7button-pin")
            launch(["-uiTestingSeed", "profiles", "-uiTestingTab", "settings"], l); press(.select); Thread.sleep(forTimeInterval: 2)
            if open("settings.manageProfiles", .down, 26) { snap("start-8manage-profiles"); if open("profiles.add") { snap("start-9new-profile") } }
            launch(["-demoServers", "-splash", "-demoLatency", "6000", "-homeServerTimeout", "1", "-serverSettleSeconds", "0"], l, 1); snap("start-10splash")
            Thread.sleep(forTimeInterval: 9); snap("start-11slow-server")
        }
    }
    func testSearch() {
        looks { l in
            let args = at("search") + ["-demoAuthors", "-demoManyTags"]
            launch(args, l); snap("search-1discover"); press(.down); press(.down); snap("search-2tiles"); press(.down, 4); snap("search-3further")
            launch(args, l); press(.down); let f = app.searchFields.firstMatch
            if f.exists { f.typeText("Lan"); Thread.sleep(forTimeInterval: 2); snap("search-4suggestions"); f.typeText("tern"); Thread.sleep(forTimeInterval: 1); if open("search.submitRow") { Thread.sleep(forTimeInterval: 3); snap("search-5results"); press(.down, 2); snap("search-6results-down") } }
            guard l == "light" else { return }
            launch(args, l); press(.down); let g = app.searchFields.firstMatch
            if g.exists { g.typeText("zzzz"); Thread.sleep(forTimeInterval: 1); if open("search.submitRow") { Thread.sleep(forTimeInterval: 3); snap("search-7no-results") } }
            for (id, name, go) in [("browse.tile.genres", "genres", XCUIRemote.Button.left), ("browse.tile.people", "people", .left), ("browse.tile.year", "years", .left)] {
                launch(args, l); guard find("browse.tile.people") else { continue }
                if name == "genres" { guard find(id, go, 4) else { continue } }
                if name == "years" { _ = find("browse.tile.genres", .left, 4); guard find(id, .down, 3) else { continue } }
                press(.select); Thread.sleep(forTimeInterval: 2); snap("search-8\(name)")
                if name == "genres" { press(.down); press(.select); Thread.sleep(forTimeInterval: 3); snap("search-9one-genre") }
            }
            launch(at("search") + ["-uiTestingSeed", "searchRecents"], l); snap("search-10recents")
        }
    }
    func testCollection() {
        looks { l in
            for s in ["favorites", "updates", "lists", "bookmarks", "history"] {
                launch(at(s) + full, l); snap("collection-1\(s)"); press(.down, 3); snap("collection-2\(s)-down")
            }
            launch(at("lists") + full, l)
            if open("lists.list.Weekend Reads") { snap("collection-3one-list"); press(.up); snap("collection-4one-list-top") }
            launch(at("lists") + full, l)
            if open("lists.list.Long Unread"), open("list.more", .up), open("list.more.rules") { snap("collection-5rules"); if open("smartList.rule.unread") { snap("collection-6one-rule") } }
            guard l == "light" else { return }
            for s in ["favorites", "updates", "lists", "bookmarks", "history"] { launch(at(s), l); snap("collection-7empty-\(s)") }
        }
    }
    func testStats() {
        looks { l in
            let args = at("stats") + full + ["-demoFinished", "1", "-demoHiddenStats", "-yearInReview", "-monthlyRecap"]
            launch(args, l); snap("stats-1top"); press(.down, 3); snap("stats-2down"); press(.down, 4); snap("stats-3further"); press(.down, 8); snap("stats-4end")
            guard l == "light" else { return }
            for p in ["whatYouRead", "patterns", "achievements", "allTime"] {
                launch(args, l); if open("stats.more.\(p)", .down, 26) { snap("stats-5\(p)"); press(.down, 4); snap("stats-6\(p)-down") }
            }
            launch(at("stats"), l); snap("stats-7empty")
        }
    }
    func testMore() {
        looks { l in
            launch(["-demoServers"], l); press(.down)
            for _ in 0..<4 where !focusedDescription().contains("poster") { press(.down) }
            for _ in 0..<22 where !isFocused(app.element("shelf.seeAll.newlyAdded")) { press(.right) }
            snap("more-1row-end"); press(.select); Thread.sleep(forTimeInterval: 3); snap("more-2row-in-full")
            launch(["-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7"], l)
            if open("series.cover", .left, 6) { snap("more-3cover") }
            launch(["-freeLibrary"], l); snap("more-4free-home")
            guard l == "light" else { return }
            press(.down, 2); press(.select); Thread.sleep(forTimeInterval: 3); snap("more-5free-book")
            launch(["-demoServers", "-demoProgress", "-uiTestingOpenLink", "series:Demo Kavita:7"], l)
            if open("series.more", .right, 6) { snap("more-6series-menu"); if open("series.more.unread") { snap("more-7asks-first") } }
            launch(at("library"), l); press(.down); press(.select); Thread.sleep(forTimeInterval: 4)
            let b = app.element("library.collections.readingList")
            if b.exists, focusLibraryOption(b) { press(.select); Thread.sleep(forTimeInterval: 2); snap("more-8reading-lists"); press(.down); press(.select); Thread.sleep(forTimeInterval: 2); snap("more-9reading-list") }
        }
    }
    func testBooks() {
        let book = ["-readerDemo", "-readerBook"]
        looks { l in
            launch(book, l, 8); snap("books-1open"); press(.down); Thread.sleep(forTimeInterval: 1); snap("books-2contents"); press(.menu)
            remote.holdPlayPause(); Thread.sleep(forTimeInterval: 2); snap("books-3options"); press(.down, 6); snap("books-4options-down"); press(.down, 8); snap("books-5options-end")
            guard l == "light" else { return }
            launch(book, l, 8); press(.select); Thread.sleep(forTimeInterval: 1); snap("books-6picked-sentence"); press(.select); Thread.sleep(forTimeInterval: 1); snap("books-7after-select")
            launch(book, l, 8); remote.press(.playPause); Thread.sleep(forTimeInterval: 8); snap("books-8read-aloud")
            launch(book, l, 8); remote.holdPlayPause(); Thread.sleep(forTimeInterval: 1.5)
            if open("book.menu.wordByWord") { snap("books-9word-by-word") }
            launch(book + ["-readerBookJapanese", "-readerBookVertical"], l, 8); snap("books-10vertical")
            launch(book, l, 8); press(.up); Thread.sleep(forTimeInterval: 1); snap("books-11bookmarked")
        }
    }
    func testReaderMore() {
        looks { l in
            launch(["-readerDemo", "-readerDemoPDF", "1"], l, 8); snap("reader-1pdf"); remote.holdPlayPause(); Thread.sleep(forTimeInterval: 1.5); snap("reader-2pdf-options")
            launch(["-readerDemo", "-readerPageFaults", "1.0=fail999,1.1=fail999"], l, 9); snap("reader-3page-failed")
            guard l == "light" else { return }
            launch(["-readerDemo", "-readerDemoLongChapter", "30", "-readerLayout", "single", "-readerDirection", "leftToRight", "-readerReturnPinned"], l, 8)
            press(.down); Thread.sleep(forTimeInterval: 1); press(.right, 10); snap("reader-4page-strip"); press(.select); Thread.sleep(forTimeInterval: 1.5); snap("reader-5back-to-page")
            launch(["-readerDemo", "-readerLayout", "single", "-readerDirection", "leftToRight", "-readerPageFaults", "2.list=fail99", "-readerStartPage", "5"], l, 8)
            press(.right, 2); Thread.sleep(forTimeInterval: 3); snap("reader-6chapter-failed")
            launch(["-readerDemo", "-readerLayout", "single", "-readerDirection", "leftToRight", "-completionSeed", "7", "-readerStartChapter", "3", "-readerStartPage", "5", "-readerDemoUpNext", "Lantern Chronicles 3"], l, 8)
            press(.right, 2); Thread.sleep(forTimeInterval: 2); snap("reader-7series-finished")
            launch(["-readerDemo", "-readerPageFaults", "1.0=hang99,1.1=hang99"], l, 5); snap("reader-8loading")
        }
    }
    func testPages() {
        looks { l in
            let all: [(String, String)] = [("settings.controls", "remote-help"), ("settings.trackers", "trackers"), ("settings.icloud", "sync"),
                ("settings.readingGoals", "goals"), ("settings.acknowledgements", "credits"), ("settings.addServer", "add-server"),
                ("settings.server.Demo Kavita", "one-server")]
            for (id, name) in l == "light" ? all : Array(all.prefix(3)) {
                launch(at("settings") + ["-trackers"], l, 5)
                if open(id, .down, 34) { snap("pages-1\(name)"); press(.down, 7); snap("pages-2\(name)-down") }
            }
            for (id, name) in [("readerDefaults.books", "books"), ("readerDefaults.pdf", "pdf"), ("readerDefaults.allReaders", "all-readers")] {
                if l == "dark", name != "books" { continue }
                launch(at("settings"), l, 5)
                if open("settings.readerDefaults", .down, 26), open(id) { snap("pages-3\(name)"); press(.down, 8); snap("pages-4\(name)-down") }
            }
            guard l == "light" else { return }
            launch(["-uiTestingSeed", "servers", "-uiTestingTab", "settings"], l, 12); if find("settings.server.Test Kavita", .down, 26) { snap("pages-5unreachable"); press(.select); Thread.sleep(forTimeInterval: 2); snap("pages-6unreachable-server") }
            launch(["-uiTestingSeed", "servers", "-uiTestingTab", "library"], l, 12); snap("pages-7library-unreachable")
            launch(["-freeLibrary", "-uiTestingTab", "settings"], l); if open("settings.server.Free Library", .down, 26) { snap("pages-8free-library") }
        }
    }
    func testLargest() {
        tag = "light"; let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch(big + ["-welcome"], "light"); snap("largest-1welcome")
        launch(big + at("search"), "light"); snap("largest-2search")
        for s in ["lists", "updates", "history", "stats"] { launch(big + at(s) + full, "light"); snap("largest-3\(s)") }
        launch(big + ["-readerDemo", "-readerBook"], "light", 8); remote.holdPlayPause(); Thread.sleep(forTimeInterval: 1.5); snap("largest-4book-options")
    }
}

/// Recorded: the journeys with the remote (never merged).
final class DesignAuditMoreUseUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = true }
    private func launch(_ args: [String]) { app = XCUIApplication(); app.launchArguments = ["-uiTesting"] + args; app.launch(); Thread.sleep(forTimeInterval: 7) }
    private func press(_ b: XCUIRemote.Button, _ n: Int = 1) { for _ in 0..<n { remote.press(b); Thread.sleep(forTimeInterval: 0.5) } }
    private func step(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let f = XCTAttachment(string: focusedDescription()); f.name = "focus-\(name)"; f.lifetime = .keepAlways; add(f)
        let a = XCTAttachment(data: XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.8) ?? Data(), uniformTypeIdentifier: "public.jpeg")
        a.name = name; a.lifetime = .keepAlways; add(a)
    }
    func testFirstOpen() {
        launch(["-welcome"]); step("1-welcome"); press(.select); Thread.sleep(forTimeInterval: 5); step("2-home")
        press(.down, 2); step("3-poster"); press(.select); Thread.sleep(forTimeInterval: 4); step("4-series"); press(.select); Thread.sleep(forTimeInterval: 5); step("5-reader")
        press(.menu); Thread.sleep(forTimeInterval: 2); step("6-closed"); press(.menu); Thread.sleep(forTimeInterval: 2); step("7-home-again")
    }
    func testCollectionUse() {
        launch(["-demoServers", "-demoFavorites", "-demoLists", "-demoHistory", "-demoUpdates", "-uiTestingTab", "favorites"]); step("1-favorites")
        press(.down); step("2-down"); press(.right, 2); step("3-right2"); press(.down, 2); step("4-down2"); remote.press(.up, forDuration: 2); step("5-held-up")
        press(.up, 3); step("6-up3"); press(.down); press(.menu); step("7-back"); press(.menu); step("8-back-again")
    }
    func testBookUse() {
        launch(["-readerDemo", "-readerBook"]); step("1-open"); press(.right, 3); step("2-turned"); press(.left); step("3-back-one")
        press(.select); step("4-select"); press(.menu); step("5-back"); press(.down); step("6-contents"); press(.down, 2); press(.select); Thread.sleep(forTimeInterval: 2); step("7-jumped")
        remote.holdPlayPause(); step("8-options"); press(.down, 3); press(.select); step("9-choice"); press(.menu); step("10-rows"); press(.menu); step("11-page"); press(.menu); step("12-out")
    }
    func testSettingsUse() {
        launch(["-demoServers", "-uiTestingTab", "settings"]); step("1-top"); press(.down, 6); step("2-down6"); press(.select); Thread.sleep(forTimeInterval: 1); step("3-page"); press(.menu); step("4-back")
        press(.down, 8); step("5-down8"); remote.press(.up, forDuration: 2); step("6-held-up"); press(.menu); step("7-back"); press(.menu); step("8-back")
    }
}

/// Steps to read: every press of the remote from the opened app to the first
/// page, by the shortest way found. Each route notes its count (never merged).
final class DesignAuditStepsUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private var app: XCUIApplication!
    private var steps: [String] = []
    override func setUp() { continueAfterFailure = true }
    private func begin(_ args: [String]) {
        steps = []; app?.terminate(); app = XCUIApplication(); app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress"] + args
        app.launch(); Thread.sleep(forTimeInterval: 8); steps.append("(starts on \(focusedDescription()))")
    }
    private func press(_ b: XCUIRemote.Button, _ name: String) { remote.press(b); steps.append(name); Thread.sleep(forTimeInterval: 0.6) }
    private func go(_ id: String, _ b: XCUIRemote.Button, _ name: String, _ max: Int = 14) {
        for _ in 0..<max { if focusedDescription().contains(id + "@") { return }; press(b, name) }
        if !focusedDescription().contains(id + "@") { steps.append("NOT ON \(id) but \(focusedDescription())") }
    }
    private func end(_ route: String) {
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.page'")).firstMatch
        let ok = page.waitForExistence(timeout: 20)
        let a = XCTAttachment(string: "\(route): \(steps.count - 1) presses, reading \(ok): \(steps.joined(separator: " > "))")
        a.name = "steps-\(route)-count"; a.lifetime = .keepAlways; add(a)
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.name = "steps-\(route)"; s.lifetime = .keepAlways; add(s)
    }
    func testResume() {
        begin(["-demoContinueReading"])
        if focusedDescription().contains("Home") || focusedDescription().isEmpty { press(.down, "down") }
        press(.select, "select"); end("resume-card")
        begin(["-demoContinueReading"])
        if focusedDescription().contains("Home") || focusedDescription().isEmpty { press(.down, "down") }
        press(.right, "right"); press(.playPause, "play"); end("resume-second")
    }
    func testNewChapter() {
        begin(["-demoFavorites", "-demoUpdates"])
        if !focusedDescription().contains("Home") { press(.up, "up") }
        press(.right, "right"); press(.right, "right"); press(.down, "down")
        steps.append("NOW ON \(focusedDescription())"); press(.right, "right"); press(.select, "select"); Thread.sleep(forTimeInterval: 2); go("updates.1", .down, "down", 6); press(.select, "select"); end("new-updates")
        // The "8 new chapters" chip on Home.
        begin(["-demoFavorites", "-demoUpdates"])
        go("home.updates", .down, "down", 3); press(.select, "select"); Thread.sleep(forTimeInterval: 3)
        steps.append("NOW ON \(focusedDescription())"); go("updates.1", .down, "down", 6); press(.select, "select"); end("new-chip")
        begin(["-demoFavorites", "-demoUpdates"])
        let row = app.element("shelf.recentlyUpdated")
        for _ in 0..<8 { if row.exists, row.frame.midY < 560, row.frame.midY > 40, focusedDescription().contains("poster") { break }; press(.down, "down") }
        press(.playPause, "play"); end("new-home")
    }
    func testOlderTitle() {
        begin([]); if !focusedDescription().contains("Home") { press(.up, "up") }
        press(.right, "right"); press(.right, "right"); press(.right, "right")
        steps.append("NOW ON \(focusedDescription())"); _ = app.searchFields.firstMatch.waitForExistence(timeout: 10); Thread.sleep(forTimeInterval: 2); press(.down, "down")
        Thread.sleep(forTimeInterval: 1); steps.append("NOW ON \(focusedDescription())")
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 10), !focusedDescription().hasPrefix("Search@") else { end("older-search"); return }
        field.typeText("Lan"); steps.append("Lan typed"); Thread.sleep(forTimeInterval: 3)
        for _ in 0..<8 where !focusedDescription().contains("search.suggestion.title") { press(.down, "down") }
        press(.playPause, "play"); end("older-search")
        begin([]); if !focusedDescription().contains("Home") { press(.up, "up") }
        press(.right, "right"); press(.down, "down"); steps.append("NOW ON \(focusedDescription())"); press(.select, "select"); Thread.sleep(forTimeInterval: 4)
        for _ in 0..<6 { press(.down, "down") }
        press(.playPause, "play"); end("older-library")
    }
}
