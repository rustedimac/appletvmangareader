import XCTest

/// Walks the screens that need no server and checks the measurable rules
/// from docs/DESIGN_GUIDE.md: minimum focus target height, horizontal safe
/// area, form column width and overlapping rows.
///
/// With `DESIGN_AUDIT_DIR` set (pass `TEST_RUNNER_DESIGN_AUDIT_DIR=<dir>` to
/// xcodebuild) it also saves a PNG of every screen to that folder for local
/// review. Never commit those screenshots.
final class DesignLayoutUITests: XCTestCase {
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: Screens

    func testProfilePicker() {
        let app = XCUIApplication.launched(seed: "profiles")
        XCTAssertTrue(app.element("profilePicker.manage").waitForExistence(timeout: 10))
        audit(app, "profile-picker")
    }

    func testSettingsScreens() {
        let app = XCUIApplication.launched(seed: "servers", tab: "settings")
        XCTAssertTrue(app.element("settings.addServer").waitForExistence(timeout: 10))
        audit(app, "settings")

        select(app.element("settings.manageProfiles"))
        XCTAssertTrue(app.element("profiles.add").waitForExistence(timeout: 5))
        audit(app, "settings-profiles")

        select(app.element("profiles.add"))
        XCTAssertTrue(app.element("profileEditor.name").waitForExistence(timeout: 5))
        audit(app, "settings-profile-editor")
        back(app, to: "profiles.add")
        back(app, to: "settings.manageProfiles")

        select(app.element("settings.readerDefaults"))
        for (page, row) in [("allReaders", "zoomScale"), ("manga", "mode"), ("pdf", "mode"), ("books", "bookDirection")] {
            select(app.element("readerDefaults.\(page)"))
            XCTAssertTrue(app.element("readerDefaults.\(row)").waitForExistence(timeout: 5))
            audit(app, "settings-reader-defaults-\(page)")
            back(app, to: "readerDefaults.\(page)")
        }
        audit(app, "settings-reader-defaults")
        back(app, to: "settings.readerDefaults")

        select(app.element("settings.customizeHome"))
        XCTAssertTrue(app.element("homeLayout.serverRows").waitForExistence(timeout: 5))
        audit(app, "settings-customize-home")
        focus(app.element("browse.libraryDefaults"), .down, maxPresses: 20)
        audit(app, "settings-customize-home-bottom")
        back(app, to: "settings.customizeHome")

        select(app.element("settings.controls"))
        XCTAssertTrue(app.element("controls.tabs").waitForExistence(timeout: 5))
        audit(app, "settings-controls")
        back(app, to: "settings.controls")

        // Settings order: Content & PIN, Customize Home, Library Defaults,
        // Remote and Controller, servers, Add Server, history and stats rows,
        // iCloud. The page outgrew 16 presses down then up, so each step goes
        // the way its row is.
        select(app.element("settings.libraryDefaults"), .up)
        XCTAssertTrue(pageTitle(app, is: "Library Defaults"))
        audit(app, "settings-library-defaults")
        back(app, to: "settings.libraryDefaults")

        select(app.element("settings.content"), .up)
        XCTAssertTrue(pageTitle(app, is: "Content & PIN"))
        audit(app, "settings-content")
        back(app, to: "settings.content")

        select(app.element("settings.icloud"), .down, maxPresses: 30)
        XCTAssertTrue(pageTitle(app, is: "iCloud Sync and Backup"))
        audit(app, "settings-icloud")
        back(app, to: "settings.icloud")

        select(app.element("settings.addServer"), .up, maxPresses: 30)
        XCTAssertTrue(app.element("serverEditor.address").waitForExistence(timeout: 5))
        audit(app, "settings-add-server")
        back(app, to: "settings.addServer")

        select(app.element("settings.server.Test Kavita"), .up)
        // No login yet, so Kavita offers username and password sign-in.
        XCTAssertTrue(app.element("serverEditor.username").waitForExistence(timeout: 5))
        audit(app, "settings-edit-server")
        focus(app.element("serverEditor.remove"), maxPresses: 22)
        audit(app, "settings-edit-server-bottom")
    }

    /// The parental PIN pad (profile with a PIN to open) and the profile
    /// picker in front of it.
    func testPINEntry() {
        let app = XCUIApplication.launched(seed: "pins", tab: "settings")
        XCTAssertTrue(app.element("profilePicker.Me").waitForExistence(timeout: 10))
        audit(app, "profile-picker-pins")
        select(app.element("profilePicker.Me"), .left)
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 5))
        audit(app, "pin-entry")
    }

    /// Settings pages keep their title in the left column, so scrolling the
    /// form never leaves the title on top of the rows, and scrolling back up
    /// brings the first row into view again.
    func testSettingsTitleNeverOverlapsRows() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.readerDefaults"))
        select(app.element("readerDefaults.manga"))
        checkTitleBesideForm(app, "settings-reader-defaults",
                             first: app.element("readerDefaults.mode"), last: app.element("readerDefaults.webtoonScrollStep"))
    }

    /// Default Reader Settings: the focused row's help sits under the page
    /// title, beside the rows, and the title stays put whether or not the
    /// row has any.
    func testReaderDefaultsHelpSitsUnderTheTitle() {
        let app = XCUIApplication.launched(tab: "settings", extra: ["-uiTestingAppearance", "light"])
        select(app.element("settings.readerDefaults"))
        select(app.element("readerDefaults.manga"))
        focus(app.element("readerDefaults.mode"))
        let title = app.element("settingsPage.title")
        let help = app.element("settingsPage.help")
        XCTAssertFalse(help.exists, "Reading Mode has no help")
        audit(app, "settings-reader-defaults-light")
        let before = title.frame

        focus(app.element("readerDefaults.firstPageAlone"))
        XCTAssertTrue(help.waitForExistence(timeout: 5), "No help for Cover on Its Own Page")
        audit(app, "settings-reader-defaults-light-help")
        XCTAssertEqual(title.frame, before, "The title moved when help appeared")
        XCTAssertGreaterThan(help.frame.minY, title.frame.maxY, "Help isn't under the title")
        XCTAssertLessThanOrEqual(help.frame.maxX, app.element("settingsPage.form").frame.minX, "Help runs into the rows")
    }

    /// Settings > Remote and Controller on every tab: the section tabs sit
    /// below the system tab bar, and nothing (legend lines, footnote, the
    /// tutorial button and its caption) ends up past the bottom safe area
    /// where it can't be reached. Tabs with a tutorial may scroll: focusing
    /// the button, the page's last row, must bring everything below the
    /// legend into view. Tabs without one have nothing to focus below the
    /// tabs, so they must fit outright. (John, 2026-11-27: tabs on top of
    /// the tab bar and the credit cut off with no way to scroll.)
    func testControlsPageNeverClips() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.controls"))
        XCTAssertTrue(app.element("controls.tabs").waitForExistence(timeout: 5))
        let screen = app.windows.firstMatch.frame
        let scale = screen.width / 1920
        // Tab bar: 68 pt tall, 46 pt from the top (DESIGN_GUIDE §2).
        let tabBarBottom: CGFloat = (46 + 68) * scale
        let bottomLimit = screen.maxY - (60 - 4) * scale

        var onTutorial = false
        for tab in ["paged", "webtoon", "book", "gamepad", "chapters"] {
            let tabButton = app.element("controls.tab.\(tab)")
            if onTutorial {
                // Up from the tutorial button lands on one of the tabs.
                remote.press(.up)
                Thread.sleep(forTimeInterval: 0.6)
                onTutorial = false
            }
            focus(tabButton, .right)
            remote.press(.select)
            Thread.sleep(forTimeInterval: 0.8)
            audit(app, "settings-controls-\(tab)")

            let track = app.element("controls.tabs").frame
            XCTAssertGreaterThanOrEqual(track.minY, tabBarBottom,
                                        "[\(tab)] section tabs at y=\(Int(track.minY / scale)) run under the tab bar")

            let tutorial = app.element("controls.tutorial.\(tab)")
            if tutorial.exists {
                focus(tutorial, .down)
                onTutorial = true
                Thread.sleep(forTimeInterval: 0.8)
                audit(app, "settings-controls-\(tab)-bottom")
            }
            // One snapshot: every legend line, the footnote, the button and
            // its caption, at their current (possibly scrolled) positions.
            guard let root = snapshot(of: app) else { continue }
            let prefix = "controls.\(tab)."
            let items = all(in: root) {
                $0.identifier.hasPrefix(prefix) || $0.identifier == "controls.footnote"
                    || $0.identifier.hasPrefix("controls.tutorial.")
            }
            XCTAssertFalse(items.filter { $0.identifier.hasPrefix(prefix) }.isEmpty, "[\(tab)] no legend lines")
            // With the tutorial focused, lines scrolled up past the top are
            // fine; the ones at the end of the page must be in view.
            let mustShow = tutorial.exists
                ? items.filter { !$0.identifier.hasPrefix(prefix) }
                    + Array(items.filter { $0.identifier.hasPrefix(prefix) }.suffix(1))
                : items
            for item in mustShow where !item.frame.isEmpty {
                XCTAssertLessThanOrEqual(item.frame.maxY, bottomLimit,
                                         "[\(tab)] \(describe(item)) ends at y=\(Int(item.frame.maxY / scale)), "
                                         + "past the bottom safe area")
                if !tutorial.exists {
                    XCTAssertGreaterThanOrEqual(item.frame.minY, tabBarBottom,
                                                "[\(tab)] \(describe(item)) is under the tab bar")
                }
            }
        }
    }

    func testWelcome() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-welcome"]
        app.launch()
        XCTAssertTrue(app.element("welcome.start").waitForExistence(timeout: 10))
        audit(app, "welcome")
        checkTitleBesideForm(app, "welcome",
                             first: app.element("welcome.start"), last: app.element("welcome.restore"))
    }

    func testServerEditorTitleNeverOverlapsRows() {
        let app = XCUIApplication.launched(seed: "servers", tab: "settings")
        select(app.element("settings.server.Test Kavita"))
        checkTitleBesideForm(app, "settings-edit-server",
                             first: app.element("serverEditor.name"), last: app.element("serverEditor.remove"))
    }

    /// The Server Type picker sits in a row with no platter of its own, so
    /// only its track and the selected segment are drawn. With the platter,
    /// the row's insets push the track in from the form column's edges.
    func testServerTypePickerHasNoRowPlatter() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.addServer"))
        let kind = app.element("serverEditor.kind")
        let name = app.element("serverEditor.name")
        XCTAssertTrue(kind.waitForExistence(timeout: 5))
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        audit(app, "settings-add-server-type")
        // Text fields report a frame a little wider than the row (their
        // capsule's focus outset), so compare with the form column instead.
        let form = app.element("settingsPage.form").frame
        let tolerance = 8 * app.windows.firstMatch.frame.width / 1920
        XCTAssertEqual(kind.frame.minX, form.minX, accuracy: tolerance,
                       "Picker \(kind.frame) is inset from the form column \(form): row platter is back")
        XCTAssertEqual(kind.frame.maxX, form.maxX, accuracy: tolerance,
                       "Picker \(kind.frame) is inset from the form column \(form): row platter is back")
    }

    private func checkTitleBesideForm(_ app: XCUIApplication, _ name: String, first: XCUIElement, last: XCUIElement,
                                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(first.waitForExistence(timeout: 5), file: file, line: line)
        let title = app.element("settingsPage.title")
        XCTAssertTrue(title.exists, "\(name) has no settings page title", file: file, line: line)

        for step in ["top", "bottom", "back-to-top"] {
            // 30: the Manga page has about 20 rows.
            if step == "bottom" { focus(last, maxPresses: 30) }
            if step == "back-to-top" { focus(first, .up, maxPresses: 30) }
            Thread.sleep(forTimeInterval: 0.8)
            audit(app, "\(name)-\(step)", file: file, line: line)
            let form = app.element("settingsPage.form").frame
            XCTAssertLessThanOrEqual(title.frame.maxX, form.minX,
                                     "[\(step)] title \(title.frame) runs into the form \(form)", file: file, line: line)
        }
        XCTAssertTrue(first.frame.minY > 0, "The first row didn't scroll back into view", file: file, line: line)
    }

    /// Value rows look like Apple's own tvOS Settings: the value sits a
    /// small, fixed gap before the chevron, the chevron stays put whether
    /// or not the row has focus, and a toggle's On/Off ends where the
    /// chevrons end. Measured from the screenshot, since a row's value and
    /// chevron aren't separate accessibility elements.
    func testSettingsValueSitsNextToChevron() {
        let app = XCUIApplication.launched(tab: "settings")
        select(app.element("settings.readerDefaults"))
        select(app.element("readerDefaults.manga"))
        let rows = ["readerDefaults.mode", "readerDefaults.direction", "readerDefaults.layout"]
        XCTAssertTrue(app.element(rows[0]).waitForExistence(timeout: 5))

        // Chevron ends on rows without focus; a focused row grows (about 3 %
        // on older tvOS), which moves its chevron with the platter.
        var chevronEnds: [CGFloat] = []
        for state in ["mode-focused", "direction-focused"] {
            focus(app.element(state == "mode-focused" ? rows[0] : rows[1]))
            Thread.sleep(forTimeInterval: 0.8)
            let shot = XCUIScreen.main.screenshot()
            saveScreenshot("settings-value-rows-\(state)")
            guard let pixels = Pixels(shot.image) else { return XCTFail("Couldn't read the screenshot") }
            let screen = app.windows.firstMatch.frame
            let scale = CGFloat(pixels.width) / screen.width

            let focusedRow = state == "mode-focused" ? rows[0] : rows[1]
            var focusedEnd: (end: CGFloat, width: CGFloat)?
            for id in rows {
                let frame = app.element(id).frame
                guard let row = trailingInk(pixels, frame: frame, scale: scale) else {
                    XCTFail("[\(state)] \(id): found no value and chevron in \(frame)")
                    continue
                }
                let gap = (row.last.lowerBound - row.previous.upperBound) / scale
                XCTAssertLessThanOrEqual(gap, 30, "[\(state)] \(id): \(Int(gap)) pt between the value and the chevron")
                XCTAssertGreaterThanOrEqual(gap, 8, "[\(state)] \(id): the value touches the chevron (\(Int(gap)) pt)")
                if id == focusedRow {
                    focusedEnd = (row.last.upperBound / scale, frame.width)
                } else {
                    chevronEnds.append(row.last.upperBound / scale)
                }
            }
            // The focused row's chevron moves only as far as the focus growth
            // takes it.
            if let focusedEnd, let unfocused = chevronEnds.last {
                let shift = abs(focusedEnd.end - unfocused)
                XCTAssertLessThanOrEqual(shift, focusedEnd.width * 0.04 + 8,
                                         "[\(state)] the focused row's chevron moves \(Int(shift)) pt")
            }

            if state == "direction-focused" {
                // The toggle's On/Off lines up with the chevrons above it.
                let toggle = app.element("readerDefaults.firstPageAlone")
                if toggle.exists, let row = trailingInk(pixels, frame: toggle.frame, scale: scale) {
                    let offset = abs(row.last.upperBound / scale - (chevronEnds.last ?? 0))
                    XCTAssertLessThanOrEqual(offset, 8, "The toggle's value ends \(Int(offset)) pt away from the chevrons")
                }
            }
        }
        // Same chevron position on every row without focus.
        if let low = chevronEnds.min(), let high = chevronEnds.max() {
            XCTAssertLessThanOrEqual(high - low, 8, "Chevrons move between rows: \(chevronEnds.map { Int($0) })")
        }
    }

    func testBrowseTabs() {
        for tab in ["home", "library", "favorites", "search"] {
            let app = XCUIApplication.launched(seed: "servers", tab: tab)
            // The seeded servers don't exist, so this shows the error states.
            Thread.sleep(forTimeInterval: 4)
            audit(app, "tab-\(tab)")
            app.terminate()
        }
    }

    func testReader() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"]
        app.launch()
        XCTAssertTrue(app.element("reader.paged").waitForExistence(timeout: 15))
        audit(app, "reader-paged", checkSafeArea: false)
        remote.holdPlayPause()
        XCTAssertTrue(app.element("reader.menu").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        audit(app, "reader-menu-settings")
        // A row's choices slide in on the panel over the drawer.
        remote.press(.select)
        XCTAssertTrue(app.element("reader.menu.mode.title").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        audit(app, "reader-menu-choices")
        remote.press(.menu)
        XCTAssertTrue(app.element("reader.menu.mode").waitForExistence(timeout: 5))
        // Up from the first row lands on the open tab (Settings), not the
        // nearest one (#200, SectionTabBar); Right from there is Chapters.
        XCTAssertTrue(focus(app.element("reader.menu.tab.settings"), .up, maxPresses: 2))
        let chapters = app.element("reader.menu.tab.chapters")
        if focus(chapters, .right, maxPresses: 2) {
            remote.press(.select)
            Thread.sleep(forTimeInterval: 0.8)
            audit(app, "reader-menu-chapters")
        }
    }

    func testReaderScrubber() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo"]
        app.launch()
        XCTAssertTrue(app.element("reader.paged").waitForExistence(timeout: 15))
        remote.holdPlayPause()
        XCTAssertTrue(app.element("reader.menu").waitForExistence(timeout: 5))
        // Pages sits beside Bookmark This Page at the top of the menu.
        focus(app.element("reader.menu.bookmark"), .up)
        select(app.element("reader.menu.browsePages"), .right)
        XCTAssertTrue(app.element("reader.scrubber").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        // The strip scrolls to the screen edges, so only sizes and overlaps
        // are checked here; the label row sits inside the safe area.
        audit(app, "reader-scrubber", checkSafeArea: false)
        let label = app.element("reader.scrubber.label").frame
        let screen = app.windows.firstMatch.frame
        let scale = screen.width / 1920
        XCTAssertGreaterThanOrEqual(label.minX, (safeSide - 1) * scale, "Scrubber label is outside the safe area")
        XCTAssertLessThanOrEqual(app.element("reader.scrubber.progress").frame.maxX,
                                 screen.width - (safeSide - 1) * scale, "Progress bar is outside the safe area")
    }

    // MARK: Checks

    /// Points of slack for focus growth and for system rows whose reported
    /// frame differs slightly from what they draw.
    private let slack: CGFloat = 24
    private let safeSide: CGFloat = 80
    private let minTarget: CGFloat = 60
    private let formColumn: CGFloat = 1000

    private func audit(_ app: XCUIApplication, _ name: String, checkSafeArea: Bool = true,
                       file: StaticString = #filePath, line: UInt = #line) {
        Thread.sleep(forTimeInterval: 0.6)
        saveScreenshot(name)

        let screen = app.windows.firstMatch.frame
        guard screen.width > 0 else { return }
        let scale = screen.width / 1920
        let targets = focusables(app, in: screen)

        for (label, frame) in targets {
            // Tab bar items are drawn by the system.
            if frame.minY < 140 * scale { continue }
            // A row cut off at the bottom of the scroll area (which ends in
            // the bottom safe area) reports only its visible part.
            if frame.maxY > screen.maxY - 60 * scale { continue }
            // A button inside a form row reports only its label's frame;
            // the row around it is what gets focus and what we measure.
            if targets.contains(where: { $0.frame != frame && $0.frame.contains(frame) }) { continue }
            XCTAssertGreaterThanOrEqual(frame.height, minTarget * scale,
                                        "[\(name)] \(label) is \(Int(frame.height / scale)) pt tall (min \(Int(minTarget)))",
                                        file: file, line: line)
            if checkSafeArea {
                XCTAssertGreaterThanOrEqual(frame.minX, (safeSide - slack) * scale,
                                            "[\(name)] \(label) starts at x=\(Int(frame.minX / scale)), inside the 80 pt side margin",
                                            file: file, line: line)
                XCTAssertLessThanOrEqual(frame.maxX, screen.width - (safeSide - slack) * scale,
                                         "[\(name)] \(label) ends at x=\(Int(frame.maxX / scale)), inside the 80 pt side margin",
                                         file: file, line: line)
            }
        }

        assertUniformRowHeights(app, name, screen: screen, file: file, line: line)
        assertReadableText(app, name, screen: screen, file: file, line: line)

        // Rows in a settings page stay inside the form column.
        if let form = snapshot(of: app.element("settingsPage.form")) {
            for cell in all(in: form, where: { $0.elementType == .cell }) where !cell.frame.isEmpty {
                XCTAssertLessThanOrEqual(cell.frame.width, (formColumn + slack) * scale,
                                         "[\(name)] row \(describe(cell)) is \(Int(cell.frame.width / scale)) pt wide",
                                         file: file, line: line)
            }
        }

        // Rows and buttons must not overlap each other. The system tab bar
        // floats over scrolled content, so leave its items out.
        let inContent = targets.filter { $0.frame.minY >= 140 * scale }
        for i in inContent.indices {
            for j in inContent.indices where j > i {
                let a = inContent[i].frame.insetBy(dx: 2 * scale, dy: 2 * scale)
                let b = inContent[j].frame.insetBy(dx: 2 * scale, dy: 2 * scale)
                // A button inside a row reports its own frame within the row's.
                if a.contains(b) || b.contains(a) { continue }
                // Some system controls report child frames that stick out a
                // little past their own frame.
                if a.contains(CGPoint(x: b.midX, y: b.midY)) || b.contains(CGPoint(x: a.midX, y: a.midY)) { continue }
                XCTAssertFalse(a.intersects(b), "[\(name)] \(inContent[i].label) overlaps \(inContent[j].label)",
                               file: file, line: line)
            }
        }
    }

    private static let focusableTypes: Set<XCUIElement.ElementType> = [
        .cell, .button, .textField, .secureTextField, .switch, .segmentedControl,
    ]

    /// On-screen focusable elements with their frames. Reads one snapshot of
    /// the whole tree: querying each element separately costs a round trip
    /// per element and made this test slow on CI.
    private func focusables(_ app: XCUIApplication, in screen: CGRect) -> [(label: String, frame: CGRect)] {
        focusableSnapshots(app, in: screen).map { (describe($0), $0.frame) }
    }

    /// The fully visible focusable elements, one per frame.
    private func focusableSnapshots(_ app: XCUIApplication, in screen: CGRect) -> [XCUIElementSnapshot] {
        guard let root = snapshot(of: app) else { return [] }
        var result: [XCUIElementSnapshot] = []
        // A segmented control is one focus target; its segments report
        // frames that overlap each other and the control, so measure only
        // the control.
        var elements: [XCUIElementSnapshot] = []
        var stack = [root]
        while let next = stack.popLast() {
            if Self.focusableTypes.contains(next.elementType) { elements.append(next) }
            if next.elementType == .segmentedControl { continue }
            stack.append(contentsOf: next.children.reversed())
        }
        for element in elements {
            let f = element.frame
            // Only fully visible elements; ones scrolled past the edge are fine.
            guard !f.isEmpty, screen.contains(f) else { continue }
            if result.contains(where: { $0.frame == f }) { continue }
            result.append(element)
        }
        return result
    }

    /// Focusable items side by side (a row of buttons or chips) share one
    /// height: a label that wraps to two lines makes its platter taller
    /// than its neighbours, which John called unacceptable (2026-11-26).
    /// Items are "side by side" when their vertical centers are within a
    /// third of the smaller height and they don't contain each other. The
    /// focused item grows (about 10 %), so it's left out.
    private func assertUniformRowHeights(_ app: XCUIApplication, _ name: String, screen: CGRect,
                                         file: StaticString = #filePath, line: UInt = #line) {
        let scale = screen.width / 1920
        let items = focusableSnapshots(app, in: screen).filter {
            !$0.hasFocus && $0.frame.minY >= 140 * scale && $0.elementType != .cell
        }
        for i in items.indices {
            for j in items.indices where j > i {
                let a = items[i].frame, b = items[j].frame
                if a.contains(b) || b.contains(a) { continue }
                // Side by side, not stacked: no horizontal overlap.
                guard a.maxX <= b.minX + 2 * scale || b.maxX <= a.minX + 2 * scale else { continue }
                let shorter = min(a.height, b.height)
                guard abs(a.midY - b.midY) < shorter / 3 else { continue }
                XCTAssertLessThanOrEqual(abs(a.height - b.height), 4 * scale,
                                         "[\(name)] \(describe(items[i])) is \(Int(a.height / scale)) pt tall but "
                                         + "\(describe(items[j])) beside it is \(Int(b.height / scale)) pt: "
                                         + "labels side by side must stay on one line",
                                         file: file, line: line)
            }
        }
    }

    /// Text is big enough to read from the couch (DESIGN_GUIDE §4, "Text
    /// sizes on Apple TV"): at least body size (29 pt) on settings pages,
    /// forms, the PIN pad, the profile picker and the welcome, and never
    /// under 23 pt (the HIG minimum) anywhere. tools/check_tv_text_size.py
    /// checks the code; this checks what's drawn, so a system style (a form
    /// footer) or a missed modifier can't slip through.
    ///
    /// A text's frame is its line height, about 1.19x its point size in SF
    /// Pro (29 pt body draws 34.6 pt tall, 25 pt caption 29.8). Only
    /// one-line texts are measured: two lines of the smallest allowed size
    /// are taller (55 pt) than any single line checked here. Every
    /// measured text goes in a "text sizes" attachment.
    private func assertReadableText(_ app: XCUIApplication, _ name: String, screen: CGRect,
                                    file: StaticString = #filePath, line: UInt = #line) {
        guard let root = snapshot(of: app) else { return }
        let scale = screen.width / 1920
        let readsLikeBody = ["settings", "welcome", "profile", "pin"].contains { name.hasPrefix($0) }
        let minimum: CGFloat = readsLikeBody ? 29 : 23
        var report: [String] = []
        for text in all(in: root, where: { $0.elementType == .staticText }) {
            let f = text.frame
            let label = text.label.trimmingCharacters(in: .whitespacesAndNewlines)
            // Off screen, under the system tab bar, or empty.
            guard !f.isEmpty, screen.contains(f), f.minY >= 140 * scale, !label.isEmpty else { continue }
            let height = f.height / scale
            guard height < 53 else {
                report.append("\(Int(height)) pt tall, several lines: \(label.prefix(60))")
                continue
            }
            let points = height / 1.193
            report.append(String(format: "%.1f pt  %@", points, String(label.prefix(60))))
            // Half a point of slack for rounding of the frame.
            XCTAssertGreaterThanOrEqual(points, minimum - 0.5,
                                        "[\(name)] \"\(label.prefix(50))\" draws at about \(Int(points.rounded())) pt; "
                                        + "the minimum here is \(Int(minimum)) pt (use TextStyle.detail or larger)",
                                        file: file, line: line)
        }
        let attachment = XCTAttachment(string: report.joined(separator: "\n"))
        attachment.name = "\(name) text sizes"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func snapshot(of element: XCUIElement) -> XCUIElementSnapshot? {
        guard element.exists else { return nil }
        return try? element.snapshot()
    }

    private func all(in root: XCUIElementSnapshot,
                     where match: (XCUIElementSnapshot) -> Bool) -> [XCUIElementSnapshot] {
        var found: [XCUIElementSnapshot] = []
        var stack = [root]
        while let next = stack.popLast() {
            if match(next) { found.append(next) }
            stack.append(contentsOf: next.children.reversed())
        }
        return found
    }

    private func describe(_ element: XCUIElementAttributes) -> String {
        let id = element.identifier.isEmpty ? element.label : element.identifier
        return "\"\(id)\""
    }

    // MARK: Pixels

    /// The two rightmost runs of ink (pixels that differ from the row's
    /// platter) along the middle of a row, in screenshot pixels: in a value
    /// row, the chevron and the last letter of the value.
    private func trailingInk(_ pixels: Pixels, frame: CGRect, scale: CGFloat) -> (last: ClosedRange<CGFloat>, previous: ClosedRange<CGFloat>)? {
        guard !frame.isEmpty else { return nil }
        let midY = Int(frame.midY * scale)
        let band = (midY - Int(10 * scale))...(midY + Int(10 * scale))
        let left = Int((frame.minX + frame.width * 0.45) * scale)
        // A focused row grows past its reported frame.
        let right = min(pixels.width - 1, Int((frame.maxX + 60) * scale))
        guard left < right, band.lowerBound >= 0, band.upperBound < pixels.height else { return nil }
        // The platter is the most common shade along the row's middle. Past
        // the platter's end the background differs from it; that run touches
        // the scan's end and is dropped below.
        var shades: [Int: Int] = [:]
        for x in left...Int(frame.maxX * scale) { shades[Int(pixels.luminance(x, midY) * 50), default: 0] += 1 }
        guard let platter = shades.max(by: { $0.value < $1.value })?.key else { return nil }
        let reference = CGFloat(platter) / 50 + 0.01
        func ink(_ x: Int) -> Bool {
            band.contains { abs(pixels.luminance(x, $0) - reference) > 0.2 }
        }

        var runs: [ClosedRange<CGFloat>] = []
        var x = right
        let joinGap = Int(3 * scale)
        while x >= left, runs.count < 3 {
            guard ink(x) else { x -= 1; continue }
            let end = x
            var start = x
            var blank = 0
            while x >= left, blank <= joinGap {
                if ink(x) {
                    start = x
                    blank = 0
                } else {
                    blank += 1
                }
                x -= 1
            }
            // A run touching the scan's end is the background past the platter.
            if end >= right - 1 { continue }
            runs.append(CGFloat(start)...CGFloat(end))
        }
        guard runs.count >= 2 else { return nil }
        return (runs[0], runs[1])
    }

    // MARK: Helpers

    /// Waits for the settings page with this title (the hero column's).
    private func pageTitle(_ app: XCUIApplication, is title: String) -> Bool {
        let predicate = NSPredicate(format: "label == %@", title)
        let found = expectation(for: predicate, evaluatedWith: app.element("settingsPage.title"))
        return XCTWaiter.wait(for: [found], timeout: 5) == .completed
    }

    private func back(_ app: XCUIApplication, to id: String) {
        remote.press(.menu)
        XCTAssertTrue(app.element(id).waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
    }

    private func saveScreenshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        // Keep screenshots of passing tests too, for review in the .xcresult.
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["DESIGN_AUDIT_DIR"], !dir.isEmpty else { return }
        let url = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: url.appendingPathComponent("\(name).png"))
    }
}

/// RGBA pixels of a screenshot, for measuring what's drawn.
private struct Pixels {
    let width: Int
    let height: Int
    private let data: [UInt8]

    init?(_ image: UIImage) {
        guard let cg = image.cgImage else { return nil }
        width = cg.width
        height = cg.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: cg.width, height: cg.height,
                                          bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            return true
        }
        guard drawn else { return nil }
        data = bytes
    }

    /// 0 (black) to 1 (white). `y` counts from the top.
    func luminance(_ x: Int, _ y: Int) -> CGFloat {
        let i = (min(max(y, 0), height - 1) * width + min(max(x, 0), width - 1)) * 4
        return (0.2126 * CGFloat(data[i]) + 0.7152 * CGFloat(data[i + 1]) + 0.0722 * CGFloat(data[i + 2])) / 255
    }
}
