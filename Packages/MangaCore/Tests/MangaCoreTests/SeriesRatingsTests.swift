import XCTest
@testable import MangaCore

/// Rate on the series page and Your Ratings on Stats (TESTING_GUIDE FAV-37).
final class SeriesRatingsTests: XCTestCase {
    private let server = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local")!)

    private func series(_ id: String, category: String = "1") -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil,
                      libraryID: category, categoryIDs: [category])
    }

    func testARatingChangesAndGoes() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        XCTAssertNil(state.rating(of: series("1").ref, profile: me))
        state.setRating(4, of: series("1"), profile: me)
        state.setRating(2, of: series("1"), profile: me)
        XCTAssertEqual(state.rating(of: series("1").ref, profile: me), 2)
        XCTAssertEqual(state.profileData[me.uuidString]?.ratings.count, 1, "One rating a series")
        state.setRating(nil, of: series("1"), profile: me)
        XCTAssertNil(state.rating(of: series("1").ref, profile: me))
    }

    /// Every number of stars has a bar, five first; what the profile hides
    /// or doesn't track counts in none.
    func testTheSpreadCountsOnlyWhatMayShow() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.addServer(server)
        func spread() -> [Int] { state.ratingSpread(profile: me, gates: [:]).map { Int($0.seconds) } }
        XCTAssertEqual(spread(), [])
        for (id, stars) in [("1", 5), ("2", 5), ("3", 3)] { state.setRating(stars, of: series(id), profile: me) }
        state.setRating(1, of: series("4", category: "9"), profile: me)
        XCTAssertEqual(spread(), [2, 0, 1, 0, 1])
        XCTAssertEqual(state.ratingSpread(profile: me, gates: [:]).map(\.name),
                       ["5 Stars", "4 Stars", "3 Stars", "2 Stars", "1 Star"])

        state.setHidesActivity(true, of: series("2").ref, profile: me)
        XCTAssertEqual(spread(), [1, 0, 1, 0, 1])
        var rules = state.contentRules ?? ContentRules()
        rules.setUntracked(true, category: "9", server: server.id)
        state.contentRules = rules
        XCTAssertEqual(spread(), [1, 0, 1, 0, 0])
    }

    /// A backup carries ratings, without the login a cover's address may
    /// hold; of two for one series the last one given stays.
    func testRatingsTravelAndTheLastOneStays() {
        var source = AppState.initial()
        let me = source.activeProfile!.id
        source.addServer(server)
        var rated = series("1")
        rated.coverURL = URL(string: "http://me:secret@kavita.local/cover/1")
        source.setRating(4, of: rated, profile: me)
        let records = SyncMapper.payloads(from: source).map { key, item in
            SyncRecord(key: key, kind: item.kind, payload: item.payload, modifiedAt: Date(), deviceID: "t")
        }
        var target = AppState()
        SyncMapper.apply(SyncPatch(records: records), to: &target)
        XCTAssertEqual(target.rating(of: rated.ref, profile: me), 4)
        XCTAssertFalse(records.contains { String(decoding: $0.payload ?? Data(), as: UTF8.self).contains("secret") })

        let old = SeriesRating(series: rated, stars: 2, ratedAt: Date(timeIntervalSince1970: 1))
        let new = SeriesRating(series: rated, stars: 5, ratedAt: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(SeriesRating.newest([old, new]), [new])
    }

    /// A rating with stars from a newer scale stays in range; one without
    /// a series is skipped alone.
    func testDamagedRatingsCostOnlyThemselves() throws {
        let good = SeriesRating(series: series("1"), stars: 4)
        var data = ProfileData()
        data.ratings = [good]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(data)) as? [String: Any])
        var list = try XCTUnwrap(json["ratings"] as? [[String: Any]])
        var high = list[0]
        high["stars"] = 90
        list += [["stars": 3], high]
        json["ratings"] = list
        let read = try JSONDecoder().decode(ProfileData.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(read.ratings.map(\.stars), [4, 5])
    }
}
