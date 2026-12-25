import XCTest

/// Apple TV's main screens for the accessibility audit: a picture, what has
/// focus after each press, and the elements VoiceOver finds, at the usual
/// and the largest text size (tvOS 27 has Larger Text). It checks nothing
/// itself; run it with "Screenshots on request" (docs/CI.md).
final class AccessibilitySweepUITests: XCTestCase {
    private var app: XCUIApplication!
    private var log: [String] = []
    private let remote = XCUIRemote.shared
    private static let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    override func setUp() { continueAfterFailure = true }

    private func keep(_ attachment: XCTAttachment, _ name: String) {
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func shot(_ name: String) {
        keep(XCTAttachment(image: XCUIScreen.main.screenshot().image, quality: .medium), name)
    }

    private func focusLine() -> String {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex
        return all.map { "[\($0.elementType.rawValue)] id=\($0.identifier) label=\($0.label) value=\($0.value ?? "") frame=\($0.frame)" }
            .joined(separator: " + ")
    }

    private func sweep(_ screen: String, _ args: [String], presses: [XCUIRemote.Button], shots: Set<Int> = [],
                       sizes: [Bool] = [false, true]) {
        for big in sizes {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting"] + args + (big ? Self.largest : [])
            app.launch()
            sleep(5)
            let name = "\(screen)-\(big ? "ax5" : "std")"
            log.append("## \(name)")
            shot("\(name)-0")
            if !big { keep(XCTAttachment(string: app.debugDescription), "\(name)-tree") }
            log.append("start: \(focusLine())")
            for (n, press) in presses.enumerated() {
                remote.press(press)
                usleep(900_000)
                log.append("\(n + 1) \(press.rawValue): \(focusLine())")
                if shots.contains(n + 1) { shot("\(name)-\(n + 1)") }
            }
            shot("\(name)-end")
            if !big {
                try? app.performAccessibilityAudit(for: .all) { issue in
                    self.log.append("AUDIT \(issue.compactDescription) | \(issue.element?.identifier ?? "-") | \(issue.element?.label ?? "-")")
                    return true
                }
            }
            app.terminate()
        }
        keep(XCTAttachment(string: log.joined(separator: "\n")), "\(screen)-focus")
        log = []
    }

    func testHome() {
        sweep("tvhome", ["-demoServers", "-demoFavorites", "-demoProgress"],
              presses: [.down, .right, .down, .down, .down], shots: [1, 3])
    }

    func testLibrary() {
        sweep("tvlibrary", ["-demoServers", "-uiTestingTab", "library"],
              presses: [.down, .select, .down, .down, .right], shots: [2, 4])
    }

    func testSeries() {
        sweep("tvseries", ["-demoServers", "-demoFavorites", "-demoLongText", "-uiTestingOpenLink", "series:Demo Kavita:7"],
              presses: [.right, .right, .down, .down, .down, .down], shots: [2, 4])
    }

    func testCollection() {
        for section in ["favorites", "updates", "lists", "stats"] {
            sweep("tvcollection-\(section)", ["-demoServers", "-demoFavorites", "-demoLists", "-demoUpdates", "-demoHistory",
                                              "-demoGoals", "-uiTestingTab", section], presses: [.down, .down, .down])
        }
    }

    func testSettings() {
        sweep("tvsettings", ["-demoServers", "-uiTestingTab", "settings"],
              presses: [.down, .down, .down, .down, .down, .select], shots: [3])
    }

    func testReaders() {
        sweep("tvpaged", ["-readerDemo"], presses: [.left, .left, .right], shots: [1])
        sweep("tvvertical", ["-readerDemo", "-readerMode", "webtoon"], presses: [.down, .down, .down], shots: [1])
        sweep("tvbook", ["-readerDemo", "-readerBook"], presses: [.right, .right], shots: [1])
    }

    func testReaderOptions() {
        for big in [false, true] {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-readerDemo"] + (big ? Self.largest : [])
            app.launch()
            sleep(5)
            remote.press(.playPause, forDuration: 1.0)
            sleep(2)
            for n in 0..<8 {
                log.append("options \(big) \(n): \(focusLine())")
                if n == 0 || n == 6 { shot("tvoptions-\(big ? "ax5" : "std")-\(n)") }
                remote.press(.down)
                usleep(900_000)
            }
            app.terminate()
        }
        keep(XCTAttachment(string: log.joined(separator: "\n")), "tvoptions-focus")
    }

    func testWelcomeAndProfiles() {
        sweep("tvwelcome", ["-welcome"], presses: [.down, .down, .down, .down, .down, .down, .down], shots: [1, 3])
        sweep("tvprofiles", ["-uiTestingSeed", "profiles"], presses: [.right, .right])
        sweep("tvpin", ["-uiTestingSeed", "pins"], presses: [.select, .right, .down])
    }

    /// The device's Bold Text, Increase Contrast, Reduce Transparency and
    /// Reduce Motion are on (tools/ci_run_piece.sh, this branch only).
    func testHelpfulSettings() {
        sweep("tvhelp-home", ["-demoServers", "-demoFavorites", "-demoProgress"], presses: [.down], sizes: [false])
        sweep("tvhelp-series", ["-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7"], presses: [.down, .down], shots: [1], sizes: [false])
        sweep("tvhelp-serieslight", ["-demoServers", "-uiTestingAppearance", "light", "-uiTestingOpenLink", "series:Demo Kavita:7"], presses: [.down, .down], shots: [1], sizes: [false])
        sweep("tvhelp-collection", ["-demoServers", "-demoFavorites", "-demoProgress", "-uiTestingTab", "collection"], presses: [.down], sizes: [false])
        sweep("tvhelp-grid", ["-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7"], presses: [.down, .select, .down], sizes: [false])
        sweep("tvhelp-library", ["-demoServers", "-uiTestingTab", "library"], presses: [.down, .select, .up], shots: [1], sizes: [false])
        sweep("tvhelp-search", ["-demoServers", "-uiTestingTab", "search"], presses: [.down, .down], sizes: [false])
        sweep("tvhelp-stats", ["-demoServers", "-demoHistory", "-demoGoals", "-uiTestingTab", "stats"], presses: [.down, .down, .down], shots: [1], sizes: [false])
        sweep("tvhelp-lists", ["-demoServers", "-demoLists", "-uiTestingTab", "lists"], presses: [.down, .down], shots: [1], sizes: [false])
        sweep("tvhelp-progress", ["-demoServers", "-demoFavorites", "-demoProgress", "-uiTestingOpenLink", "series:Demo Kavita:1"], presses: [.down, .down, .down, .down, .down], shots: [2, 3], sizes: [false])
        for look in ["dark", "light"] {
            sweep("tvhelp-menus\(look)", ["-demoServers", "-uiTestingAppearance", look, "-uiTestingOpenLink", "series:Demo Kavita:7"], presses: [.right, .right, .down, .down, .right], shots: [2, 3, 4], sizes: [false])
        }
        sweep("tvhelp-settings", ["-demoServers", "-uiTestingTab", "settings"], presses: [.down], sizes: [false])
    }

    /// What sits outside the pages' own scroll views: the readers' options,
    /// Sort & View and its choices, Welcome, profiles, PIN.
    func testHelpfulPanels() {
        for look in ["dark", "light"] {
            for (reader, extra) in [("manga", []), ("book", ["-readerBook"])] {
                app = XCUIApplication()
                app.launchArguments = ["-uiTesting", "-readerDemo", "-uiTestingAppearance", look] + extra
                app.launch()
                sleep(5)
                remote.press(.playPause, forDuration: 1.0)
                sleep(2)
                shot("tvpanel-\(reader)-\(look)-0")
                remote.press(.down)
                usleep(900_000)
                remote.press(.down)
                usleep(900_000)
                shot("tvpanel-\(reader)-\(look)-2")
                remote.press(.select)
                sleep(1)
                shot("tvpanel-\(reader)-\(look)-choices")
                app.terminate()
            }
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "library", "-uiTestingAppearance", look]
            app.launch()
            sleep(5)
            for press in [XCUIRemote.Button.down, .select, .up] { remote.press(press); sleep(1) }
            for _ in 0..<6 where !app.buttons["library.options"].hasFocus { remote.press(.right); usleep(600_000) }
            remote.press(.select)
            sleep(2)
            shot("tvpanel-library-\(look)-0")
            for press in [XCUIRemote.Button.down, .down] { remote.press(press); sleep(1) }
            remote.press(.select)
            sleep(1)
            shot("tvpanel-library-\(look)-choices")
            app.terminate()
            // Settings: the profile, a page's row, then Customize Home's choices and switches.
            sweep("tvpanel-settings-\(look)", ["-demoServers", "-uiTestingTab", "settings", "-uiTestingAppearance", look],
                  presses: [.down, .down, .down, .down, .down, .select, .down, .down, .down, .down, .down, .down, .down, .down, .down, .down, .select],
                  shots: [1, 2, 6, 8, 10, 12, 14, 16], sizes: [false])
            sweep("tvpanel-profile-\(look)", ["-demoServers", "-uiTestingTab", "settings", "-uiTestingAppearance", look],
                  presses: [.down, .down, .select, .down, .down, .select, .down, .down, .down, .down], shots: [3, 4, 6, 9], sizes: [false])
            sweep("tvpanel-server-\(look)", ["-welcome", "-uiTestingAppearance", look],
                  presses: [.down, .down, .down, .down, .down, .select, .down, .down, .down], shots: [6, 7, 8], sizes: [false])
            sweep("tvpanel-welcome-\(look)", ["-welcome", "-uiTestingAppearance", look], presses: [.down], sizes: [false])
            sweep("tvpanel-profiles-\(look)", ["-uiTestingSeed", "profiles", "-uiTestingAppearance", look], presses: [.right], sizes: [false])
            sweep("tvpanel-pin-\(look)", ["-uiTestingSeed", "pins", "-uiTestingAppearance", look], presses: [.select, .down], sizes: [false])
        }
    }

    /// Reduce Transparency alone.
    func testHelpfulTransparency() {
        sweep("tvrt-series", ["-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7"], presses: [.down], sizes: [false])
        sweep("tvrt-light", ["-demoServers", "-uiTestingAppearance", "light", "-uiTestingOpenLink", "series:Demo Kavita:7"], presses: [.down, .down], sizes: [false])
        sweep("tvrt-library", ["-demoServers", "-uiTestingTab", "library"], presses: [.down, .select, .up], sizes: [false])
        sweep("tvrt-collection", ["-demoServers", "-demoFavorites", "-uiTestingTab", "collection"], presses: [.down], sizes: [false])
    }

    /// The device's own settings, to compare with pictures from before.
    func testNormalLook() {
        sweep("tvnormal-series", ["-demoServers", "-demoFavorites", "-demoLongText", "-uiTestingOpenLink", "series:Demo Kavita:7"],
              presses: [.right, .right, .down, .down, .down, .down], shots: [1, 2, 4], sizes: [false])
        sweep("tvnormal-library", ["-demoServers", "-uiTestingTab", "library"], presses: [.down, .select, .down, .down, .right], shots: [1, 2, 4], sizes: [false])
        for section in ["favorites", "lists", "stats"] {
            sweep("tvnormal-\(section)", ["-demoServers", "-demoFavorites", "-demoLists", "-demoUpdates", "-demoHistory",
                                          "-demoGoals", "-uiTestingTab", section], presses: [.down, .down, .down], sizes: [false])
        }
    }
}
