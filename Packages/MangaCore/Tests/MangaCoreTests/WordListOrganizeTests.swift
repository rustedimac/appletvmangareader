import XCTest
@testable import MangaCore

final class WordListOrganizeTests: XCTestCase {
    let server = UUID()

    func seen(_ series: String, page: Int = 1) -> WordAppearance {
        WordAppearance(series: SeriesSummary(ref: SeriesRef(serverID: server, seriesID: series), title: "Sample Series \(series)", coverURL: nil),
                       chapterID: "c1", chapterTitle: "Chapter 1", page: page, sentence: "悩むんよね？",
                       date: Date(timeIntervalSince1970: 10))
    }

    func nayamu() -> WordListEntry {
        .word(entryID: 1_589_480, text: "悩む", reading: "なやむ", meanings: ["to be worried"], meaningLanguage: "eng",
              partsOfSpeech: ["godan verb", "intransitive"], jlpt: 3, isCommon: true, now: Date(timeIntervalSince1970: 10))
    }

    func testAutomaticTagsCanBeRemovedRenamedAndAddedTo() {
        var list = WordList()
        list.save(nayamu(), at: seen("1"))
        let id = nayamu().id
        XCTAssertEqual(list.tags(of: list.entry(id)!).map(\.name), ["Sample Series 1", "N3", "Verb", "New"])
        XCTAssertEqual(list.tags(of: list.entry(id)!, lookups: WordLookups(count: 3)).last?.name, WordList.keepsComingUp)

        list.setTag("N3", on: false, automatic: true, for: id)
        list.setTag("Chapter 3 review", on: true, automatic: false, for: id)
        list.setStatus(.known, for: id)
        list.renameTag(WordTag(key: "Verb", name: "Verb", isAutomatic: true), to: "動詞")
        let tags = list.tags(of: list.entry(id)!)
        XCTAssertEqual(tags.map(\.name), ["Sample Series 1", "動詞", "Known", "Chapter 3 review"])
        XCTAssertEqual(tags.map(\.isAutomatic), [true, true, true, false])

        list.lookedUpAgain(id)
        XCTAssertEqual(list.entry(id)?.status, .learning, "looked up again after Known")
        XCTAssertEqual(list.organized(list.entries, tags: ["Verb", "Chapter 3 review"], sort: .newest, lookups: { _ in WordLookups() }).count, 1)
        XCTAssertEqual(list.organized(list.entries, tags: ["N3"], sort: .newest, lookups: { _ in WordLookups() }).count, 0)
    }

    func testSeriesTagFindsOnlyTheSeriesSavedWords() {
        func ref(_ id: String) -> SeriesRef { SeriesRef(serverID: server, seriesID: id) }
        var list = WordList()
        XCTAssertNil(list.seriesTag(of: ref("1")))
        list.save(nayamu(), at: seen("1"))
        list.save(nayamu(), at: seen("2"))
        XCTAssertEqual(list.seriesTag(of: ref("2")), "Sample Series 2")
        XCTAssertNil(list.seriesTag(of: ref("3")))
        list.setTag("Sample Series 1", on: false, automatic: true, for: nayamu().id)
        XCTAssertNil(list.seriesTag(of: ref("1")), "The tag was switched off on its only word")
    }

    func testSorts() {
        var list = WordList()
        list.save(nayamu(), at: seen("1"))
        list.save(.word(entryID: 1, text: "魚", reading: "さかな", meanings: ["fish"], meaningLanguage: "eng",
                        now: Date(timeIntervalSince1970: 20)), at: seen("1"))
        list.save(.word(entryID: 1, text: "魚", reading: "さかな", meanings: ["fish"], meaningLanguage: "eng"), at: seen("2"))
        let fish = list.entries.first { $0.text == "魚" }!.id
        XCTAssertEqual(list.organized(list.entries, tags: [], sort: .kana, lookups: { _ in WordLookups() }).map(\.text), ["魚", "悩む"])
        XCTAssertEqual(list.organized(list.entries, tags: [], sort: .common, lookups: { _ in WordLookups() }).first?.id, fish)
        let counts = [nayamu().id: WordLookups(count: 5, last: Date(timeIntervalSinceNow: -30 * 86_400)),
                      fish: WordLookups(count: 6, last: Date())]
        XCTAssertEqual(list.organized(list.entries, tags: [], sort: .mostLookedUp, lookups: { counts[$0.id] ?? WordLookups() }).first?.id, fish)
        XCTAssertEqual(list.organized(list.entries, tags: [], sort: .fading, lookups: { counts[$0.id] ?? WordLookups() }).first?.id, nayamu().id)
    }

    func testSortingWorksOutEachWordOnce() {
        let words = (0..<64).map { n in
            WordListEntry.word(entryID: n, text: "語\(n)", reading: "ご\(n)", meanings: ["word"], meaningLanguage: "eng")
        }
        for sort in [WordListSort.mostLookedUp, .fading] {
            var asked = 0
            let sorted = WordList().organized(words, tags: [], sort: sort) { _ in
                asked += 1
                return WordLookups(count: 2, last: Date(timeIntervalSince1970: 10))
            }
            XCTAssertEqual(asked, 64, "\(sort)")
            XCTAssertEqual(sorted.map(\.id), words.map(\.id), "equal words keep their order: \(sort)")
        }
    }

    func testKanaOrderOnALongListIsQuick() {
        // Every number from 10000 to 19999 once, out of order.
        let words = (0..<10_000).map { n in
            WordListEntry.word(entryID: 10_000 + n * 2741 % 10_000, text: "語", reading: "カタカナ、\(10_000 + n * 2741 % 10_000)",
                               meanings: ["word"], meaningLanguage: "eng")
        }
        let start = ContinuousClock.now
        let sorted = WordList().organized(words, tags: [], sort: .kana) { _ in WordLookups() }
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(1))
        XCTAssertEqual(sorted.map(\.entryID), Array(10_000..<20_000))
    }

    func testWordTypes() {
        XCTAssertEqual(WordList.wordType(["adverbial noun"]), "Noun")
        XCTAssertEqual(WordList.wordType(["な-adjective", "noun"]), "Adjective")
        XCTAssertEqual(WordList.wordType(["と-adverb"]), "Adverb")
        XCTAssertEqual(WordList.wordType(["する verb", "noun"]), "Verb")
        XCTAssertNil(WordList.wordType(["particle"]))
    }

    /// A Korean word: its own tag, its KRDict level as a tag, its part of
    /// speech as for Japanese, and a dictionary key apart from Japanese
    /// entries with the same number.
    func testKoreanWordsHaveTheirLevelAndLanguage() throws {
        var list = WordList()
        let meokda = WordListEntry.word(language: "ko", entryID: 1_589_480, text: "먹다", reading: nil,
                                        meanings: ["to eat"], meaningLanguage: "eng", partsOfSpeech: ["verb"],
                                        koreanLevel: KoreanLevel.beginner.rawValue, now: Date(timeIntervalSince1970: 10))
        list.save(meokda, at: seen("1"))
        list.save(nayamu(), at: seen("1"))
        XCTAssertNotEqual(meokda.id, nayamu().id)
        XCTAssertEqual(list.tags(of: list.entry(meokda.id)!).map(\.name),
                       ["Sample Series 1", WordList.korean, "Beginner", "Verb", "New"])
        XCTAssertNotEqual(WordListEntry.dictionaryKey(language: "ko", entryID: 1_589_480),
                          WordListEntry.dictionaryKey(language: "ja", entryID: 1_589_480))
        // Lists saved before Korean words decode without a level.
        let old = try JSONEncoder().encode(nayamu())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: old) as? [String: Any])
        json["koreanLevel"] = nil
        let decoded = try JSONDecoder().decode(WordListEntry.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.koreanLevel)
        XCTAssertEqual(decoded.jlpt, 3)
    }

    /// Undo in a playlist brings back what was taken out, where it was, and
    /// leaves a word added or taken out since alone.
    func testUndoPutsOnlyTheRemovedWordsBackInAPlaylist() throws {
        var list = WordList()
        let id = list.addPlaylist("Evening")
        for word in ["a", "b", "c", "d"] { list.setEntry(word, in: id, true) }
        let old = try XCTUnwrap(list.playlist(id))
        for word in ["b", "c"] { list.setEntry(word, in: id, false) }
        list.setEntry("d", in: id, false)
        list.setEntry("new", in: id, true)
        list.putBack(["b", "c"], in: old)
        XCTAssertEqual(list.playlist(id)?.entryIDs, ["a", "b", "c", "new"])
    }
}
