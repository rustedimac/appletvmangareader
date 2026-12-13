import XCTest

/// Apple TV: favorites carry a heart in their cover's top-left corner
/// (John, 2026-12-13); the Favorites screen leaves it out. `-demoFavorites`
/// favorites "Demo Kavita" series 1–4.
final class FavoriteMarkUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(tab: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites", "-uiTestingTab", tab]
        app.launch()
        return app
    }

    func testHeartOnFavoritesInTheLibrary() {
        let app = launch(tab: "library")
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 15), "No server list")
        select(server)
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 15), "No posters:\n\(app.debugDescription)")
        sleep(1)
        for n in 1...4 {
            let heart = app.descendants(matching: .any)["poster.favorite.\(n)"]
            XCTAssertTrue(heart.waitForExistence(timeout: 5), "No heart on favorite \(n)")
            let cover: CGRect = app.buttons["poster.\(n)"].frame
            let tag: CGRect = heart.frame
            XCTAssertTrue(cover.contains(tag), "Heart \(tag) outside its cover \(cover)")
            XCTAssertLessThan(tag.maxX, cover.midX, "Heart \(tag) not on the left of \(cover)")
            XCTAssertLessThan(tag.maxY, cover.minY + cover.height / 4, "Heart \(tag) not at the top of \(cover)")
        }
        XCTAssertFalse(app.descendants(matching: .any)["poster.favorite.5"].exists, "Series 5 isn't a favorite")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Favorite marks, Apple TV Library"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testNoHeartOnTheFavoritesScreen() {
        let app = launch(tab: "favorites")
        XCTAssertTrue(app.buttons["poster.1"].waitForExistence(timeout: 15), "No favorites:\n\(app.debugDescription)")
        sleep(1)
        let hearts = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.favorite.'"))
        XCTAssertEqual(hearts.count, 0, "A heart on the Favorites screen")
    }
}
