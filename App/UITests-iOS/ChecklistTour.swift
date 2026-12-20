import XCTest

/// Base of the checklist tours (docs/TESTING_GUIDE.md, "Checklist tours"):
/// walks through the maintainer's checklist items that leave a screenshot
/// and the element tree at each stop, for a look afterwards. They run on
/// the Mac by `tools/checklist_run.py`, never in CI: every tour is skipped
/// unless `CHECKLIST_TOURS=1` (`TEST_RUNNER_CHECKLIST_TOURS=1` on the
/// xcodebuild line).
class ChecklistTour: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CHECKLIST_TOURS"] == "1", "Checklist tours only on request")
        continueAfterFailure = true
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    /// Runs `walk` once per look, each on a fresh launch with `arguments`:
    /// Light and Dark, and on an iPad upright and turned. `walk` gets the
    /// look's name ("dark-landscape") for its checkpoints.
    func eachLook(_ arguments: [String], _ walk: (String) -> Void) {
        let turns: [UIDeviceOrientation] = UIDevice.current.userInterfaceIdiom == .pad ? [.portrait, .landscapeLeft] : [.portrait]
        for appearance in ["light", "dark"] {
            for turn in turns {
                app?.terminate()
                app = XCUIApplication()
                app.launchArguments = ["-uiTesting", "-uiTestingAppearance", appearance] + arguments
                app.launch()
                XCUIDevice.shared.orientation = turn
                sleep(2)
                walk("\(appearance)-\(turn == .portrait ? "portrait" : "landscape")")
            }
        }
    }

    /// One stop: a screenshot and the element tree (every element's type,
    /// frame, identifier and label), both named `<stop>-<look>`.
    func checkpoint(_ stop: String, _ look: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "\(stop)-\(look)"
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "\(stop)-\(look)-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }
}
