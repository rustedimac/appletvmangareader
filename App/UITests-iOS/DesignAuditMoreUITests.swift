import XCTest

/// Design audit captures (never merged): every screen that isn't in
/// DesignAuditShotsUITests. Same rules: nothing is checked, a step that
/// can't be done is noted. Upright in Light and Dark, sideways in Light.
class AuditCase: XCTestCase {
    var app: XCUIApplication!
    var tag = ""

    override func setUp() { continueAfterFailure = true }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    // MARK: Helpers

    func launch(_ args: [String], _ look: String = "light") {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingAppearance", look] + args
        app.launch()
    }
    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func note(_ text: String) {
        let a = XCTAttachment(string: text); a.name = "note-\(tag)-\(text.prefix(40))"; a.lifetime = .keepAlways; add(a)
    }
    func snap(_ name: String, tree: Bool = true) {
        Thread.sleep(forTimeInterval: 1.2)
        let a = XCTAttachment(data: XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.85) ?? Data(),
                              uniformTypeIdentifier: "public.jpeg")
        a.name = "\(name)-\(tag)"; a.lifetime = .keepAlways; add(a)
        guard tree, tag.hasSuffix("light") else { return }
        let t = XCTAttachment(string: app.debugDescription)
        t.name = "\(name)-\(tag)-frames"; t.lifetime = .keepAlways; add(t)
    }
    @discardableResult
    func tap(_ id: String, wait: TimeInterval = 6) -> Bool {
        let e = el(id)
        guard e.waitForExistence(slow: wait), e.isHittable else { note("no \(id)"); return false }
        e.tap(); return true
    }
    func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
    func drag(_ y1: CGFloat, _ y2: CGFloat, x: CGFloat = 0.5) {
        point(x, y1).press(forDuration: 0.05, thenDragTo: point(x, y2), withVelocity: .default, thenHoldForDuration: 0.2)
    }
    func tab(_ title: String) {
        let inBar = app.tabInBar(title)
        let b = inBar.exists ? inBar : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if b.waitForExistence(slow: 5) { b.tap() } else { note("no tab \(title)") }
    }
    func each(_ sideways: Bool, _ body: (String) -> Void) {
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        for look in sideways ? ["light"] : ["light", "dark"] { tag = "\(sideways ? "side" : "up")-\(look)"; body(look) }
    }
    let demo = ["-demoServers", "-demoFavorites", "-demoContinueReading", "-demoProgress", "-demoHistory", "-demoGoals"]
    func posterReady() {
        let p = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        if !p.waitForExistence(slow: 20) { note("no posters") }
    }

    /// Scrolls down until `id` can be pressed, then presses it.
    @discardableResult
    func find(_ id: String, _ drags: Int = 9) -> Bool {
        let e = el(id); _ = e.waitForExistence(slow: 3)
        let low = app.windows.firstMatch.frame.maxY - 90
        for _ in 0..<drags where !(e.exists && e.isHittable && e.frame.midY < low) { drag(0.75, 0.4) }
        guard e.exists, e.isHittable else { note("can't find \(id)"); return false }
        e.tap(); return true
    }
    func down(_ n: Int = 1) { for _ in 0..<n { drag(0.8, 0.25) } }
    func aside() { point(0.03, 0.6).tap(); sleep(1) }
    func back() { let b = app.backButton(); if b.exists { b.tap(); sleep(1) } else { note("no back") } }
    func type(_ text: String) {
        let f = app.searchFields.firstMatch
        guard f.waitForExistence(slow: 8) else { return note("no search field") }
        f.tap(); sleep(1); f.typeText(text)
    }
    /// Opens the app, waits for `id`, takes `name`.
    @discardableResult
    func open(_ name: String, _ args: [String], _ look: String, wait id: String, _ seconds: UInt32 = 2) -> Bool {
        launch(args, look)
        let ok = el(id).waitForExistence(slow: 15); if !ok { note("\(name) without \(id)") }
        sleep(seconds); snap(name); return ok
    }
}

final class DesignAuditMoreUITests: AuditCase {
    private let servers = ["-demoServers"]
    private func at(_ tab: String) -> [String] { ["-demoServers", "-uiTestingTab", tab] }

    // MARK: First open, profiles, PIN

    private func start(_ sideways: Bool) {
        each(sideways) { look in
            open("start-1welcome", ["-welcome"], look, wait: "welcome.title"); down(2); snap("start-2welcome-end")
            for _ in 0..<4 { drag(0.3, 0.8) }
            if find("welcome.addServer") { sleep(1); snap("start-3add-server"); app.swipeUp(); snap("start-4add-server-end") }
            open("start-5whos-reading", ["-uiTestingSeed", "profiles"], look, wait: "profilePicker.Kid")
            launch(["-sharedDevice", "-uiTestingSeed", "pins"], look)
            if tap("profilePicker.Me", wait: 12) { snap("start-6pin"); for _ in 0..<4 { tap("pin.key.2", wait: 1) }; snap("start-7pin-wrong") }
            guard look == "light" else { return }
            launch(["-uiTestingSeed", "profiles", "-sharedDevice"] + at("settings"), look)
            if tap("profilePicker.Me", wait: 12) { sleep(2) }
            if find("settings.manageProfiles") {
                snap("start-8manage-profiles")
                if tap("profiles.add") { snap("start-9new-profile") }
            }
            launch(servers + ["-splash", "-demoLatency", "6000", "-homeServerTimeout", "1", "-serverSettleSeconds", "0"], look)
            snap("start-10splash", tree: false); _ = el("shelf.newlyAdded").waitForExistence(slow: 12); snap("start-11slow-server")
        }
    }
    func testStartUp() { start(false) }
    func testStartSide() { start(true) }

    // MARK: Search and browsing by genre, tag, person

    private func search(_ sideways: Bool) {
        each(sideways) { look in
            open("search-1discover", at("search") + ["-demoAuthors", "-demoManyTags"], look, wait: "browse.tile.genres")
            down(); snap("search-2discover-more"); drag(0.3, 0.85); drag(0.3, 0.85)
            type("Lan"); snap("search-3suggestions")
            app.typeText("tern\n"); _ = el("shelf.search.Demo Kavita").waitForExistence(slow: 10); sleep(1); snap("search-4results")
            launch(at("search"), look); type("Lantern genre:nosuch\n"); sleep(3); snap("search-5no-results")
            launch(at("search"), look); type("Chronicles genre:"); snap("search-6filter-suggestions")
            launch(at("search") + ["-demoAuthors", "-demoManyTags"], look)
            if tap("browse.tile.genres", wait: 12) { sleep(2); snap("search-7genres"); if tap("browse.genre.Mystery") { sleep(3); snap("search-8one-genre") } }
            guard look == "light" else { return }
            if tap("facet.sort.menu") { snap("search-9genre-sort"); aside() }
            if tap("facet.filter") { snap("search-10genre-filter") }
            for (tile, name) in [("browse.tile.people", "people"), ("browse.tile.tags", "tags"), ("browse.tile.year", "years"), ("browse.tile.status", "status"), ("browse.tile.language", "languages")] {
                launch(at("search") + ["-demoAuthors", "-demoManyTags"], look)
                if tap(tile, wait: 12) { sleep(2); snap("search-11\(name)") }
            }
            launch(at("search") + ["-uiTestingSeed", "searchRecents"], look); sleep(3); type(""); snap("search-12recents")
        }
    }
    func testSearchUp() { search(false) }
    func testSearchSide() { search(true) }

    // MARK: Collection

    private func collection(_ sideways: Bool) {
        each(sideways) { look in
            let full = ["-demoFavorites", "-demoLists", "-demoHistory", "-demoUpdates", "-demoProgress", "-demoBookmarkNote", "-demoCoverTags"]
            open("collection-1favorites", at("favorites") + full, look, wait: "favorites.sort.menu")
            open("collection-2lists", at("lists") + full, look, wait: "lists.list.Weekend Reads")
            if tap("lists.list.Weekend Reads") { sleep(2); snap("collection-3one-list") }
            open("collection-4updates", at("updates") + full, look, wait: "updates.count")
            open("collection-5history", at("history") + full, look, wait: "history.search"); down(); snap("collection-6history-more")
            open("collection-7bookmarks", at("bookmarks") + full, look, wait: "bookmarks.search")
            open("collection-8words", at("wordList") + ["-demoWords"], look, wait: "wordList.rows")
            open("collection-9downloads", at("downloads") + ["-downloadsDemoStates"], look, wait: "downloads.storage")
            guard look == "light" else { return }
            down(); snap("collection-10downloads-end")
            launch(at("favorites") + full, look); if tap("favorites.sort.menu", wait: 12) { snap("collection-11favorites-sort"); aside() }
            if tap("collection.sections") { snap("collection-12sections"); aside() }
            launch(at("lists") + full, look); if tap("lists.new", wait: 12) { snap("collection-13new-list") }
            launch(at("lists") + full, look)
            if tap("lists.list.Weekend Reads", wait: 12) {
                sleep(1); if tap("list.sort.menu") { snap("collection-14list-sort"); aside() }
                if tap("list.more") { snap("collection-15list-more"); if tap("list.more.reorder") { sleep(1); snap("collection-16reorder") } }
            }
            launch(at("lists") + full, look)
            if tap("lists.list.Long Unread", wait: 12) {
                sleep(1); snap("collection-17smart-list")
                if tap("list.more"), tap("list.more.rules") {
                    sleep(1); snap("collection-18rules")
                    if tap("smartList.add") { snap("collection-19add-rule"); aside() }
                    if tap("smartList.rule.unread") { sleep(1); snap("collection-20one-rule") }
                }
            }
            launch(at("bookmarks") + full, look); if tap("bookmark.note.1-2.4", wait: 12) { sleep(1); snap("collection-21bookmark-note") }
            launch(at("updates") + full, look); if tap("updates.more", wait: 12) { snap("collection-22updates-more"); aside() }
            launch(at("wordList") + ["-demoWords"], look); if tap("wordList.sort", wait: 12) { snap("collection-23word-sort"); aside() }
            for s in ["favorites", "lists", "updates", "history", "bookmarks", "wordList", "downloads"] {
                launch(at(s), look); sleep(4); snap("collection-24empty-\(s)")
            }
        }
    }
    func testCollectionUp() { collection(false) }
    func testCollectionSide() { collection(true) }

    // MARK: Stats

    private func stats(_ sideways: Bool) {
        each(sideways) { look in
            let args = at("stats") + ["-demoHistory", "-demoGoals", "-demoWords", "-demoRatings", "-demoFinished", "1", "-demoHiddenStats", "-yearInReview", "-monthlyRecap"]
            open("stats-1top", args, look, wait: "stats.today"); down(); snap("stats-2middle"); down(3); snap("stats-3end")
            for page in ["whatYouRead", "words", "patterns", "achievements", "allTime", "goals"] {
                if look == "dark", page != "whatYouRead" { continue }
                launch(args, look); _ = el("stats.today").waitForExistence(slow: 12)
                if find("stats.more.\(page)", 14) { sleep(2); snap("stats-4\(page)"); down(2); snap("stats-5\(page)-more") }
            }
            guard look == "light" else { return }
            for id in ["stats.yearInReview", "stats.monthlyRecap"] {
                launch(args, look); _ = el("stats.today").waitForExistence(slow: 12)
                if find(id, 14) { sleep(2); snap("stats-6\(id.dropFirst(6))"); down(2); snap("stats-7\(id.dropFirst(6))-more") }
            }
            open("stats-8empty", at("stats"), look, wait: "stats.today")
        }
    }
    func testStatsUp() { stats(false) }
    func testStatsSide() { stats(true) }

    // MARK: More of the library and series pages

    private func library(_ sideways: Bool) {
        each(sideways) { look in
            launch(servers, look); posterReady()
            for _ in 0..<4 where !el("shelf.seeAll.newlyAdded").isHittable { drag(0.75, 0.4) }
            if tap("shelf.seeAll.newlyAdded") { sleep(2); snap("more-1row-in-full"); if tap("homeGrid.layout") { sleep(1); snap("more-2row-as-list") } }
            launch(servers + ["-demoProgress", "-uiTestingTab", "library"], look)
            if tap("library.server.Demo Kavita", wait: 15) {
                sleep(3); if tap("library.more"), tap("library.select") { sleep(1); app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).element(boundBy: 1).tap(); snap("more-3selecting") }
            }
            launch(servers + ["-demoProgress", "-uiTestingOpenLink", "series:Demo Kavita:7"], look)
            _ = el("series.title").waitForExistence(slow: 20)
            if tap("series.more"), tap("series.more.unread") { snap("more-4undo") }
            if tap("series.cover") { sleep(1); snap("more-5cover") }
            guard look == "light" else { return }
            launch(servers + ["-demoProgress", "-trackers", "-uiTestingOpenLink", "series:Demo Kavita:7"], look)
            _ = el("series.title").waitForExistence(slow: 20)
            let c = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.'")).element(boundBy: 1)
            if c.scrolledIntoView(in: app) { c.press(forDuration: 1.2); if tap("chapter.menu.select") { sleep(1); snap("more-6selecting-chapters"); if tap("select.more") { snap("more-7selecting-more"); aside() } } }
            for kind in ["readingList", "collection", "smartFilter"] {
                launch(at("library"), look); guard tap("library.server.Demo Kavita", wait: 15) else { continue }
                sleep(2); if !el("library.collections.\(kind)").isHittable { tap("library.more") }
                if tap("library.collections.\(kind)") {
                    sleep(2); snap("more-8\(kind)")
                    let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'collection.'")).firstMatch
                    if first.exists, first.isHittable { first.tap(); sleep(2); snap("more-9\(kind)-open") }
                }
            }
            launch(at("library"), look)
            if tap("library.server.Demo Kavita", wait: 15) { sleep(2); if !el("library.chooseCategories").isHittable { tap("library.more") }; if tap("library.chooseCategories") { sleep(1); snap("more-10choose-libraries") } }
            open("more-11free-home", ["-freeLibrary"], look, wait: "shelf.newlyAdded", 4)
            let p = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            if p.exists { p.tap(); sleep(3); snap("more-12free-book"); down(2); snap("more-13free-book-end") }
            launch(["-freeLibrary", "-uiTestingTab", "library"], look); sleep(3); snap("more-14free-library")
        }
    }
    func testMoreUp() { library(false) }
    func testMoreSide() { library(true) }

    // MARK: Settings pages

    private func pages(_ sideways: Bool) {
        each(sideways) { look in
            let light = look == "light"
            let all: [(String, String)] = [("settings.servers", "servers"), ("settings.folders", "folders"), ("settings.downloads", "downloads"),
                ("settings.notifications", "notifications"), ("settings.search", "search"), ("settings.lists", "lists"), ("settings.trackers", "trackers"),
                ("settings.content", "content"), ("settings.icloud", "sync"), ("settings.historyPrivacy", "history"), ("settings.readingGoals", "goals"),
                ("settings.guides", "guides"), ("settings.acknowledgements", "credits")]
            // Sideways: a sample, so the run ends within GitHub's hour.
            let sample = ["servers", "downloads", "trackers", "content", "guides", "credits"]
            for (id, name) in sideways ? all.filter({ light && sample.contains($0.1) }) : light ? all : Array(all.prefix(4)) {
                launch(at("settings") + ["-trackers"], look); sleep(1)
                guard find(id, 12) else { continue }
                sleep(1); snap("pages-1\(name)")
                guard light else { continue }
                down(3); snap("pages-2\(name)-end")
            }
            func books(_ row: String, _ name: String, _ more: String? = nil) {
                launch(at("settings"), look); sleep(1)
                guard find("settings.readerDefaults", 12), find(row) else { return }
                sleep(1); snap("pages-3\(name)"); down(); snap("pages-4\(name)-middle"); down(3); snap("pages-5\(name)-end")
            }
            if light || !sideways { books("readerDefaults.books", "books") }
            guard light else { return }
            if !sideways { books("readerDefaults.pdf", "pdf"); books("readerDefaults.allReaders", "all-readers") }
            launch(at("settings"), look); sleep(1)
            if find("settings.readerDefaults", 12), find("readerDefaults.allReaders"), find("readerDefaults.lookUpDictionary") { sleep(2); snap("pages-6look-up"); down(2); snap("pages-7look-up-end") }
            launch(at("settings"), look); sleep(1)
            if find("settings.servers", 12) {
                if find("settings.server.Demo Kavita") { sleep(1); snap("pages-8one-server"); down(3); snap("pages-9one-server-end"); back() }
                if find("settings.addServer") { sleep(1); snap("pages-10add-server") }
            }
            if sideways { return }
            launch(["-uiTestingSeed", "servers", "-uiTestingTab", "settings"], look); sleep(8); snap("pages-11unreachable")
            if find("settings.servers", 12) { sleep(3); snap("pages-12servers-unreachable") }
            launch(at("settings"), look); sleep(1)
            if find("settings.guides", 12), find("guides.awayFromHome") { sleep(2); snap("pages-13one-guide"); down(2); snap("pages-14one-guide-more") }
            launch(["-freeLibrary", "-uiTestingTab", "settings"], look); sleep(1)
            if find("settings.servers", 12), find("settings.server.Free Library") { sleep(1); snap("pages-15free-library"); down(2); snap("pages-16free-library-end") }
        }
    }
    func testPagesUp() { pages(false) }
    func testPagesSide() { pages(true) }

    // MARK: Books

    private func book(_ args: [String], _ look: String) -> Bool {
        launch(["-readerDemo", "-readerBook"] + args, look)
        guard el("book.page").waitForExistence(slow: 20) else { note("no book"); return false }
        sleep(2); return true
    }
    private func bars() { if !(el("reader.chrome.options").exists && el("reader.chrome.options").isHittable) { point(0.5, 0.5).tap(); sleep(1) } }
    private func panelDown(_ n: Int = 1) {
        for _ in 0..<n {
            let f = el("book.menu").frame.intersection(app.windows.firstMatch.frame), w = app.windows.firstMatch.frame
            guard f.height > 60 else { drag(0.85, 0.5); continue }
            drag((f.minY + f.height * 0.8) / w.height, (f.minY + f.height * 0.25) / w.height, x: f.midX / w.width)
        }
    }
    private func books(_ sideways: Bool) {
        each(sideways) { look in
            guard book([], look) else { return }
            snap("books-1open"); bars(); snap("books-2bars")
            if tap("reader.chrome.options") { sleep(1); snap("books-3options"); panelDown(); snap("books-4options-more"); panelDown(3); snap("books-5options-end") }
            if book([], look) {
                let s = point(0.3, 0.45)
                s.press(forDuration: 0.8, thenDragTo: s.withOffset(CGVector(dx: 80, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
                sleep(1); snap("books-6picked-text"); if tap("book.selection.highlight") { sleep(1); snap("books-7highlight") }
            }
            if book([], look) { bars(); if tap("book.bar.chapters") { sleep(1); snap("books-8contents") } }
            if book([], look) { bars(); if tap("book.bar.wordByWord") { sleep(1); snap("books-9word-by-word") } }
            if book([], look) { bars(); if tap("book.bar.readAloud") { sleep(5); snap("books-10read-aloud") } }
            if book(["-readerBookJapanese", "-readerBookVertical"], look) { bars(); snap("books-11vertical") }
            guard look == "light" else { return }
            if book([], look) {
                bars(); tap("reader.chrome.bookmark")
                if tap("book.bar.chapters") {
                    if tap("book.chapters.marks") { sleep(1); snap("books-12marks") }
                    if tap("book.chapters.search"), tap("book.search.field") { el("book.search.field").typeText("curiouser\n"); sleep(3); snap("books-13search") }
                }
            }
            if book(["-readerBookNotes"], look), tap("book.link.0") { sleep(1); snap("books-14footnote"); if tap("book.note.go") { sleep(1); snap("books-15after-link") } }
            if book(["-readerBookImages"], look) {
                bars()
                if tap("book.bar.chapters"), tap("book.chapters.images") {
                    sleep(3); snap("books-16pictures")
                    if tap("book.images.picture.2") { sleep(2); snap("books-17picture-page"); let p = el("book.picture.0"); if p.exists { p.doubleTap(); sleep(1); snap("books-18picture-large") } }
                }
            }
            if book(["-readerBookStyled"], look) { snap("books-19styled") }
            if book(["-readerBookFixed"], look) { bars(); snap("books-20fixed") }
            if book([], look) { bars(); if tap("reader.chrome.options"), tap("book.menu.theme") { sleep(1); snap("books-21theme-menu"); let s = app.buttons["Sepia"].firstMatch; if s.exists { s.tap(); sleep(1); snap("books-22sepia") } } }
            launch(["-demoServers", "-downloadsDemo", "-downloadsDemoBooks", "-uiTestingOpenLink", "series:Demo Kavita:1"], look)
            _ = el("series.title").waitForExistence(slow: 20)
            let c = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.'")).firstMatch
            if c.scrolledIntoView(in: app) { c.tap(); sleep(4); snap("books-23needs-download") }
        }
    }
    func testBooksUp() { books(false) }
    func testBooksSide() { books(true) }

    // MARK: The rest of the reader

    private func manga(_ args: [String], _ look: String, _ id: String = "reader.paged") -> Bool {
        launch(["-readerDemo"] + args, look)
        guard el(id).waitForExistence(slow: 20) else { note("no reader"); return false }
        sleep(2); return true
    }
    private func readerMore(_ sideways: Bool) {
        each(sideways) { look in
            let one = ["-readerLayout", "single", "-readerDirection", "leftToRight", "-completionSeed", "7"]
            if manga(one + ["-readerStartChapter", "1", "-readerStartPage", "5"], look) { point(0.9, 0.5).tap(); sleep(1); snap("reader-1end-of-chapter") }
            if manga(["-annotationFingerDraws"], look) {
                bars(); if tap("reader.chrome.annotate") { sleep(2); point(0.25, 0.45).press(forDuration: 0.1, thenDragTo: point(0.7, 0.55)); sleep(1); snap("reader-2drawing"); if tap("reader.annotations.layers") { sleep(1); snap("reader-3layers") } }
            }
            if manga(["-readerDemoPDF", "1"], look, "reader.chrome.options") || el("reader.paged").exists { bars(); snap("reader-4pdf"); if tap("reader.chrome.options") { sleep(1); snap("reader-5pdf-options") } }
            if manga(["-readerPageFaults", "1.0=fail999,1.1=fail999"], look) { sleep(4); snap("reader-6page-failed") }
            guard look == "light" else { return }
            if manga(one + ["-readerStartChapter", "1", "-readerStartPage", "0"], look) { point(0.1, 0.5).tap(); sleep(1); snap("reader-7start-of-chapter") }
            if manga(one + ["-readerStartChapter", "3", "-readerStartPage", "5", "-readerDemoUpNext", "Lantern Chronicles 3"], look) { for _ in 0..<2 { point(0.9, 0.5).tap(); sleep(1) }; snap("reader-8series-finished") }
            if manga(one + ["-readerPageFaults", "2.list=fail99", "-readerStartPage", "5"], look) { point(0.9, 0.5).tap(); sleep(1); point(0.9, 0.5).tap(); sleep(3); snap("reader-9chapter-failed") }
            launch(["-demoServers", "-downloadsDemo", "-demoReadingStyleWait", "120000", "-uiTestingOpenLink", "series:Demo Kavita:1"], look)
            _ = el("series.title").waitForExistence(slow: 20)
            let c = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.'")).firstMatch
            if c.scrolledIntoView(in: app) { c.tap(); sleep(4); snap("reader-10opening") }
            if manga(["-readerPace", "30"], look) { bars(); snap("reader-11time-left") }
            if manga(["-readerDemoLongChapter", "30", "-readerLayout", "single", "-readerDirection", "leftToRight", "-readerReturnPinned"], look) {
                bars(); let s = el("reader.chrome.slider")
                if s.exists { s.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).press(forDuration: 0.1, thenDragTo: s.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))); sleep(1); snap("reader-12back-to-page") }
            }
            if manga(["-connectedInputs", "gamepad,keyboard"], look) { bars(); if tap("reader.chrome.options") { sleep(1); for _ in 0..<8 where !el("reader.menu.controls").isHittable { panelPull() }; if tap("reader.menu.controls") { panelPull(); snap("reader-13controls") } } }
            if manga(["-annotationFingerDraws", "-annotationDemo"], look) { bars(); if tap("reader.chrome.options") { sleep(1); for _ in 0..<8 where !el("reader.menu.annotations").isHittable { panelPull() }
                tap("reader.menu.annotations"); for _ in 0..<4 where !el("reader.menu.layers").isHittable { panelPull() }; if tap("reader.menu.layers") { sleep(1); snap("reader-14layers-page") } } }
            if manga([], look) { bars(); if tap("reader.chrome.options"), tap("reader.menu.share") { sleep(3); snap("reader-15share") } }
            if manga(["-readerMode", "webtoon", "-readerStartPage", "4"], look, "reader.webtoon.strip") { for _ in 0..<5 { drag(0.85, 0.15) }; sleep(1); snap("reader-16vertical-end") }
        }
    }
    private func panelPull() {
        let f = el("reader.options.panel").frame.intersection(app.windows.firstMatch.frame), w = app.windows.firstMatch.frame
        guard f.height > 60 else { return drag(0.85, 0.5) }
        drag((f.minY + f.height * 0.8) / w.height, (f.minY + f.height * 0.4) / w.height, x: f.midX / w.width)
    }
    func testReaderMoreUp() { readerMore(false) }
    func testReaderMoreSide() { readerMore(true) }

    // MARK: Look Up

    private static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/fixture.json").path
    private func bubble(_ page: XCUIElement) -> XCUICoordinate {
        let f = page.frame, aspect = f.height > 0 ? f.width / f.height : 0.7
        return page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62 + (0.062 * 1.25 / 2 + 0.062 * 0.7) * aspect))
    }
    private func lookUp(_ args: [String], _ look: String) -> Bool {
        launch(["-readerDemo", "-readerDemoJapanese", "1", "-lookupDictionaryFixture", Self.fixture, "-lookupStrokesFixture",
                (Self.fixture as NSString).deletingLastPathComponent + "/strokes.json"] + args, look)
        guard el("reader.page.0").waitForExistence(slow: 20) else { note("no page"); return false }
        for _ in 0..<12 where !el("lookup.panel").exists { bubble(el("reader.page.0")).press(forDuration: 1.3); _ = el("lookup.panel").waitForExistence(slow: 3) }
        sleep(2); if !el("lookup.panel").exists { note("no Look Up panel") }
        return el("lookup.panel").exists
    }
    private func lookUps(_ sideways: Bool) {
        each(sideways) { look in
            if lookUp([], look) {
                snap("lookup-1panel"); drag(0.8, 0.5); snap("lookup-2panel-more")
                if tap("lookup.kanji.猫") { sleep(2); snap("lookup-3kanji"); tap("lookup.kanjiDetail.close") }
            }
            if lookUp([], look), tap("lookup.share.panel") { sleep(2); snap("lookup-4share-panel") }
            launch(["-uiTestingTab", "wordList", "-demoWords", "-lookupDictionaryFixture", Self.fixture, "-cameraLookUpSample"], look)
            if tap("collection.cameraLookUp", wait: 15) {
                sleep(2); snap("lookup-5camera-photo")
                for _ in 0..<5 where !el("lookup.panel").exists { bubble(el("cameraLookup.photo")).tap(); _ = el("lookup.panel").waitForExistence(slow: 5) }
                snap("lookup-6camera-panel")
            }
            guard look == "light" else { return }
            launch(["-uiTestingTab", "wordList", "-demoWords", "-lookupDictionaryFixture", Self.fixture], look)
            if tap("collection.cameraLookUp", wait: 15) { sleep(2); snap("lookup-7camera-start") }
            launch(["-uiTestingTab", "wordList", "-demoWords", "-lookupDictionaryFixture", Self.fixture], look)
            let w = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.'")).firstMatch
            if w.waitForExistence(slow: 12) { w.tap(); sleep(3); snap("lookup-8saved-word") }
            if lookUp([], look), tap("lookup.sentence") { sleep(1); snap("lookup-9sentence") }
        }
    }
    func testLookUpUp() { lookUps(false) }
    func testLookUpSide() { lookUps(true) }

    /// Largest text, upright, Light: one picture of each main page.
    func testLargest() {
        tag = "up-light"
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        let full = ["-demoFavorites", "-demoLists", "-demoHistory", "-demoUpdates", "-demoWords", "-demoGoals"]
        open("largest-1welcome", big + ["-welcome"], "light", wait: "welcome.title")
        open("largest-2search", big + at("search"), "light", wait: "browse.tile.genres")
        for s in ["lists", "updates", "history", "bookmarks", "wordList", "downloads", "stats"] { launch(big + at(s) + full + ["-downloadsDemoStates"], "light"); sleep(5); snap("largest-3\(s)") }
        if book(big, "light") { bars(); snap("largest-4book"); if tap("reader.chrome.options") { sleep(1); snap("largest-5book-options") } }
        if lookUp(big, "light") { snap("largest-6lookup") }
        launch(big + ["-uiTestingSeed", "profiles"], "light"); sleep(4); snap("largest-7whos-reading")
    }
}

/// Recorded: the journeys, read frame by frame (never merged).
final class DesignAuditMoreUseUITests: AuditCase {
    private func step(_ name: String) { Thread.sleep(forTimeInterval: 1); snap(name, tree: false) }

    /// First open, a sample library, the first page of a book.
    func testFirstOpen() {
        tag = "use"; launch(["-welcome"], "light"); _ = el("welcome.title").waitForExistence(slow: 15); step("1-welcome")
        if find("welcome.start") { sleep(4); step("2-home") }
        let p = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        if p.waitForExistence(slow: 15) { p.tap(); sleep(3); step("3-series"); tap("series.continue"); sleep(4); step("4-reading"); tap("reader.chrome.close"); sleep(2); step("5-closed") }
    }
    /// Search, open, one series' direction changed, back.
    func testSearchAndDirection() {
        tag = "use"; launch(["-demoServers", "-uiTestingTab", "search"], "light"); type("Lantern"); step("1-typed"); app.typeText("\n"); sleep(4); step("2-results")
        let p = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        if p.exists { p.tap(); sleep(3); step("3-series"); tap("series.continue"); sleep(4); step("4-reader") }
        if !el("reader.chrome.options").exists { point(0.5, 0.5).tap(); sleep(1) }
        if tap("reader.chrome.options") { sleep(1); step("5-options"); tap("reader.menu.direction"); sleep(1); step("6-direction"); let b = app.buttons["Left to Right"].firstMatch; if b.exists { b.tap(); sleep(1); step("7-chosen") } }
        point(0.05, 0.05).tap(); sleep(1); tap("reader.chrome.close"); sleep(2); step("8-closed"); back(); step("9-results-again")
    }
    /// A book: turn, highlight, contents, Word by Word, options, close.
    func testBookUse() {
        tag = "use"; launch(["-readerDemo", "-readerBook", "-readerDemoCover"], "light")
        if el("demo.openReader").waitForExistence(slow: 10) { el("demo.openReader").tap() }
        _ = el("book.page").waitForExistence(slow: 20); sleep(2); step("1-open")
        for _ in 0..<3 { point(0.92, 0.5).tap(); sleep(1) }; step("2-turned")
        point(0.8, 0.5).press(forDuration: 0.05, thenDragTo: point(0.4, 0.5), withVelocity: .slow, thenHoldForDuration: 0.3); sleep(1); step("3-half-drag")
        let s = point(0.3, 0.45); s.press(forDuration: 0.8, thenDragTo: s.withOffset(CGVector(dx: 80, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        if tap("book.selection.highlight") { sleep(1); step("4-highlight"); point(0.5, 0.15).tap(); sleep(1); step("5-marked") }
        if !el("book.bar.chapters").isHittable { point(0.5, 0.5).tap(); sleep(1) }
        if tap("book.bar.chapters") { sleep(1); step("6-contents"); tap("book.chapters.marks"); sleep(1); step("7-marks"); tap("book.bar.chapters"); sleep(1); step("8-contents-closed") }
        if tap("book.bar.wordByWord") { sleep(1); tap("wordByWord.play"); sleep(4); step("9-word-by-word"); tap("wordByWord.close"); sleep(1); step("10-back-in-book") }
        if tap("reader.chrome.options") { sleep(1); tap("book.menu.size.larger"); tap("book.menu.size.larger"); sleep(1); step("11-larger"); point(0.15, 0.2).tap(); sleep(1) }
        tap("reader.chrome.close"); sleep(2); step("12-closed")
    }
    /// Collection's sections one after the other, a list opened and closed, a delete undone.
    func testCollectionUse() {
        tag = "use"; launch(["-demoServers", "-demoFavorites", "-demoLists", "-demoHistory", "-demoUpdates", "-demoWords", "-uiTestingTab", "favorites"], "light")
        _ = el("favorites.sort.menu").waitForExistence(slow: 12); step("1-favorites")
        for s in ["updates", "lists", "bookmarks", "history", "stats"] { app.openCollectionSection(s); sleep(2); step("2-\(s)") }
        app.openCollectionSection("lists"); sleep(1)
        if tap("lists.list.Long Unread") { sleep(1); if tap("list.more"), tap("list.more.rules") { sleep(1); if tap("smartList.rule.unread") { sleep(1); tap("smartRule.delete"); sleep(1); step("3-deleted"); tap("undo.button"); sleep(1); step("4-undone") } } }
    }
    /// Look up a word, save it, find it in the Word List.
    func testLookUpUse() {
        tag = "use"
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/fixture.json").path
        launch(["-readerDemo", "-readerDemoJapanese", "1", "-wordListPersist", "-lookupDictionaryFixture", fixture], "light")
        let page = el("reader.page.0"); _ = page.waitForExistence(slow: 20)
        for _ in 0..<12 where !el("lookup.panel").exists {
            let f = page.frame, aspect = f.height > 0 ? f.width / f.height : 0.7
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62 + 0.0822 * aspect)).press(forDuration: 1.3); _ = el("lookup.panel").waitForExistence(slow: 3)
        }
        step("1-panel"); tap("lookup.card.saveWord"); sleep(1); step("2-saved")
        if el("lookup.close").exists { tap("lookup.close") } else { el("lookup.panel").swipeDown(velocity: .fast) }
        sleep(1); step("3-closed")
        launch(["-uiTestingTab", "wordList", "-wordListPersist", "-lookupDictionaryFixture", fixture], "light"); sleep(3); step("4-word-list")
    }
    /// Download a chapter, watch it, open it; then a server that can't be reached.
    func testDownloadUse() {
        tag = "use"; launch(["-demoServers", "-downloadsDemo", "-downloadsDemoPageDelay", "2", "-uiTestingOpenLink", "series:Demo Kavita:1"], "light")
        _ = el("series.title").waitForExistence(slow: 20)
        let d = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'chapterDownload.'")).firstMatch
        if d.scrolledIntoView(in: app) { d.tap(); sleep(3); step("1-downloading"); sleep(12); step("2-downloaded") }
        launch(["-uiTestingSeed", "servers"], "light"); sleep(14); step("3-unreachable"); tab("Library"); sleep(3); step("4-library")
    }
    /// A child's profile: Shared Device on, add one, switch to it.
    func testProfileUse() {
        tag = "use"; launch(["-demoServers", "-uiTestingTab", "settings"], "light"); sleep(2); step("1-settings")
        let s = el("settings.sharedDevice")
        for _ in 0..<12 where !(s.exists && s.isHittable) { drag(0.75, 0.4) }
        if s.exists { s.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap(); sleep(1); step("2-shared") }
        if find("settings.manageProfiles") { sleep(1); step("3-profiles"); if tap("profiles.add") { sleep(1); step("4-new-profile"); let n = el("profileEditor.name"); if n.exists { n.tap(); n.typeText("Kid") }; step("5-named"); down(); step("6-more"); tap("profileEditor.add"); sleep(1); step("7-added") } }
    }
}

/// Steps to read: every tap, swipe, letter typed and menu choice from the
/// opened app to the first page. Each route notes its count (never merged).
final class DesignAuditStepsUITests: AuditCase {
    private var steps: [String] = []
    private func begin(_ args: [String]) { tag = "steps"; steps = []; launch(["-demoServers", "-demoProgress"] + args); posterReady(); sleep(2) }
    private func did(_ what: String) { steps.append(what); sleep(2) }
    private func press(_ id: String, _ what: String) { if tap(id, wait: 10) { did(what) } else { steps.append("FAILED \(what)") } }
    private func firstPoster() -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch }
    private func end(_ route: String) {
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.page'")).firstMatch
        let ok = page.waitForExistence(slow: 15); snap("steps-\(route)", tree: false)
        let a = XCTAttachment(string: "\(route): \(steps.count) steps, reading \(ok): \(steps.joined(separator: " > "))")
        a.name = "steps-\(route)-count"; a.lifetime = .keepAlways; add(a)
    }
    /// Last read.
    func testResume() {
        begin(["-demoOnDeck"])
        // Each tab draws its own bar; the one on screen.
        let bar = app.descendants(matching: .any).matching(identifier: "onDeck.open").allElementsBoundByIndex.first { $0.isHittable }
        if let bar { bar.tap(); did("On Deck bar") }; end("resume-ondeck")
        begin(["-demoContinueReading"]); let p = firstPoster(); if p.exists { p.tap(); did("first cover") }; press("series.continue", "Continue"); end("resume-cover")
        begin(["-demoContinueReading", "-continueReadingStyle", "card"])
        let r = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'continueCard.resume.'")).firstMatch
        if r.waitForExistence(slow: 8) { r.tap(); did("Resume on the card") }; end("resume-card")
    }
    /// A new chapter of a favorite.
    func testNewChapter() {
        begin(["-demoFavorites", "-demoUpdates"]); tab("Collection"); did("Collection"); press("collection.sections", "sections menu")
        let u = app.buttons["Updates"].firstMatch; if u.waitForExistence(slow: 5) { u.tap(); did("Updates") }; press("updates.1", "its row"); end("new-updates")
        begin(["-demoFavorites", "-demoUpdates"]); press("home.updates", "new chapters chip"); press("updates.1", "its row"); end("new-chip")
        begin(["-demoFavorites", "-demoUpdates"]); let row = el("shelf.recentlyUpdated"); let h = app.windows.firstMatch.frame.maxY
        for _ in 0..<6 where !(row.exists && row.frame.maxY < h - 260) { drag(0.75, 0.35); did("scroll") }
        let y = row.frame.maxY, c = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex.first { $0.frame.minY > y - 10 && $0.isHittable }
        if let c { c.tap(); did("its cover") }; press("series.continue", "Continue"); end("new-home")
    }
    /// An older title, by name and through the library.
    func testOlderTitle() {
        begin([]); tab("Search"); did("Search tab"); snap("steps-search-open", tree: false)
        let f = app.searchFields.firstMatch, up = app.keyboards.firstMatch.waitForExistence(slow: 3)
        if !up { f.tap(); did("search field") }
        f.typeText("Lan"); did("L"); did("a"); did("n")
        let s = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'search.suggestion.title.'")).firstMatch
        if s.waitForExistence(slow: 12) { s.tap(); did("the title") }; press("series.continue", "Continue"); end("older-search")
        begin([]); tab("Library"); did("Library tab"); snap("steps-library-open", tree: false)
        let server = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Demo Kavita'")).firstMatch
        if !firstPoster().exists, server.waitForExistence(slow: 8) { server.tap(); did("the server") }
        drag(0.8, 0.2); did("scroll"); let c = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex.last { $0.isHittable }
        if let c { c.tap(); did("the cover") }; press("series.continue", "Continue"); end("older-library")
    }
}
