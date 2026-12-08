import XCTest

/// Screenshots of the Settings screens for a look on each device (the Look
/// update, job 2): Settings, its pushed pages, Servers (reachable and not),
/// Welcome and "Who's reading?", in Light and Dark, upright and turned.
/// Not a check: it only runs with `LOOK_SHOTS=1` in the test environment
/// (`TEST_RUNNER_LOOK_SHOTS=1` on the xcodebuild command line), and keeps
/// every screenshot as an attachment in the result bundle.
final class LookSettingsShotsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LOOK_SHOTS"] == "1", "Screenshots only on request")
        continueAfterFailure = true
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testSettingsScreens() {
        for appearance in ["light", "dark"] {
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                let tag = "\(appearance)-\(orientation == .portrait ? "portrait" : "landscape")"
                launch(["-demoServers", "-demoFavorites", "-uiTestingTab", "settings"], appearance: appearance)
                XCUIDevice.shared.orientation = orientation
                sleep(2)
                shot("settings-top-\(tag)")
                app.swipeUp()
                sleep(1)
                shot("settings-middle-\(tag)")
                app.swipeUp()
                app.swipeUp()
                sleep(1)
                shot("settings-end-\(tag)")
                for _ in 0..<6 { app.swipeDown() }

                for (id, name) in [("settings.servers", "servers"), ("settings.folders", "folders"),
                                   ("settings.historyPrivacy", "history"), ("settings.customizeHome", "customize-home"),
                                   ("settings.readerDefaults", "reader-defaults"), ("settings.libraryDefaults", "library-defaults"),
                                   ("settings.content", "content-filters"), ("settings.guides", "guides")] {
                    guard open(id) else { continue }
                    sleep(1)
                    shot("\(name)-\(tag)")
                    app.swipeUp()
                    app.swipeUp()
                    sleep(1)
                    shot("\(name)-end-\(tag)")
                    app.backButton().tap()
                    sleep(1)
                    for _ in 0..<6 { app.swipeDown() }
                }

                // A server that can't be reached: the dot, the summary and
                // the Tailscale note.
                launch(["-uiTestingSeed", "servers", "-uiTestingTab", "settings"], appearance: appearance)
                XCUIDevice.shared.orientation = orientation
                sleep(6)
                shot("settings-unreachable-\(tag)")
                if open("settings.servers") {
                    sleep(4)
                    shot("servers-unreachable-\(tag)")
                    app.swipeUp()
                    sleep(1)
                    shot("servers-unreachable-end-\(tag)")
                }

                launch(["-welcome"], appearance: appearance)
                XCUIDevice.shared.orientation = orientation
                sleep(2)
                shot("welcome-\(tag)")
                app.swipeUp()
                sleep(1)
                shot("welcome-end-\(tag)")

                launch(["-uiTestingSeed", "profiles"], appearance: appearance)
                XCUIDevice.shared.orientation = orientation
                sleep(2)
                shot("whos-reading-\(tag)")

                launch(["-uiTestingSeed", "pins"], appearance: appearance)
                XCUIDevice.shared.orientation = orientation
                sleep(2)
                let me = app.buttons["profilePicker.Me"]
                if me.waitForExistence(timeout: 5) {
                    me.tap()
                    sleep(1)
                    shot("pin-\(tag)")
                }
            }
        }
    }

    private func launch(_ arguments: [String], appearance: String) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingAppearance", appearance] + arguments
        app.launch()
    }

    private func open(_ identifier: String) -> Bool {
        let row = app.descendants(matching: .any)[identifier].firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        guard row.exists && row.isHittable else { return false }
        row.tap()
        return true
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
