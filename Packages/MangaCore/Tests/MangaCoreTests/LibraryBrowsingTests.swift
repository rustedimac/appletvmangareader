import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

private let serverID = UUID(uuidString: "7C9E6679-7425-40DE-944B-E07FC1F90AE7")!

private func series(_ id: String, _ title: String, unread: Int? = nil, library: String? = nil,
                    categories: [String]? = nil, pages: Int? = nil, read: Int? = nil, chapters: Int? = nil) -> SeriesSummary {
    SeriesSummary(ref: SeriesRef(serverID: serverID, seriesID: id), title: title, coverURL: nil, unreadCount: unread,
                  libraryID: library, categoryIDs: categories, pageCount: pages, pagesRead: read, chapterCount: chapters)
}

final class AlphabetIndexTests: XCTestCase {
    func testLetterForTitle() {
        XCTAssertEqual(AlphabetIndex.letter(for: "Ember Chronicles"), "E")
        XCTAssertEqual(AlphabetIndex.letter(for: "élan vital"), "E")
        XCTAssertEqual(AlphabetIndex.letter(for: "[Oneshot] Quiet Harbor"), "O")
        XCTAssertEqual(AlphabetIndex.letter(for: "\u{201C}Quoted\u{201D}"), "Q")
        XCTAssertEqual(AlphabetIndex.letter(for: "ｚｅｐｈｙｒ"), "Z", "full-width Latin folds to A–Z")
        XCTAssertEqual(AlphabetIndex.letter(for: "100 Lanterns"), "#")
        XCTAssertEqual(AlphabetIndex.letter(for: "   "), "#")
        XCTAssertEqual(AlphabetIndex.letters.count, 27)
        XCTAssertEqual(AlphabetIndex.letters.first, "#")
        XCTAssertEqual(AlphabetIndex.letters.last, "Z")
    }

    func testJumpAscending() {
        let titles = ["3 Moons", "Amber", "Birch", "Delta", "Echo"]
        XCTAssertEqual(AlphabetIndex.jump(to: "#", in: titles, hasMore: false), .index(0))
        XCTAssertEqual(AlphabetIndex.jump(to: "B", in: titles, hasMore: false), .index(2))
        XCTAssertEqual(AlphabetIndex.jump(to: "C", in: titles, hasMore: false), .index(3), "missing letter lands on the next")
        XCTAssertEqual(AlphabetIndex.jump(to: "M", in: titles, hasMore: true), .needsMore)
        XCTAssertEqual(AlphabetIndex.jump(to: "M", in: titles, hasMore: false), .index(4), "past the end lands on the last")
        XCTAssertEqual(AlphabetIndex.jump(to: "A", in: [], hasMore: false), .none)
    }

    func testJumpDescending() {
        let titles = ["Zephyr", "Willow", "Meadow", "Ember"]
        XCTAssertEqual(AlphabetIndex.jump(to: "W", in: titles, descending: true, hasMore: false), .index(1))
        XCTAssertEqual(AlphabetIndex.jump(to: "P", in: titles, descending: true, hasMore: false), .index(2))
        XCTAssertEqual(AlphabetIndex.jump(to: "B", in: titles, descending: true, hasMore: true), .needsMore)
    }

    /// Kavita sorts Korean and Japanese titles after Z (John's Light Novel
    /// library, 2026-11-30): they must not count as past any letter.
    func testJumpWithNonLatinTitlesAfterZ() {
        let titles = ["4부 프롤로그", "ePapyrus PDF Document", "Full page photo", "pdf", "Untitled",
                      "고블린 슬레이어", "夜の港"]
        XCTAssertEqual(AlphabetIndex.jump(to: "#", in: titles, hasMore: true), .index(0))
        XCTAssertEqual(AlphabetIndex.jump(to: "F", in: titles, hasMore: true), .index(2))
        XCTAssertEqual(AlphabetIndex.jump(to: "G", in: titles, hasMore: true), .index(3), "missing letter lands on the next")
        XCTAssertEqual(AlphabetIndex.jump(to: "V", in: titles, hasMore: true), .index(5),
                       "past the last Latin title: just after it, without loading every page")
        XCTAssertEqual(AlphabetIndex.jump(to: "Z", in: titles, hasMore: false), .index(5))
    }

    func testJumpDescendingWithNonLatinTitlesFirst() {
        let titles = ["夜の港", "고블린", "Zephyr", "Willow", "Meadow", "Ember", "3 Moons"]
        XCTAssertEqual(AlphabetIndex.jump(to: "W", in: titles, descending: true, hasMore: false), .index(3),
                       "the non-Latin titles at the top don't match every letter")
        XCTAssertEqual(AlphabetIndex.jump(to: "B", in: titles, descending: true, hasMore: true), .index(6))
        XCTAssertEqual(AlphabetIndex.jump(to: "#", in: titles, descending: true, hasMore: false), .index(6),
                       "Korean and Japanese have letters of their own now, so # is the digits at the end")
        XCTAssertEqual(AlphabetIndex.jump(to: "B", in: Array(titles.prefix(5)), descending: true, hasMore: true), .needsMore)
    }
}

/// Korean and Japanese in the same index (John 2026-12-02). Titles are
/// made up for the tests.
final class MultiScriptIndexTests: XCTestCase {
    func testKoreanTitlesFileUnderTheirFirstConsonant() {
        XCTAssertEqual(AlphabetIndex.letter(for: "고요한 바다"), "ㄱ")
        XCTAssertEqual(AlphabetIndex.letter(for: "까마귀 정원"), "ㄱ", "double consonants file under the single one")
        XCTAssertEqual(AlphabetIndex.letter(for: "나무 아래"), "ㄴ")
        XCTAssertEqual(AlphabetIndex.letter(for: "똑똑한 고양이"), "ㄷ")
        XCTAssertEqual(AlphabetIndex.letter(for: "쌍둥이 별"), "ㅅ")
        XCTAssertEqual(AlphabetIndex.letter(for: "「하늘」 이야기"), "ㅎ", "leading brackets are skipped")
        XCTAssertEqual(AlphabetIndex.letter(for: "ㅋㅋ 일기"), "ㅋ", "a bare consonant")
        XCTAssertEqual(AlphabetIndex.letter(for: "\u{1112}\u{1161}\u{11AB}"), "ㅎ", "decomposed Hangul composes first")
    }

    func testKanaTitlesFileUnderTheirRow() {
        XCTAssertEqual(AlphabetIndex.letter(for: "あおい空"), "あ")
        XCTAssertEqual(AlphabetIndex.letter(for: "ぎんいろ"), "か", "voiced kana file under the plain row")
        XCTAssertEqual(AlphabetIndex.letter(for: "ソラの手紙"), "さ", "katakana")
        XCTAssertEqual(AlphabetIndex.letter(for: "ﾄﾞｱの向こう"), "た", "half-width katakana")
        XCTAssertEqual(AlphabetIndex.letter(for: "ぱんだ日和"), "は")
        XCTAssertEqual(AlphabetIndex.letter(for: "ミライ"), "ま")
        XCTAssertEqual(AlphabetIndex.letter(for: "ゆめ"), "や")
        XCTAssertEqual(AlphabetIndex.letter(for: "ルル"), "ら")
        XCTAssertEqual(AlphabetIndex.letter(for: "をとめ"), "わ")
        XCTAssertEqual(AlphabetIndex.letter(for: "【ねこ】の家"), "な", "brackets are skipped")
    }

    func testKanjiTitlesFileUnderTheirReading() {
        let letter = AlphabetIndex.letter(for: "夜の港")
        #if canImport(Darwin)
        XCTAssertEqual(letter, "や", "よるのみなと, from the system's Japanese reading")
        XCTAssertEqual(AlphabetIndex.letter(for: "花火の夜"), "は", "はなび")
        #else
        XCTAssertEqual(letter, "漢", "no Japanese tokenizer on Linux: the kanji entry")
        #endif
    }

    func testIndexShowsOnlyTheScriptsACategoryHas() {
        XCTAssertEqual(AlphabetIndex.letters(for: []), AlphabetIndex.letters, "nothing known yet: # A–Z")
        XCTAssertEqual(AlphabetIndex.letters(for: [.latin]).count, 27)
        let korean = AlphabetIndex.letters(for: [.hangul])
        XCTAssertEqual(korean, ["#", "ㄱ", "ㄴ", "ㄷ", "ㄹ", "ㅁ", "ㅂ", "ㅅ", "ㅇ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"])
        let all = AlphabetIndex.letters(for: [.kana, .latin, .hangul])
        XCTAssertEqual(all.count, 1 + 26 + 14 + 10)
        XCTAssertEqual(all.firstIndex(of: "Z")! + 1, all.firstIndex(of: "ㄱ"), "Latin, then Korean")
        XCTAssertEqual(all.firstIndex(of: "ㅎ")! + 1, all.firstIndex(of: "あ"), "then Japanese")
        XCTAssertEqual(AlphabetIndex.groups(in: ["Amber", "고요한 바다", "100 Lanterns"]), [.latin, .hangul])
        XCTAssertEqual(AlphabetIndex.groups(in: ["ソラの手紙"]), [.kana])
        XCTAssertEqual(AlphabetIndex.groups(in: ["100", "!!"]), [])
        XCTAssertEqual(AlphabetIndex.spokenName("#"), "Numbers and symbols")
        XCTAssertEqual(AlphabetIndex.spokenName("漢"), "Kanji")
    }

    /// Only letters with titles (John 2026-12-03), in index order, # only
    /// when a title needs it.
    func testIndexListsOnlyLettersWithTitles() {
        let titles = ["Willow", "Amber", "나무 아래", "까마귀 정원", "ソラの手紙", "Amber Two"]
        let present = AlphabetIndex.lettersPresent(in: titles)
        XCTAssertEqual(present, ["A", "W", "ㄱ", "ㄴ", "さ"])
        XCTAssertEqual(AlphabetIndex.letters(present: present), ["A", "W", "ㄱ", "ㄴ", "さ"])
        XCTAssertEqual(AlphabetIndex.letters(present: AlphabetIndex.lettersPresent(in: ["100 Lanterns", "Zephyr"])), ["#", "Z"])
        XCTAssertEqual(AlphabetIndex.letters(present: []), [])
    }

    func testMixedCategorySortsInIndexOrder() {
        let titles = ["ソラの手紙", "나무 아래", "Willow", "あおい空", "고요한 바다", "100 Lanterns", "Amber", "ぎんいろ", "까마귀 정원"]
        let items = titles.enumerated().map { series("\($0.offset)", $0.element) }
        let sorted = items.sorted(by: .titleAscending).map(\.title)
        XCTAssertEqual(sorted, ["100 Lanterns", "Amber", "Willow", "고요한 바다", "까마귀 정원", "나무 아래",
                                "あおい空", "ぎんいろ", "ソラの手紙"])
        XCTAssertEqual(items.sorted(by: .titleDescending).map(\.title), sorted.reversed())
        // Every title's letter is at or after the one before it, in index order.
        let ranks = sorted.map { AlphabetIndex.allLetters.firstIndex(of: AlphabetIndex.letter(for: $0))! }
        XCTAssertEqual(ranks, ranks.sorted())
    }

    func testJumpInAMixedCategory() {
        let titles = ["100 Lanterns", "Amber", "Willow", "고요한 바다", "까마귀 정원", "나무 아래", "あおい空", "ぎんいろ", "ソラの手紙"]
        XCTAssertEqual(AlphabetIndex.jump(to: "ㄱ", in: titles, hasMore: false), .index(3))
        XCTAssertEqual(AlphabetIndex.jump(to: "ㄴ", in: titles, hasMore: false), .index(5))
        XCTAssertEqual(AlphabetIndex.jump(to: "ㄷ", in: titles, hasMore: false), .index(6), "missing consonant: the next title")
        XCTAssertEqual(AlphabetIndex.jump(to: "X", in: titles, hasMore: false), .index(3), "past Latin: Korean starts")
        XCTAssertEqual(AlphabetIndex.jump(to: "か", in: titles, hasMore: false), .index(7))
        XCTAssertEqual(AlphabetIndex.jump(to: "さ", in: titles, hasMore: false), .index(8))
        XCTAssertEqual(AlphabetIndex.jump(to: "わ", in: titles, hasMore: true), .needsMore)
        XCTAssertEqual(AlphabetIndex.jump(to: "ㅎ", in: Array(titles.prefix(6)), hasMore: true), .needsMore)
        let descending = Array(titles.reversed())
        XCTAssertEqual(AlphabetIndex.jump(to: "ㄱ", in: descending, descending: true, hasMore: false), .index(4),
                       "Z–A: the last Korean consonant at or before ㄱ")
        XCTAssertEqual(AlphabetIndex.jump(to: "あ", in: descending, descending: true, hasMore: false), .index(2))
    }
}

final class LibrarySortTests: XCTestCase {
    func testClientSideSorting() {
        let items = [series("1", "Willow 10"), series("2", "Willow 9"), series("3", "Amber")]
        XCTAssertEqual(items.sorted(by: .titleAscending).map(\.title), ["Amber", "Willow 9", "Willow 10"])
        XCTAssertEqual(items.sorted(by: .titleDescending).map(\.title), ["Willow 10", "Willow 9", "Amber"])
        let dates: [SeriesRef: Date] = [items[0].ref: Date(timeIntervalSince1970: 100), items[2].ref: Date(timeIntervalSince1970: 200)]
        XCTAssertEqual(items.sorted(by: .recentlyAdded, dates: dates).map(\.ref.seriesID), ["3", "1", "2"],
                       "newest first, undated last")
        XCTAssertEqual(items.sorted(by: .oldestAdded, dates: dates).map(\.ref.seriesID), ["1", "3", "2"],
                       "oldest first, undated still last")
        XCTAssertTrue(LibrarySort.titleAscending.isTitleOrder)
        XCTAssertFalse(LibrarySort.recentlyRead.isTitleOrder)
    }

    /// A sort menu lists each field once; the order button flips every
    /// field but Random.
    func testFieldsAndOrder() {
        XCTAssertEqual(LibrarySort.fields.map(\.title),
                       ["Title", "Author", "Last Updated", "Date Added", "Last Read", "Random"])
        XCTAssertEqual(Set(LibrarySort.fields.flatMap { [$0, $0.reversed] }), Set(LibrarySort.allCases))
        for sort in LibrarySort.allCases {
            XCTAssertEqual(sort.reversed.reversed, sort)
            XCTAssertEqual(sort.reversed.field, sort.field)
            XCTAssertEqual(sort.selecting(sort.field), sort, "the picked field keeps its order")
            if sort != .random { XCTAssertNotEqual(sort.ascending, sort.reversed.ascending) }
        }
        XCTAssertNil(LibrarySort.random.directionLabel)
        XCTAssertEqual(LibrarySort.titleDescending.summary, "Title, Z to A")
        XCTAssertEqual(LibrarySort.oldestRead.summary, "Last Read, Oldest First")
        XCTAssertEqual(LibrarySort.titleDescending.selecting(.recentlyAdded), .recentlyAdded)
    }

    func testGridDensityGrows() {
        XCTAssertLessThan(GridDensity.standard.posterWidth, GridDensity.large.posterWidth)
        XCTAssertEqual(GridDensity.standard.posterWidth, 230, "matches the shelves' poster size")
        XCTAssertEqual(GridDensity.list.posterWidth, GridDensity.standard.posterWidth,
                       "where a platform has no list yet, the list falls back to the standard grid")
    }

    /// Grid is every library's default (John 2026-12-01): a profile layout
    /// saved before then under "gridDensity" reads as Grid unless it was
    /// Large Grid; one saved since ("posterLayout") is kept, except List,
    /// which left the poster sizes on 2026-12-08 and reads as Grid with See
    /// All as a list (`HomeMergeTests.testSavedListPosterSizeMovesToSeeAll`).
    /// A library's own "compact" still reads as List; unknown values fall
    /// back to the default.
    func testOldProfileLayoutReadsAsGridUnlessLarge() throws {
        let decode = { (json: String) in try JSONDecoder().decode(BrowsePreferences.self, from: Data(json.utf8)).gridDensity }
        XCTAssertEqual(try decode(#"{}"#), .standard)
        XCTAssertEqual(try decode(#"{"gridDensity":"compact"}"#), .standard)
        XCTAssertEqual(try decode(#"{"gridDensity":"list"}"#), .standard)
        XCTAssertEqual(try decode(#"{"gridDensity":"large"}"#), .large)
        XCTAssertEqual(try decode(#"{"gridDensity":"huge"}"#), .standard)
        XCTAssertEqual(try decode(#"{"posterLayout":"list"}"#), .standard)
        XCTAssertEqual(try decode(#"{"gridDensity":"large","posterLayout":"list"}"#), .standard)
        var prefs = BrowsePreferences()
        prefs.gridDensity = .large
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self), #"{"posterLayout":"large"}"#)
        // An old Large Grid saves back under its own key until it changes.
        var old = try JSONDecoder().decode(BrowsePreferences.self, from: Data(#"{"gridDensity":"large"}"#.utf8))
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(old), as: UTF8.self), #"{"gridDensity":"large"}"#)
        XCTAssertEqual(old, BrowsePreferences(gridDensity: .large))
        old.gridDensity = .standard
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(old), as: UTF8.self), #"{}"#)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(GridDensity.list), as: UTF8.self), #""list""#)
        let options = try JSONDecoder().decode(LibraryOptions.self,
                                               from: Data(#"{"display":"compact","sort":"random"}"#.utf8))
        XCTAssertEqual(options.display, .list)
        XCTAssertEqual(options.sort, .random)
        let unknown = try JSONDecoder().decode(LibraryOptions.self,
                                               from: Data(#"{"display":"mosaic","sort":"titleDescending"}"#.utf8))
        XCTAssertNil(unknown.display, "an unknown layout uses the profile's")
        XCTAssertEqual(unknown.sort, .titleDescending, "and keeps the other options")
    }

    func testDisplayIsPerLibraryAndResets() {
        var prefs = BrowsePreferences()
        let key = LibraryKey(serverID: UUID(), categoryID: "1")
        prefs.gridDensity = .large
        XCTAssertNil(prefs.resolvedOptions(for: key).display, "unset: the profile's layout applies")
        prefs.setOptions(LibraryOptions(display: .list), for: key)
        XCTAssertEqual(prefs.resolvedOptions(for: key).display, .list)
        XCTAssertFalse(prefs.options(for: key).isEmpty)
        prefs.setOptions(LibraryOptions(), for: key)
        XCTAssertNil(prefs.libraries[key.storageKey], "Reset to Default removes the entry")
    }

    func testReadingStyleAndGridOrder() {
        let base = ReaderSettings(mode: .webtoon, direction: .leftToRight, layout: .double)
        let rtl = LibraryReadingStyle.rightToLeft.apply(to: base)
        XCTAssertEqual(rtl.mode, .webtoon, "a direction never switches a vertical reader to paged")
        XCTAssertEqual(rtl.direction, .rightToLeft)
        XCTAssertEqual(rtl.layout, .double, "other settings are kept")
        XCTAssertEqual(LibraryReadingStyle.vertical.apply(to: .default).mode, .webtoon)
        XCTAssertEqual(LibraryReadingStyle.leftToRight.apply(to: .default).direction, .leftToRight)

        XCTAssertFalse(LibraryOptions().gridIsRightToLeft(defaultDirection: .rightToLeft),
                       "unset grids fill from the top left, even for manga (John, 2026-12-13)")
        let match = LibraryOptions(gridOrder: .automatic)
        XCTAssertFalse(match.gridIsRightToLeft(defaultDirection: .leftToRight))
        XCTAssertTrue(match.gridIsRightToLeft(defaultDirection: .rightToLeft),
                      "Match Reading on My Default follows the profile's direction")
        XCTAssertFalse(LibraryOptions(readingStyle: .rightToLeft).gridIsRightToLeft(defaultDirection: .leftToRight),
                       "a right-to-left library still starts at the left unless asked")
        XCTAssertTrue(LibraryOptions(readingStyle: .rightToLeft, gridOrder: .automatic).gridIsRightToLeft(defaultDirection: .leftToRight))
        XCTAssertFalse(LibraryOptions(readingStyle: .leftToRight, gridOrder: .automatic).gridIsRightToLeft(defaultDirection: .rightToLeft))
        XCTAssertFalse(LibraryOptions(readingStyle: .rightToLeft, gridOrder: .leftToRight).gridIsRightToLeft(defaultDirection: .rightToLeft))
        XCTAssertTrue(LibraryOptions(readingStyle: .leftToRight, gridOrder: .rightToLeft).gridIsRightToLeft(defaultDirection: .leftToRight))
    }

    /// Older builds saved nothing for Match Reading; it now loads as Left to
    /// Right, and a picked Match Reading is saved so it stays.
    func testShelfDirectionDefaultsToLeftToRight() throws {
        XCTAssertEqual(LibraryDefaults.default.gridOrder, .leftToRight)
        let old = try JSONDecoder().decode(LibraryDefaults.self, from: Data("{}".utf8))
        XCTAssertEqual(old.gridOrder, .leftToRight)
        let match = LibraryDefaults(gridOrder: .automatic)
        XCTAssertEqual(try JSONDecoder().decode(LibraryDefaults.self, from: JSONEncoder().encode(match)), match)
    }

    func testDictatedSearchLosesPunctuation() {
        XCTAssertEqual(CrossServerSearch.normalize("Ember chronicles."), "Ember chronicles")
        XCTAssertEqual(CrossServerSearch.normalize(" \u{201C}Harbor\u{201D}? "), "Harbor")
        XCTAssertEqual(CrossServerSearch.normalize("夜の港。"), "夜の港")
        XCTAssertEqual(CrossServerSearch.normalize("Mr. Willow"), "Mr. Willow", "inner punctuation stays")
        XCTAssertNil(CrossServerSearch.normalize(" . "))
    }
}

final class PosterBadgesTests: XCTestCase {
    func testKavitaShowsPageProgress() {
        let b = PosterBadges(series: series("1", "A", unread: 150, pages: 200, read: 50), caption: .pages)
        XCTAssertEqual(b.corner, .none, "unread pages are not a badge")
        XCTAssertEqual(b.progress, 0.25)
        XCTAssertEqual(b.caption, "200 pages")
        XCTAssertEqual(PosterBadges(series: series("1", "A", pages: 1200, read: 1200)).corner, .finished)
        XCTAssertEqual(PosterBadges(series: series("1", "A", pages: 1200, read: 0), caption: .pages).caption, "1,200 pages")
        XCTAssertNil(PosterBadges(series: series("1", "A", pages: 10, read: 0)).progress)
    }

    func testChaptersIsTheDefaultCaption() {
        XCTAssertEqual(PosterCaption.default, .chapters)
        // Kavita lists pages only: no caption until the count arrives.
        let kavita = series("1", "A", unread: 150, pages: 1383, read: 50)
        XCTAssertNil(PosterBadges(series: kavita).caption)
        XCTAssertTrue(PosterCaption.chapters.needsChapterCount(kavita))
        let counted = kavita.withCount(SeriesCount(count: 42))
        XCTAssertEqual(PosterBadges(series: counted).caption, "42 chapters")
        XCTAssertEqual(PosterBadges(series: counted).progress, PosterBadges(series: kavita).progress, "badges unchanged")
        XCTAssertFalse(PosterCaption.chapters.needsChapterCount(counted))
        XCTAssertEqual(PosterBadges(series: kavita.withCount(SeriesCount(count: 1))).caption, "1 chapter")
        XCTAssertEqual(PosterBadges(series: kavita.withCount(SeriesCount(count: 12, unit: .volume))).caption, "12 volumes")
        XCTAssertEqual(PosterBadges(series: kavita.withCount(SeriesCount(count: 1, unit: .book))).caption, "1 book")
        XCTAssertEqual(series("1", "A", chapters: 3).withCount(SeriesCount(count: 9)).chapterCount, 3, "listing wins")
    }

    func testPageListingsGetAnUnreadChapterBadge() {
        // Kavita: unreadCount is pages, so the badge waits for the chapter
        // count fetch, whatever the caption shows.
        let kavita = series("1", "A", unread: 150, pages: 1383, read: 50)
        XCTAssertEqual(PosterBadges(series: kavita, caption: .progress).corner, .none)
        XCTAssertTrue(PosterCaption.progress.needsChapterCount(kavita))
        XCTAssertTrue(PosterCaption.off.needsChapterCount(kavita))
        let counted = kavita.withCount(SeriesCount(count: 42, unread: 30))
        XCTAssertEqual(counted.unreadChapters, 30)
        XCTAssertEqual(PosterBadges(series: counted, caption: .progress).corner, .unread(30))
        XCTAssertFalse(PosterCaption.progress.needsChapterCount(counted))
        // Unread series (0%) get the badge too.
        let fresh = series("1", "A", unread: 100, pages: 100, read: 0).withCount(SeriesCount(count: 5, unread: 5))
        XCTAssertEqual(PosterBadges(series: fresh, caption: .progress).corner, .unread(5))
        // Finished: a check, and no fetch needed.
        let done = series("1", "A", unread: 0, pages: 100, read: 100)
        XCTAssertFalse(PosterCaption.progress.needsChapterCount(done))
        XCTAssertEqual(PosterBadges(series: done.withCount(SeriesCount(count: 5, unread: 0))).corner, .finished)
        // Chapter listings keep their own unread count.
        XCTAssertNil(series("1", "A", unread: 3, chapters: 12).withCount(SeriesCount(count: 12, unread: 9)).unreadChapters)
        // Reading updates it, and a guest never sees the owner's.
        let read = SeriesProgressOverride(unreadCount: 4, chapterCount: 42, pageCount: 1383, pagesRead: 900).applied(to: counted)
        XCTAssertEqual(PosterBadges(series: read).corner, .unread(4))
        XCTAssertNil(GuestSession.withoutServerProgress(counted).unreadChapters)
        // A new chapter after the saved listing said none were left.
        var saved = series("1", "A", unread: 0, chapters: 12)
        saved.unreadChapters = 0
        XCTAssertFalse(SeriesProgressOverride(unreadCount: 1, chapterCount: 13).applied(to: saved).isFinished)
    }

    /// Selecting a cover on the Mac loads its series; the cover changes only then.
    func testProgressIsNewsOnceSomethingWasRead() {
        let listed = series("1", "A", unread: 5, chapters: 6)
        XCTAssertFalse(SeriesProgressOverride(unreadCount: 5, chapterCount: 6, chaptersRead: 1.4).isNews(for: listed), "a chapter only started")
        XCTAssertTrue(SeriesProgressOverride(unreadCount: 4, chapterCount: 6).isNews(for: listed))
        XCTAssertTrue(SeriesProgressOverride(unreadCount: 5, chapterCount: 6).isNews(for: series("1", "A")), "saved without counts")
        let pages = series("1", "A", unread: 70, pages: 100, read: 30)
        XCTAssertFalse(SeriesProgressOverride(unreadCount: 5, chapterCount: 6, pageCount: 100, pagesRead: 30).isNews(for: pages))
        XCTAssertTrue(SeriesProgressOverride(unreadCount: 5, chapterCount: 6, pageCount: 100, pagesRead: 34).isNews(for: pages))
        XCTAssertFalse(SeriesProgressOverride(unreadCount: 5, chapterCount: 6).isNews(for: pages), "pages unknown")
        // A new chapter, with as much read, or unread, as before.
        let finished = series("1", "A", unread: 0, pages: 100, read: 100)
        XCTAssertTrue(SeriesProgressOverride(unreadCount: 1, chapterCount: 6, pageCount: 120, pagesRead: 100).isNews(for: finished))
        XCTAssertTrue(SeriesProgressOverride(unreadCount: 5, chapterCount: 7).isNews(for: listed))
    }

    func testPagesFallBackToChapters() {
        XCTAssertEqual(PosterBadges(series: series("1", "A", unread: 3, chapters: 12), caption: .pages).caption, "12 chapters")
        XCTAssertFalse(PosterCaption.pages.needsChapterCount(series("1", "A", pages: 10, read: 0)))
        XCTAssertTrue(PosterCaption.pages.needsChapterCount(series("1", "A", unread: 2)))
    }

    func testProgressAndOffCaptions() {
        let b = PosterBadges(series: series("1", "A", unread: 3, chapters: 12), caption: .progress)
        XCTAssertNil(b.caption)
        XCTAssertEqual(b.titleProgress, 0.75)
        XCTAssertEqual(b.corner, .unread(3), "corner badge stays")
        XCTAssertEqual(PosterBadges(series: series("1", "A", unread: 4, chapters: 4), caption: .progress).titleProgress, 0,
                       "unread series show an empty bar")
        XCTAssertEqual(PosterBadges(series: series("1", "A", pages: 10, read: 10), caption: .progress).titleProgress, 1)
        XCTAssertNil(PosterBadges(series: series("1", "A", unread: 4), caption: .progress).titleProgress, "nothing to measure")
        XCTAssertFalse(PosterCaption.progress.needsChapterCount(series("1", "A")))
        let off = PosterBadges(series: series("1", "A", unread: 3, chapters: 12), caption: .off)
        XCTAssertNil(off.caption)
        XCTAssertNil(off.titleProgress)
        XCTAssertEqual(off.corner, .unread(3))
        XCTAssertFalse(PosterCaption.off.needsChapterCount(series("1", "A")))
    }

    func testCountUnits() {
        let ref = SeriesRef(serverID: serverID, seriesID: "1")
        func chapter(_ format: ContentFormat?) -> Chapter {
            Chapter(id: UUID().uuidString, seriesRef: ref, title: "", number: 1, pageCount: 1, format: format)
        }
        func two(_ unit: SeriesCountUnit) -> SeriesCount {
            var count = SeriesCount(count: 2, unit: unit, unread: 2)
            count.pages = 2 // one page a chapter
            return count
        }
        XCTAssertEqual(SeriesCount(chapters: [chapter(nil), chapter(.images)]), two(.chapter))
        XCTAssertEqual(SeriesCount(chapters: [chapter(.epub), chapter(.pdf)]), two(.book))
        XCTAssertEqual(SeriesCount(chapters: [chapter(nil)], seriesFormat: .epub).unit, .book)
        XCTAssertEqual(SeriesCount(chapters: []).count, 0)
    }

    func testSuwayomiShowsUnreadChapters() {
        let b = PosterBadges(series: series("1", "A", unread: 3, chapters: 12))
        XCTAssertEqual(b.corner, .unread(3))
        XCTAssertEqual(b.progress, 0.75)
        XCTAssertEqual(b.caption, "12 chapters")
        XCTAssertEqual(b.accessibilityValue, "3 unread, 75 percent read, 12 chapters")
        XCTAssertEqual(PosterBadges(series: series("1", "A", unread: 0, chapters: 1)).corner, .finished)
        XCTAssertEqual(PosterBadges(series: series("1", "A", unread: 0, chapters: 1)).caption, "1 chapter")
    }

    func testFallsBackToUnreadCount() {
        XCTAssertEqual(PosterBadges(series: series("1", "A", unread: 4)), PosterBadges(corner: .unread(4)))
        XCTAssertEqual(PosterBadges(series: series("1", "A", unread: 0)), PosterBadges())
        XCTAssertEqual(PosterBadges(series: series("1", "A")), PosterBadges())
    }
}

final class HomeLayoutTests: XCTestCase {
    func testDefaultOrderAndHiding() {
        var layout = HomeLayout()
        XCTAssertEqual(layout.visibleRows, HomeLayout.defaultOrder)
        XCTAssertTrue(layout.isDefault)
        layout.setHidden(.newlyAdded, true)
        XCTAssertFalse(layout.visibleRows.contains(.newlyAdded))
        XCTAssertTrue(layout.rows.contains(.newlyAdded), "hidden rows keep their place")
        layout.setHidden(.newlyAdded, false)
        XCTAssertTrue(layout.isDefault)
    }

    func testMoving() {
        var layout = HomeLayout()
        XCTAssertFalse(layout.canMove(.continueReading, by: -1))
        XCTAssertTrue(layout.canMove(.continueReading, by: 1))
        layout.move(.caughtUp, by: -10)
        XCTAssertEqual(layout.rows.first, .caughtUp)
        layout.move(.favorites, by: 1)
        XCTAssertEqual(layout.rows, [.caughtUp, .continueReading, .atAGlance, .pickUpAgain, .favorites, .recentlyUpdated, .newlyAdded])
        layout.move(.favorites, by: 99)
        XCTAssertEqual(layout.rows.last, .favorites)
        XCTAssertFalse(layout.canMove(.favorites, by: 1))
    }

    func testDecodingKeepsKnownKindsAndRestoresMissingOnes() throws {
        // Saved by a version without Up to Date or Pick Up Again, plus a
        // kind from the future.
        let json = #"{"order":["newlyAdded","futureRow","continueReading","favorites","recentlyUpdated"],"hidden":["favorites","futureRow"]}"#
        let layout = try JSONDecoder().decode(HomeLayout.self, from: Data(json.utf8))
        XCTAssertEqual(layout.rows, [.newlyAdded, .caughtUp, .continueReading, .atAGlance, .favorites, .pickUpAgain,
                                     .recentlyUpdated],
                       "Up to Date goes back after New, At a Glance after Continue Reading, Pick Up Again after Favorites, which precede them by default")
        XCTAssertEqual(layout.hidden, [.favorites])
        XCTAssertEqual(layout.visibleRows, [.newlyAdded, .caughtUp, .continueReading, .atAGlance, .pickUpAgain,
                                            .recentlyUpdated])
    }
}

extension HomeLayoutTests {
    /// Continue Reading is posters until Card is picked, the choice is saved
    /// only when it isn't the default, and Reset Home Rows leaves it alone.
    func testContinueReadingStyleDefaultsToPostersAndRoundTrips() throws {
        var layout = HomeLayout()
        XCTAssertEqual(layout.continueReadingStyle, .posters)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(layout), as: UTF8.self).contains("continueReadingStyle"),
                       "the default isn't written")

        layout.continueReadingStyle = .card
        XCTAssertFalse(layout.isDefault)
        XCTAssertTrue(layout.rowsAreDefault, "the style isn't part of the row order")
        let decoded = try JSONDecoder().decode(HomeLayout.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(decoded.continueReadingStyle, .card)
        XCTAssertEqual(decoded, layout)

        layout.setHidden(.favorites, true)
        layout.resetRows()
        XCTAssertEqual(layout.continueReadingStyle, .card, "Reset Home Rows keeps the style")
    }

    func testContinueReadingStyleFromOlderOrNewerVersionsReadsAsPosters() throws {
        let old = try JSONDecoder().decode(HomeLayout.self, from: Data(#"{"order":[],"hidden":[]}"#.utf8))
        XCTAssertEqual(old.continueReadingStyle, .posters)
        let future = try JSONDecoder().decode(HomeLayout.self,
                                              from: Data(#"{"order":[],"hidden":[],"continueReadingStyle":"carousel"}"#.utf8))
        XCTAssertEqual(future.continueReadingStyle, .posters)
        XCTAssertEqual(ContinueReadingStyle.allCases.map(\.title), ["Posters", "Card"])
    }
}

final class BrowsePreferencesTests: XCTestCase {
    let profile = UUID()

    /// Settings > Theme was removed (2026-11-28). Preferences saved with a
    /// theme still decode, keep everything else, and drop the theme on save.
    func testStoredThemeFromOlderVersionIsIgnored() throws {
        let old = Data(#"{"theme":"blackStock","gridDensity":"large","showsProgressPercent":false}"#.utf8)
        let prefs = try JSONDecoder().decode(BrowsePreferences.self, from: old)
        XCTAssertEqual(prefs.gridDensity, .large)
        XCTAssertFalse(prefs.showsProgressPercent)
        let encoded = String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self)
        XCTAssertFalse(encoded.contains("theme"), encoded)
        XCTAssertEqual(try JSONDecoder().decode(BrowsePreferences.self, from: Data(#"{"theme":"celadon"}"#.utf8)),
                       BrowsePreferences())
    }

    func testDefaultsEncodeToNothingAndOldStateDecodes() throws {
        let data = try JSONEncoder().encode(BrowsePreferences())
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "{}")
        var prefs = BrowsePreferences()
        prefs.posterCaption = .progress
        let encoded = try JSONEncoder().encode(prefs)
        XCTAssertEqual(String(decoding: encoded, as: UTF8.self), #"{"posterCaption":"progress"}"#)
        XCTAssertEqual(try JSONDecoder().decode(BrowsePreferences.self, from: encoded).posterCaption, .progress)
        XCTAssertEqual(try JSONDecoder().decode(BrowsePreferences.self, from: Data(#"{"posterCaption":"sparkles"}"#.utf8)).posterCaption,
                       .chapters, "unknown values fall back")
        let old = #"{"serverSettings":{},"favorites":[],"progress":{},"defaultReaderSettings":{"mode":"paged","direction":"rightToLeft","layout":"double","firstPageAlone":true,"shiftPairing":false,"background":"black","webtoonWidth":0.6,"webtoonScrollStep":0.75},"readerOverrides":{}}"#
        let decoded = try JSONDecoder().decode(ProfileData.self, from: Data(old.utf8))
        XCTAssertNil(decoded.browse)
        let summary = #"{"ref":{"serverID":"7C9E6679-7425-40DE-944B-E07FC1F90AE7","seriesID":"1"},"title":"T","unreadCount":2}"#
        let s = try JSONDecoder().decode(SeriesSummary.self, from: Data(summary.utf8))
        XCTAssertNil(s.pageCount)
        XCTAssertNil(s.chapterCount)
    }

    func testRoundTripThroughStateStore() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        let key = LibraryKey(serverID: serverID, categoryID: "4")
        state.updateBrowse(profile: p) {
            $0.gridDensity = .large
            $0.home.setHidden(.newlyAdded, true)
            $0.setOptions(LibraryOptions(sort: .recentlyAdded, readingStyle: .rightToLeft), for: key)
        }
        let store = StateStore(backing: InMemoryKeyValueStore())
        store.save(state)
        let loaded = store.load().browse(profile: p)
        XCTAssertEqual(loaded.gridDensity, .large)
        XCTAssertTrue(loaded.home.isHidden(.newlyAdded))
        XCTAssertEqual(loaded.options(for: key).sort, .recentlyAdded)

        // Back to defaults stores nothing.
        state.updateBrowse(profile: p) { $0 = BrowsePreferences() }
        XCTAssertNil(state.profileData[p.uuidString]?.browse)
    }

    func testLibraryReadingStyleAppliesUnlessSeriesHasOwnSettings() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        state.setDefaultReaderSettings(ReaderSettings(mode: .paged, direction: .rightToLeft), profile: p)
        state.updateBrowse(profile: p) {
            $0.setOptions(LibraryOptions(readingStyle: .leftToRight), for: LibraryKey(serverID: serverID, categoryID: "comics"))
            $0.setOptions(LibraryOptions(readingStyle: .vertical), for: LibraryKey(serverID: serverID, categoryID: "webtoon"))
        }
        let comic = series("1", "Orbit", library: "comics")
        let strip = series("2", "Summit", categories: ["webtoon", "comics"])
        let other = series("3", "Meadow", library: "manga")
        XCTAssertEqual(state.readerSettings(for: comic, profile: p).direction, .leftToRight)
        XCTAssertEqual(state.readerSettings(for: strip, profile: p).mode, .webtoon, "first category with a style wins")
        XCTAssertEqual(state.readerSettings(for: other, profile: p), ReaderSettings(mode: .paged, direction: .rightToLeft))

        // Changed in the reader: the series' own direction wins over the
        // library's, setting by setting.
        let own = ReaderSettings(mode: .paged, direction: .rightToLeft, layout: .single)
        state.recordReaderSettingsChange(from: state.readerSettings(for: comic, profile: p), to: own,
                                         for: comic, profile: p)
        XCTAssertEqual(state.readerSettings(for: comic, profile: p), own)
        XCTAssertEqual(state.defaultReaderSettings(for: comic, profile: p).direction, .leftToRight,
                       "Reset to Default goes back to the library's style")
    }

    func testPdfAndEpubSeriesReadLeftToRightByDefault() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        state.setDefaultReaderSettings(ReaderSettings(mode: .paged, direction: .rightToLeft), profile: p)
        var pdf = series("4", "Atlas", library: "docs")
        pdf.format = .pdf
        var book = series("5", "Harbor", library: "docs")
        book.format = .epub
        let scan = series("6", "Ember", library: "docs")
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).mode, .paged)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).direction, .leftToRight)
        XCTAssertEqual(state.readerSettings(for: book, profile: p).direction, .leftToRight)
        XCTAssertEqual(state.readerSettings(for: scan, profile: p).direction, .rightToLeft,
                       "image series keep the profile default")

        state.updateBrowse(profile: p) {
            $0.setOptions(LibraryOptions(readingStyle: .rightToLeft), for: LibraryKey(serverID: serverID, categoryID: "manga"))
        }
        var mangaPdf = series("7", "Quarry", library: "manga")
        mangaPdf.format = .pdf
        XCTAssertEqual(state.readerSettings(for: mangaPdf, profile: p).direction, .rightToLeft,
                       "a library reading style wins over the PDF default")

        state.recordReaderSettingsChange(from: state.readerSettings(for: pdf, profile: p),
                                         to: state.readerSettings(for: pdf, profile: p).with(\.direction, .rightToLeft),
                                         for: pdf, profile: p)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).direction, .rightToLeft, "a series' own settings win")
        XCTAssertEqual(state.defaultReaderSettings(for: pdf, profile: p).direction, .leftToRight,
                       "Reset to Default goes back to left to right")
    }

    func testPDFDefaultsGoTheirOwnWayOnceChanged() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        var pdf = series("4", "Atlas", library: "docs")
        pdf.format = .pdf
        let manga = series("6", "Ember", library: "docs")

        state.setDefaultReaderSettings(ReaderSettings(background: .gray), profile: p)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).background, .gray, "follows until changed")

        state.setPDFReaderSettings(state.pdfReaderSettings(profile: p).with(\.background, .white), profile: p)
        state.setDefaultReaderSettings(ReaderSettings(mode: .webtoon, background: .black), profile: p)
        XCTAssertEqual(state.readerSettings(for: manga, profile: p).background, .black)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).background, .white)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).mode, .paged)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).direction, .leftToRight)

        // What every page reader shares follows the profile default.
        state.setDefaultReaderSettings(ReaderSettings(background: .black, lookUpLanguage: "de", fourKoma: .off), profile: p)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).lookUpLanguage, "de")
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).fourKoma, .off, "the PDF page has no 4-Koma row")
        // Set as Default on a PDF leaves manga's pages alone.
        state.setDefaultReaderSettings(state.readerSettings(for: pdf, profile: p).with(\.fit, .width).with(\.lookUpLanguage, "fr"),
                                       from: pdf, profile: p)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).fit, .width)
        XCTAssertEqual(state.readerSettings(for: manga, profile: p).fit, .screen)
        XCTAssertEqual(state.readerSettings(for: manga, profile: p).background, .black)
        XCTAssertEqual(state.readerSettings(for: manga, profile: p).lookUpLanguage, "fr")

        var tankobon = pdf
        tankobon.serverReadingStyle = .rightToLeft
        XCTAssertEqual(state.readerSettings(for: tankobon, profile: p).direction, .rightToLeft,
                       "the server's direction still counts while the PDF default has the app's own")
        state.setPDFReaderSettings(state.pdfReaderSettings(profile: p).with(\.direction, .rightToLeft), profile: p)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: p).direction, .rightToLeft)
    }

    func testDismissedContinueReadingReturnsWhenReadAgain() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        let a = series("1", "A"), b = series("2", "B")
        state.recordProgress(a.ref, chapterID: "c1", page: 2, completed: false, profile: p, now: Date(timeIntervalSince1970: 100))
        state.updateBrowse(profile: p) { $0.dismissFromContinueReading(a.ref, at: Date(timeIntervalSince1970: 200)) }
        XCTAssertEqual(state.filterContinueReading([a, b], profile: p).map(\.title), ["B"])
        state.recordProgress(a.ref, chapterID: "c1", page: 3, completed: false, profile: p, now: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(state.filterContinueReading([a, b], profile: p).map(\.title), ["A", "B"])
    }

    func testCaughtUpFollowsSeriesDetail() {
        var prefs = BrowsePreferences()
        let s = series("1", "Willow", unread: 1)
        func detail(read: [Bool]) -> SeriesDetail {
            SeriesDetail(summary: s, synopsis: nil, authors: [], genres: [], status: nil,
                         chapters: read.enumerated().map { i, r in
                             Chapter(id: "\(i)", seriesRef: s.ref, title: "Chapter \(i + 1)", number: Double(i + 1),
                                     pageCount: 20, isRead: r)
                         })
        }
        prefs.noteCaughtUp(detail(read: [true, false]), now: Date(timeIntervalSince1970: 1))
        XCTAssertTrue(prefs.caughtUp.isEmpty)
        prefs.noteCaughtUp(detail(read: [true, true]), now: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(prefs.caughtUp.map(\.series.title), ["Willow"])
        XCTAssertEqual(prefs.caughtUp.first?.series.unreadCount, 0)
        prefs.noteCaughtUp(detail(read: [true, true]), now: Date(timeIntervalSince1970: 3))
        XCTAssertEqual(prefs.caughtUp.first?.caughtUpAt, Date(timeIntervalSince1970: 2), "seeing it again keeps the date")

        XCTAssertFalse(prefs.pruneCaughtUp(seenIn: [series("1", "Willow", unread: 0)]))
        XCTAssertTrue(prefs.pruneCaughtUp(seenIn: [series("1", "Willow", unread: 2)]), "a new chapter ends Up to Date")
        XCTAssertTrue(prefs.caughtUp.isEmpty)

        for n in 0..<(BrowsePreferences.caughtUpLimit + 5) {
            let other = series("x\(n)", "S\(n)")
            prefs.noteCaughtUp(SeriesDetail(summary: other, synopsis: nil, authors: [], genres: [], status: nil,
                                            chapters: [Chapter(id: "c", seriesRef: other.ref, title: "1", number: 1, pageCount: 1, isRead: true)]),
                               now: Date(timeIntervalSince1970: Double(10 + n)))
        }
        XCTAssertEqual(prefs.caughtUp.count, BrowsePreferences.caughtUpLimit)
        XCTAssertEqual(prefs.caughtUp.first?.series.title, "S\(BrowsePreferences.caughtUpLimit + 4)", "newest first")
    }

    func testRemovingServerClearsItsBrowseData() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        let server = ServerConfig(id: serverID, kind: .kavita, name: "K", baseURL: URL(string: "http://k")!)
        state.addServer(server)
        state.updateBrowse(profile: p) {
            $0.gridDensity = .large
            $0.setOptions(LibraryOptions(sort: .recentlyRead), for: LibraryKey(serverID: serverID, categoryID: "1"))
            $0.dismissFromContinueReading(series("1", "A").ref, at: Date())
        }
        XCTAssertEqual(state.visibleCaughtUp(profile: p).count, 0)
        state.removeServer(serverID)
        let prefs = state.browse(profile: p)
        XCTAssertTrue(prefs.libraries.isEmpty)
        XCTAssertTrue(prefs.dismissedContinueReading.isEmpty)
        XCTAssertEqual(prefs.gridDensity, .large, "profile-wide settings stay")
    }
}

final class LibrarySortClientTests: XCTestCase {
    func testKavitaSendsSortOptions() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/Plugin/authenticate", body: #"{"username":"u","token":"jwt"}"#)
        mock.on("POST", "api/Series/v2", body: #"[{"id":5,"name":"Harbor Lights","pages":40,"pagesRead":10,"libraryId":1}]"#)
        let client = KavitaClient(config: ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k.local")!),
                                  apiKey: "KEY", transport: mock)
        let page = try await client.series(in: MangaCategory(id: "1", name: "L"), page: 1, pageSize: 10, sort: .recentlyRead)
        XCTAssertEqual(page.items.first?.pageCount, 40)
        XCTAssertEqual(page.items.first?.pagesRead, 10)
        let sort = try XCTUnwrap(jsonBody(mock.lastRequest(containing: "api/Series/v2"))["sortOptions"] as? [String: Any])
        XCTAssertEqual(sort["sortField"] as? Int, 7)
        XCTAssertEqual(sort["isAscending"] as? Bool, false)

        _ = try await client.series(in: MangaCategory(id: "1", name: "L"), page: 1, pageSize: 10)
        let plain = try XCTUnwrap(jsonBody(mock.lastRequest(containing: "api/Series/v2"))["sortOptions"] as? [String: Any])
        XCTAssertEqual(plain["sortField"] as? Int, 1)
        XCTAssertEqual(plain["isAscending"] as? Bool, true)
        XCTAssertEqual(KavitaClient.sortOptions(.recentlyUpdated).sortField, 4)
        XCTAssertEqual(KavitaClient.sortOptions(.recentlyAdded).sortField, 2)
        XCTAssertEqual(KavitaClient.sortOptions(.titleDescending).isAscending, false)
        XCTAssertEqual(KavitaClient.sortOptions(.oldestAdded).sortField, 2)
        XCTAssertEqual(KavitaClient.sortOptions(.oldestAdded).isAscending, true)
    }

    /// Last Read, oldest first: the started series, then the never read
    /// ones by title, which Kavita alone would put first.
    func testKavitaOldestReadPutsNeverReadLast() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/Plugin/authenticate", body: #"{"username":"u","token":"jwt"}"#)
        mock.onBody("POST", "api/Series/v2", bodyContains: #""sortField":7"#,
                    body: #"[{"id":5,"name":"Five"},{"id":6,"name":"Six"},{"id":7,"name":"Seven"}]"#)
        mock.onBody("POST", "api/Series/v2", bodyContains: #""sortField":1"#, body: #"[{"id":8,"name":"Eight"}]"#)
        let client = KavitaClient(config: ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k.local")!),
                                  apiKey: "KEY", transport: mock)
        var ids: [[String]] = []
        for page in 1...3 {
            let found = try await client.series(in: MangaCategory(id: "1", name: "L"), page: page, pageSize: 2, sort: .oldestRead)
            ids.append(found.items.map(\.ref.seriesID))
        }
        XCTAssertEqual(ids, [["5", "6"], ["7"], ["8"]])
        let unread = try XCTUnwrap(mock.lastRequest(containing: "api/Series/v2"))
        XCTAssertTrue(unread.url?.query?.contains("pageNumber=1") == true, "the never read ones start at their own first page")
    }

    func testSuwayomiSortsByDatesAndCachesLaterPages() async throws {
        let mock = MockTransport()
        mock.onGraphQL("category(id", body: loadFixture("suwayomi-category-dates"))
        let client = SuwayomiClient(config: ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "http://s.local")!),
                                    username: nil, password: nil, transport: mock)
        let cat = MangaCategory(id: "1", name: "C")
        let added = try await client.series(in: cat, page: 1, pageSize: 2, sort: .recentlyAdded)
        XCTAssertEqual(added.items.map(\.title), ["Birch Hollow", "Cedar Gate"])
        XCTAssertEqual(added.items.first?.chapterCount, 4)
        XCTAssertTrue(added.hasMore)
        let rest = try await client.series(in: cat, page: 2, pageSize: 2, sort: .recentlyAdded)
        XCTAssertEqual(rest.items.map(\.title), ["Amber Road"])
        XCTAssertEqual(mock.requests.count, 1, "page 2 reuses page 1's download")

        let read = try await client.series(in: cat, page: 1, pageSize: 3, sort: .recentlyRead)
        XCTAssertEqual(read.items.map(\.title), ["Amber Road", "Birch Hollow", "Cedar Gate"], "never read goes last, by title")
        let oldest = try await client.series(in: cat, page: 1, pageSize: 3, sort: .oldestAdded)
        XCTAssertEqual(oldest.items.map(\.title), ["Amber Road", "Cedar Gate", "Birch Hollow"])
        XCTAssertEqual(mock.requests.count, 3, "page 1 always refreshes")
        let body = String(decoding: mock.requests.last?.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(body.contains("inLibraryAt"), body)
    }

    func testSuwayomiFallsBackWhenServerRejectsExtraFields() async throws {
        let mock = MockTransport()
        mock.onGraphQL("inLibraryAt", body: #"{"errors":[{"message":"Validation error: Field 'inLibraryAt' undefined"}]}"#)
        mock.onGraphQL("category(id", body: #"{"data":{"category":{"mangas":{"nodes":[{"id":1,"title":"Quiet Pond","unreadCount":1,"inLibrary":true}]}}}}"#)
        let client = SuwayomiClient(config: ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "http://s.local")!),
                                    username: nil, password: nil, transport: mock)
        let page = try await client.series(in: MangaCategory(id: "1", name: "C"), page: 1, pageSize: 10, sort: .recentlyUpdated)
        XCTAssertEqual(page.items.map(\.title), ["Quiet Pond"])
        XCTAssertNil(page.items.first?.chapterCount)
        XCTAssertEqual(mock.requests.count, 2)
    }

    func testDemoServerSortsByTitle() async throws {
        let server = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "D", baseURL: URL(string: "https://demo.invalid")!),
                                         seriesCount: 20, latency: .zero)
        let all = MangaCategory(id: "all", name: "All")
        let asc = try await server.series(in: all, page: 1, pageSize: 20, sort: .titleAscending).items.map(\.title)
        XCTAssertEqual(Array(asc.prefix(3)), ["Ember Chronicles 1", "Ember Chronicles 9", "Ember Chronicles 17"])
        XCTAssertEqual(asc.last, "Zephyr Chronicles 16")
        let desc = try await server.series(in: all, page: 1, pageSize: 20, sort: .titleDescending).items.map(\.title)
        XCTAssertEqual(desc, asc.reversed())
        let added = try await server.series(in: all, page: 1, pageSize: 3, sort: .recentlyAdded).items.map(\.ref.seriesID)
        XCTAssertEqual(added, ["20", "19", "18"])
        let oldest = try await server.series(in: all, page: 1, pageSize: 3, sort: .oldestAdded).items.map(\.ref.seriesID)
        XCTAssertEqual(oldest, ["1", "2", "3"])
        XCTAssertEqual(AlphabetIndex.jump(to: "M", in: asc, hasMore: false), .index(asc.firstIndex(of: "Meadow Chronicles 4")!))
    }
}

final class ChapterRowDetailTests: XCTestCase {
    func testUnreadChaptersShowPageCount() {
        let ref = SeriesRef(serverID: serverID, seriesID: "1")
        XCTAssertEqual(Chapter(id: "1", seriesRef: ref, title: "Volume 1", number: 1, pageCount: 184).rowDetail, "184 pages")
        XCTAssertEqual(Chapter(id: "1", seriesRef: ref, title: "Volume 1", number: 1, pageCount: 1).rowDetail, "1 page")
        XCTAssertEqual(Chapter(id: "1", seriesRef: ref, title: "C", number: 1, pageCount: 0).rowDetail, "", "Suwayomi before pages load")
        XCTAssertEqual(Chapter(id: "1", seriesRef: ref, title: "C", number: 1, pageCount: 20, lastPageRead: 4).rowDetail, "Page 5 of 20")
        XCTAssertEqual(Chapter(id: "1", seriesRef: ref, title: "C", number: 1, pageCount: 20, isRead: true).rowDetail, "Read")
    }

    /// Date, pages, release group (John, 2026-12-08): the group goes last so
    /// it's what a short row cuts, never the date.
    func testChapterDetailLineOrder() {
        XCTAssertEqual(Chapter.detailLine(date: "Jan 26, 2023", rowDetail: "17 pages", group: "Cirno9baka"),
                       "Jan 26, 2023 · 17 pages · Cirno9baka")
        XCTAssertEqual(Chapter.detailLine(date: "Jan 26, 2023", rowDetail: "17 pages", group: nil), "Jan 26, 2023 · 17 pages")
        XCTAssertEqual(Chapter.detailLine(date: nil, rowDetail: "", group: "Kizen Manga"), "Kizen Manga")
        XCTAssertEqual(Chapter.detailLine(date: "Jan 26, 2023", rowDetail: "Page 5 of 20", group: ""), "Jan 26, 2023 · Page 5 of 20")
    }
}

final class DemoFinishedSeriesTests: XCTestCase {
    func testMarkAllReadFinishesTheSeries() async throws {
        let server = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "D", baseURL: URL(string: "https://demo.invalid")!),
                                         latency: .zero)
        server.markAllRead(seriesID: "1")
        let detail = try await server.seriesDetail("1")
        XCTAssertTrue(detail.chapters.allSatisfy(\.isRead))
        var prefs = BrowsePreferences()
        prefs.noteCaughtUp(detail, now: Date())
        XCTAssertEqual(prefs.caughtUp.map(\.series.ref.seriesID), ["1"])
        let page = try await server.series(in: MangaCategory(id: "all", name: "All"), page: 1, pageSize: 1)
        XCTAssertEqual(PosterBadges(series: page.items[0]).corner, .finished)
    }

    /// Series page Bookmarks section: collapsed by default, a series keeps
    /// only a choice that differs from the default, and changing the
    /// default drops choices that now match it.
    func testBookmarksSectionDefaultAndSeriesChoice() throws {
        let one = SeriesRef(serverID: UUID(), seriesID: "1")
        let two = SeriesRef(serverID: UUID(), seriesID: "2")
        var prefs = BrowsePreferences()
        XCTAssertEqual(prefs.bookmarksSection, .collapsed)
        XCTAssertEqual(prefs.bookmarksSection(for: one), .collapsed)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self), "{}")

        prefs.setBookmarksSection(.expanded, for: one)
        XCTAssertEqual(prefs.bookmarksSection(for: one), .expanded)
        XCTAssertEqual(prefs.bookmarksSection(for: two), .collapsed)
        prefs.setBookmarksSection(.collapsed, for: one)
        XCTAssertTrue(prefs.seriesBookmarksSection.isEmpty, "a choice equal to the default isn't kept")

        prefs.setBookmarksSection(.expanded, for: one)
        prefs.setBookmarksSectionDefault(.expanded)
        XCTAssertTrue(prefs.seriesBookmarksSection.isEmpty, "choices matching the new default are dropped")
        prefs.setBookmarksSection(.collapsed, for: two)

        let data = try JSONEncoder().encode(prefs)
        let back = try JSONDecoder().decode(BrowsePreferences.self, from: data)
        XCTAssertEqual(back.bookmarksSection(for: one), .expanded)
        XCTAssertEqual(back.bookmarksSection(for: two), .collapsed)

        let odd = try JSONDecoder().decode(BrowsePreferences.self, from: Data(
            #"{"bookmarksSection":"sideways","seriesBookmarksSection":{"a|1":"expanded","a|2":"sideways"}}"#.utf8))
        XCTAssertEqual(odd.bookmarksSection, .collapsed, "unknown values fall back to the default")
        XCTAssertEqual(odd.seriesBookmarksSection, ["a|1": .expanded], "one unreadable choice costs only itself")

        for i in 0..<(BrowsePreferences.seriesSectionLimit + 5) {
            prefs.setBookmarksSection(.collapsed, for: SeriesRef(serverID: UUID(), seriesID: "\(i)"))
        }
        XCTAssertEqual(prefs.seriesBookmarksSection.count, BrowsePreferences.seriesSectionLimit)
    }

    /// Chapter Layout: rows by default; a series keeps only a layout that
    /// differs from the default, and switching it back forgets it.
    func testChapterLayoutDefaultAndSeriesChoice() throws {
        let one = SeriesRef(serverID: UUID(), seriesID: "1")
        let two = SeriesRef(serverID: UUID(), seriesID: "2")
        var prefs = BrowsePreferences()
        XCTAssertEqual(prefs.chapterLayout(for: one), .list)

        prefs.setChapterLayout(.grid, for: one)
        XCTAssertEqual(prefs.chapterLayout(for: one), .grid)
        XCTAssertEqual(prefs.chapterLayout(for: two), .list)
        prefs.setChapterLayout(.list, for: one)
        XCTAssertTrue(prefs.seriesChapterLayout.isEmpty, "switching back to the default forgets the series")

        prefs.setChapterLayout(.grid, for: one)
        prefs.setChapterLayoutDefault(.grid)
        XCTAssertTrue(prefs.seriesChapterLayout.isEmpty, "layouts matching the new default are dropped")
        prefs.setChapterLayout(.list, for: two)

        let back = try JSONDecoder().decode(BrowsePreferences.self, from: try JSONEncoder().encode(prefs))
        XCTAssertEqual(back.chapterLayout(for: one), .grid)
        XCTAssertEqual(back.chapterLayout(for: two), .list)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(BrowsePreferences()), as: UTF8.self), "{}")
    }

    /// Chapter Order: newest first by default, saved only when set to
    /// oldest first (John, 2026-12-14).
    func testChapterOrderDefaultsToNewestFirst() throws {
        var prefs = BrowsePreferences()
        XCTAssertFalse(prefs.chaptersOldestFirst)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self), "{}")
        prefs.chaptersOldestFirst = true
        let json = String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self)
        XCTAssertEqual(json, #"{"chaptersOldestFirst":true}"#)
        let back = try JSONDecoder().decode(BrowsePreferences.self, from: Data(json.utf8))
        XCTAssertTrue(back.chaptersOldestFirst)
        let odd = try JSONDecoder().decode(BrowsePreferences.self, from: Data(#"{"chaptersOldestFirst":"yes"}"#.utf8))
        XCTAssertFalse(odd.chaptersOldestFirst, "an unreadable value falls back to newest first")
    }
}
