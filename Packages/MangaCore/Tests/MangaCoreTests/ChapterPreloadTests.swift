import XCTest
@testable import MangaCore

/// The rules behind chapter preloading (docs/PRELOADING.md): which
/// chapters are kept, the page order and how much of the next chapter loads.
final class ChapterPreloadTests: XCTestCase {
    private func ch(_ n: Int) -> ChapterCacheKey { ChapterCacheKey(serverID: "s", chapterID: "c\(n)") }

    // MARK: Retention: kept until 3 other chapters are opened

    func testChapterIsKeptUntilThreeOtherChaptersAreOpened() {
        var r = ChapterRetention()
        XCTAssertEqual(r.open(ch(1)), [])
        XCTAssertEqual(r.open(ch(2)), [])
        XCTAssertEqual(r.open(ch(3)), [])
        XCTAssertTrue(r.contains(ch(1)), "two others opened: still kept")
        XCTAssertEqual(r.open(ch(4)), [ch(1)], "the third other chapter pushes it out")
        XCTAssertEqual(r.kept, [ch(4), ch(3), ch(2)])
        XCTAssertEqual(r.open(ch(5)), [ch(2)])
    }

    func testReopeningAChapterRestartsItsCount() {
        var r = ChapterRetention()
        r.open(ch(1)); r.open(ch(2)); r.open(ch(1))
        r.open(ch(3))
        XCTAssertEqual(r.open(ch(4)), [ch(2)], "1 was opened again after 2, so 2 goes first")
        XCTAssertTrue(r.contains(ch(1)))
        XCTAssertEqual(r.open(ch(5)), [ch(1)], "3, 4 and 5 opened since 1")
    }

    func testOpeningTheSameChapterAgainEvictsNothing() {
        var r = ChapterRetention()
        r.open(ch(1)); r.open(ch(2)); r.open(ch(3))
        XCTAssertEqual(r.open(ch(3)), [])
        XCTAssertEqual(r.open(ch(3)), [])
        XCTAssertEqual(r.kept, [ch(3), ch(2), ch(1)])
    }

    func testUpcomingChapterDoesNotCountAsOpened() {
        var r = ChapterRetention()
        r.open(ch(1)); r.open(ch(2)); r.open(ch(3))
        XCTAssertEqual(r.setUpcoming(ch(4)), [])
        XCTAssertTrue(r.contains(ch(1)), "preloading the next chapter pushes nothing out")
        XCTAssertEqual(r.kept, [ch(3), ch(2), ch(1), ch(4)])
        // Moving into it counts.
        XCTAssertEqual(r.open(ch(4)), [ch(1)])
        XCTAssertNil(r.upcoming)
        XCTAssertEqual(r.current, ch(4))
    }

    func testUpcomingChapterIsDroppedWhenAnotherChapterOpens() {
        var r = ChapterRetention()
        r.open(ch(1))
        r.setUpcoming(ch(2))
        XCTAssertEqual(r.open(ch(1)), [], "reopening the open chapter keeps the next one")
        XCTAssertEqual(r.upcoming, ch(2))
        XCTAssertEqual(r.open(ch(7)), [ch(2)], "jumped elsewhere: the preloaded next chapter goes")
        XCTAssertNil(r.upcoming)
    }

    func testNewUpcomingReplacesTheOldOne() {
        var r = ChapterRetention()
        r.open(ch(1))
        r.setUpcoming(ch(2))
        XCTAssertEqual(r.setUpcoming(ch(3)), [ch(2)])
        XCTAssertEqual(r.setUpcoming(ch(1)), [], "an opened chapter is already kept")
        XCTAssertEqual(r.upcoming, ch(3))
    }

    func testEvictionForSpaceOnlyMakesRoomForTheOpenChapter() {
        var r = ChapterRetention()
        r.open(ch(1)); r.open(ch(2)); r.open(ch(3))
        r.setUpcoming(ch(4))
        XCTAssertEqual(r.evictionCandidate(toMakeRoomFor: ch(3)), ch(1), "oldest first")
        XCTAssertNil(r.evictionCandidate(toMakeRoomFor: ch(4)), "the next chapter never pushes out read ones")
        XCTAssertNil(r.evictionCandidate(toMakeRoomFor: ch(2)))
        r.remove(ch(1)); r.remove(ch(2))
        XCTAssertEqual(r.evictionCandidate(toMakeRoomFor: ch(3)), ch(4), "then the next chapter")
        r.remove(ch(4))
        XCTAssertNil(r.evictionCandidate(toMakeRoomFor: ch(3)))
    }

    func testRetentionRoundTripsThroughJSON() throws {
        var r = ChapterRetention()
        r.open(ch(1)); r.open(ch(2)); r.setUpcoming(ch(3))
        let back = try JSONDecoder().decode(ChapterRetention.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back, r)
    }

    // MARK: Order

    func testOrderStartsOnScreenAndMostlyGoesAhead() {
        XCTAssertEqual(PreloadOrder.pages(from: 4, count: 10), [4, 5, 6, 7, 3, 8, 9, 2, 1, 0])
        XCTAssertEqual(PreloadOrder.pages(from: 0, count: 4), [0, 1, 2, 3])
        XCTAssertEqual(PreloadOrder.pages(from: 3, count: 4), [3, 2, 1, 0])
        XCTAssertEqual(PreloadOrder.pages(from: 9, count: 4), [3, 2, 1, 0], "clamped")
        XCTAssertEqual(PreloadOrder.pages(from: 0, count: 0), [])
        XCTAssertEqual(Set(PreloadOrder.pages(from: 17, count: 40)), Set(0..<40))
    }

    // MARK: Plan

    func testNextChapterStartsAtSeventyPercent() {
        XCTAssertFalse(PreloadPlan.shouldPreloadNext(page: 5, count: 10), "6 of 10")
        XCTAssertTrue(PreloadPlan.shouldPreloadNext(page: 6, count: 10), "7 of 10")
        XCTAssertTrue(PreloadPlan.shouldPreloadNext(page: 4, count: 6), "5 of 6")
        XCTAssertFalse(PreloadPlan.shouldPreloadNext(page: 3, count: 6), "4 of 6 is 67%")
        XCTAssertFalse(PreloadPlan.shouldPreloadNext(page: 0, count: 0))
    }

    func testNextChapterDepthAdaptsToConditions() {
        let fine = PreloadConditions()
        XCTAssertEqual(PreloadPlan.nextChapterPages(count: 30, conditions: fine, averagePageBytes: 500_000,
                                                    freeBytes: 100_000_000), 30, "everything fits")
        XCTAssertEqual(PreloadPlan.nextChapterPages(count: 30, conditions: fine, averagePageBytes: nil,
                                                    freeBytes: 0), 30, "no estimate yet")
        XCTAssertEqual(PreloadPlan.nextChapterPages(count: 30, conditions: fine, averagePageBytes: 1_000_000,
                                                    freeBytes: 10_000_000), 10, "as many as fit")
        XCTAssertEqual(PreloadPlan.nextChapterPages(count: 30, conditions: fine, averagePageBytes: 1_000_000,
                                                    freeBytes: 0), 4, "never fewer than the opening pages")
        for limited in [PreloadConditions(isExpensive: true), PreloadConditions(isLowPowerMode: true),
                        PreloadConditions(isHot: true), PreloadConditions(hadRecentMemoryWarning: true)] {
            XCTAssertEqual(PreloadPlan.nextChapterPages(count: 30, conditions: limited, averagePageBytes: 1,
                                                        freeBytes: .max), 4)
        }
        XCTAssertEqual(PreloadPlan.nextChapterPages(count: 2, conditions: PreloadConditions(isExpensive: true),
                                                    averagePageBytes: nil, freeBytes: 0), 2)
        XCTAssertEqual(PreloadPlan.nextChapterPages(count: 30, conditions: PreloadConditions(isConstrained: true),
                                                    averagePageBytes: nil, freeBytes: .max), 0, "Low Data Mode")
        XCTAssertFalse(PreloadPlan.preloadsOpenChapter(PreloadConditions(isConstrained: true)))
        XCTAssertTrue(PreloadPlan.preloadsOpenChapter(PreloadConditions(isExpensive: true)))
    }

    // MARK: Settings

    func testSettingsDefaultOnAndDecodeTolerantly() throws {
        XCTAssertEqual(ChapterPreloadSettings(), ChapterPreloadSettings(enabled: true, cacheLimitMB: 500))
        let empty = try JSONDecoder().decode(ChapterPreloadSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, ChapterPreloadSettings())
        let odd = try JSONDecoder().decode(ChapterPreloadSettings.self,
                                           from: Data(#"{"enabled":"yes","cacheLimitMB":-3}"#.utf8))
        XCTAssertEqual(odd, ChapterPreloadSettings())
        let defaults = UserDefaults(suiteName: "ChapterPreloadTests-\(UUID().uuidString)")!
        ChapterPreloadSettings(enabled: false, cacheLimitMB: 1000).save(to: defaults)
        XCTAssertEqual(ChapterPreloadSettings.load(from: defaults), ChapterPreloadSettings(enabled: false, cacheLimitMB: 1000))
        XCTAssertEqual(ChapterPreloadSettings.label(forLimit: 2000), "2 GB")
        XCTAssertEqual(ChapterPreloadSettings.label(forLimit: 250), "250 MB")
    }
}
