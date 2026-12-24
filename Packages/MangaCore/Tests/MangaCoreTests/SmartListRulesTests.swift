import XCTest
@testable import MangaCore

/// Smart list rules and the value picker's autocomplete (Collection > Lists).
final class SmartListRulesTests: XCTestCase {
    private let mystery = SeriesFacts(authors: ["Mira Okafor"], genres: ["Mystery", "Drama"], tags: ["Slow Burn"],
                                      language: "English", status: "Ongoing", rating: 4.5, ageRating: "Teen")
    private let comedy = SeriesFacts(authors: ["Tomás Reyes"], genres: ["Comedy"], tags: [],
                                     language: "Spanish", status: "Completed", rating: 3)
    private let bare = SeriesFacts()

    func testNameRulesIgnoreCaseAndAccents() {
        let rule = SmartListRule(field: .author, values: ["tomas reyes"])
        XCTAssertTrue(rule.matches(comedy, unread: nil))
        XCTAssertFalse(rule.matches(mystery, unread: nil))
        XCTAssertTrue(SmartListRule(field: .genre, values: [" MYSTERY "]).matches(mystery, unread: nil))
    }

    /// Suwayomi has only genres: a Tag rule finds them, and the reverse.
    func testGenreAndTagRulesLookAtBoth() {
        XCTAssertTrue(SmartListRule(field: .tag, values: ["Comedy"]).matches(comedy, unread: nil))
        XCTAssertTrue(SmartListRule(field: .genre, values: ["Slow Burn"]).matches(mystery, unread: nil))
        XCTAssertFalse(SmartListRule(field: .tag, comparison: .isNone, values: ["Comedy"]).matches(comedy, unread: nil))
    }

    /// As the whole library's rules do (`LibraryFilter.statuses`).
    func testStatusRulesKnowTheServersWords() {
        let completed = SmartListRule(field: .status, values: ["Completed"])
        for word in ["Completed", "Ended", "Publishing_Finished"] {
            XCTAssertTrue(completed.matches(SeriesFacts(status: word), unread: nil), word)
        }
        XCTAssertFalse(completed.matches(SeriesFacts(status: "Ongoing"), unread: nil))
        XCTAssertTrue(SmartListRule(field: .status, values: ["Hiatus"]).matches(SeriesFacts(status: "On_Hiatus"), unread: nil))
        XCTAssertTrue(SmartListRule(field: .status, values: ["Licensed"]).matches(SeriesFacts(status: "licensed"), unread: nil))
    }

    func testSeveralValuesMeanAnyOfThem() {
        let rule = SmartListRule(field: .genre, values: ["Comedy", "Mystery"])
        XCTAssertTrue(rule.matches(mystery, unread: nil))
        XCTAssertTrue(rule.matches(comedy, unread: nil))
        XCTAssertFalse(rule.matches(bare, unread: nil))
    }

    func testIsNotPassesSeriesTheServerSaysNothingAbout() {
        let rule = SmartListRule(field: .language, comparison: .isNone, values: ["Spanish"])
        XCTAssertTrue(rule.matches(mystery, unread: nil))
        XCTAssertFalse(rule.matches(comedy, unread: nil))
        XCTAssertTrue(rule.matches(bare, unread: nil))
    }

    func testNumberRules() {
        let rated = SmartListRule(field: .rating, comparison: .atLeast, number: 4)
        XCTAssertTrue(rated.matches(mystery, unread: nil))
        XCTAssertFalse(rated.matches(comedy, unread: nil))
        XCTAssertFalse(rated.matches(bare, unread: nil), "No rating passes neither way")
        XCTAssertFalse(SmartListRule(field: .rating, comparison: .atMost, number: 4).matches(bare, unread: nil))

        let unread = SmartListRule(field: .unread, comparison: .atLeast, number: 1)
        XCTAssertTrue(unread.matches(bare, unread: 3))
        XCTAssertFalse(unread.matches(bare, unread: 0))
        XCTAssertFalse(unread.matches(bare, unread: nil))
        XCTAssertTrue(SmartListRule(field: .unread, comparison: .atMost, number: 0).matches(bare, unread: 0))
    }

    func testMatchAllAndAny() {
        let rules = [SmartListRule(field: .genre, values: ["Mystery"]),
                     SmartListRule(field: .status, values: ["Completed"])]
        let all = SmartListRules(match: .all, rules: rules)
        XCTAssertFalse(all.matches(mystery, unread: nil))
        XCTAssertFalse(all.matches(comedy, unread: nil))
        let any = SmartListRules(match: .any, rules: rules)
        XCTAssertTrue(any.matches(mystery, unread: nil))
        XCTAssertTrue(any.matches(comedy, unread: nil))
        XCTAssertFalse(any.matches(bare, unread: nil))
    }

    func testNoRulesHoldNothingAndUnfinishedRulesAreLeftOut() {
        XCTAssertFalse(SmartListRules().matches(mystery, unread: nil))
        let unfinished = SmartListRule(field: .tag)
        XCTAssertFalse(unfinished.isComplete)
        XCTAssertFalse(SmartListRules(rules: [unfinished]).matches(mystery, unread: nil))
        let rules = SmartListRules(rules: [SmartListRule(field: .genre, values: ["Mystery"]), unfinished])
        XCTAssertTrue(rules.matches(mystery, unread: nil), "A rule still being filled in doesn't empty the list")
    }

    func testLimit() {
        XCTAssertEqual(SmartListRules(limit: 2).limited([1, 2, 3]), [1, 2])
        XCTAssertEqual(SmartListRules(limit: nil).limited([1, 2, 3]), [1, 2, 3])
        XCTAssertEqual(SmartListRules(limit: 5).limited([1, 2, 3]), [1, 2, 3])
    }

    func testRulesFromANewerBuildAreKeptAndMatchNothing() throws {
        let json = """
        {"match":"sideways","limit":-3,"rules":[
          {"field":"publisher","comparison":"startsWith","values":["North"]},
          {"field":"genre","values":["Mystery"]},
          {"comparison":"is"}
        ]}
        """
        // A rule without a field can't be read, which costs that rule only
        // (a rule from a newer build has a field, so it is never lost this
        // way; see below).
        let broken = try JSONDecoder().decode(SmartListRules.self, from: Data(json.utf8))
        XCTAssertEqual(broken.match, .all)
        XCTAssertNil(broken.limit)
        XCTAssertEqual(broken.rules.map(\.field.rawValue), ["publisher", "genre"])

        let newer = """
        {"match":"all","rules":[{"field":"publisher","comparison":"startsWith","values":["North"]},
                                 {"field":"genre","values":["Mystery"]}]}
        """
        let rules = try JSONDecoder().decode(SmartListRules.self, from: Data(newer.utf8))
        XCTAssertEqual(rules.rules.count, 2)
        XCTAssertEqual(rules.rules[0].field.rawValue, "publisher")
        XCTAssertEqual(rules.rules[1].comparison, .isAny)
        XCTAssertFalse(rules.matches(mystery, unread: nil), "An unknown rule under All matches nothing")
        // Saved again as it came.
        let again = try JSONDecoder().decode(SmartListRules.self, from: JSONEncoder().encode(rules))
        XCTAssertEqual(again, rules)
        XCTAssertEqual(again.rules[0].comparison.rawValue, "startsWith")
    }

    func testFactsWithMissingFieldsLoad() throws {
        let facts = try JSONDecoder().decode(SeriesFacts.self, from: Data(#"{"genres":["Drama"],"rating":"high"}"#.utf8))
        XCTAssertEqual(facts.genres, ["Drama"])
        XCTAssertTrue(facts.authors.isEmpty)
        XCTAssertNil(facts.rating)
    }

    func testSuggestionsAreMostUsedFirstAndMergeSpellings() {
        let facts = [SeriesFacts(genres: ["Mystery", "Drama", "mystery"]),
                     SeriesFacts(genres: ["mystery", "Comedy"]),
                     SeriesFacts(genres: ["Mystery", "Drama", " "]),
                     bare]
        let got = SmartListSuggestions.values(for: .genre, in: facts)
        XCTAssertEqual(got.map(\.value), ["Mystery", "Drama", "Comedy"])
        XCTAssertEqual(got.map(\.count), [3, 2, 1])
        XCTAssertTrue(SmartListSuggestions.values(for: .rating, in: facts).isEmpty)
        XCTAssertEqual(SmartListSuggestions.values(for: .language, in: [mystery, comedy, mystery]).map(\.value),
                       ["English", "Spanish"])
    }

    func testTypingNarrowsSuggestionsPrefixFirst() {
        let all = [SmartListSuggestion(value: "Dark Comedy", count: 9),
                   SmartListSuggestion(value: "Comedy", count: 5),
                   SmartListSuggestion(value: "Tragicomedy", count: 4),
                   SmartListSuggestion(value: "Cómic", count: 2),
                   SmartListSuggestion(value: "Drama", count: 1)]
        XCTAssertEqual(SmartListSuggestions.filtered(all, by: "com").map(\.value),
                       ["Comedy", "Cómic", "Dark Comedy", "Tragicomedy"])
        XCTAssertEqual(SmartListSuggestions.filtered(all, by: "  ").count, 5)
        XCTAssertTrue(SmartListSuggestions.filtered(all, by: "zzz").isEmpty)
    }

    func testSummaries() {
        XCTAssertEqual(SmartListRule(field: .genre, values: ["Mystery", "Thriller"]).summary, "Genre is Mystery or Thriller")
        XCTAssertEqual(SmartListRule(field: .rating, comparison: .atLeast, number: 4).summary, "Rating at least 4")
        XCTAssertEqual(SmartListRule(field: .rating, comparison: .atLeast, number: 3.5).summary, "Rating at least 3.5")
    }

    func testANumberTooBigToCountIsShownAsItIs() {
        let rule = SmartListRule(field: .rating, comparison: .atLeast, number: 1e20)
        XCTAssertEqual(rule.valueSummary, "1e+20")
        XCTAssertEqual(rule.summary, "Rating at least 1e+20")
        XCTAssertEqual(SmartListRule(field: .rating, number: 4).valueSummary, "4")
    }

    func testLanguageNames() {
        XCTAssertEqual(SeriesFacts.languageName("en"), "English")
        XCTAssertEqual(SeriesFacts.languageName("en-US"), "English")
        XCTAssertEqual(SeriesFacts.languageName("ja"), "Japanese")
        XCTAssertEqual(SeriesFacts.languageName(" English "), "English")
        XCTAssertEqual(SeriesFacts.languageName("zz"), "zz")
        XCTAssertNil(SeriesFacts.languageName("  "))
    }

    func testFactsFromSeriesDetail() {
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        var detail = SeriesDetail(summary: SeriesSummary(ref: ref, title: "Lantern Harbor", coverURL: nil),
                                  synopsis: nil, authors: ["Mira Okafor"], genres: ["Mystery"], status: "Ongoing", chapters: [])
        XCTAssertEqual(detail.facts, SeriesFacts(authors: ["Mira Okafor"], genres: ["Mystery"], status: "Ongoing"))
        detail.tags = ["Slow Burn"]
        detail.language = "ko"
        detail.rating = 4
        detail.ageRating = .teen
        XCTAssertEqual(detail.facts.tags, ["Slow Burn"])
        XCTAssertEqual(detail.facts.language, "Korean")
        XCTAssertEqual(detail.facts.ageRating, "Teen")
        detail.ageRating = .unknown
        XCTAssertNil(detail.facts.ageRating)
    }
}
