import XCTest
@testable import MangaCore

final class ReadingPaceTests: XCTestCase {
    func testNoPaceUntilEnoughSamples() {
        var pace = ReadingPace()
        for _ in 0..<(ReadingPace.samplesNeeded - 1) { pace.add(seconds: 20) }
        XCTAssertNil(pace.secondsPerPage)
        pace.add(seconds: 20)
        XCTAssertEqual(pace.secondsPerPage, 20)
    }

    func testSkimmingAndWalkingAwayAreNotSamples() {
        var pace = ReadingPace()
        XCTAssertFalse(pace.add(seconds: 0.4))
        XCTAssertFalse(pace.add(seconds: 400))
        XCTAssertFalse(pace.add(seconds: .infinity))
        XCTAssertFalse(pace.add(seconds: 10, pages: 0))
        XCTAssertTrue(pace.samples.isEmpty)
        // A spread is two pages: 1.6 s on it is 0.8 s a page, skimming.
        XCTAssertFalse(pace.add(seconds: 1.6, pages: 2))
        XCTAssertTrue(pace.add(seconds: 30, pages: 2))
        XCTAssertEqual(pace.samples, [15])
    }

    func testPaceIsTheMedianSoOnePauseDoesNotMoveIt() {
        var pace = ReadingPace()
        for s in [10.0, 12, 11, 170, 9] { pace.add(seconds: s) }
        XCTAssertEqual(pace.secondsPerPage, 11)
        pace.add(seconds: 13)
        XCTAssertEqual(pace.secondsPerPage, 11.5)
    }

    func testOnlyTheLatestSamplesAreKept() {
        var pace = ReadingPace()
        for _ in 0..<ReadingPace.samplesKept { pace.add(seconds: 60) }
        for _ in 0..<ReadingPace.samplesKept { pace.add(seconds: 5) }
        XCTAssertEqual(pace.samples.count, ReadingPace.samplesKept)
        XCTAssertEqual(pace.secondsPerPage, 5)
    }

    func testDecodingDropsBadSamples() throws {
        let data = Data(#"{"samples":[0.2,8,9000,12]}"#.utf8)
        let pace = try JSONDecoder().decode(ReadingPace.self, from: data)
        XCTAssertEqual(ReadingPace(samples: pace.samples).samples, [8, 12])
    }

    // MARK: Time left

    func testMinutesRoundUpAndNeverShowZero() {
        XCTAssertEqual(TimeLeft.minutes(pagesLeft: 1, secondsPerPage: 5), 1)
        XCTAssertEqual(TimeLeft.minutes(pagesLeft: 12, secondsPerPage: 30), 6)
        XCTAssertEqual(TimeLeft.minutes(pagesLeft: 13, secondsPerPage: 30), 7)
    }

    func testNothingLeftOrNoPaceShowsNothing() {
        XCTAssertNil(TimeLeft.minutes(pagesLeft: 0, secondsPerPage: 30))
        XCTAssertNil(TimeLeft.minutes(pagesLeft: 10, secondsPerPage: nil))
        XCTAssertNil(TimeLeft.minutes(pagesLeft: 10, secondsPerPage: 0))
    }

    func testLabels() {
        XCTAssertEqual(TimeLeft.label(minutes: 1), "1 min left")
        XCTAssertEqual(TimeLeft.label(minutes: 6), "6 min left")
        XCTAssertEqual(TimeLeft.label(minutes: 59), "59 min left")
        XCTAssertEqual(TimeLeft.label(minutes: 60), "1 hr left")
        XCTAssertEqual(TimeLeft.label(minutes: 68), "1 hr 10 min left")
        XCTAssertEqual(TimeLeft.label(minutes: 122), "2 hr left")
        XCTAssertEqual(TimeLeft.spokenLabel(minutes: 1), "About 1 minute left in this chapter")
        XCTAssertEqual(TimeLeft.spokenLabel(minutes: 6), "About 6 minutes left in this chapter")
        XCTAssertEqual(TimeLeft.spokenLabel(minutes: 60), "About 1 hour left in this chapter")
        XCTAssertEqual(TimeLeft.spokenLabel(minutes: 131), "About 2 hours 10 minutes left in this chapter")
    }

    // MARK: Dwell

    func testDwellTimesAPageAndRestarts() {
        var dwell = PageDwell()
        XCTAssertNil(dwell.take(at: 100), "nothing was being timed yet")
        XCTAssertEqual(dwell.take(at: 112), 12)
        XCTAssertEqual(dwell.take(at: 120), 8)
    }

    func testDwellStopsWhileSomethingIsInFront() {
        var dwell = PageDwell()
        dwell.start(at: 0)
        dwell.pause(at: 10)      // options open
        dwell.pause(at: 12)      // and the app goes to the background
        dwell.resume(at: 50)
        XCTAssertEqual(dwell.elapsed(at: 60), 10)
        dwell.resume(at: 60)
        XCTAssertEqual(dwell.take(at: 65), 15)
    }

    func testDwellStartedWhilePausedCountsFromResume() {
        var dwell = PageDwell()
        dwell.pause(at: 0)
        dwell.start(at: 5)
        dwell.resume(at: 20)
        XCTAssertEqual(dwell.take(at: 27), 7)
    }

    func testResetForgetsThePage() {
        var dwell = PageDwell()
        dwell.start(at: 0)
        dwell.reset()
        XCTAssertNil(dwell.take(at: 30))
        XCTAssertEqual(dwell.take(at: 40), 10)
        dwell.resume(at: 41)     // an unmatched resume is ignored
        XCTAssertEqual(dwell.take(at: 45), 5)
    }

    // MARK: Book

    func testSeriesUsesItsOwnPaceOnceItHasOne() {
        var book = ReadingPaceBook()
        let a = ReadingPaceBook.key(serverID: UUID(), seriesID: "a")
        let b = ReadingPaceBook.key(serverID: UUID(), seriesID: "b")
        for _ in 0..<ReadingPaceBook.overallSamplesNeeded {
            book.add(seconds: 20, pages: 1, series: a, mode: .paged, now: 1)
        }
        XCTAssertEqual(book.secondsPerPage(series: a, mode: .paged), 20)
        // A new series borrows the profile's pace in that mode...
        XCTAssertEqual(book.secondsPerPage(series: b, mode: .paged), 20)
        // ...but not across modes: a vertical strip reads differently.
        XCTAssertNil(book.secondsPerPage(series: b, mode: .webtoon))
        for _ in 0..<ReadingPace.samplesNeeded {
            book.add(seconds: 6, pages: 1, series: b, mode: .paged, now: 2)
        }
        XCTAssertEqual(book.secondsPerPage(series: b, mode: .paged), 6)
        XCTAssertEqual(book.secondsPerPage(series: a, mode: .paged), 20)
    }

    func testOverallPaceNeedsMoreSamplesThanASeries() {
        var book = ReadingPaceBook()
        for i in 0..<(ReadingPaceBook.overallSamplesNeeded - 1) {
            // Spread over series so none has a pace of its own.
            book.add(seconds: 20, pages: 1, series: "s\(i / 4)", mode: .paged, now: 1)
        }
        XCTAssertNil(book.secondsPerPage(series: "new", mode: .paged))
    }

    func testLeastRecentlyReadSeriesDropOff() {
        var book = ReadingPaceBook()
        for i in 0..<(ReadingPaceBook.seriesKept + 5) {
            book.add(seconds: 20, pages: 1, series: "s\(i)", mode: .paged, now: Double(i))
        }
        XCTAssertEqual(book.series.count, ReadingPaceBook.seriesKept)
        XCTAssertNil(book.series["s0"])
        XCTAssertNotNil(book.series["s\(ReadingPaceBook.seriesKept + 4)"])
    }

    func testStoreKeepsEachProfileApart() throws {
        let suite = "ReadingPaceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingPaceStore(defaults: defaults)
        let me = UUID(), other = UUID()
        var book = store.book(profile: me)
        for _ in 0..<ReadingPace.samplesNeeded {
            book.add(seconds: 14, pages: 1, series: "x", mode: .webtoon, now: 3)
        }
        store.save(book, profile: me)
        XCTAssertEqual(store.book(profile: me), book)
        XCTAssertEqual(store.book(profile: me).secondsPerPage(series: "x", mode: .webtoon), 14)
        XCTAssertEqual(store.book(profile: other), ReadingPaceBook())
        store.remove(profile: me)
        XCTAssertEqual(store.book(profile: me), ReadingPaceBook())
    }

    func testBookDecodesFromAnOlderOrBrokenShape() throws {
        let book = try JSONDecoder().decode(ReadingPaceBook.self, from: Data(#"{"series":7}"#.utf8))
        XCTAssertEqual(book, ReadingPaceBook())
    }
}
