import XCTest
@testable import MangaCore

/// Likely Next in Collection > Updates (FAV-34).
final class ReleaseRhythmTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_760_000_000)
    private let ref = SeriesRef(serverID: UUID(), seriesID: "1")

    private func day(_ n: Double) -> Date { start.addingTimeInterval(n * 86_400) }

    /// Chapters 1, 2, ... that came out on `days`.
    private func chapters(_ days: [Double]) -> [Chapter] {
        days.enumerated().map { i, d in
            Chapter(id: "c\(i)", seriesRef: ref, title: "", number: Double(i), pageCount: 1, updatedAt: day(d),
                    chapterNumber: Double(i + 1))
        }
    }

    private func rhythm(_ days: [Double], status: String? = "Ongoing") -> ReleaseRhythm? {
        ReleaseRhythm(chapters(days), status: status)
    }

    func testASteadySeriesHasAPace() throws {
        let weekly = try XCTUnwrap(rhythm([0, 7, 14, 21.5, 28]))
        XCTAssertEqual(weekly.days, 7)
        XCTAssertEqual(weekly.last, day(28))
        XCTAssertEqual(rhythm([0, 7, 14, 28, 35, 42])?.days, 7, "one week off")
        XCTAssertEqual(rhythm([0, 7, 14, 21, 28, 28.1])?.days, 7, "two at once count once")
        XCTAssertEqual(rhythm([0, 7, 14, 21, 28], status: nil)?.days, 7)
    }

    func testNoPaceWithoutASteadySeries() {
        XCTAssertNil(rhythm([0, 7, 14, 21]), "too few")
        XCTAssertNil(rhythm([0, 3, 30, 34, 70, 71.5]), "too uneven")
        XCTAssertNil(rhythm([0, 0.01, 0.02, 0.03, 0.04, 0.05]), "added in one go")
        XCTAssertNil(rhythm([0, 90, 180, 270, 360]), "too seldom")
        XCTAssertNil(rhythm([0, 7, 14, 21, 28], status: "Completed"))
        XCTAssertNil(rhythm([0, 7, 14, 21, 28], status: "On Hiatus"))
    }

    /// The source's upload date, not the day the server fetched it, and one
    /// release per chapter when two teams have it, only one with a volume.
    func testTheEarlierDateOfEachChapterCounts() {
        var list = chapters([0, 7, 14, 21, 28])
        for i in list.indices {
            list[i].addedAt = day(30)
            list[i].group = "A"
            list[i].volume = 2
        }
        list += list.map { chapter in
            var other = chapter
            other.id += "-b"
            other.group = "B"
            other.volume = nil
            other.updatedAt = chapter.updatedAt?.addingTimeInterval(3 * 86_400)
            return other
        }
        XCTAssertEqual(ReleaseRhythm(list, status: nil), rhythm([0, 7, 14, 21, 28]))
    }

    func testUpcomingIsSoonestFirstAndEndsAfterAMissedTurn() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func favorite(_ title: String, _ days: [Double]) -> Favorite {
            var f = Favorite(series: SeriesSummary(ref: SeriesRef(serverID: ref.serverID, seriesID: title), title: title, coverURL: nil))
            f.rhythm = rhythm(days)
            return f
        }
        let favorites = [favorite("Fern", [0, 7, 14, 21, 28]), favorite("Ash", [0, 5, 10, 15, 20, 25]), favorite("Oak", [0, 40])]
        func upcoming(_ d: Double) -> [UpcomingChapter] {
            AppState.initial().upcomingChapters(favorites, now: day(d), calendar: calendar)
        }
        XCTAssertEqual(upcoming(29).map(\.series.title), ["Ash", "Fern"])
        XCTAssertEqual(upcoming(29).map(\.day), [day(30), day(35)].map(calendar.startOfDay))
        XCTAssertEqual(upcoming(32).first?.day, calendar.startOfDay(for: day(32)), "late: today")
        XCTAssertEqual(upcoming(36).map(\.series.title), ["Fern"])
        XCTAssertEqual(upcoming(43), [])
    }
}
