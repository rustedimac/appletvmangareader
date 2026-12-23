import XCTest

/// Temporary: removed before the pull request.
final class TmpFilesUITests: XCTestCase {
    private let app = XCUIApplication()

    func testPickedFiles() {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting", "-uiTestingSeed", "sync", "-uiTestingTab", "settings"]
        app.launch()
        for id in ["settings.icloud", "icloud.backup"] {
            let row = app.descendants(matching: .any).matching(identifier: id).firstMatch
            _ = row.waitForExistence(timeout: 30)
            for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
            row.tap()
        }
        for (name, bad) in [("broken", true), ("good", false)] {
            let pick = app.buttons["backup.import"]
            XCTAssertTrue(pick.waitForExistence(timeout: 30))
            pick.tap()
            sleep(12)
            for step in 0..<8 {
                shot("picker-\(name)-\(step)")
                if let file = hittable(name) { file.tap(); break }
                guard let next = hittable("ato。") ?? hittable("On My iPhone") ?? hittable("Browse") else {
                    XCTFail("Stuck in the picker\n" + app.debugDescription)
                    return
                }
                next.tap()
                sleep(6)
            }
            let alert = app.alerts["Couldn't Restore"]
            let restored = app.descendants(matching: .any).matching(identifier: "backup.restored").firstMatch
            if bad {
                let appeared = alert.waitForExistence(timeout: 30)
                shot("after-\(name)")
                XCTAssertTrue(appeared, "No alert after the picker\n" + app.debugDescription)
                print("TMP alert:", alert.staticTexts.allElementsBoundByIndex.map(\.label))
                alert.buttons["OK"].firstMatch.tap()
                XCTAssertFalse(restored.exists)
            } else {
                XCTAssertTrue(restored.waitForExistence(timeout: 30), app.debugDescription)
                sleep(3)
                shot("after-\(name)")
                print("TMP restored:", restored.frame, app.tabBars.firstMatch.frame)
            }
        }
    }

    private func hittable(_ label: String) -> XCUIElement? {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] %@", label))
            .allElementsBoundByIndex.last { $0.exists && $0.isHittable }
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
