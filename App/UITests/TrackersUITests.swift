import XCTest

/// Settings → Sync and Backup → Trackers (docs/TRACKERS.md). `-trackers`
/// gives the build made-up client ids, MangaUpdates and Kitsu; nothing signs in.
final class TrackersUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// With no tracker in the build there's no Trackers row at all.
    func testHiddenWithoutTrackers() {
        let app = XCUIApplication.launched(tab: "settings")
        XCTAssertTrue(app.element("settings.icloud").waitForExistence(timeout: 10))
        XCTAssertFalse(app.element("settings.trackers").exists)
    }

    func testTrackersStartSignedOut() {
        let app = XCUIApplication.launched(tab: "settings", extra: ["-trackers"])
        select(app.element("settings.trackers"), maxPresses: 30)
        let aniList = app.element("trackers.anilist")
        XCTAssertTrue(aniList.waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("trackers.myanimelist").exists)
        XCTAssertTrue(app.element("trackers.mangaupdates").exists)
        XCTAssertTrue(app.element("trackers.kitsu").exists)
        XCTAssertTrue(app.element("trackers.hardcover").exists)
        XCTAssertTrue(app.element("trackers.autoUpdate").exists)
        let signedOut = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Not Signed In", "Not Signed In")).firstMatch
        XCTAssertTrue(signedOut.exists, "rows say they're not signed in")
    }

    /// MangaUpdates and Kitsu have no page to open: the login is typed here.
    func testMangaUpdatesAsksForALogin() { asksForALogin("mangaupdates") }
    func testKitsuAsksForALogin() { asksForALogin("kitsu") }

    private func asksForALogin(_ service: String) {
        let app = XCUIApplication.launched(tab: "settings", extra: ["-trackers"])
        select(app.element("settings.trackers"), maxPresses: 30)
        select(app.element("trackers.\(service)"))
        XCTAssertTrue(app.element("tracker.username").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("tracker.password").exists)
        XCTAssertFalse(app.element("tracker.signIn").isEnabled, "nothing to sign in with yet")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "tracker-\(service)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Signing in on the Apple TV shows a page for the phone.
    func testSignInShowsAPhoneAddress() {
        let app = XCUIApplication.launched(tab: "settings", extra: ["-trackers"])
        select(app.element("settings.trackers"), maxPresses: 30)
        select(app.element("trackers.anilist"))
        select(app.element("tracker.signIn"))
        let address = app.element("trackerSignIn.address")
        let problem = app.element("trackerSignIn.problem")
        let deadline = Date().addingTimeInterval(15)
        while !address.exists && !problem.exists && Date() < deadline { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertTrue(address.exists || problem.exists, "the page starts or explains why not")
        if address.exists {
            XCTAssertTrue(address.label.hasPrefix("http://"), address.label)
            XCTAssertTrue(app.element("trackerSignIn.qr").exists)
        }
    }
}
