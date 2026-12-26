import XCTest
@testable import MangaCore

final class ReaderBackgroundTests: XCTestCase {
    func testAutomaticFollowsTheAppsLook() {
        XCTAssertEqual(ReaderBackground.automatic.resolved(appIsDark: false), .white)
        XCTAssertEqual(ReaderBackground.automatic.resolved(appIsDark: true), .black)
        XCTAssertTrue(ReaderBackground.automatic.isLight(appIsDark: false))
        XCTAssertFalse(ReaderBackground.automatic.isLight(appIsDark: true))
    }

    func testFixedBackgroundsStayAsSet() {
        for dark in [false, true] {
            XCTAssertEqual(ReaderBackground.black.resolved(appIsDark: dark), .black)
            XCTAssertEqual(ReaderBackground.gray.resolved(appIsDark: dark), .gray)
            XCTAssertEqual(ReaderBackground.white.resolved(appIsDark: dark), .white)
            XCTAssertFalse(ReaderBackground.gray.isLight(appIsDark: dark), "grey is a dark page")
        }
    }

    func testNewSettingsStartOnAutomatic() {
        XCTAssertEqual(ReaderSettings().background, .automatic)
    }

    /// Settings saved before Automatic existed keep their background.
    func testSavedBackgroundsStillLoad() throws {
        for raw in ["black", "gray", "white"] {
            let decoded = try JSONDecoder().decode(ReaderBackground.self, from: Data("\"\(raw)\"".utf8))
            XCTAssertEqual(decoded.rawValue, raw)
        }
    }
}
