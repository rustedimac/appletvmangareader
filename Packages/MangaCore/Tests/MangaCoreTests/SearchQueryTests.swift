import XCTest
@testable import MangaCore

/// Search operators (docs/TESTING_GUIDE.md SRC-03): parsing that never
/// fails, matching, and running a query on a server.
final class SearchQueryTests: XCTestCase {
    typealias Node = SearchQuery.Node

    private func root(_ text: String) -> Node? { SearchQuery(text).root }

    // MARK: Parsing

    func testPlainTypingStaysPlain() {
        for text in ["lantern courier", "Pride and Prejudice", "Re:Zero", "sci-fi", "Dune: Messiah", "is:nope"] {
            XCTAssertFalse(SearchQuery(text).usesOperators, text)
        }
        XCTAssertEqual(SearchQuery("Pride and Prejudice").textSearches, ["Pride and Prejudice"],
                       "lowercase and is a word, and the words search together")
        XCTAssertEqual(root("Re:Zero"), .term("Re:Zero", quoted: false), "an unknown field is a word")
        XCTAssertEqual(root("sci-fi"), .term("sci-fi", quoted: false), "a minus inside a word doesn't negate")
    }

    func testOperatorsAndPrecedence() {
        XCTAssertEqual(root("(genre:mystery OR genre:thriller) is:favorite"),
                       .and([.or([.filter(.genre, "mystery", quoted: false), .filter(.genre, "thriller", quoted: false)]),
                             .state(.favorite)]))
        XCTAssertEqual(root("a b OR c"), .or([.and([.term("a", quoted: false), .term("b", quoted: false)]),
                                              .term("c", quoted: false)]), "AND binds tighter than OR")
        XCTAssertEqual(root("lantern -tag:horror"),
                       .and([.term("lantern", quoted: false), .not(.filter(.tag, "horror", quoted: false))]))
        XCTAssertEqual(root("NOT is:downloaded"), .not(.state(.downloaded)))
        XCTAssertEqual(root("author:\"le guin\""), .filter(.author, "le guin", quoted: true))
        XCTAssertEqual(root("by:Sōseki"), .filter(.author, "Sōseki", quoted: false), "by: is author:")
        XCTAssertEqual(root("format:epub"), .format(.epub))
        XCTAssertEqual(root("ext:cbz"), .format(.images))
        XCTAssertEqual(root("is:favourite"), .state(.favorite))
    }

    func testForgivingEdges() {
        XCTAssertEqual(root("“smart quotes”"), .term("smart quotes", quoted: true))
        XCTAssertEqual(root("\"Dune: Messiah"), .term("Dune: Messiah", quoted: true), "an unclosed quote takes the rest")
        XCTAssertEqual(root("title:\"Us or Them\""), .filter(.title, "Us or Them", quoted: true), "OR inside quotes is text")
        XCTAssertEqual(root("a OR"), .term("a", quoted: false), "a stray OR is dropped")
        XCTAssertEqual(root("OR b"), .term("b", quoted: false))
        XCTAssertEqual(root("((a b"), .and([.term("a", quoted: false), .term("b", quoted: false)]), "unclosed groups close")
        XCTAssertEqual(root("x)"), .term("x", quoted: false))
        XCTAssertNil(root("NOT"))
        XCTAssertNil(root("-"))
        XCTAssertNil(root("\"\""))
        XCTAssertEqual(root("Ender's Game"), .and([.term("Ender's", quoted: false), .term("Game", quoted: false)]),
                       "single quotes are letters")
    }

    func testWhatIsFetched() {
        let q = SearchQuery("wheel of time is:unread author:\"le guin\" -genre:horror")
        XCTAssertEqual(q.textSearches, ["wheel of time", "le guin"])
        XCTAssertEqual(q.facets, [.genre("horror")])
        XCTAssertFalse(q.needsLocalSeries)
        XCTAssertTrue(SearchQuery("is:unread is:favorite").needsLocalSeries, "only states: the profile's own series")
        XCTAssertTrue(SearchQuery("lantern OR is:favorite").needsLocalSeries, "one branch names nothing to fetch")
        XCTAssertEqual(SearchQuery("is:ongoing").facets, [.status(.ongoing)])
    }

    // MARK: Matching

    private let server = UUID()

    private func series(_ title: String, authors: [String] = [], format: ContentFormat? = nil) -> SeriesSummary {
        var s = SeriesSummary(ref: SeriesRef(serverID: server, seriesID: title), title: title, coverURL: nil)
        s.authors = authors
        s.format = format
        return s
    }

    func testMatching() {
        let book = series("The Left Hand", authors: ["Le Guin, Ursula"], format: .epub)
        let context = SearchQuery.Context(state: { state, _ in state == .unread }, serverName: { _ in "Home Kavita" })
        func check(_ text: String, _ expected: Bool, line: UInt = #line) {
            XCTAssertEqual(SearchQuery(text).matches(book, context: context), expected, text, line: line)
        }
        check("author:\"ursula le guin\"", true)   // either name order
        check("author:guin is:unread", true)
        check("author:guin -is:unread", false)
        check("left hand format:epub", true)
        check("left format:pdf", false)
        check("server:kavita hand", true)
        check("nothing OR hand", true)
        check("\"hand left\"", false)              // a phrase keeps its order
        check("\"left han\"", false)               // and holds whole words
        check("title:\"left hand\"", true)
        check("genre:romance hand", true)          // the app can't tell: that part is skipped
    }

    /// A quoted phrase holds whole words, as on Google (John 2026-12-25).
    func testPhraseIsWholeWords() {
        for (phrase, title, expected) in [("Ember Chronicles 1", "Ember Chronicles 1", true),
                                          ("Ember Chronicles 1", "Ember Chronicles 17", false),
                                          ("chronicles 1", "Ember Chronicles 17: Chronicles 1", true),
                                          ("ember", "September", false), ("ender", "Ender's Game", true),
                                          ("cafe", "Night Café", true), ("dune:", "Dune: Messiah", true),
                                          ("海道", "東海道の旅", true), ("第1", "第10巻", false), ("", "Ember", false)] {
            XCTAssertEqual(SearchMatch.containsPhrase(title, phrase), expected, "\(phrase) in \(title)")
        }
    }

    /// `writer:` and `artist:` look in their own role when the listing
    /// says who did what, else in everyone (John 2026-12-21).
    func testWriterAndArtist() {
        XCTAssertEqual(root("art:Abe"), .filter(.artist, "Abe", quoted: false))
        var split = series("Frieren", authors: ["Yamada", "Abe"])
        split.writers = ["Yamada"]
        split.artists = ["Abe"]
        let plain = series("Other", authors: ["Abe"])
        var unknown = series("Unlisted")
        unknown.authors = nil
        let context = SearchQuery.Context(serverFound: { text, s in s.title == "Unlisted" && text.lowercased() == "abe" })
        for (text, s, expected) in [("artist:abe", split, true), ("writer:abe", split, false), ("writer:yamada", split, true),
                                    ("author:abe", split, true), ("writer:abe", plain, true), ("artist:abe", unknown, true),
                                    ("artist:yamada", unknown, false)] {
            XCTAssertEqual(SearchQuery(text).matches(s, context: context), expected, "\(text) on \(s.title)")
        }
    }

    // MARK: Wave 2

    func testWave2Operators() {
        XCTAssertEqual(root("added:30d"), .since(.added, days: 30))
        XCTAssertEqual(root("updated:2w"), .since(.updated, days: 14))
        XCTAssertEqual(root("added:1y"), .since(.added, days: 365))
        XCTAssertEqual(root("added:soon"), .term("added:soon", quoted: false), "a bad age is a word")
        XCTAssertEqual(root("added:99999999999999999y"), .term("added:99999999999999999y", quoted: false),
                       "a huge age is a word, not an overflow")
        XCTAssertEqual(root("list:\"to read\""), .filter(.list, "to read", quoted: true))
        XCTAssertEqual(root("shelf:later"), .filter(.list, "later", quoted: false))
        XCTAssertEqual(root("has:notes"), .state(.notes))
        XCTAssertEqual(root("has:bookmark"), .state(.bookmarks))
        XCTAssertEqual(root("is:notes"), .term("is:notes", quoted: false), "has: values aren't is:")
        XCTAssertEqual(root("has:favorite"), .term("has:favorite", quoted: false))
        XCTAssertEqual(SearchQuery("is:hiatus OR is:canceled").facets, [.status(.hiatus), .status(.cancelled)])
        XCTAssertTrue(SearchQuery("list:later").needsLocalSeries, "lists are the profile's own series")
        XCTAssertTrue(SearchQuery("updated:7d").needsLocalSeries)
        XCTAssertFalse(SearchQuery("lantern updated:7d").needsLocalSeries)

        let now = Date(timeIntervalSince1970: 100 * 86_400)
        var book = series("The Left Hand")
        book.serverAddedAt = now.addingTimeInterval(-40 * 86_400)
        book.latestChapterAt = now.addingTimeInterval(-3 * 86_400)
        let context = SearchQuery.Context(state: { state, _ in state == .notes },
                                          inList: { name, _ in name == "later" }, now: now)
        func check(_ text: String, _ expected: Bool, line: UInt = #line) {
            XCTAssertEqual(SearchQuery(text).matches(book, context: context), expected, text, line: line)
        }
        check("updated:7d", true)
        check("added:30d", false)
        check("added:6w", true)
        check("list:later has:notes", true)
        check("list:other", false)
        check("-has:notes", false)
        check("hand updated:1d", false)
        XCTAssertFalse(SearchQuery("added:1d").matches(series("Undated"), context: context),
                       "no date: not known to be recent")
    }

    /// Days and signs, and Gmail's date words for Last Updated.
    func testDates() throws {
        XCTAssertEqual(root("lastread:>6m"), .older(.lastread, days: 180))
        XCTAssertEqual(root("lastread:<6m"), .since(.lastread, days: 180))
        XCTAssertEqual(root("older_than:1y"), .older(.updated, days: 365))
        XCTAssertEqual(root("newer_than:2d"), .since(.updated, days: 2))
        XCTAssertEqual(root("before:3/1/2026"), root("updated:<2026-03-01"))
        XCTAssertEqual(root("older:2026/3/1"), root("before:2026-03-01"))
        XCTAssertEqual(root("newer:2026-03-01"), root("updated:>=2026-03-01"))
        for word in ["before:30d", "older_than:2026-03-01", "before:sunrise", "after:2026-02-30", "after:6026-03-01", "added:=30d", "added:1/2"] {
            XCTAssertEqual(root(word), .term(word, quoted: false), "a bad value is a word")
        }

        var book = series("Lantern")
        let noon = try XCTUnwrap(SearchQuery.day("2026-03-01")).lowerBound.addingTimeInterval(12 * 3600)
        book.latestChapterAt = noon
        book.serverAddedAt = noon
        let context = SearchQuery.Context(now: noon.addingTimeInterval(40 * 86_400))
        for (text, expected) in [
            ("before:2026-03-01", false), ("before:2026-03-02", true), ("after:2026-03-01", true), ("after:2026-03-02", false),
            ("added:2026-03-01", true), ("added:>2026-03-01", false), ("added:<=2026-03-01", true),
            ("older_than:30d", true), ("newer_than:30d", false), ("older_than:2m", false),
        ] {
            XCTAssertEqual(SearchQuery(text).matches(book, context: context), expected, text)
        }
        for text in ["before:2030-01-01", "older_than:1d", "lastread:>1d"] {
            XCTAssertFalse(SearchQuery(text).matches(series("Undated"), context: context), "\(text): no date, left out")
        }
    }

    func testWave2Suggestions() {
        let suggest = { (text: String) in
            OperatorSuggestions.build(text: text, tagNames: [], serverNames: [], people: [], listNames: ["To Read", "Later"])
        }
        XCTAssertEqual(suggest("list:to").items.map(\.label), ["list:\"To Read\""])
        XCTAssertEqual(suggest("has:").items.map(\.label), ["has:bookmarks", "has:notes", "has:highlights"])
        XCTAssertEqual(suggest("high").items.map(\.label), ["has:highlights"], "a has: value's name finds has:")
        XCTAssertEqual(suggest("upd").items.map(\.label), ["updated:"])
        XCTAssertEqual(suggest("added:").items.map(\.label), ["added:7d", "added:30d", "added:1y"])
    }

    func testNumbersMissingAndLastRead() {
        XCTAssertEqual(root("chapters:<50"), .number(.chapters, .less, 50))
        XCTAssertEqual(root("progress:>=80%"), .number(.progress, .atLeast, 80))
        XCTAssertEqual(root("volumes:3"), .number(.volumes, .equal, 3))
        for word in ["pages:many", "pages:>", "pages:>-5", "no:idea", "no:favorite"] {
            XCTAssertEqual(root(word), .term(word, quoted: false), "a bad value is a word")
        }
        XCTAssertEqual(root("no:genre"), .missing(.genre))
        XCTAssertEqual(root("no:notes"), .not(.state(.notes)))
        XCTAssertEqual(SearchQuery("-collection:picks no:tag").facets, [.collection("picks"), .missing(.tag)])
        XCTAssertTrue(SearchQuery("chapters:<50").needsLocalSeries)

        let now = Date(timeIntervalSince1970: 100 * 86_400)
        var pages = series("Pages")          // a Kavita listing
        pages.pageCount = 200
        pages.pagesRead = 100
        var books = series("Books")          // a Komga listing
        books.chapterCount = 4
        books.countUnit = .book
        books.unreadCount = 4
        let bare = series("Bare")            // a Kavita search result
        var count = SeriesCount(count: 10, unread: 1)
        count.chapterVolumes = 2
        let context = SearchQuery.Context(inList: { name, _ in name == "Later" },
                                          lastRead: { $0.title == "Pages" ? now.addingTimeInterval(-3 * 86_400) : nil },
                                          count: { $0.title == "Bare" ? count : nil }, now: now)
        for (text, s, expected) in [
            ("progress:50", pages, true), ("progress:>50", pages, false), ("progress:0", books, true),
            ("progress:>=90", bare, true), ("pages:<=200", pages, true), ("pages:>1", books, false),
            ("chapters:<5", books, true), ("chapters:10", bare, true), ("chapters:>1", pages, false),
            ("volumes:4", books, true), ("volumes:2", bare, true),
            ("lastread:7d", pages, true), ("lastread:2d", pages, false), ("lastread:1y", books, false),
        ] {
            XCTAssertEqual(SearchQuery(text).matches(s, context: context), expected, "\(text) on \(s.title)")
        }
        XCTAssertFalse(SearchQuery("wrong pages:>1").mayMatch(bare, context: context), "no count needed")
        XCTAssertTrue(SearchQuery("bare pages:>1").mayMatch(bare, context: context))
    }

    func testNewSuggestions() {
        let suggest = { (text: String) in
            OperatorSuggestions.build(text: text, tagNames: [], serverNames: [], people: [], collectionNames: ["Harbor Picks"])
        }
        XCTAssertEqual(suggest("collection:har").items.map(\.label), ["collection:\"Harbor Picks\""])
        XCTAssertEqual(suggest("prog").items.map(\.label), ["progress:"])
        for field in ["no:", "progress:", "chapters:", "volumes:", "pages:", "lastread:"] {
            XCTAssertFalse(suggest(field).items.isEmpty, field)
            for item in suggest(field).items {
                XCTAssertTrue(SearchQuery(item.completion).usesOperators, "\(item.label) isn't read as a filter")
            }
        }
    }

    // MARK: Running

    func testCollection() async {
        let server = demo(30)
        let harbor = Set((1...30).filter { SampleLibraryServer.title(for: $0).hasPrefix("Harbor") })
        let found = await OperatorSearch.run(SearchQuery("collection:picks"), on: [server], local: .init())
        XCTAssertEqual(ids(found), harbor)
        let names = await OperatorSearch.collectionNames(on: server)
        XCTAssertEqual(names, ["Harbor Picks"])
        let komga = SampleLibraryServer(config: ServerConfig(kind: .komga, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                        seriesCount: 30, latency: .zero)
        let skipped = await OperatorSearch.run(SearchQuery("Harbor collection:picks"), on: [komga], local: .init())
        XCTAssertEqual(skipped.first?.skippedFilters, 1, "no collections there")
        let categories = SampleLibraryServer(config: ServerConfig(kind: .suwayomi, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                             seriesCount: 30, latency: .zero)
        let third = await OperatorSearch.run(SearchQuery("collection:third"), on: [categories], local: .init())
        XCTAssertEqual(ids(third), Set((1...30).filter { $0 % 3 == 0 }), "Suwayomi's categories")
    }

    /// A series whose listing has no chapter count gets it fetched.
    func testCountsAreFetchedWhenTheListingHasNone() async {
        let server = demo(30)
        let mine = (1...12).map { n in
            SeriesSummary(ref: SeriesRef(serverID: server.config.id, seriesID: String(n)), title: "Mine \(n)", coverURL: nil)
        }
        let few = await OperatorSearch.run(SearchQuery("chapters:<6"), on: [server], local: .init(series: mine))
        XCTAssertEqual(ids(few), Set((1...12).filter { SampleLibraryServer.chapterCount(for: $0) < 6 }))
    }

    private func demo(_ count: Int) -> SampleLibraryServer {
        SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                            seriesCount: count, latency: .zero)
    }

    private func ids(_ results: [ServerSearchResults]) -> Set<Int> {
        Set(results.flatMap(\.series).compactMap { Int($0.ref.seriesID) })
    }

    func testTextAndGenreFilter() async {
        // Mystery is ids 2, 5, 8, ... (n % 3 == 2); every title has "Chronicles".
        let server = demo(30)
        let mystery = await OperatorSearch.run(SearchQuery("Chronicles genre:mystery"), on: [server], local: .init())
        XCTAssertEqual(ids(mystery), Set((1...30).filter { $0 % 3 == 2 }))
        let others = await OperatorSearch.run(SearchQuery("Chronicles -genre:mystery"), on: [server], local: .init())
        XCTAssertEqual(ids(others), Set((1...30).filter { $0 % 3 != 2 }))
    }

    func testFiltersWithoutText() async {
        // Ongoing: even, not a multiple of 5 or 7.
        let result = await OperatorSearch.run(SearchQuery("genre:mystery is:ongoing"), on: [demo(30)], local: .init())
        XCTAssertEqual(ids(result), Set((1...30).filter { $0 % 3 == 2 && SampleLibraryServer.status(for: $0) == .ongoing }))
    }

    func testStatesSearchTheProfilesOwnSeries() async {
        let server = demo(30)
        let mine = [3, 4, 9].map { n in
            SeriesSummary(ref: SeriesRef(serverID: server.config.id, seriesID: String(n)),
                          title: SampleLibraryServer.title(for: n), coverURL: nil)
        }
        let local = OperatorSearch.Local(series: mine, state: { state, s in
            state == .favorite ? ["3", "9"].contains(s.ref.seriesID) : nil
        })
        let result = await OperatorSearch.run(SearchQuery("is:favorite"), on: [server], local: local)
        XCTAssertEqual(ids(result), [3, 9])
    }
}

/// Operator autocomplete (SRC-03).
final class OperatorSuggestionsTests: XCTestCase {
    private func build(_ text: String, tags: [String] = ["Romance", "Science Fiction", "Time Travel"],
                       servers: [String] = ["Home Kavita"], people: [String] = ["Lana Sample"]) -> (items: [OperatorSuggestion], isValue: Bool) {
        OperatorSuggestions.build(text: text, tagNames: tags, serverNames: servers, people: people)
    }

    func testFieldNamesWhileTyping() {
        let s = build("lantern au")
        XCTAssertFalse(s.isValue)
        XCTAssertEqual(s.items.map(\.label), ["author:"])
        XCTAssertEqual(s.items.first?.completion, "lantern author:")
        XCTAssertEqual(build("unr").items.map(\.label), ["is:unread"], "a state's name finds is:")
        XCTAssertEqual(build("-fav").items.map(\.completion), ["-is:favorite "], "the minus stays")
        XCTAssertTrue(build("a").items.isEmpty, "one letter suggests nothing")
        XCTAssertTrue(build("lantern ").items.isEmpty)
    }

    func testValuesAfterAField() {
        let genre = build("is:unread genre:sci")
        XCTAssertTrue(genre.isValue)
        XCTAssertEqual(genre.items.map(\.completion), ["is:unread genre:\"Science Fiction\" "], "values with spaces are quoted")
        XCTAssertEqual(build("is:").items.count, OperatorSuggestions.limit, "every state, up to the limit")
        XCTAssertEqual(build("server:k").items.map(\.label), ["server:\"Home Kavita\""])
        XCTAssertEqual(build("author:\"lana s").items.map(\.label), ["author:\"Lana Sample\""], "an open quote is one word")
        XCTAssertTrue(build("Re:Ze").items.isEmpty, "an unknown field suggests nothing")
        XCTAssertTrue(build("is:unread").items.isEmpty, "a finished value isn't offered again")
    }

    func testGenrePickedMidQueryJoinsTheQuery() {
        XCTAssertEqual(OperatorSuggestions.facetWord(of: "lantern myst"), "myst")
        XCTAssertEqual(OperatorSuggestions.facetWord(of: "lantern -myst"), "myst")
        XCTAssertNil(OperatorSuggestions.facetWord(of: "myst"), "one word opens the genre's page")
        XCTAssertNil(OperatorSuggestions.facetWord(of: "lantern "))
        XCTAssertNil(OperatorSuggestions.facetWord(of: "lantern genre:myst"), "a field gets its own values")
        XCTAssertEqual(OperatorSuggestions.facetCompletion(text: "lantern myst", name: "Mystery", kind: .genre),
                       "lantern genre:Mystery ")
        XCTAssertEqual(OperatorSuggestions.facetCompletion(text: "is:unread -time", name: "Time Travel", kind: .tag),
                       "is:unread -tag:\"Time Travel\" ", "a tag, quoted, minus kept")
        XCTAssertEqual(OperatorSuggestions.facetCompletion(text: "lantern sho", name: "Shounen", kind: .demographic),
                       "lantern genre:Shounen ")
        XCTAssertNil(OperatorSuggestions.facetCompletion(text: "myst", name: "Mystery", kind: .genre))
        // The written query finds the genre.
        let query = SearchQuery("lantern genre:Mystery ")
        XCTAssertTrue(query.usesOperators)
        XCTAssertEqual(query.textSearches, ["lantern"])
    }

    /// Every example on the cheat sheet works as typed, and every field
    /// search suggests is on it.
    func testCheatSheetExamplesParse() {
        let examples = SearchCheatSheet.groups.flatMap(\.entries).map(\.example)
        for example in examples {
            XCTAssertTrue(SearchQuery(example).usesOperators, example)
        }
        let all = SearchCheatSheet.groups.flatMap(\.entries).map { $0.example + " " + $0.meaning }.joined(separator: " ")
        for field in OperatorSuggestions.fields {
            XCTAssertTrue(all.contains(field.name), "\(field.name) isn't on the cheat sheet")
        }
    }

    func testWithoutEachFilter() {
        func options(_ text: String) -> [String] {
            SearchQuery(text).withoutEachFilter.map { "\($0.filter)|\($0.query)" }
        }
        XCTAssertEqual(options("night train genre:\"Slice of Life\" NOT is:unread -tag:food"),
                       ["genre:\"Slice of Life\"|night train NOT is:unread -tag:food",
                        "NOT is:unread|night train genre:\"Slice of Life\" -tag:food",
                        "-tag:food|night train genre:\"Slice of Life\" NOT is:unread"])
        XCTAssertEqual(options("genre:horror"), [], "nothing would be left to search")
        XCTAssertEqual(options("Re:Zero night"), [], "not a filter")
        XCTAssertEqual(options("lantern OR genre:horror"), [])
        XCTAssertEqual(options("lantern (genre:horror)"), [])
    }
}
