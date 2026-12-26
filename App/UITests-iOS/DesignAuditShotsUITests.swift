import XCTest

/// Design audit captures (never merged): six screens in every look a person
/// meets them in, each picture with the page's element frames beside it.
/// Nothing here checks anything; a step that can't be done is noted.
final class DesignAuditShotsUITests: XCTestCase {
    private var app: XCUIApplication!
    private var tag = ""

    override func setUp() { continueAfterFailure = true }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    // MARK: Helpers

    private func launch(_ args: [String], _ look: String = "light") {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingAppearance", look] + args
        app.launch()
    }
    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func note(_ text: String) {
        let a = XCTAttachment(string: text); a.name = "note-\(tag)-\(text.prefix(40))"; a.lifetime = .keepAlways; add(a)
    }
    private func snap(_ name: String, tree: Bool = true) {
        Thread.sleep(forTimeInterval: 1.2)
        let a = XCTAttachment(data: XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.85) ?? Data(),
                              uniformTypeIdentifier: "public.jpeg")
        a.name = "\(name)-\(tag)"; a.lifetime = .keepAlways; add(a)
        guard tree, tag.hasSuffix("light") else { return }
        let t = XCTAttachment(string: app.debugDescription)
        t.name = "\(name)-\(tag)-frames"; t.lifetime = .keepAlways; add(t)
    }
    @discardableResult
    private func tap(_ id: String, wait: TimeInterval = 6) -> Bool {
        let e = el(id)
        guard e.waitForExistence(slow: wait), e.isHittable else { note("no \(id)"); return false }
        e.tap(); return true
    }
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
    private func drag(_ y1: CGFloat, _ y2: CGFloat, x: CGFloat = 0.5) {
        point(x, y1).press(forDuration: 0.05, thenDragTo: point(x, y2), withVelocity: .default, thenHoldForDuration: 0.2)
    }
    private func tab(_ title: String) {
        let inBar = app.auditTab(title)
        let b = inBar.exists ? inBar : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if b.waitForExistence(slow: 5) { b.tap() } else { note("no tab \(title)") }
    }
    private func each(_ sideways: Bool, _ body: (String) -> Void) {
        XCUIDevice.shared.orientation = sideways ? .landscapeLeft : .portrait
        for look in ["light", "dark"] { tag = "\(sideways ? "side" : "up")-\(look)"; body(look) }
    }
    private let demo = ["-demoServers", "-demoFavorites", "-demoContinueReading", "-demoProgress", "-demoHistory", "-demoGoals"]
    private func posterReady() {
        let p = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        if !p.waitForExistence(slow: 20) { note("no posters") }
    }

    // MARK: Home

    private func home(_ sideways: Bool) {
        each(sideways) { look in
            launch(demo + ["-demoOnDeck"], look); posterReady(); sleep(2)
            snap("home-1top")
            drag(0.75, 0.3); snap("home-2middle")
            for _ in 0..<5 { drag(0.75, 0.25) }
            snap("home-3end")
            guard look == "light" else { return }
            launch(demo + ["-continueReadingStyle", "card"], look); posterReady()
            snap("home-4card")
            let p = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).element(boundBy: 1)
            if p.exists { p.press(forDuration: 1.2); snap("home-5hold-menu"); point(0.02, 0.5).tap() }
            launch(["-demoServers"], look); posterReady()
            for _ in 0..<3 where !el("shelf.seeAll.newlyAdded").isHittable { drag(0.75, 0.4) }
            if tap("shelf.seeAll.newlyAdded") { sleep(2); snap("home-6see-all") }
        }
    }
    func testHomeUp() { home(false) }
    func testHomeSide() { home(true) }

    // MARK: Library

    private func library(_ sideways: Bool) {
        each(sideways) { look in
            launch(demo + ["-uiTestingTab", "library"], look)
            _ = el("library.server.Demo Kavita").waitForExistence(slow: 15); sleep(2)
            snap("library-1servers")
            guard tap("library.server.Demo Kavita") else { return }
            _ = el("category.all").waitForExistence(slow: 10); sleep(2)
            snap("library-2grid")
            drag(0.8, 0.3); snap("library-3scrolled")
            drag(0.3, 0.85); drag(0.3, 0.85)
            if tap("library.sort.menu") { snap("library-4sort"); app.auditClose(el("library.sort.random")) }
            if tap("library.options") {
                snap("library-5filter")
                let tabs = app.segmentedControls["libraryOptions.tabs"]
                if tabs.exists { tabs.buttons["Display"].tap(); snap("library-6display") }
                point(0.03, 0.15).tap()
            }
            guard look == "light" else { return }
            sleep(1)
            if tap("library.more") { snap("library-7more-menu"); point(0.03, 0.6).tap() }
            launch(demo + ["-demoLongTitle", "-demoMixedScripts", "-uiTestingTab", "library"], look)
            if tap("library.server.Demo Suwayomi", wait: 15) { sleep(3); snap("library-8other-server") }
        }
    }
    func testLibraryUp() { library(false) }
    func testLibrarySide() { library(true) }

    // MARK: Series page

    private func series(_ sideways: Bool) {
        each(sideways) { look in
            launch(["-demoServers", "-demoProgress", "-demoReleaseBookmark", "-demoReleases", "-demoManyTags", "-demoAuthors",
                    "-uiTestingOpenLink", "series:Demo Suwayomi:1"], look)
            _ = el("series.title").waitForExistence(slow: 20); sleep(2)
            snap("series-1top")
            drag(0.75, 0.3); snap("series-2chapters")
            for _ in 0..<3 { drag(0.8, 0.25) }
            snap("series-3end")
            launch(["-demoServers", "-demoProgress", "-demoManyTags", "-demoAuthors", "-demoLongTitle",
                    "-uiTestingOpenLink", "series:Demo Suwayomi:7"], look)
            _ = el("series.title").waitForExistence(slow: 20); sleep(2)
            snap("series-4long-names")
            guard look == "light" else { return }
            if tap("series.synopsis") { snap("series-5description-open") }
            if tap("series.tags.more") { snap("series-6tags-open") }
            if tap("series.more") { snap("series-7more-menu"); point(0.03, 0.6).tap(); sleep(1) }
            if tap("series.download") { snap("series-8download-menu"); point(0.03, 0.6).tap(); sleep(1) }
            if tap("series.title") { snap("series-9title-menu"); point(0.03, 0.6).tap(); sleep(1) }
            launch(["-demoServers", "-demoProgress", "-demoChapterGrid", "-demoVolumes",
                    "-uiTestingOpenLink", "series:Demo Kavita:1"], look)
            _ = el("series.title").waitForExistence(slow: 20); sleep(2)
            drag(0.75, 0.3); snap("series-10covers")
            launch(["-demoServers", "-demoProgress", "-uiTestingOpenLink", "series:Demo Kavita:1"], look)
            _ = el("series.title").waitForExistence(slow: 20)
            let c = app.buttons["chapter.1-3"]
            if c.auditScroll(in: app) { c.press(forDuration: 1.2); snap("series-11chapter-menu") }
        }
    }
    func testSeriesUp() { series(false) }
    func testSeriesSide() { series(true) }

    // MARK: Reader controls

    private func showBars() {
        if !el("reader.chrome.close").waitForExistence(slow: 4) { point(0.5, 0.5).tap() }
        _ = el("reader.chrome.close").waitForExistence(slow: 4)
    }
    private func controls(_ sideways: Bool) {
        each(sideways) { look in
            launch(["-readerDemo", "-tapZoneOverlay"], look)
            _ = el("reader.paged").waitForExistence(slow: 20); snap("controls-1first-open")
            launch(["-readerDemo"], look)
            _ = el("reader.paged").waitForExistence(slow: 20); showBars(); snap("controls-2bars")
            if tap("reader.chrome.pages") { snap("controls-3pages"); point(0.5, 0.2).tap(); sleep(1) }
            guard look == "light" else { return }
            showBars()
            if tap("reader.chrome.titleButton") { snap("controls-4title"); point(0.05, 0.6).tap(); sleep(1) }
            showBars()
            if tap("reader.chrome.play") { sleep(2); snap("controls-5page-timer") }
            launch(["-readerDemo", "-readerLayout", "double"], look)
            _ = el("reader.paged").waitForExistence(slow: 20); showBars(); snap("controls-6two-pages")
            launch(["-readerDemo", "-readerMode", "webtoon"], look)
            sleep(6); showBars(); snap("controls-7vertical")
            launch(["-readerDemo", "-readerLayout", "single"], look)
            _ = el("reader.paged").waitForExistence(slow: 20); sleep(1)
            app.windows.firstMatch.pinch(withScale: 2.2, velocity: 2); snap("controls-8zoomed")
        }
    }
    func testControlsUp() { controls(false) }
    func testControlsSide() { controls(true) }

    // MARK: Reader options

    private func openOptions(_ args: [String], _ look: String) -> Bool {
        launch(["-readerDemo", "-readerMenuGroups"] + args, look)
        sleep(6); showBars()
        guard tap("reader.chrome.options") else { return false }
        _ = el("reader.options.panel").waitForExistence(slow: 6); sleep(1)
        return true
    }
    /// Drags inside the part of the panel that shows, by fractions of it.
    private func pull(_ y1: CGFloat, _ y2: CGFloat) {
        let panel = el("reader.options.panel"), w = app.windows.firstMatch.frame
        guard panel.exists else { return note("panel closed") }
        let f = panel.frame.intersection(w)
        guard f.height > 60, w.width > 1 else { return note("panel frame \(f)") }
        let x = f.midX / w.width
        drag((f.minY + f.height * y1) / w.height, (f.minY + f.height * y2) / w.height, x: x)
    }
    private func reach(_ id: String) -> Bool {
        let e = el(id)
        for _ in 0..<12 where !(e.exists && e.isHittable && e.frame.maxY < app.windows.firstMatch.frame.maxY - 40) { pull(0.8, 0.45) }
        if e.exists, e.isHittable { return true }
        note("can't reach \(id)"); return false
    }
    private func grabUp() {
        let grab = app.buttons["Sheet Grabber"].firstMatch
        guard grab.exists else { return note("no grabber") }
        let from = grab.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: point(0.5, 0.05))
    }
    private func options(_ sideways: Bool) {
        each(sideways) { look in
            guard openOptions([], look) else { return }
            snap("options-1open")
            grabUp(); snap("options-2grabber-pulled-up")
            if look == "dark" { return } // the pages inside look the same in Dark on every size; done on iPhone and iPad 13
            for (id, name) in [("reader.menu.section.display", "display"), ("reader.menu.section.touch", "touch"),
                               ("reader.menu.annotations", "annotations"), ("reader.menu.picture", "picture")] {
                guard openOptions([], look), reach(id) else { continue }
                el(id).tap(); sleep(1); pull(0.8, 0.45); snap("options-3\(name)")
                guard look == "light" else { continue }
                pull(0.8, 0.3); snap("options-3\(name)-more")
            }
            if openOptions([], look) {
                for _ in 0..<8 { pull(0.85, 0.25) }
                snap("options-4end")
            }
            if openOptions([], look), reach("reader.menu.section.touch") {
                el("reader.menu.section.touch").tap(); sleep(1)
                if reach("reader.menu.tapZones") {
                    el("reader.menu.tapZones").tap(); snap("options-5tap-zones"); pull(0.85, 0.6); snap("options-6tap-zones-more")
                }
            }
            guard look == "light" else { return }
            if openOptions([], look) {
                for tab in ["Chapters", "Bookmarks"] {
                    let b = app.buttons[tab].firstMatch
                    if b.exists { b.tap(); snap("options-7\(tab.lowercased())") } else { note("no \(tab)") }
                }
            }
            if openOptions(["-readerMode", "webtoon"], look) { snap("options-8vertical") }
        }
    }
    func testOptionsUp() { options(false) }
    func testOptionsSide() { options(true) }

    // MARK: Settings

    private func settings(_ sideways: Bool) {
        each(sideways) { look in
            launch(demo + ["-uiTestingTab", "settings"], look); sleep(3)
            snap("settings-1top")
            drag(0.8, 0.25); snap("settings-2middle")
            for _ in 0..<4 { drag(0.8, 0.2) }
            snap("settings-3end")
            if sideways, look == "dark" { return }
            for (id, name) in [("settings.readerDefaults", "reader"), ("settings.customizeHome", "home"),
                               ("settings.libraryDefaults", "library"), ("settings.content", "content"),
                               ("settings.servers", "servers"), ("settings.historyPrivacy", "history"),
                               ("settings.lists", "lists"), ("settings.icloud", "sync")] {
                launch(demo + ["-uiTestingTab", "settings"], look); sleep(2)
                let row = el(id)
                for _ in 0..<7 where !(row.exists && row.isHittable) { drag(0.75, 0.35) }
                guard row.exists, row.isHittable else { note("no \(id)"); continue }
                row.tap(); snap("settings-page-\(name)")
                guard look == "light" else { continue }
                for _ in 0..<3 { drag(0.8, 0.25) }
                snap("settings-page-\(name)-end")
                if name == "reader" {
                    for _ in 0..<4 { drag(0.25, 0.85) }
                    if tap("readerDefaults.manga") {
                        snap("settings-page-manga"); for _ in 0..<4 { drag(0.8, 0.25) }; snap("settings-page-manga-end")
                    }
                }
            }
        }
    }
    func testSettingsUp() { settings(false) }
    func testSettingsSide() { settings(true) }

    // MARK: Awkward states (upright, Light)

    func testStates() {
        tag = "up-light"
        launch(["-demoServers", "-demoLatency", "9000"]); sleep(2); snap("state-home-slow", tree: false)
        sleep(4); snap("state-home-slow-later", tree: false)
        launch([]); sleep(4); snap("state-home-empty")
        tab("Library"); snap("state-library-empty")
        launch(["-welcome"]); sleep(4); snap("state-welcome")
        launch(["-demoServers", "-demoSignedOut"]); sleep(5); snap("state-home-signed-out")
        launch(["-uiTestingSeed", "servers"]); sleep(12); snap("state-home-unreachable")
        tab("Library"); sleep(3); snap("state-library-unreachable")
        launch(["-readerDemo", "-readerPageFaults", "1.0=fail20,1.1=fail20"]); sleep(10); snap("state-reader-page-failed")
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch(demo + big); posterReady(); snap("state-largest-home")
        launch(demo + big + ["-uiTestingTab", "library"]); sleep(3)
        if tap("library.server.Demo Kavita", wait: 15) { sleep(3); snap("state-largest-library") }
        launch(big + ["-demoServers", "-demoProgress", "-uiTestingOpenLink", "series:Demo Kavita:7"])
        _ = el("series.title").waitForExistence(slow: 20); sleep(1); snap("state-largest-series")
        if openOptions(big, "light") { snap("state-largest-options") }
        launch(demo + big + ["-uiTestingTab", "settings"]); sleep(3); snap("state-largest-settings")
    }
}

/// Recorded: the same six screens in use (never merged). The recording is
/// read frame by frame.
final class DesignAuditUseUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = true }

    private func launch(_ args: [String]) {
        app = XCUIApplication(); app.launchArguments = ["-uiTesting"] + args; app.launch()
    }
    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func p(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
    private func log(_ text: String) {
        let a = XCTAttachment(string: "\(Date().timeIntervalSince1970) \(text)")
        a.name = "log-\(text.prefix(60))"; a.lifetime = .keepAlways; add(a)
    }
    private func snap(_ name: String) {
        let a = XCTAttachment(data: XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.85) ?? Data(),
                              uniformTypeIdentifier: "public.jpeg")
        a.name = name; a.lifetime = .keepAlways; add(a)
    }
    @discardableResult private func tap(_ id: String) -> Bool {
        let e = el(id)
        guard e.waitForExistence(slow: 8), e.isHittable else { log("no \(id)"); return false }
        log("tap \(id)"); e.tap(); return true
    }

    /// Home, a series, its reader, closing into On Deck, opening from it.
    func testReadAndComeBack() {
        launch(["-demoServers", "-demoProgress", "-demoContinueReading"])
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        guard poster.waitForExistence(slow: 20) else { return log("no posters") }
        sleep(2); snap("1-before")
        app.swipeUp(); sleep(1); app.swipeDown(); sleep(1)
        poster.tap(); sleep(3); snap("2-series")
        tap("series.continue"); sleep(4); snap("3-reader")
        for _ in 0..<3 { p(0.1, 0.5).tap(); sleep(1) }
        for _ in 0..<2 { p(0.2, 0.5).press(forDuration: 0.02, thenDragTo: p(0.85, 0.5)); sleep(1) }
        p(0.2, 0.5).press(forDuration: 0.05, thenDragTo: p(0.6, 0.5), withVelocity: .slow, thenHoldForDuration: 0.3); sleep(2)
        snap("4-after-turns")
        p(0.5, 0.3).press(forDuration: 0.05, thenDragTo: p(0.5, 0.85), withVelocity: 600, thenHoldForDuration: 0); sleep(3)
        snap("5-closed")
        if !el("series.title").exists, el("reader.chrome.close").exists { tap("reader.chrome.close"); sleep(2) }
        let back = app.backButton(); if back.exists { back.tap() }
        sleep(3); snap("6-home-after")
        tap("onDeck.open"); sleep(4); snap("7-reopened")
        if !el("reader.chrome.close").exists { p(0.5, 0.5).tap() }
        tap("reader.chrome.close"); sleep(3)
        let bar = el("onDeck")
        if bar.exists { log("swipe On Deck away"); bar.swipeLeft(); sleep(2); snap("8-swiped-away") }
    }

    /// Everything in the reader's bars, then the options.
    func testReaderBarsAndOptions() {
        launch(["-readerDemo", "-readerMenuGroups"]); sleep(6)
        snap("1-open")
        p(0.5, 0.5).tap(); sleep(1); snap("2-toggle"); p(0.5, 0.5).tap(); sleep(1)
        if !el("reader.chrome.options").exists { p(0.5, 0.5).tap(); sleep(1) }
        let slider = el("reader.chrome.slider")
        if slider.exists { slider.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))); sleep(1); snap("3-slid") }
        tap("reader.chrome.bookmark"); sleep(1); snap("4-bookmarked")
        tap("reader.chrome.pages"); sleep(2); snap("5-pages"); p(0.5, 0.15).tap(); sleep(1)
        app.windows.firstMatch.pinch(withScale: 2.5, velocity: 3); sleep(1); snap("6-pinched")
        p(0.5, 0.5).press(forDuration: 0.05, thenDragTo: p(0.3, 0.3)); sleep(1)
        app.windows.firstMatch.pinch(withScale: 0.3, velocity: -3); sleep(1); snap("7-back")
        if !el("reader.chrome.options").exists { p(0.5, 0.5).tap(); sleep(1) }
        tap("reader.chrome.options"); sleep(2); snap("8-options")
        tap("reader.menu.layout"); sleep(2); snap("9-layout-menu"); p(0.05, 0.1).tap(); sleep(1)
        tap("reader.menu.section.display"); sleep(1); snap("10-display-open")
        p(0.05, 0.05).tap(); sleep(2); snap("11-closed")
    }

    /// Library: categories, the letters, sort, tabs pressed twice.
    func testLibraryUse() {
        launch(["-demoServers", "-demoProgress", "-demoSeriesCount", "400", "-uiTestingTab", "library"])
        tap("library.server.Demo Kavita"); sleep(4); snap("1-grid")
        app.swipeUp(velocity: .fast); app.swipeUp(velocity: .fast); sleep(1); snap("2-flung")
        let jump = el("library.jump")
        if jump.exists {
            let top = jump.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
            top.press(forDuration: 0.1, thenDragTo: jump.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)), withVelocity: .slow, thenHoldForDuration: 0.5)
            sleep(1); snap("3-letters")
        } else { log("no letters") }
        tap("library.sort.menu"); sleep(1); tap("library.sort.authorAscending"); sleep(2); snap("4-sorted")
        p(0.03, 0.7).tap(); sleep(1)
        let lib = app.auditTab("Library"); if lib.exists { log("Library pressed again"); lib.tap(); sleep(2); snap("5-tab-again"); lib.tap(); sleep(2); snap("6-tab-twice") }
    }

    /// The series page: description, tags, order, layout, a swipe on a row.
    func testSeriesUse() {
        launch(["-demoServers", "-demoProgress", "-demoManyTags", "-uiTestingOpenLink", "series:Demo Kavita:1"])
        guard el("series.title").waitForExistence(slow: 20) else { return log("no series page") }
        sleep(2)
        tap("series.synopsis"); sleep(1); snap("1-description"); tap("series.synopsis"); sleep(1)
        tap("series.tags.more"); sleep(1); snap("2-tags"); tap("series.tags.less"); sleep(1)
        tap("series.favorite"); sleep(1); snap("3-favorite")
        app.swipeUp(); sleep(1)
        tap("series.sort"); sleep(1); snap("4-order"); tap("series.chapterLayout"); sleep(2); snap("5-layout"); tap("series.chapterLayout"); sleep(1)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.1-'")).element(boundBy: 1)
        if row.exists { row.swipeRight(velocity: .fast); sleep(2); snap("6-swiped-row") }
        app.swipeDown(); app.swipeDown(); sleep(1)
        tap("series.cover"); sleep(2); snap("7-cover")
    }

    /// Settings: in and out of pages, a switch, quit and come back.
    func testSettingsUse() {
        launch(["-demoServers", "-uiTestingTab", "settings"]); sleep(3); snap("1-top")
        for id in ["settings.readerDefaults", "settings.customizeHome", "settings.libraryDefaults"] {
            tap(id); sleep(2); app.swipeUp(); sleep(1); app.swipeDown(); sleep(1); app.backButton().tap(); sleep(1)
        }
        let look = el("settings.appearance")
        for _ in 0..<5 where !(look.exists && look.isHittable) { app.swipeUp() }
        if tap("settings.appearance") { sleep(1); snap("2-appearance"); let d = app.buttons["Dark"].firstMatch; if d.waitForExistence(slow: 3) { d.tap(); sleep(2); snap("3-dark") } }
        for _ in 0..<4 { app.swipeUp() }
        snap("4-end")
    }
}

private extension XCUIElement {
    func auditScroll(in app: XCUIApplication) -> Bool {
        let w = app.windows.firstMatch
        for _ in 0..<6 where !(exists && isHittable && frame.maxY < w.frame.maxY * 0.8) {
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        return exists && isHittable
    }
}
private extension XCUIApplication {
    func auditClose(_ content: XCUIElement) {
        windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.7)).tap()
        _ = content.waitForNonExistence(timeout: 5)
    }
    func auditTab(_ title: String) -> XCUIElement {
        let tab = tabBars.buttons[title]
        let folded = tabBars.buttons.matching(NSPredicate(format: "label != 'Search'")).firstMatch
        if !tab.exists, folded.exists { folded.tap(); _ = tab.waitForExistence(timeout: 5) }
        return tab
    }
}
