import XCTest

/// Design audit captures on Apple TV (never merged). See the iOS file.
final class DesignAuditShotsUITests: XCTestCase {
    private var app: XCUIApplication!
    private let remote = XCUIRemote.shared
    private var tag = "light"

    override func setUp() { continueAfterFailure = true }

    private func launch(_ args: [String], _ look: String) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingAppearance", look] + args
        app.launch()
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
    private func focusOn(_ id: String, _ first: XCUIRemote.Button = .down, _ max: Int = 20) -> Bool {
        let e = app.element(id)
        for d in [first, first == .down ? .up : first == .up ? .down : first == .left ? .right : .left] as [XCUIRemote.Button] {
            for _ in 0..<max { if e.exists, isFocused(e) { return true }; press(d) }
        }
        note("no focus on \(id): \(focusedDescription())"); return false
    }
    private let demo = ["-demoServers", "-demoFavorites", "-demoContinueReading", "-demoProgress", "-demoHistory", "-demoGoals"]
    private func looks(_ body: (String) -> Void) { for l in ["light", "dark"] { tag = l; body(l) } }

    func testHome() {
        looks { l in
            launch(demo, l); Thread.sleep(forTimeInterval: 7); snap("home-1top")
            press(.down); snap("home-2row1"); press(.right, 2); snap("home-3right")
            press(.down); snap("home-4row2"); press(.down); snap("home-5row3"); press(.down, 4); snap("home-6end")
            if l == "light" { press(.up); remote.press(.select, forDuration: 1.3); snap("home-7hold-menu") }
        }
    }
    func testLibrary() {
        looks { l in
            launch(demo + ["-uiTestingTab", "library"], l); Thread.sleep(forTimeInterval: 6); snap("library-1servers")
            press(.down); snap("library-2focus"); press(.select); Thread.sleep(forTimeInterval: 4); snap("library-3grid")
            press(.down, 2); snap("library-4focused-cover"); press(.down, 3); snap("library-5scrolled")
            press(.right, 8); snap("library-6letters")
            press(.menu); Thread.sleep(forTimeInterval: 1.5); snap("library-7after-back")
        }
    }
    func testLibraryPanels() {
        looks { l in
            launch(demo + ["-demoLongTitle", "-uiTestingTab", "library"], l); Thread.sleep(forTimeInterval: 6)
            press(.down); press(.select); Thread.sleep(forTimeInterval: 4)
            press(.up); press(.right, 7); snap("library-8icons")
            press(.left, 6); snap("library-9icons-left")
            for i in 0..<6 {
                if i > 0 { guard focusIcon(i) else { note("icon \(i) not reached"); continue } }
                press(.select); Thread.sleep(forTimeInterval: 1); snap("library-10icon\(i)")
                if i > 0 { press(.menu) }; Thread.sleep(forTimeInterval: 1)
            }
        }
    }
    /// Shuffle opens nothing, so focus stays on it; after a panel closes it is on the chips.
    private func focusIcon(_ i: Int) -> Bool {
        let ids = ["library.random", "library.options", "library.collections.readingList", "library.collections.collection", "library.collections.smartFilter", "library.chooseCategories"]
        let on = { ids.contains { self.app.element($0).exists && self.isFocused(self.app.element($0)) } }
        for _ in 0..<3 where !on() { press(.up); press(.right, 7); press(.left) }
        return focusOn(ids[i], .right, 6)
    }
    func testSettingsEnd() {
        looks { l in
            launch(demo + ["-uiTestingTab", "settings"], l); Thread.sleep(forTimeInterval: 6); press(.down, 20)
            for i in 7...11 { press(.down, 4); snap("settings-\(i)down") }
        }
    }
    func testSeriesLongTitle() {
        looks { l in
            launch(["-demoServers", "-demoProgress", "-demoLongTitle", "-demoManyTags", "-demoAuthors", "-uiTestingOpenLink", "series:Demo Suwayomi:7"], l)
            Thread.sleep(forTimeInterval: 8); snap("series-9long-title")
            guard l == "light" else { return }
            press(.right, 2); press(.select); Thread.sleep(forTimeInterval: 1); snap("series-10more")
            press(.menu); press(.up); press(.select); Thread.sleep(forTimeInterval: 1); snap("series-11description")
        }
    }
    func testSeries() {
        looks { l in
            launch(["-demoServers", "-demoProgress", "-demoManyTags", "-demoAuthors", "-demoReleases", "-demoReleaseBookmark",
                    "-uiTestingOpenLink", "series:Demo Suwayomi:1"], l)
            Thread.sleep(forTimeInterval: 8); snap("series-1top")
            press(.right); snap("series-2right"); press(.down); snap("series-3down"); press(.down, 2); snap("series-4chapters"); press(.down, 6); snap("series-5further")
            launch(["-demoServers", "-demoProgress", "-demoLongText", "-demoAuthors", "-uiTestingOpenLink", "series:Demo Suwayomi:7"], l)
            Thread.sleep(forTimeInterval: 8); snap("series-6long-names"); press(.down, 3); snap("series-7long-chapters")
            guard l == "light" else { return }
            launch(["-demoServers", "-demoProgress", "-demoChapterGrid", "-demoVolumes", "-uiTestingOpenLink", "series:Demo Kavita:1"], l)
            Thread.sleep(forTimeInterval: 8); press(.down, 3); snap("series-8covers")
        }
    }
    func testControls() {
        looks { l in
            launch(["-readerDemo", "-readerHints"], l); Thread.sleep(forTimeInterval: 5); snap("controls-1open")
            launch(["-readerDemo", "-readerHUDPinned"], l); Thread.sleep(forTimeInterval: 8); snap("controls-2hud")
            press(.down); Thread.sleep(forTimeInterval: 1); snap("controls-3page-strip"); press(.menu)
            guard l == "light" else { return }
            press(.playPause); Thread.sleep(forTimeInterval: 2); snap("controls-4page-timer"); press(.playPause)
            press(.select); Thread.sleep(forTimeInterval: 1); snap("controls-5zoomed"); press(.menu)
            press(.left, 6); snap("controls-6end-of-chapter")
            launch(["-readerDemo", "-readerMode", "webtoon", "-readerHUDPinned"], l); Thread.sleep(forTimeInterval: 8); snap("controls-7vertical")
        }
    }
    func testOptions() {
        looks { l in
            launch(["-readerDemo", "-readerMenuGroups"], l); Thread.sleep(forTimeInterval: 8)
            remote.holdPlayPause(); Thread.sleep(forTimeInterval: 2); snap("options-1open")
            press(.select); Thread.sleep(forTimeInterval: 1); snap("options-2choices"); press(.menu)
            for i in 3...8 { press(.down, 3); snap("options-\(i)down") }
            for name in ["display", "touch"] {
                let head = app.element("reader.menu.section.\(name)")
                guard head.exists, focusOn("reader.menu.section.\(name)", .up, 16) else { note("no \(name)"); continue }
                press(.select); press(.down, 2); snap("options-9\(name)-open"); _ = focusOn("reader.menu.section.\(name)", .up, 16); press(.select)
            }
        }
    }
    func testSettings() {
        looks { l in
            launch(demo + ["-uiTestingTab", "settings"], l); Thread.sleep(forTimeInterval: 6); snap("settings-1top")
            for i in 2...6 { press(.down, 4); snap("settings-\(i)down") }
            for (id, name) in [("settings.readerDefaults", "reader"), ("settings.customizeHome", "home"), ("settings.libraryDefaults", "library"), ("settings.content", "content")] {
                launch(demo + ["-uiTestingTab", "settings"], l); Thread.sleep(forTimeInterval: 5)
                guard focusOn(id, .down, 26) else { continue }
                press(.select); Thread.sleep(forTimeInterval: 1); snap("settings-page-\(name)")
                if name == "reader" { press(.down); press(.select); Thread.sleep(forTimeInterval: 1); snap("settings-page-reader-second"); press(.down, 6); snap("settings-page-reader-second-down") }
                else { press(.down, 5); snap("settings-page-\(name)-down") }
            }
        }
    }
    func testStates() {
        tag = "light"
        launch(["-demoServers", "-demoLatency", "9000"], "light"); Thread.sleep(forTimeInterval: 3); snap("state-home-slow")
        launch([], "light"); Thread.sleep(forTimeInterval: 5); snap("state-home-empty")
        launch(["-uiTestingSeed", "servers"], "light"); Thread.sleep(forTimeInterval: 14); snap("state-home-unreachable")
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch(demo + big, "light"); Thread.sleep(forTimeInterval: 8); press(.down); snap("state-largest-home")
        launch(demo + big + ["-uiTestingTab", "settings"], "light"); Thread.sleep(forTimeInterval: 6); snap("state-largest-settings")
        launch(["-readerDemo"] + big, "light"); Thread.sleep(forTimeInterval: 8); remote.holdPlayPause(); Thread.sleep(forTimeInterval: 1); snap("state-largest-options")
    }
}

/// Recorded: the same screens in use with the remote (never merged).
final class DesignAuditUseUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = true }
    private func launch(_ args: [String]) { app = XCUIApplication(); app.launchArguments = ["-uiTesting"] + args; app.launch() }
    private func press(_ b: XCUIRemote.Button, _ n: Int = 1) { for _ in 0..<n { remote.press(b); Thread.sleep(forTimeInterval: 0.5) } }
    private func step(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let f = XCTAttachment(string: focusedDescription()); f.name = "focus-\(name)"; f.lifetime = .keepAlways; add(f)
        let a = XCTAttachment(data: XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.8) ?? Data(), uniformTypeIdentifier: "public.jpeg")
        a.name = name; a.lifetime = .keepAlways; add(a)
    }
    func testHomeAndLibrary() {
        launch(["-demoServers", "-demoContinueReading", "-demoProgress"]); Thread.sleep(forTimeInterval: 8)
        press(.down, 4); step("1-down4"); press(.up, 2); step("2-up2"); press(.menu); step("3-back"); press(.menu); step("4-back-again")
        press(.right); Thread.sleep(forTimeInterval: 2); press(.down); press(.select); Thread.sleep(forTimeInterval: 4); step("5-library")
        remote.press(.down, forDuration: 3); step("6-held-down"); press(.up, 3); step("7-up3"); remote.press(.up, forDuration: 2); step("8-held-up")
        press(.menu); step("9-back"); press(.menu); step("10-back"); press(.menu); step("11-back"); press(.menu); step("12-back")
    }
    func testReadAndComeBack() {
        launch(["-demoServers", "-demoProgress", "-uiTestingOpenLink", "series:Demo Kavita:1"]); Thread.sleep(forTimeInterval: 8); step("1-series")
        for (i, b) in ([.up, .down, .left, .right, .down, .down, .up, .up] as [XCUIRemote.Button]).enumerated() { press(b); step("2-\(i)") }
        if focus(app.element("series.continue"), .up, maxPresses: 8) { press(.select) }
        Thread.sleep(forTimeInterval: 4); step("3-reader"); press(.left, 3); step("4-turned"); press(.right); step("5-back-one")
        remote.press(.left, forDuration: 2); step("6-held"); press(.down); step("7-strip"); press(.menu)
        remote.holdPlayPause(); step("8-options"); press(.down, 2); press(.select); step("9-choice"); press(.menu); step("10-rows"); press(.menu); step("11-page")
        press(.menu); Thread.sleep(forTimeInterval: 2); step("12-closed"); press(.menu); Thread.sleep(forTimeInterval: 2); step("13-out")
    }
}
