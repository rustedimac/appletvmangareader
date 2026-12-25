import XCTest

/// Every main screen at the default and the largest text size, for the
/// accessibility audit: a picture, the elements VoiceOver finds, and what
/// Xcode's own accessibility audit says. It checks nothing itself; run it
/// with "Screenshots on request" (docs/CI.md).
final class AccessibilitySweepUITests: XCTestCase {
    private var app: XCUIApplication!
    private var issues: [String] = []
    private static let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    private static let fixture: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/fixture.json").path

    private struct Step {
        var name: String
        var scrolls = 0
        var act: () -> Void = {}
    }

    override func setUp() { continueAfterFailure = true }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func tap(_ id: String, scroll: Bool = false) {
        let target = el(id)
        _ = target.waitForExistence(slow: 6)
        if scroll { for _ in 0..<14 where !(target.exists && target.isHittable) { app.swipeUp(velocity: .slow) } }
        guard target.exists else { note("MISSING \(id)"); return }
        if target.isHittable { target.tap() } else { note("NOT HITTABLE \(id) \(target.frame)"); target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    private func middle(_ x: Double = 0.5, _ y: Double = 0.45) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    }

    private func note(_ text: String) { issues.append(text) }

    private func text(_ name: String, _ body: String) {
        let attachment = XCTAttachment(string: body)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(image: XCUIScreen.main.screenshot().image, quality: .medium)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func sweep(_ screen: String, _ args: [String], large: Bool = true, _ steps: [Step]) {
        for big in large ? [false, true] : [false] {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting"] + args + (big ? Self.largest : [])
            app.launch()
            sleep(4)
            for step in steps {
                let name = "\(screen)-\(step.name)-\(big ? "ax5" : "std")"
                note("## \(name)")
                step.act()
                sleep(2)
                shot(name)
                if !big { text(name + "-tree", app.debugDescription) }
                let kinds: XCUIAccessibilityAuditType = big ? [.textClipped, .hitRegion, .contrast] : .all
                do {
                    try app.performAccessibilityAudit(for: kinds) { issue in
                        let e = issue.element
                        self.note("\(issue.compactDescription) | \(e?.identifier ?? "-") | \(e?.label.prefix(80) ?? "-") | \(e.map { "\($0.frame)" } ?? "-")")
                        return true
                    }
                } catch { note("audit failed: \(error)") }
                if step.scrolls > 0 {
                    for n in 1...step.scrolls {
                        app.swipeUp(velocity: .slow)
                        sleep(1)
                        shot("\(name)-down\(n)")
                    }
                    for _ in 0..<(step.scrolls + 1) { app.swipeDown() }
                }
            }
            app.terminate()
        }
        text("\(screen)-issues", issues.joined(separator: "\n"))
        issues = []
    }

    func testHome() {
        sweep("home", ["-demoServers", "-demoFavorites", "-demoProgress", "-demoUpdates", "-demoGoals"], [Step(name: "top", scrolls: 3)])
    }

    func testHomeCards() {
        sweep("homecards", ["-demoServers", "-demoFavorites", "-demoProgress", "-continueReadingStyle", "card"], [Step(name: "top")])
    }

    func testLibrary() {
        sweep("library", ["-demoServers", "-uiTestingTab", "library"], [
            Step(name: "servers"),
            Step(name: "grid", scrolls: 1) { self.tap("library.server.Demo Kavita") },
            Step(name: "options", scrolls: 1) { self.tap("library.options") },
        ])
    }

    func testSeries() {
        sweep("series", ["-demoServers", "-demoFavorites", "-demoBookmarkNote", "-demoLongText", "-uiTestingOpenLink", "series:Demo Kavita:7"], [
            Step(name: "page", scrolls: 3),
            Step(name: "more") { self.tap("series.more") },
        ])
    }

    func testCollection() {
        for section in ["favorites", "updates", "lists", "bookmarks", "history", "downloads"] {
            sweep("collection-\(section)", ["-demoServers", "-demoFavorites", "-demoLists", "-demoUpdates", "-demoHistory", "-demoBookmarkNote",
                                            "-downloadsDemo", "-downloadsDemoStates", "-uiTestingTab", section],
                  [Step(name: "top", scrolls: 1)])
        }
    }

    func testStats() {
        sweep("stats", ["-demoServers", "-demoHistory", "-demoGoals", "-uiTestingTab", "stats"], [Step(name: "top", scrolls: 5)])
    }

    func testWordList() {
        sweep("words", ["-wordListPersist", "-demoWords", "-uiTestingTab", "wordList", "-lookupDictionaryFixture", Self.fixture], [
            Step(name: "list", scrolls: 1),
            Step(name: "camera") { self.tap("collection.cameraLookUp") },
        ])
    }

    func testSearch() {
        sweep("search", ["-demoServers", "-uiTestingTab", "search"], [
            Step(name: "browse", scrolls: 2),
            Step(name: "results", scrolls: 1) {
                let field = self.app.searchFields.firstMatch
                guard field.waitForExistence(slow: 5) else { return self.note("MISSING search field") }
                field.tap()
                field.typeText("lantern\n")
                sleep(3)
            },
        ])
    }

    func testSettingsRoot() {
        sweep("settings", ["-demoServers", "-uiTestingTab", "settings"], [Step(name: "root", scrolls: 4)])
    }

    private func settingsPages(_ pages: [String]) {
        for id in pages {
            sweep(id.replacingOccurrences(of: ".", with: "-"), ["-demoServers", "-trackers", "-uiTestingTab", "settings"],
                  [Step(name: "page", scrolls: 2) { self.tap(id, scroll: true) }])
        }
    }

    func testSettingsPagesA() {
        settingsPages(["settings.profileCard", "settings.readerDefaults", "settings.customizeHome", "settings.libraryDefaults", "settings.content"])
    }

    func testSettingsPagesB() {
        settingsPages(["settings.servers", "settings.downloads", "settings.notifications", "settings.lists", "settings.icloud",
                       "settings.trackers", "settings.historyPrivacy", "settings.guides"])
    }

    func testReaderDefaultsManga() {
        sweep("readerdefaults", ["-demoServers", "-uiTestingTab", "settings"], [
            Step(name: "manga", scrolls: 3) { self.tap("settings.readerDefaults", scroll: true); self.tap("readerDefaults.manga") },
        ])
    }

    func testServerEditor() {
        sweep("servereditor", ["-demoServers", "-uiTestingTab", "settings"], [
            Step(name: "add", scrolls: 2) { self.tap("settings.servers", scroll: true); self.tap("settings.addServer", scroll: true) },
        ])
    }

    func testPagedReader() {
        sweep("paged", ["-readerDemo"], [
            Step(name: "page"),
            Step(name: "bars") { if !self.el("reader.chrome.options").exists { self.middle() } },
            Step(name: "pages") { self.tap("reader.chrome.pages") },
            Step(name: "options", scrolls: 3) { self.tap("reader.chrome.pages"); self.tap("reader.chrome.options") },
        ])
        sweep("chaptercard", ["-readerDemo", "-completionSeed", "7", "-readerLayout", "single", "-readerDirection", "leftToRight",
                              "-readerStartChapter", "1", "-readerStartPage", "99"], [Step(name: "end") { self.middle(0.9); sleep(1); self.middle(0.9) }])
    }

    func testVerticalReader() {
        sweep("vertical", ["-readerDemo", "-readerMode", "webtoon"], [
            Step(name: "page"),
            Step(name: "bars") { if !self.el("reader.chrome.options").exists { self.middle() } },
        ])
    }

    func testBook() {
        sweep("book", ["-readerDemo", "-readerBook", "-readerBookNotes"], [
            Step(name: "page"),
            Step(name: "chapters") { self.tap("book.bar.chapters") },
            Step(name: "options", scrolls: 3) { self.tap("book.bar.chapters"); self.tap("reader.chrome.options") },
        ])
        sweep("wordbyword", ["-readerDemo", "-readerBook"], [Step(name: "open") { self.tap("book.bar.wordByWord") }])
    }

    func testLookUp() {
        sweep("lookup", ["-wordListPersist", "-lookupDictionaryFixture", Self.fixture, "-readerDemo", "-readerDemoJapanese", "1"], [
            Step(name: "panel") {
                let page = self.el("reader.page.0")
                _ = page.waitForExistence(slow: 15)
                let aspect = page.frame.height > 0 ? page.frame.width / page.frame.height : 0.7
                let spot = page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62 + (0.062 * 1.25 / 2 + 0.062 * 0.7) * aspect))
                let end = Date().addingTimeInterval(40 * ciSlow)
                while Date() < end, !self.el("lookup.panel").exists {
                    spot.press(forDuration: 1.3)
                    _ = self.el("lookup.panel").waitForExistence(slow: 3)
                }
                self.el("lookup.panel").swipeUp()
            },
            Step(name: "panel-down") { self.el("lookup.panel").swipeUp() },
            Step(name: "share") { self.tap("lookup.share.panel") },
        ])
    }

    func testWelcomeAndProfiles() {
        sweep("welcome", ["-welcome"], [Step(name: "top", scrolls: 2)])
        sweep("profiles", ["-sharedDevice", "-uiTestingSeed", "profiles"], [Step(name: "picker", scrolls: 1)])
        sweep("pin", ["-sharedDevice", "-uiTestingSeed", "pins"], [Step(name: "pad") { self.tap("profilePicker.Me") }])
    }

    /// The device's Bold Text, Increase Contrast, Reduce Transparency and
    /// Reduce Motion are on (tools/ci_run_piece.sh, this branch only).
    func testHelpfulSettings() {
        sweep("help-home", ["-demoServers", "-demoFavorites", "-demoProgress"], large: false, [Step(name: "top")])
        sweep("help-series", ["-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7"], large: false, [Step(name: "page")])
        sweep("help-settings", ["-demoServers", "-uiTestingTab", "settings"], large: false, [Step(name: "root")])
        sweep("help-stats", ["-demoServers", "-demoHistory", "-demoGoals", "-uiTestingTab", "stats"], large: false, [Step(name: "top", scrolls: 1)])
        sweep("help-paged", ["-readerDemo"], large: false, [
            Step(name: "bars") { if !self.el("reader.chrome.options").exists { self.middle() } },
            Step(name: "options") { self.tap("reader.chrome.options") },
        ])
    }

    /// The follow-up of 12-25: the pages the test checklist found, at the
    /// default size, xxLarge, Accessibility L and the largest.
    func testLargeFollowUp() {
        let pages: [(String, [String], Int)] = [
            ("home", ["-demoServers", "-demoFavorites", "-demoProgress", "-demoUpdates", "-demoHistory", "-demoGoals"], 1),
            ("glance", ["-demoServers", "-demoHistory"], 0),
            ("favorites", ["-demoServers", "-demoFavorites", "-uiTestingTab", "favorites"], 1),
            ("stats", ["-demoServers", "-demoHistory", "-demoGoals", "-uiTestingTab", "stats"], 2),
            ("settings", ["-demoServers", "-uiTestingTab", "settings"], 5),
        ]
        for (page, args, scrolls) in pages {
            for (tag, size) in [("std", "L"), ("xxl", "XXL"), ("ax3", "AccessibilityL"), ("ax5", "AccessibilityXXXL")] {
                app = XCUIApplication()
                app.launchArguments = ["-uiTesting"] + args + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory" + size]
                app.launch()
                sleep(5)
                shot("large-\(page)-\(tag)-0")
                for n in 0..<scrolls {
                    app.swipeUp(velocity: .slow)
                    sleep(1)
                    shot("large-\(page)-\(tag)-\(n + 1)")
                }
                app.terminate()
            }
        }
    }

    /// The small finds of 12-25: Stats tiles and arrows, Settings > Lists,
    /// the series menu, upright and sideways.
    func testSmallFinds() {
        func open(_ args: [String]) {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers"] + args
            app.launch()
            sleep(5)
        }
        for (tag, side) in [("portrait", UIDeviceOrientation.portrait), ("landscape", .landscapeLeft)] {
            for look in ["light", "dark"] {
                XCUIDevice.shared.orientation = side
                open(["-demoHistory", "-demoGoals", "-uiTestingTab", "stats", "-uiTestingAppearance", look])
                shot("finds-stats-\(tag)-\(look)")
                tap("stats.period")
                sleep(1)
                shot("finds-stats-months-\(tag)-\(look)")
                app.terminate()
            }
            open(["-uiTestingTab", "settings"])
            tap("settings.lists", scroll: true)
            sleep(2)
            shot("finds-lists-\(tag)")
            app.terminate()
            open(["-demoFavorites", "-uiTestingOpenLink", "series:Demo Kavita:7"])
            tap("series.more")
            sleep(2)
            shot("finds-menu-\(tag)")
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
        text("finds-issues", issues.joined(separator: "\n"))
    }
}
