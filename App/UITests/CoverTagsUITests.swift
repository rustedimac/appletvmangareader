import XCTest

/// Apple TV: the format tag ("EPUB", "PDF") and the percentage read on a
/// cover's bottom edge never cover each other and stay on the cover (John,
/// 2026-12-05, seen on iPhone first). Every demo cover carries both with
/// `-demoCoverTags`; checked on Home, focused poster included.
final class CoverTagsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    func testTagsApartOnHome() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress", "-demoCoverTags"]
        app.launch()
        let first = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'poster.coverPercent.'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20), "No percentages on the covers:\n\(app.debugDescription)")
        sleep(1)
        let percents = drawn("poster.coverPercent.")
        let formats = drawn("poster.format.")
        XCTAssertFalse(formats.isEmpty, "No format tags on the covers")
        for format in formats {
            for percent in percents {
                XCTAssertFalse(format.intersects(percent), "Format tag \(format) and percentage \(percent) overlap")
            }
        }
        let posters: [CGRect] = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'"))
            .allElementsBoundByIndex.map(\.frame)
        for tag in percents + formats {
            XCTAssertTrue(posters.contains { $0.insetBy(dx: -1, dy: -1).contains(tag) }, "Tag \(tag) isn't on a cover")
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Cover tags on Home"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The frames on screen of the elements whose identifier starts with
    /// `prefix`.
    private func drawn(_ prefix: String) -> [CGRect] {
        let window: CGRect = app.windows.firstMatch.frame
        return app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .allElementsBoundByIndex.map(\.frame)
            .filter { $0.width > 1 && $0.height > 1 && window.contains(CGPoint(x: $0.midX, y: $0.midY)) }
    }
}
