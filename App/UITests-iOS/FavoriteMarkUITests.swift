import XCTest

/// Favorites carry a heart in their cover's top-left corner (John,
/// 2026-12-13). `-demoFavorites` favorites "Demo Kavita" series 1–4; the
/// rest of the library isn't. Checked in the Library grid in both
/// orientations, where favorites and other series sit side by side; the
/// Favorites screen and Home's Favorites row (and its See All) leave it out.
final class FavoriteMarkUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    func testHeartOnFavoritesOnlyPortrait() {
        launchLibrary()
        checkHearts("portrait")
    }

    func testHeartOnFavoritesOnlyLandscape() {
        launchLibrary()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        checkHearts("landscape")
    }

    /// The Favorites grid leaves the heart out: every poster there is one.
    func testNoHeartOnTheFavoritesScreen() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-uiTestingTab", "favorites"]
        app.launch()
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(slow: 15), "No favorites:\n\(app.debugDescription)")
        sleep(1)
        XCTAssertEqual(app.frames(withIdentifierPrefix: "poster.favorite.").count, 0, "A heart on the Favorites screen")
    }

    /// Home's Favorites row leaves it out too.
    func testNoHeartOnHomesFavoritesRow() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"]
        app.launch()
        let row = app.descendants(matching: .any)["shelfRow.favorites"]
        XCTAssertTrue(row.buttons["poster.1"].waitForExistence(slow: 15), "No Favorites row:\n\(app.debugDescription)")
        sleep(1)
        let hearts = row.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'poster.favorite.'"))
        XCTAssertEqual(hearts.count, 0, "A heart on Home's Favorites row")
    }

    // MARK: Helpers

    private func launchLibrary() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-uiTestingTab", "library"]
        app.launch()
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(slow: 15), "No server list:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(slow: 10), "No posters:\n\(app.debugDescription)")
        sleep(1)
    }

    /// Series 1–4 have a heart 6 pt in from their cover's top-left corner;
    /// series 5 has none. VoiceOver hears "Favorite".
    private func checkHearts(_ when: String) {
        for n in 1...4 {
            let poster = app.buttons["poster.\(n)"]
            let heart = app.descendants(matching: .any)["poster.favorite.\(n)"]
            XCTAssertTrue(heart.waitForExistence(slow: 5), "No heart on favorite \(n) (\(when))")
            let cover: CGRect = poster.frame
            let tag: CGRect = heart.frame
            XCTAssertEqual(tag.minX - cover.minX, 6, accuracy: 1, "Heart \(tag) not 6 pt from the left of \(cover) (\(when))")
            XCTAssertEqual(tag.minY - cover.minY, 6, accuracy: 1, "Heart \(tag) not 6 pt from the top of \(cover) (\(when))")
            XCTAssertLessThan(tag.maxX, cover.midX, "Heart \(tag) reaches the right half of \(cover) (\(when))")
            XCTAssertTrue((poster.value as? String ?? "").hasPrefix("Favorite"),
                          "VoiceOver value of favorite \(n) is \(String(describing: poster.value)) (\(when))")
        }
        XCTAssertFalse(app.descendants(matching: .any)["poster.favorite.5"].exists, "Series 5 isn't a favorite (\(when))")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Favorite marks \(when)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
