import XCTest
@testable import MangaCore

final class FavoriteUpdatesTests: XCTestCase {
    private let day: TimeInterval = 86_400
    private let favorited = Date(timeIntervalSince1970: 1_760_000_000)
    private let ref = SeriesRef(serverID: UUID(), seriesID: "1")
    private var state = AppState.initial()
    private var profile: UUID { state.profiles[0].id }

    override func setUp() {
        state = .initial()
        state.addServer(ServerConfig(id: ref.serverID, kind: .suwayomi, name: "S", baseURL: URL(string: "http://s.local")!))
        state.setFavorite(SeriesSummary(ref: ref, title: "Fern Stair", coverURL: nil), true, profile: profile, now: favorited)
    }

    /// A chapter that arrived `days` after the series was favorited.
    private func chapter(_ n: Double, days: Double, read: Bool = false, group: String? = nil, id: String? = nil) -> Chapter {
        Chapter(id: id ?? "c\(n)", seriesRef: ref, title: "Chapter \(n)", number: n, pageCount: 10, isRead: read,
                group: group, chapterNumber: n, addedAt: favorited.addingTimeInterval(days * day))
    }

    /// Loads `chapters` on `day` and returns the favorite's row.
    @discardableResult
    private func load(_ chapters: [Chapter], onDay d: Double) -> FavoriteUpdate? {
        let detail = SeriesDetail(summary: SeriesSummary(ref: ref, title: "Fern Stair", coverURL: nil), synopsis: nil,
                                  authors: [], genres: [], status: nil, chapters: chapters)
        let now = favorited.addingTimeInterval(d * day)
        state.updateFavorite(from: detail, profile: profile, now: now)
        return state.favoriteUpdates(profile: profile, now: now).first
    }

    func testOnlyUnreadArrivalsSinceFavoriting() throws {
        XCTAssertNil(load([chapter(1, days: -9), chapter(2, days: -1)], onDay: 0), "the back catalogue isn't new")
        let row = try XCTUnwrap(load([chapter(1, days: -9), chapter(2, days: -1), chapter(3, days: 1, read: true),
                                      chapter(4, days: 2), chapter(5, days: 3)], onDay: 4))
        XCTAssertEqual(row.chapters.map(\.number), [4, 5])
        XCTAssertEqual(row.summaryLine, "2 new · Ch. 4–5")
        XCTAssertEqual(row.newestArrival, favorited.addingTimeInterval(3 * day))
        XCTAssertTrue(row.nextIsNew)
    }

    func testBehindPointsAtTheNextUnread() throws {
        let row = try XCTUnwrap(load([chapter(1, days: -9, read: true), chapter(2, days: -1), chapter(3, days: 1)], onDay: 2))
        XCTAssertEqual(row.next?.number, 2)
        XCTAssertEqual(row.nextLine, "Next for you: Ch. 2")
        XCTAssertEqual(state.favoriteUpdate(of: ref, profile: profile, now: favorited.addingTimeInterval(2 * day)), row)
        XCTAssertFalse(row.nextIsNew)
    }

    func testReadingAndTimeTakeChaptersOut() {
        load([chapter(1, days: -9), chapter(2, days: 1), chapter(3, days: 20)], onDay: 20)
        XCTAssertEqual(state.favoriteUpdates(profile: profile, now: favorited.addingTimeInterval(32 * day)).first?.chapters.map(\.number), [3],
                       "after 30 days it is no longer new")
        state.markRead(ref, chapterIDs: ["c3.0"], profile: profile)
        XCTAssertEqual(state.favoriteUpdates(profile: profile, now: favorited.addingTimeInterval(21 * day)).first?.chapters.map(\.number), [2])
    }

    func testARebuiltLibraryStartsAfresh() {
        load([chapter(1, days: -9), chapter(2, days: -1)], onDay: 0)
        let rebuilt = [chapter(1, days: 5), chapter(2, days: 5), chapter(3, days: 5)]
        XCTAssertNil(load(rebuilt, onDay: 6))
        XCTAssertEqual(load(rebuilt + [chapter(4, days: 7)], onDay: 8)?.chapters.map(\.number), [4])
    }

    /// Old chapters the server has no dates for are still from before.
    func testAnUndatedChapterIsNotARebuiltLibrary() {
        var old = chapter(1, days: -9)
        old.addedAt = nil
        XCTAssertEqual(load([old, chapter(2, days: 1)], onDay: 2)?.chapters.map(\.number), [2])
    }

    func testTwoTeamsReleasesCountOnce() {
        let old = [chapter(1, days: -9, group: "A"), chapter(2, days: -8, read: true, group: "A")]
        let late = chapter(2, days: 1, group: "B", id: "2B")
        XCTAssertNil(load(old + [late], onDay: 2), "a second release of a chapter that was read")
        let both = [chapter(3, days: 1, group: "B", id: "3B"), chapter(3, days: 2, group: "A", id: "3A")]
        XCTAssertEqual(load(old + both, onDay: 3)?.chapters.map(\.id), ["3B"])
        state.setReleaseGroup("A", for: ref, profile: profile)
        XCTAssertEqual(load(old + both, onDay: 3)?.chapters.map(\.id), ["3A"], "the release the series follows")
    }

    /// A season that starts again at 1 is not a second release.
    func testRestartedNumbersFromOneTeamAreNew() {
        let row = load([chapter(1, days: -9, read: true, group: "A"), chapter(1, days: 1, group: "A", id: "s2")], onDay: 2)
        XCTAssertEqual(row?.chapters.map(\.id), ["s2"])
    }
}
