import UIKit
import XCTest

/// TEMPORARY: diagnosis of "iPad recent searches can't be picked or
/// cleared" (`SearchProbe` in the app). Each test builds the Search page one
/// way (`-uiTestingSearchProbe <tokens>`), selects the empty field, touches
/// a recent search and reports whether the row's action ran, with
/// screenshots, the app's own log and the element tree attached. A variant
/// whose touch does nothing is a result, not a failure: only
/// `testZZSummary` fails, on purpose, so the job's log carries every result
/// on one line. Removed before the fix is proposed for main.
final class SearchProbeUITests: XCTestCase {
    private var app: XCUIApplication!
    /// The file the app writes its log into (`SEARCH_PROBE_LOG`).
    private var logPath = ""

    /// One line per variant, in the order they ran.
    private static var results: [String] = []
    private static let started = Date()
    /// The run stops starting variants after this long, so the job always
    /// ends in time to deliver what it has.
    private static let budget: TimeInterval = 36 * 60

    override func setUp() {
        continueAfterFailure = true
        _ = Self.started
    }

    // MARK: Picking a recent search: the app's Search page

    func testPickAppDrawer() { pickRecent("drawer") }
    func testPickAppDrawerTouches() { pickRecent("drawer,touches") }
    func testPickAppDrawerNoRole() { pickRecent("drawer,norole") }
    func testPickAppDrawerKeepTitle() { pickRecent("drawer,keepTitle") }
    func testPickAppDrawerAlways() { pickRecent("drawer,always") }
    func testPickAppDrawerAlwaysKeepTitle() { pickRecent("drawer,always,keepTitle") }
    func testPickAppDrawerHoldKeepTitle() { pickRecent("drawer,hold,keepTitle") }
    func testPickAppDrawerNoObscure() { pickRecent("drawer,noobscure") }
    func testPickAppDrawerSuggestions() { pickRecent("drawer,suggestions") }
    func testPickAppAutomatic() { pickRecent("automatic") }
    func testPickAppAutomaticAlways() { pickRecent("automatic,always") }
    func testPickAppAutomaticHold() { pickRecent("automatic,hold") }
    func testPickAppAutomaticSuggestions() { pickRecent("automatic,suggestions") }
    func testPickAppAutomaticSuggestionsNoRole() { pickRecent("automatic,suggestions,norole") }
    func testPickAppToolbar() { pickRecent("toolbar") }
    func testPickAppToolbarSuggestions() { pickRecent("toolbar,suggestions") }

    // MARK: Picking a recent search: the bare page

    func testPickBareDrawer() { pickRecent("bare,drawer") }
    func testPickBareDrawerTouches() { pickRecent("bare,drawer,touches") }
    func testPickBareDrawerAlways() { pickRecent("bare,drawer,always") }
    func testPickBareDrawerNoObscure() { pickRecent("bare,drawer,noobscure") }
    func testPickBareDrawerSuggestions() { pickRecent("bare,drawer,suggestions") }
    func testPickBareAutomatic() { pickRecent("bare,automatic") }
    func testPickBareAutomaticSuggestions() { pickRecent("bare,automatic,suggestions") }
    func testPickBareToolbar() { pickRecent("bare,toolbar") }
    func testPickBareToolbarSuggestions() { pickRecent("bare,toolbar,suggestions") }
    func testPickBareTabsDrawer() { pickRecent("bare,tabs,drawer") }
    func testPickBareTabsAutomatic() { pickRecent("bare,tabs,automatic") }
    func testPickBareTabsAutomaticSuggestions() { pickRecent("bare,tabs,automatic,suggestions") }
    func testPickBareTabsToolbarSuggestions() { pickRecent("bare,tabs,toolbar,suggestions") }

    // MARK: A row touched with text in the field (the comparison)

    func testTypedAppDrawerTouches() {
        guard let field = launch("drawer,touches", seed: nil) else { return }
        field.tap()
        field.typeText("Chronicles genre:myst")
        let row = element("search.operator.genre:Mystery")
        let shown = row.waitForExistence(slow: 15)
        shot("2 text typed")
        guard shown else {
            report("drawer,touches typed", passed: false, "no filter row to touch")
            return
        }
        row.tap()
        let fired = waitForLog("ROW ACTION", seconds: 2) || fieldText(field) == "Chronicles genre:Mystery "
        shot("3 after touching the row")
        report("drawer,touches typed", passed: fired, "row action ran: \(fired); field: \(fieldText(field))")
    }

    func testTypedBareDrawerTouches() {
        guard let field = launch("bare,drawer,touches", seed: nil) else { return }
        field.tap()
        field.typeText("a")
        let row = element("probe.row.Lantern")
        let shown = row.waitForExistence(slow: 8)
        shot("2 text typed")
        guard shown else {
            report("bare,drawer,touches typed", passed: false, "no row to touch")
            return
        }
        row.tap()
        let fired = waitForLog("ROW ACTION", seconds: 2) || fieldText(field) == "Lantern"
        shot("3 after touching the row")
        report("bare,drawer,touches typed", passed: fired, "row action ran: \(fired); field: \(fieldText(field))")
    }

    // MARK: Clear All (the app's Search page)

    func testClearAppDrawer() { clearRecents("drawer") }
    func testClearAppDrawerAlwaysKeepTitle() { clearRecents("drawer,always,keepTitle") }
    func testClearAppDrawerHoldKeepTitle() { clearRecents("drawer,hold,keepTitle") }
    func testClearAppAutomatic() { clearRecents("automatic") }
    func testClearAppAutomaticSuggestions() { clearRecents("automatic,suggestions") }
    func testClearAppToolbarSuggestions() { clearRecents("toolbar,suggestions") }

    // MARK: Every result on one line

    /// Runs last (tests run in name order) and fails on purpose: the
    /// failure message is how the results reach the job's log.
    func testZZSummary() {
        note("all results", Self.results.joined(separator: "\n"))
        XCTFail("PROBE RESULTS (\(Self.results.count)) || " + Self.results.joined(separator: " || "))
    }

    // MARK: Steps

    /// Selects the empty field, taps the recent search "Lantern" and
    /// reports whether its action ran. A row that is still there after a
    /// tap that did nothing is tapped once more.
    private func pickRecent(_ probe: String) {
        guard let field = launch(probe, seed: "searchRecents") else { return }
        field.tap()
        let lantern = element("search.recent.Lantern")
        let shown = lantern.waitForExistence(slow: 6)
        shot("2 field selected")
        if probe.contains("touches") { note("tree with the field selected", app.debugDescription) }
        guard shown else {
            report(probe, passed: false, "no recent row after selecting the field")
            return
        }
        let frame = lantern.frame
        lantern.tap()
        let logged = waitForLog("ROW ACTION", seconds: 2)
        let fired = logged || fieldText(field) == "Lantern"
        shot("3 after tapping the recent")
        var summary = "row action ran: \(fired) (log: \(logged)); field: \(fieldText(field)); row at \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))"
        if !fired {
            let still = lantern.exists
            summary += "; row still shown: \(still)"
            if still {
                lantern.tap()
                let second = waitForLog("ROW ACTION", seconds: 1.5) || fieldText(field) == "Lantern"
                shot("4 after a second tap")
                summary += "; second tap ran the action: \(second)"
            }
        }
        report(probe, passed: fired, summary)
    }

    /// Selects the empty field, taps Clear All and reports whether the
    /// question came up and the list was cleared.
    private func clearRecents(_ probe: String) {
        guard let field = launch(probe, seed: "searchRecents") else { return }
        field.tap()
        let clear = element("search.clearRecents")
        let shown = clear.waitForExistence(slow: 6)
        shot("2 field selected")
        guard shown else {
            report(probe + " clear", passed: false, "no Clear All after selecting the field")
            return
        }
        clear.tap()
        let confirm = element("search.confirmClearRecents")
        let asked = confirm.waitForExistence(slow: 3)
        shot("3 after tapping Clear All")
        var cleared = false
        if asked {
            confirm.tap()
            cleared = element("search.recent.Romance").waitForNonExistence(timeout: 3 * ciSlow)
        }
        report(probe + " clear", passed: asked && cleared, "Clear All asked: \(asked); list cleared: \(cleared)")
    }

    // MARK: Helpers

    /// Launches the app on Search with the probe on and returns the search
    /// field, or nil (reported) when none is on screen.
    private func launch(_ probe: String, seed: String?) -> XCUIElement? {
        app = XCUIApplication()
        guard Date().timeIntervalSince(Self.started) < Self.budget else {
            Self.results.append("[\(probe)] NOT RUN: out of time")
            return nil
        }
        logPath = NSTemporaryDirectory() + "searchprobe-\(UUID().uuidString).txt"
        var arguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "search", "-uiTestingSearchProbe", probe]
        if let seed { arguments += ["-uiTestingSeed", seed] }
        app.launchArguments = arguments
        app.launchEnvironment["SEARCH_PROBE_LOG"] = logPath
        app.launch()
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(slow: 10) {
            shot("1 no field at launch")
            // The field may be folded into a bar button.
            let button = app.buttons.matching(NSPredicate(format: "label ==[c] 'Search'")).firstMatch
            if button.exists { button.tap() }
        }
        guard field.waitForExistence(slow: 3) else {
            shot("1 no search field")
            report(probe, passed: false, "no search field on screen")
            return nil
        }
        return field
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func fieldText(_ field: XCUIElement) -> String {
        guard field.exists else { return "(no field)" }
        return (field.value as? String) ?? "(no value)"
    }

    /// The app's log: from the file it writes, or from the on-screen
    /// element's label when the file isn't there.
    private func probeLog() -> String {
        if let text = try? String(contentsOfFile: logPath, encoding: .utf8), !text.isEmpty { return text }
        let log = element("probe.log")
        return log.exists ? "(from the screen) " + log.label : "(no probe log)"
    }

    private func waitForLog(_ text: String, seconds: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(seconds * ciSlow)
        while Date() < end {
            if probeLog().contains(text) { return true }
            usleep(250_000)
        }
        return probeLog().contains(text)
    }

    /// A half-size JPEG of the screen: the pictures go to a branch of the
    /// repository, so they are kept small.
    private func shot(_ name: String) {
        let full = XCUIScreen.main.screenshot().image
        let target = CGSize(width: full.size.width * full.scale / 2, height: full.size.height * full.scale / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            full.draw(in: CGRect(origin: .zero, size: target))
        }
        let attachment = XCTAttachment(image: small, quality: .medium)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func note(_ name: String, _ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Attaches the app's log, the element tree and the result, and keeps
    /// the result for `testZZSummary`.
    private func report(_ probe: String, passed: Bool, _ summary: String) {
        let line = "[\(probe)] \(passed ? "WORKS" : "FAILS"): \(summary)"
        note("log", probeLog())
        note("tree at the end", app.debugDescription)
        note("summary", line)
        Self.results.append(line)
    }
}
