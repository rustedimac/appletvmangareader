import XCTest

final class KeyboardProbeUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = true }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func report(_ name: String) {
        sleep(4)
        let k = app.keyboards.firstMatch
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
        let focus = app.debugDescription.split(separator: "\n").filter { $0.contains("Focused") }.joined(separator: "|")
        let line = "PROBE \(name): keyboard=\(k.exists ? "\(k.frame)" : "none") window=\(app.windows.firstMatch.frame) focus=\(focus)"
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.05)).tap()
        sleep(2)
        let p = el("kbprobe")
        XCTFail(line + "\nAPP " + (p.exists ? p.label : "no label"))
    }

    private func reader(_ extra: [String], _ name: String) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-kbProbe"] + extra
        app.launch()
        XCTAssertTrue(el("reader.paged").waitForExistence(slow: 15))
        el("reader.chrome.options").tap()
        let mode = app.buttons["reader.menu.mode"]
        XCTAssertTrue(mode.waitForExistence(slow: 5))
        mode.tap()
        report(name)
    }

    func testReaderMenu() { reader([], "reader") }
    func testReaderMenuNoCatcher() { reader(["-noKeyCatcher"], "reader-no-catcher") }

    func testSettingsMenu() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "settings"]
        app.launch()
        let tab = app.tabBars.buttons["Settings"].firstMatch
        if tab.waitForExistence(slow: 10) { tab.tap() }
        let row = el("settings.appearance")
        var n = 0
        while !(row.exists && row.isHittable), n < 10 { app.swipeUp(); n += 1 }
        row.tap()
        report("settings")
    }
}
