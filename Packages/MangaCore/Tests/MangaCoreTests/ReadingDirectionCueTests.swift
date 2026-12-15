import XCTest
@testable import MangaCore

/// The arrow shown when a book opens (`ReaderSettings.showsDirectionCue`,
/// `directionCue`).
final class ReadingDirectionCueTests: XCTestCase {
    func testPointsTheWayTheBookReads() {
        XCTAssertEqual(ReaderSettings(mode: .paged, direction: .rightToLeft).directionCue, .left)
        XCTAssertEqual(ReaderSettings(mode: .paged, direction: .leftToRight).directionCue, .right)
        XCTAssertEqual(ReaderSettings(mode: .webtoon, direction: .rightToLeft).directionCue, .down)
        XCTAssertEqual(ReaderSettings.webtoonDefault.directionCue, .down)
        XCTAssertEqual(ReadingDirectionCue.left.label, "Reads right to left")
        XCTAssertEqual(ReadingDirectionCue.down.systemImage, "arrow.down")
    }

    func testOnByDefaultAndOlderSettingsTurnItOn() throws {
        XCTAssertTrue(ReaderSettings.default.showsDirectionCue)
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"direction":"leftToRight"}"#.utf8))
        XCTAssertTrue(old.showsDirectionCue)
        let garbage = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"showsDirectionCue":"maybe"}"#.utf8))
        XCTAssertTrue(garbage.showsDirectionCue)
    }

    func testSavedPerSeriesAndRoundTrips() throws {
        let off = ReaderSettings.default.with(\.showsDirectionCue, false)
        XCTAssertNotEqual(off, .default, "a series that turned it off differs from the default (Reset to Default)")
        let decoded = try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(off))
        XCTAssertFalse(decoded.showsDirectionCue)
    }

    func testMenuRowInEveryModeAfterTheSharedRows() {
        let paged = ReaderMenuOptions.items(for: .default)
        // The progress bar, then the paged reader's Timer Border, follow the arrow.
        XCTAssertEqual(Array(paged.suffix(3)), [.directionCue, .progressStrip, .pageTimerBorder])
        let webtoon = ReaderMenuOptions.items(for: .webtoonDefault)
        XCTAssertEqual(Array(webtoon.suffix(2)), [.directionCue, .progressStrip])
        let touch = ReaderMenuOptions.items(for: .default, touch: true)
        // Touch screens group their rows: the arrow is with Display.
        let display = ReaderMenuOptions.touchSections(for: .default).first { $0.section == .display }
        XCTAssertEqual(display?.items.contains(.directionCue), true)
        XCTAssertEqual(touch.filter { $0 == .directionCue }.count, 1)
    }
}
