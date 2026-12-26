import XCTest
@testable import MangaCore

/// The always-on chapter progress bar (iPhone and iPad image readers).
final class ChapterProgressStripTests: XCTestCase {
    private let ref = SeriesRef(serverID: UUID(), seriesID: "1")

    private func chapter(_ title: String, number: Double, chapterNumber: Double? = nil) -> Chapter {
        Chapter(id: title, seriesRef: ref, title: title, number: number, pageCount: 20, chapterNumber: chapterNumber)
    }

    func testLabelPrefersServerNumberThenTitleThenVolumeThenPlace() {
        XCTAssertEqual(ChapterProgressStrip.label(for: chapter("Anything", number: 3, chapterNumber: 12), at: 0), "12")
        XCTAssertEqual(ChapterProgressStrip.label(for: chapter("x", number: 3, chapterNumber: 10.5), at: 0), "10.5")
        XCTAssertEqual(ChapterProgressStrip.label(for: chapter("Vol. 2 Ch. 14 - The Pier", number: 3), at: 0), "14")
        XCTAssertEqual(ChapterProgressStrip.label(for: chapter("Volume 5", number: 1), at: 0), "Vol. 5")
        XCTAssertEqual(ChapterProgressStrip.label(for: chapter("Vol. 2 Ch. 14", number: 3), at: 0), "14")
        XCTAssertEqual(ChapterProgressStrip.label(for: chapter("The Pier", number: 3), at: 4), "5")
        XCTAssertEqual(ChapterProgressStrip.label(for: chapter("第12話", number: 3), at: 0), "12")
    }

    func testFractionCountsThePageOnScreen() {
        XCTAssertEqual(ChapterProgressStrip.fraction(page: 0, count: 4), 0.25)
        XCTAssertEqual(ChapterProgressStrip.fraction(page: 3, count: 4), 1)
        XCTAssertEqual(ChapterProgressStrip.fraction(page: 9, count: 4), 1)
        XCTAssertEqual(ChapterProgressStrip.fraction(page: -3, count: 4), 0)
        XCTAssertEqual(ChapterProgressStrip.fraction(page: 0, count: 0), 0)
    }

    func testContentIsTheChapterAndItsFill() {
        let chapters = [chapter("Chapter 1", number: 1), chapter("Chapter 2", number: 2)]
        XCTAssertEqual(ChapterProgressStrip.content(chapters: chapters, index: 0, lastVisiblePage: 9, pageCount: 20),
                       .init(current: "1", fraction: 0.5))
        XCTAssertEqual(ChapterProgressStrip.content(chapters: chapters, index: 1, lastVisiblePage: 19, pageCount: 20),
                       .init(current: "2", fraction: 1))
        XCTAssertNil(ChapterProgressStrip.content(chapters: chapters, index: 0, lastVisiblePage: 0, pageCount: 0))
        XCTAssertNil(ChapterProgressStrip.content(chapters: chapters, index: nil, lastVisiblePage: 0, pageCount: 20))
    }

    /// It and the controls never show together, and it hides for
    /// anything else that is up.
    func testShowsOnlyWhileNothingElseIsUp() {
        func shows(enabled: Bool = true, controls: Bool = false, menu: Bool = false, annotating: Bool = false,
                   loaded: Bool = true, endCard: Bool = false, tutorial: Bool = false) -> Bool {
            ChapterProgressStrip.shows(enabled: enabled, controlsVisible: controls, menuOpen: menu,
                                       annotating: annotating, loaded: loaded, onEndCard: endCard, tutorial: tutorial)
        }
        XCTAssertTrue(shows())
        XCTAssertFalse(shows(enabled: false))
        XCTAssertFalse(shows(controls: true))
        XCTAssertFalse(shows(menu: true))
        XCTAssertFalse(shows(annotating: true))
        XCTAssertFalse(shows(loaded: false))
        XCTAssertFalse(shows(endCard: true))
        XCTAssertFalse(shows(tutorial: true))
    }

    /// On by default, a saved off stays off, and it's a touch-screen row
    /// in Page Display (not on Apple TV).
    func testSettingDefaultsOnAndLivesInDisplay() throws {
        XCTAssertTrue(ReaderSettings.default.showsProgressStrip)
        XCTAssertTrue(ReaderSettings.webtoonDefault.showsProgressStrip)
        XCTAssertTrue(try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"layout":"single"}"#.utf8)).showsProgressStrip)
        let off = ReaderSettings(showsProgressStrip: false)
        XCTAssertFalse(try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(off)).showsProgressStrip)
        XCTAssertTrue(ReaderMenuItem.progressStrip.differs(off, from: .default))
        XCTAssertFalse(ReaderMenuItem.progressStrip.differs(.default, from: .default))
        XCTAssertTrue(ReaderMenuOptions.items(for: .default, touch: true).contains(.progressStrip))
        XCTAssertTrue(ReaderMenuOptions.items(for: .webtoonDefault, touch: true).contains(.progressStrip))
        // Apple TV has no bar, so no row (John, 2026-12-16).
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.progressStrip))
        let plan = ReaderMenuOptions.plan(for: .default, touch: true)
        XCTAssertTrue(plan.groups.first { $0.group == .display }?.items.contains(.progressStrip) == true)
    }
}
