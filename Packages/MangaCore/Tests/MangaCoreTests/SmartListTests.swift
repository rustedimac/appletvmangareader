import XCTest
@testable import MangaCore

/// Smart lists: a list with rules shows the profile's Favorites that match,
/// judged on the details saved with each favorite.
final class SmartListTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    /// One profile with three favorites (saved details below) and one
    /// series that isn't a favorite.
    private func fixture() -> (state: AppState, me: UUID, series: [SeriesSummary]) {
        var state = SyncFixtures.populated()
        let server = state.servers[0].id
        let me = state.activeProfile!.id
        let series = ["Star Harbor", "Paper Comet", "Quiet Orchard", "Amber Tide"].enumerated().map {
            SyncFixtures.series(server, "\($0.offset + 1)", $0.element)
        }
        let facts = [
            SeriesFacts(authors: ["Mira Okafor"], genres: ["Mystery", "Drama"], language: "English", rating: 4.5),
            SeriesFacts(authors: ["Tomás Reyes"], genres: ["Comedy", "Romance"], language: "Japanese", rating: 3),
            SeriesFacts(authors: ["Mira Okafor"], genres: ["Mystery", "Horror"], language: "English"),
        ]
        state.profileData[me.uuidString]!.favorites = (0..<3).map {
            Favorite(series: series[$0], addedAt: at(Double($0)), unreadChapters: $0 * 2, facts: facts[$0])
        }
        return (state, me, series)
    }

    private func titles(_ s: AppState, _ list: UUID, _ me: UUID) -> [String] {
        s.sorted(s.visibleReadingListEntries(list, profile: me), list: list, profile: me).map(\.series.title)
    }

    func testASmartListShowsTheFavoritesThatMatch() throws {
        var (s, me, _) = fixture()
        let mystery = try XCTUnwrap(s.createSmartList(named: "Mysteries", rules: .genres(including: ["mystery"]),
                                                      sort: ReadingListSort(key: .title, ascending: true),
                                                      profile: me, now: t0))
        XCTAssertTrue(mystery.isSmart)
        XCTAssertEqual(titles(s, mystery.id, me), ["Quiet Orchard", "Star Harbor"])

        // Genres in and out, like Search's filter.
        let noHorror = try XCTUnwrap(s.createSmartList(named: "No Horror",
                                                       rules: .genres(including: ["Mystery", "Comedy"], excluding: ["Horror"]),
                                                       profile: me, now: at(1)))
        XCTAssertEqual(Set(titles(s, noHorror.id, me)), ["Star Harbor", "Paper Comet"])
        XCTAssertNil(s.createSmartList(named: "mysteries", rules: SmartListRules(), profile: me), "names are unique")
    }

    /// Kavita lists a series' unread pages: they aren't chapters.
    func testUnreadPagesOfAFavoriteArentChapters() throws {
        var (s, me, series) = fixture()
        var new = series[0]
        new.ref.seriesID = "pages"
        (new.title, new.pageCount, new.pagesRead, new.unreadCount, new.unreadChapters) = ("Never Refreshed", 1200, 0, 1200, nil)
        s.setFavorite(new, true, profile: me, now: t0)
        let list = try XCTUnwrap(s.createSmartList(named: "Unread", rules: SmartListRules(rules: [SmartListRule(field: .unread, comparison: .atLeast, number: 2)]),
                                                   profile: me, now: t0))
        XCTAssertEqual(Set(titles(s, list.id, me)), ["Quiet Orchard", "Paper Comet"])
        // Known chapters count.
        new.unreadChapters = 9
        s.setFavorite(new, false, profile: me, now: at(1))
        s.setFavorite(new, true, profile: me, now: at(2))
        XCTAssertEqual(s.visibleReadingListEntries(list.id, profile: me).first { $0.series.ref == new.ref }?.unreadChapters, 9)
    }

    func testRulesLimitAndAnyMatch() throws {
        var (s, me, _) = fixture()
        let rules = SmartListRules(match: .any, rules: [
            SmartListRule(field: .rating, comparison: .atLeast, number: 4),
            SmartListRule(field: .language, values: ["japanese"]),
        ])
        let list = try XCTUnwrap(s.createSmartList(named: "Picks", rules: rules,
                                                   sort: ReadingListSort(key: .title, ascending: false),
                                                   profile: me, now: t0))
        XCTAssertEqual(titles(s, list.id, me), ["Star Harbor", "Paper Comet"])

        var limited = rules
        limited.limit = 1
        s.setSmartListRules(limited, list: list.id, profile: me, now: at(5))
        XCTAssertEqual(titles(s, list.id, me), ["Star Harbor"], "the limit keeps the first in the list's sort")
        XCTAssertEqual(s.readingList(list.id, profile: me)?.modifiedAt, at(5))

        // Unread chapters come from the favorite.
        s.setSmartListRules(SmartListRules(rules: [SmartListRule(field: .unread, comparison: .atLeast, number: 2)]),
                            list: list.id, profile: me, now: at(6))
        XCTAssertEqual(titles(s, list.id, me), ["Quiet Orchard", "Paper Comet"])
    }

    func testASmartListHoldsNoPickedSeriesAndFollowsFavorites() throws {
        var (s, me, series) = fixture()
        let list = try XCTUnwrap(s.createSmartList(named: "Okafor",
                                                   rules: SmartListRules(rules: [SmartListRule(field: .author, values: ["Mira Okafor"])]),
                                                   profile: me, now: t0))
        // Newest favorite first; a smart list has no List Order, so one
        // set anyway (the profile's default for lists) falls back.
        XCTAssertEqual(titles(s, list.id, me), ["Quiet Orchard", "Star Harbor"])
        s.setReadingListSort(ReadingListSort(key: .listOrder, ascending: true), list: list.id, profile: me)
        XCTAssertEqual(s.readingListSort(list.id, profile: me), .default)
        XCTAssertFalse(ReadingListSortKey.offered(smart: true).contains(.listOrder))
        XCTAssertEqual(ReadingListSortKey.dateAdded.title(smart: true), "Date Favorited")
        XCTAssertEqual(ReadingListSortKey.dateAdded.title(smart: false), "Added to List")

        s.setSeries(series[3], inReadingList: list.id, true, profile: me, now: at(1))
        XCTAssertTrue(s.readingList(list.id, profile: me)!.items.isEmpty, "series can't be put in a smart list by hand")

        // Unfavoriting takes it out; a new favorite with no details yet
        // matches on its authors.
        s.profileData[me.uuidString]!.favorites.removeAll { $0.series.ref == series[0].ref }
        var amber = series[3]
        amber.authors = ["Mira Okafor"]
        s.profileData[me.uuidString]!.favorites.append(Favorite(series: amber, addedAt: at(9)))
        XCTAssertEqual(titles(s, list.id, me), ["Amber Tide", "Quiet Orchard"])

        // Until its details load, it is left out of rules about them, even
        // "is not" ones it would otherwise pass.
        let noHorror = try XCTUnwrap(s.createSmartList(named: "No Horror", rules: .genres(including: [], excluding: ["Horror"]),
                                                       sort: ReadingListSort(key: .title, ascending: true),
                                                       profile: me, now: at(11)))
        XCTAssertEqual(titles(s, noHorror.id, me), ["Paper Comet"])

        // Rules don't turn a list of picked series smart.
        let picked = try XCTUnwrap(s.createReadingList(named: "Picked", profile: me, now: at(10)))
        s.setSmartListRules(.genres(including: ["Drama"]), list: picked.id, profile: me)
        XCTAssertFalse(s.readingList(picked.id, profile: me)!.isSmart)
    }

    func testLoadingSeriesDetailSavesTheFavoritesFacts() {
        var (s, me, series) = fixture()
        let detail = SeriesDetail(summary: series[1], synopsis: nil, authors: ["Tomás Reyes"],
                                  genres: ["Slice of Life"], status: "Ongoing", chapters: [])
        s.updateFavorite(from: detail, profile: me, now: at(1))
        let favorite = s.profileData[me.uuidString]!.favorites.first { $0.series.ref == series[1].ref }
        XCTAssertEqual(favorite?.facts, detail.facts)
        XCTAssertEqual(favorite?.facts?.genres, ["Slice of Life"])
    }

    /// Progress, Chapters, dates, Format and Server on Favorites, which
    /// never ask a server.
    func testReadingDateFormatAndServerRules() throws {
        var (s, me, series) = fixture()
        let now = Date()
        func daysAgo(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }
        // A Kavita-like listing: pages, no chapter count.
        s.mutateData(me) {
            $0.favorites[0].series.pageCount = 100
            $0.favorites[0].series.pagesRead = 0
            $0.favorites[0].series.format = .epub
            $0.favorites[1].series.serverAddedAt = daysAgo(3)
            $0.favorites[2].latestChapterAt = daysAgo(400)
        }
        let chapters = (1...4).map { n in
            Chapter(id: "\(n)", seriesRef: series[0].ref, title: "\(n)", number: Double(n), pageCount: 25, isRead: n < 4)
        }
        s.updateFavorite(from: SeriesDetail(summary: s.profileData[me.uuidString]!.favorites[0].series, synopsis: nil,
                                            authors: [], genres: [], status: nil, chapters: chapters), profile: me, now: now)
        XCTAssertNil(s.profileData[me.uuidString]!.favorites[0].series.chapterCount, "its poster keeps its own count")

        func matching(_ rule: SmartListRule) throws -> Set<String> {
            let list = try XCTUnwrap(s.createSmartList(named: rule.id.uuidString, rules: SmartListRules(rules: [rule]), profile: me))
            return Set(titles(s, list.id, me))
        }
        let all: Set = ["Star Harbor", "Paper Comet", "Quiet Orchard"]
        XCTAssertEqual(try matching(SmartListRule(field: .progress, number: 75)), ["Star Harbor"])
        XCTAssertEqual(try matching(SmartListRule(field: .progress, comparison: .atMost, number: 50)), [], "unknown passes neither way")
        XCTAssertEqual(try matching(SmartListRule(field: .chapters, comparison: .atMost, number: 5)), ["Star Harbor"])
        XCTAssertEqual(try matching(SmartListRule(field: .dateAdded, number: 7)), ["Paper Comet"])
        XCTAssertEqual(try matching(SmartListRule(field: .dateAdded, comparison: .notInLast, number: 1)), all, "no date is not recent")
        XCTAssertEqual(try matching(SmartListRule(field: .lastUpdated, number: 365)), [])
        XCTAssertEqual(try matching(SmartListRule(field: .lastUpdated, number: 730)), ["Quiet Orchard"])
        XCTAssertEqual(try matching(SmartListRule(field: .lastRead, comparison: .notInLast, number: 30)).isEmpty, false)
        XCTAssertEqual(try matching(SmartListRule(field: .format, values: ["EPUB"])), ["Star Harbor"])
        XCTAssertEqual(try matching(SmartListRule(field: .server, values: [s.servers[0].name.uppercased()])), all)
        XCTAssertEqual(try matching(SmartListRule(field: .server, comparison: .isNone, values: [s.servers[0].name])), [])
        XCTAssertEqual(s.smartListSuggestions(for: .server, profile: me), [SmartListSuggestion(value: s.servers[0].name, count: 3)])
    }

    func testSmartListsSaveSyncAndRestore() throws {
        var (source, me, _) = fixture()
        let rules = SmartListRules(match: .any, rules: [SmartListRule(field: .genre, values: ["Mystery"])], limit: 5)
        let list = try XCTUnwrap(source.createSmartList(named: "Mysteries", rules: rules, profile: me, now: t0)).id

        // Saving.
        let decoded = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(source))
        XCTAssertEqual(decoded.readingList(list, profile: me)?.rules, rules)
        XCTAssertEqual(decoded.profileData[me.uuidString]?.favorites.map(\.facts),
                       source.profileData[me.uuidString]?.favorites.map(\.facts))

        // Sync.
        let records = SyncMapper.payloads(from: source).map { key, item in
            SyncRecord(key: key, kind: item.kind, payload: item.payload, modifiedAt: at(10), deviceID: "t")
        }
        var target = AppState.initial()
        target.profiles = source.profiles
        target.activeProfileID = source.activeProfileID
        SyncMapper.apply(SyncPatch(records: records), to: &target)
        XCTAssertEqual(target.readingList(list, profile: me)?.rules, rules)
        // Sync may deliver the favorites in another order; the list's sort
        // puts them back in the same one.
        XCTAssertEqual(target.sorted(target.readingListEntries(list, profile: me), list: list, profile: me).map(\.series.title),
                       source.sorted(source.readingListEntries(list, profile: me), list: list, profile: me).map(\.series.title))
        XCTAssertEqual(source.readingListEntries(list, profile: me).count, 2)

        // Backup.
        let backup = try MangaBackup.parse(MangaBackup.export(state: source, now: at(100)))
        var local = source
        local.deleteReadingList(list, profile: me)
        _ = SyncMapper.apply(MangaBackup.restorePatch(state: local, backup: backup), to: &local)
        XCTAssertEqual(local.readingList(list, profile: me)?.rules, rules)
    }

    func testValuePickerOffersWhatVisibleFavoritesHave() {
        var (s, me, _) = fixture()
        XCTAssertEqual(s.smartListSuggestions(for: .author, profile: me),
                       [SmartListSuggestion(value: "Mira Okafor", count: 2), SmartListSuggestion(value: "Tomás Reyes", count: 1)])
        XCTAssertEqual(s.smartListSuggestions(for: .genre, profile: me).first, SmartListSuggestion(value: "Mystery", count: 2))
        // A favorite with a Hidden genre takes everything it has out of the
        // picker, so nothing it could reveal is offered.
        s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))
        let genres = s.smartListSuggestions(for: .genre, profile: me)
        XCTAssertEqual(genres.map(\.value), ["Comedy", "Drama", "Mystery", "Romance"])
        XCTAssertFalse(genres.contains { $0.value == "Horror" })
        XCTAssertEqual(genres.first { $0.value == "Mystery" }?.count, 1)
    }

    func testEditingARule() {
        let genre = SmartListRule(field: .genre, comparison: .isNone, values: ["Horror"])
        let switched = genre.switching(to: .rating)
        XCTAssertEqual(switched.id, genre.id)
        XCTAssertEqual(switched.comparison, .atLeast)
        XCTAssertTrue(switched.values.isEmpty)
        XCTAssertEqual(switched.number, 0.5, "a number rule starts at its first choice")
        XCTAssertTrue(switched.isComplete)
        XCTAssertEqual(SmartListRule(field: .unread).valueSummary, "1")
        XCTAssertNil(SmartListRule(field: .genre).number)
        XCTAssertEqual(SmartListField.rating.numberChoices(keeping: 4.2).filter { $0 > 4 && $0 < 4.5 }, [4.2])
        XCTAssertEqual(SmartListField.rating.numberChoices(keeping: 4), SmartListField.rating.numberChoices)
        XCTAssertEqual(genre.switching(to: .genre), genre)
        XCTAssertEqual(genre.valueSummary, "Horror")
        XCTAssertEqual(SmartListRule(field: .tag).valueSummary, "None")
        XCTAssertEqual(SmartListRule(field: .rating, number: 3.5).valueSummary, "3.5")
        XCTAssertEqual(SmartListField.rating.numberChoices.first, 0.5)
        XCTAssertEqual(SmartListField.rating.numberChoices.last, 5)
        XCTAssertEqual(SmartListField.unread.numberChoices.first, 1)
        XCTAssertTrue(SmartListField.status.isPickList)
        XCTAssertFalse(SmartListField.genre.isPickList)
        XCTAssertEqual(SmartListRules().limitChoices.first, .some(nil))
        XCTAssertEqual(genre.switching(to: .lastRead).valueSummary, "30 days")
        XCTAssertEqual(genre.switching(to: .lastRead).comparison, .inLast)
        XCTAssertEqual(genre.switching(to: .progress).valueSummary, "50%")
        XCTAssertEqual([1, 365, 730].map(SmartListField.dateAdded.label), ["1 day", "1 year", "2 years"])
        for field in SmartListField.known where field.isNumeric {
            XCTAssertTrue(field.numberChoices.contains(SmartListRule(field: field).number ?? -1), field.rawValue)
        }
    }

    func testRulesSummary() {
        XCTAssertEqual(SmartListRules().summary, "No rules yet")
        XCTAssertEqual(SmartListRules.genres(including: ["Mystery", "Drama"], excluding: ["Horror"], limit: 10).summary,
                       "From Favorites where Genre is Mystery or Drama and Genre is not Horror, up to 10 series")
        let any = SmartListRules(match: .any, rules: [SmartListRule(field: .rating, comparison: .atLeast, number: 4),
                                                      SmartListRule(field: .author, values: ["Mira Okafor"]),
                                                      SmartListRule(field: .tag)])
        XCTAssertEqual(any.summary, "From Favorites where any of: Rating at least 4; Author is Mira Okafor")
    }

    func testAnUnreadableRuleSetStillLoadsTheList() throws {
        let json = """
        {"id":"9C4E7A10-0000-4B6D-8E2F-0000000000E1","name":"Smart","order":0,"items":[],"rules":"junk"}
        """
        let list = try JSONDecoder().decode(ReadingList.self, from: Data(json.utf8))
        XCTAssertEqual(list.name, "Smart")
        XCTAssertFalse(list.isSmart)

        // A rule that can't be read costs only that rule.
        let ruleJSON = #"{"match":"any","rules":[{"values":["Drama"]},{"field":"genre","values":["Mystery"]}]}"#
        let rules = try JSONDecoder().decode(SmartListRules.self, from: Data(ruleJSON.utf8))
        XCTAssertEqual(rules.rules.map(\.values), [["Mystery"]])
        XCTAssertEqual(rules.match, .any)
    }
}
