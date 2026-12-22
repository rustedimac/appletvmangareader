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
        let text = (try? String(contentsOfFile: "/tmp/kbprobe.txt", encoding: .utf8)) ?? "no file"
        XCTFail(line + " APP " + text.replacingOccurrences(of: "\n", with: " ;; "))
    }

    private func reader(_ extra: [String], _ name: String) {
        try? FileManager.default.removeItem(atPath: "/tmp/kbprobe.txt")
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

    func testReaderMenuBefore() { reader(["-noInputView"], "before") }
    func testReaderMenuNoKeyboardView() { reader([], "input-view") }
}
