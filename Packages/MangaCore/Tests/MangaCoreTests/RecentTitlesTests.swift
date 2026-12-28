import XCTest
@testable import MangaCore

final class RecentTitlesTests: XCTestCase {
    private let ref = SeriesRef(serverID: UUID(), seriesID: "2")
    private let profile = UUID()

    private func target(_ chapter: String?) -> ContinueTarget {
        ContinueTarget(series: SeriesSummary(ref: ref, title: "Harbor Chronicles 2", coverURL: nil), chapterID: chapter, page: nil)
    }

    private func chapter(_ title: String) -> Chapter { Chapter(id: "3", seriesRef: ref, title: title, number: 3, pageCount: 20) }

    func testTheChapterIsNamedOnlyWhereItOpensAgain() {
        var titles = RecentTitles()
        XCTAssertEqual(titles.label(target("3"), profile: profile), "Harbor Chronicles 2")
        titles.opened(chapter("Chapter 3"), of: ref, profile: profile)
        XCTAssertEqual(titles.label(target("3"), profile: profile), "Harbor Chronicles 2, Chapter 3")
        XCTAssertEqual(titles.label(target("4"), profile: profile), "Harbor Chronicles 2", "read on with another device")
        XCTAssertEqual(titles.label(target(nil), profile: profile), "Harbor Chronicles 2", "finished")
        XCTAssertEqual(titles.label(target("3"), profile: UUID()), "Harbor Chronicles 2", "another profile")
        titles.opened(chapter("Harbor Chronicles 2"), of: ref, profile: profile)
        XCTAssertEqual(titles.label(target("3"), profile: profile), "Harbor Chronicles 2", "a book named as its series")
    }

    func testTitlesGoWithHistory() throws {
        var titles = RecentTitles()
        titles.opened(chapter("Chapter 3"), of: ref, profile: profile)
        titles = try JSONDecoder().decode(RecentTitles.self, from: JSONEncoder().encode(titles))
        titles.keep([profile: [ref]])
        XCTAssertEqual(titles.label(target("3"), profile: profile), "Harbor Chronicles 2, Chapter 3")
        titles.keep([profile: []])
        XCTAssertEqual(titles, RecentTitles())
        titles.opened(chapter("Chapter 3"), of: ref, profile: profile)
        titles.keep([:])
        XCTAssertEqual(titles, RecentTitles(), "the profile is gone")
    }
}
