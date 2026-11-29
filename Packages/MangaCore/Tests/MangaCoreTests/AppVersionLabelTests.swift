import XCTest
@testable import MangaCore

final class AppVersionLabelTests: XCTestCase {
    func testFullLabel() {
        XCTAssertEqual(AppVersionLabel.text(version: "0.1.0", build: "12", commit: "abc1234"),
                       "Version 0.1.0 (12) · abc1234")
    }

    func testMissingPartsAreLeftOut() {
        XCTAssertEqual(AppVersionLabel.text(version: "0.1.0", build: "1", commit: ""), "Version 0.1.0 (1)")
        XCTAssertEqual(AppVersionLabel.text(version: nil, build: nil, commit: nil), "Version unknown")
        // An unexpanded build setting never shows.
        XCTAssertEqual(AppVersionLabel.text(version: "1.0", build: "$(CURRENT_PROJECT_VERSION)", commit: "$(MR_GIT_COMMIT)"),
                       "Version 1.0")
    }

    func testFromInfoDictionary() {
        let info: [String: Any] = ["CFBundleShortVersionString": "2.0", "CFBundleVersion": "7", "MRGitCommit": "d1a1adc+"]
        XCTAssertEqual(AppVersionLabel.text(info: info), "Version 2.0 (7) · d1a1adc+")
    }
}
