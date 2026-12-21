import XCTest
@testable import MangaCore

final class PicturePresetTests: XCTestCase {
    func testSaveReplacesByNameAndDeleteKeepsStarters() {
        var state = AppState.initial()
        let profile = state.activeProfileID!
        state.savePicturePreset(name: " Soft ", picture: PictureSettings(contrast: 0.8), profile: profile)
        state.savePicturePreset(name: "soft", picture: PictureSettings(contrast: 1.3), profile: profile)
        state.savePicturePreset(name: "  ", picture: .default, profile: profile)
        let presets = state.picturePresets(profile: profile)
        XCTAssertEqual(presets.map(\.name), ["Old Scan", "Night", "Soft"])
        XCTAssertEqual(presets.last?.picture.contrast, 1.3)

        state.setPicturePresets(presets.filter { $0.name != "Soft" }, profile: profile)
        XCTAssertEqual(state.picturePresets(profile: profile).map(\.name), ["Old Scan", "Night"])
        XCTAssertTrue(state.profileData[profile.uuidString]!.picturePresets.isEmpty)
    }

    func testApplyCopiesValuesAndMatchesIgnoringHiddenBrightness() {
        let night = PicturePreset.builtIn[1]
        let current = PictureSettings(brightness: -0.2, sharpen: .high)
        let touch = night.applied(to: current, keepsBrightness: true)
        XCTAssertEqual(touch.brightness, -0.2)
        XCTAssertEqual(touch.color, .inverted)
        XCTAssertEqual(touch.sharpen, .off)
        XCTAssertEqual(night.applied(to: current, keepsBrightness: false).brightness, 0)
        XCTAssertEqual(PicturePreset.matching(touch, in: PicturePreset.builtIn, ignoresBrightness: true)?.id, night.id)
        XCTAssertNil(PicturePreset.matching(touch, in: PicturePreset.builtIn, ignoresBrightness: false))
    }
}
