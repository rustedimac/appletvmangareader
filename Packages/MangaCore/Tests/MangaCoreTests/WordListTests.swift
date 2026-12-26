import XCTest
@testable import MangaCore

final class WordListTests: XCTestCase {
    let server = UUID()
    let otherServer = UUID()

    func series(_ id: String, server: UUID? = nil) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server ?? self.server, seriesID: id), title: "Sample Series \(id)", coverURL: nil)
    }

    func seen(_ s: SeriesSummary, chapter: String = "c1", page: Int, at seconds: Double, sentence: String = "悩むんよね？") -> WordAppearance {
        WordAppearance(series: s, chapterID: chapter, chapterTitle: "Chapter 1", chapterNumber: 1, page: page,
                       sentence: sentence, box: TextBox(x: 0.1, y: 0.2, width: 0.2, height: 0.3),
                       date: Date(timeIntervalSince1970: seconds))
    }

    func nayamu(_ seconds: Double = 0, meanings: [String] = ["to be worried; to be troubled"]) -> WordListEntry {
        .word(entryID: 1_589_480, text: "悩む", reading: "なやむ", meanings: meanings, meaningLanguage: "eng",
              partsOfSpeech: ["Godan verb"], jlpt: 3, isCommon: true, now: Date(timeIntervalSince1970: seconds))
    }

    func testSavingTheSameWordAgainAddsThePageNotARow() {
        var list = WordList()
        let one = series("1")
        list.save(nayamu(), at: seen(one, page: 3, at: 10))
        list.save(nayamu(20, meanings: ["to be worried"]), at: seen(one, page: 7, at: 20))
        XCTAssertEqual(list.entries.count, 1)
        let entry = list.entries[0]
        XCTAssertEqual(entry.appearances.map(\.page), [7, 3], "newest page first")
        XCTAssertEqual(entry.timesSeen, 2)
        XCTAssertEqual(entry.meanings, ["to be worried"], "takes the newer meanings")
        XCTAssertEqual(entry.updatedAt, Date(timeIntervalSince1970: 20))
    }

    /// Stats > Words (FAV-32): each entry counts on the day it was
    /// first saved, days without a save are there, and both ends belong.
    func testSavedWordsPerDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func day(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
        }
        func word(_ text: String, _ date: Date) -> WordListEntry {
            .word(entryID: nil, text: text, reading: nil, meanings: [], meaningLanguage: "eng", now: date)
        }
        let list = WordList(entries: [
            word("a", day(11, 29, hour: 23)), word("b", day(11, 30)), word("c", day(12, 2, hour: 23)),
            .phrase(text: "d", now: day(12, 2, hour: 1)), word("e", day(12, 3)),
        ])
        XCTAssertEqual(list.firstSaved, day(11, 29, hour: 23))
        let saved = list.saved(from: day(11, 30), through: day(12, 2, hour: 23), calendar: calendar)
        XCTAssertEqual(saved.days.map(\.count), [1, 0, 2])
        XCTAssertEqual(saved.words, 2)
        XCTAssertEqual(saved.phrases, 1)
        XCTAssertEqual(saved.bestDay?.day, day(12, 2))
        XCTAssertEqual(saved.months(calendar: calendar).map(\.count), [1, 2])
        // Seen again on another page: still the day it was first saved.
        var again = list
        again.save(word("b", day(12, 2)), at: seen(series("1"), page: 1, at: day(12, 2).timeIntervalSince1970))
        XCTAssertEqual(again.saved(from: day(11, 30), through: day(12, 2), calendar: calendar).days.map(\.count), [1, 0, 2])
        XCTAssertTrue(WordList().saved(from: day(12, 1), through: day(12, 2), calendar: calendar).isEmpty)
        // The other copy of a backup, saved later: still the first day.
        again.merge([word("a", day(12, 3))])
        XCTAssertEqual(again.firstSaved, day(11, 29, hour: 23))
        // An older copy than the one here gives its first day too.
        again.merge([word("e", day(11, 28))])
        XCTAssertEqual(again.firstSaved, day(11, 28))
        XCTAssertEqual(again.entries.first { $0.text == "e" }?.updatedAt, day(12, 3))
    }

    /// Stats > Words (FAV-32): a word sent to Anki twice counts once, on the
    /// day it was sent last, and is kept with the list.
    func testSentToAnki() throws {
        func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n * 86_400) }
        let entries = ["a", "b", "c"].map {
            WordListEntry.word(entryID: nil, text: $0, reading: nil, meanings: [], meaningLanguage: "eng", now: day(1))
        }
        var list = WordList(entries: entries)
        XCTAssertEqual(list.sentToAnki(from: day(0), through: day(9)), 0)
        list.markSentToAnki(entries[0].id, at: day(2))
        list.markSentToAnki(entries[0].id, at: day(5))
        list.markSentToAnki(entries[1].id, at: day(6))
        let loaded = try JSONDecoder().decode(WordList.self, from: JSONEncoder().encode(list))
        XCTAssertEqual(loaded.sentToAnki(from: day(0), through: day(4)), 0)
        XCTAssertEqual(loaded.sentToAnki(from: day(4), through: day(5)), 1)
        XCTAssertEqual(loaded.sentToAnki(from: day(0), through: day(9)), 2)
        XCTAssertEqual(loaded.entries.map(\.updatedAt), entries.map(\.updatedAt), "it keeps its place")
    }

    /// Stats > Words (FAV-32): lookups count per day, stay when their word
    /// drops off Recently Looked Up, and are kept with the list.
    func testLookupsPerDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func day(_ day: Int, hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        var recent = WordList(entries: [.word(entryID: nil, text: "a", reading: nil, meanings: [], meaningLanguage: "eng", now: day(1))])
        XCTAssertNil(recent.firstLookup)
        for date in [day(1, hour: 23), day(3), day(3, hour: 9), day(4)] { recent.countLookup(of: "a", at: date, calendar: calendar) }
        recent.keepNewest(0)
        let loaded = try JSONDecoder().decode(WordList.self, from: JSONEncoder().encode(recent))
        let counts = loaded.lookedUp(from: day(1), through: day(3, hour: 23), calendar: calendar)
        XCTAssertEqual(counts.days.map(\.count), [1, 0, 2])
        XCTAssertEqual(counts.words, 3)
        XCTAssertEqual(counts.bestDay?.day, day(3))
        XCTAssertTrue(WordList().lookedUp(from: day(1), through: day(3), calendar: calendar).isEmpty)

        // By JLPT level, each lookup of a word that has one.
        XCTAssertTrue(loaded.jlptLevels(from: day(1), through: day(3), calendar: calendar).isEmpty)
        for (jlpt, date) in [(5, day(1)), (5, day(1, hour: 9)), (nil, day(2)), (2, day(3, hour: 23)), (1, day(4))] {
            recent.countLookup(of: "a", jlpt: jlpt, at: date, calendar: calendar)
        }
        let leveled = try JSONDecoder().decode(WordList.self, from: JSONEncoder().encode(recent))
        let bars = leveled.jlptLevels(from: day(1), through: day(3), calendar: calendar)
        XCTAssertEqual(bars.map(\.name), ["N5", "N4", "N3", "N2", "N1"])
        XCTAssertEqual(bars.map(\.seconds), [2, 0, 0, 1, 0])
        XCTAssertNil(try JSONDecoder().decode(WordList.self, from: Data(#"{"entries":[]}"#.utf8)).lookupDays, "a list saved before the count")
    }

    /// Stats > Words: what came up more than once in the range, most first,
    /// and the kanji of all looked-up words, once per word.
    func testMostLookedUp() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let days = (1...3).map { calendar.date(from: DateComponents(year: 2026, month: 12, day: $0))! }
        var recent = WordList()
        for (word, day) in [("ねこ", 0), ("食べる", 0), ("食べる", 1), ("ねこ", 1), ("ねこ", 1), ("食事", 1), ("人人", 1), ("犬", 2), ("犬", 2)] {
            recent.countLookup(of: word, at: days[day], calendar: calendar)
        }
        let loaded = try JSONDecoder().decode(WordList.self, from: JSONEncoder().encode(recent))
        let most = loaded.mostLookedUp(from: days[0], through: days[1], limit: 5, calendar: calendar)
        XCTAssertEqual(most.words.map(\.name), ["ねこ", "食べる"])
        XCTAssertEqual(most.words.map(\.seconds), [3, 2])
        XCTAssertEqual(most.kanji.map(\.name), ["食"])
        XCTAssertEqual(most.kanji.map(\.seconds), [3])
        XCTAssertEqual(loaded.mostLookedUp(from: days[0], through: days[2], limit: 1, calendar: calendar).words.map(\.name), ["ねこ"])
        XCTAssertTrue(WordList().mostLookedUp(from: days[0], through: days[2], limit: 5, calendar: calendar).words.isEmpty)
    }

    func testSavingFromTheSamePageTwiceCountsOncePerPage() {
        var list = WordList()
        let one = series("1")
        list.save(nayamu(), at: seen(one, page: 3, at: 10))
        list.save(nayamu(), at: seen(one, page: 3, at: 30))
        XCTAssertEqual(list.entries[0].appearances.count, 1)
        XCTAssertEqual(list.entries[0].appearances[0].date, Date(timeIntervalSince1970: 30))
        XCTAssertTrue(list.contains(nayamu().id, at: seen(one, page: 3, at: 0)))
        XCTAssertFalse(list.contains(nayamu().id, at: seen(one, page: 4, at: 0)))
    }

    func testAppearancesAreCappedButCounted() {
        var list = WordList()
        let one = series("1")
        let no = WordListEntry.word(entryID: 1_469_800, text: "の", reading: nil, meanings: ["of"], meaningLanguage: "eng")
        for page in 0..<(WordListEntry.maxAppearances + 15) {
            list.save(no, at: seen(one, page: page, at: Double(page)))
        }
        XCTAssertEqual(list.entries[0].appearances.count, WordListEntry.maxAppearances)
        XCTAssertEqual(list.entries[0].appearances.first?.page, WordListEntry.maxAppearances + 14)
        XCTAssertEqual(list.entries[0].timesSeen, WordListEntry.maxAppearances + 15)
    }

    func testNewestEntryComesFirst() {
        var list = WordList()
        let one = series("1")
        list.save(nayamu(), at: seen(one, page: 1, at: 10))
        list.save(.phrase(text: "何悩んでるん"), at: seen(one, page: 2, at: 20))
        XCTAssertEqual(list.entries.map(\.kind), [.phrase, .word])
        list.save(nayamu(), at: seen(one, page: 5, at: 30))
        XCTAssertEqual(list.entries.map(\.kind), [.word, .phrase])
    }

    func testPhrasesFoldSpacingAndPunctuation() {
        XCTAssertEqual(WordListEntry.phraseID(language: "ja", text: "悩むんよね？"),
                       WordListEntry.phraseID(language: "ja", text: "悩むん よね?"))
        var list = WordList()
        list.save(.phrase(text: "悩むんよね？"), at: seen(series("1"), page: 1, at: 1))
        list.save(.phrase(text: "悩むん よね?", translation: "You worry, huh?"), at: seen(series("1"), page: 2, at: 2))
        XCTAssertEqual(list.entries.count, 1)
        XCTAssertEqual(list.entries[0].translation, "You worry, huh?")
        XCTAssertEqual(list.entries[0].text, "悩むんよね？", "keeps the text first saved")
    }

    func testDifferentReadingsAreDifferentWords() {
        let nama = WordListEntry.word(entryID: 1, text: "生", reading: "なま", meanings: ["raw"], meaningLanguage: "eng")
        let sei = WordListEntry.word(entryID: 2, text: "生", reading: "せい", meanings: ["life"], meaningLanguage: "eng")
        XCTAssertNotEqual(nama.id, sei.id)
    }

    func testFilterByKindAndSearch() {
        var list = WordList()
        let one = series("1")
        list.save(nayamu(), at: seen(one, page: 1, at: 1))
        list.save(.phrase(text: "ナヤミ多いね", translation: "So many worries"), at: seen(series("2"), page: 2, at: 2))
        XCTAssertEqual(list.filtered(.word, query: "").map(\.text), ["悩む"])
        XCTAssertEqual(list.filtered(.phrase, query: "").count, 1)
        XCTAssertEqual(list.filtered(nil, query: "ナヤム").map(\.text), ["悩む"], "katakana finds the hiragana reading")
        XCTAssertEqual(list.filtered(nil, query: "なやみ").map(\.kind), [.phrase], "hiragana finds katakana text")
        XCTAssertEqual(list.filtered(nil, query: "WORRIED").map(\.text), ["悩む"])
        XCTAssertEqual(list.filtered(nil, query: "series 2").map(\.kind), [.phrase], "series title")
        XCTAssertTrue(list.filtered(.word, query: "worries").isEmpty)
    }

    func testRemoveAndRemovingAServer() {
        var list = WordList()
        list.save(nayamu(), at: seen(series("1"), page: 1, at: 1))
        list.save(nayamu(), at: seen(series("9", server: otherServer), page: 1, at: 2))
        list.removeServer(otherServer)
        XCTAssertEqual(list.entries[0].appearances.map(\.series.ref.serverID), [server])
        list.remove(nayamu().id)
        XCTAssertTrue(list.isEmpty)
    }

    func testFileStoreRoundTripsPerProfile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileWordListStore(root: root)
        let a = UUID(), b = UUID()
        var list = WordList()
        list.save(nayamu(), at: seen(series("1"), page: 4, at: 5))
        store.save(list, profile: a)
        XCTAssertEqual(store.load(profile: a), list)
        XCTAssertTrue(store.load(profile: b).isEmpty)
        store.save(WordList(), profile: a)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("\(a.uuidString).json").path))
    }

    func testFileStoreKeepsAnUnreadableFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let p = UUID()
        let file = root.appendingPathComponent("\(p.uuidString).json")
        try Data("not json".utf8).write(to: file)
        let store = FileWordListStore(root: root)
        XCTAssertTrue(store.load(profile: p).isEmpty)
        XCTAssertEqual(try Data(contentsOf: file.appendingPathExtension("unreadable")), Data("not json".utf8))
    }

    /// A restore on a new install changes the profile's id: its words join
    /// the ones already kept under the new one.
    func testAListFollowsItsProfilesNewID() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("wordlist-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileWordListStore(root: root)
        let old = UUID(), new = UUID()
        var mine = WordList(), kept = WordList()
        let picture = Data("bubble".utf8), other = Data("other bubble".utf8)
        var word = nayamu(), phrase = WordListEntry.phrase(text: "何悩んでるん", now: Date(timeIntervalSince1970: 20))
        word.crop = store.saveCrop(picture, profile: old)
        phrase.crop = store.saveCrop(other, profile: new)
        mine.save(word, at: seen(series("1"), page: 3, at: 10))
        kept.save(phrase, at: nil)
        store.save(mine, profile: old)
        store.save(kept, profile: new)
        store.move(from: old, to: new)
        XCTAssertEqual(store.load(profile: new).entries.count, 2)
        XCTAssertTrue(store.load(profile: old).isEmpty)
        let crops = store.load(profile: new).entries.compactMap(\.crop)
        XCTAssertEqual(Set(crops.compactMap { try? Data(contentsOf: store.cropURL($0, profile: new)) }), [picture, other])
        store.move(from: old, to: new)
        XCTAssertEqual(store.load(profile: new).entries.count, 2)
    }

    /// Backup round trip: each profile's entries come back; restoring merges
    /// (the later copy wins, nothing is removed).
    func testBackupRoundTripMerges() throws {
        let p = UUID()
        var source = WordList()
        source.save(nayamu(), at: seen(series("1"), page: 3, at: 10))
        source.save(.phrase(text: "何悩んでるん", now: Date(timeIntervalSince1970: 20)), at: seen(series("1"), page: 4, at: 20))
        let mine = source.addPlaylist("Chapter 1", now: Date(timeIntervalSince1970: 30))
        source.setEntry(nayamu().id, in: mine, true, now: Date(timeIntervalSince1970: 30))
        let data = MangaBackup.export(state: SyncFixtures.populated(), wordLists: [p: source])
        let lists = MangaBackup.wordLists(in: try MangaBackup.parse(data))
        XCTAssertEqual(lists[p]?.entries.count, 2)
        XCTAssertEqual(Set(lists[p]?.entries ?? []), Set(source.entries))
        XCTAssertEqual(lists[p]?.playlists, source.playlists)

        var local = WordList()
        local.save(nayamu(30, meanings: ["newer here"]), at: seen(series("2"), page: 1, at: 30))
        XCTAssertEqual(local.merge(lists[p]?.entries ?? []), 1, "only the phrase is new; the word changed later here")
        XCTAssertEqual(local.entry(nayamu().id)?.meanings, ["newer here"])
        XCTAssertEqual(local.merge(lists[p]?.entries ?? []), 0)
        var noted = try XCTUnwrap(local.entry(nayamu().id))
        noted.note = "from the other device"
        XCTAssertEqual(local.merge([noted]), 1, "a note from the same save comes across")
        XCTAssertEqual(local.entry(nayamu().id)?.note, "from the other device")
        noted.status = .known
        noted.tags = ["Review"]
        XCTAssertEqual(local.merge([noted]), 1, "status and tags from the same save come across")
        XCTAssertEqual(local.entry(nayamu().id)?.status, .known)
        XCTAssertEqual(local.entry(nayamu().id)?.tags, ["Review"])

        XCTAssertTrue(MangaBackup.summary(SyncApplyEffects(), savedWords: 2).contains("2 Word List entries"))
    }

    func testNotesAreSearchableAndKeepTheEntrysPlace() {
        var list = WordList()
        list.save(nayamu(), at: seen(series("1"), page: 1, at: 10))
        list.save(.phrase(text: "何悩んでるん", now: Date(timeIntervalSince1970: 20)), at: seen(series("1"), page: 2, at: 20))
        list.setNote("Kansai ending", for: nayamu().id)
        XCTAssertEqual(list.entries.map(\.kind), [.phrase, .word], "a note doesn't move the entry")
        XCTAssertEqual(list.filtered(nil, query: "kansai").map(\.id), [nayamu().id])
        list.setNote(String(repeating: "あ", count: 600), for: nayamu().id)
        XCTAssertEqual(list.entry(nayamu().id)?.note?.count, TextLimit.bookmarkNote.max)
        list.setNote("  \n", for: nayamu().id)
        XCTAssertNil(list.entry(nayamu().id)?.note)
    }

    /// Crops: a save without one keeps the entry's, ones no entry names are pruned, and
    /// deleting the profile deletes them.
    func testPlaylistsKeepTheirOwnOrder() {
        var list = WordList()
        let a = nayamu(), b = WordListEntry.phrase(text: "何悩んでるん"), c = WordListEntry.phrase(text: "そうなん")
        for e in [a, b, c] { list.save(e, at: nil) }
        let id = list.addPlaylist("  Hard ones ")
        XCTAssertEqual(list.playlist(id)?.name, "Hard ones")
        for e in [c, a, b] { list.setEntry(e.id, in: id, true) }
        XCTAssertEqual(list.entries(in: id).map(\.id), [c.id, a.id, b.id], "the order they were added, not newest")
        list.move(b.id, in: id, by: -1)
        XCTAssertEqual(list.entries(in: id).map(\.id), [c.id, b.id, a.id])
        list.remove(c.id)
        XCTAssertEqual(list.entries(in: id).map(\.id), [b.id, a.id], "a removed entry is skipped")
        list.move(b.id, in: id, by: -1)
        XCTAssertEqual(list.entries(in: id).first?.id, b.id, "already first among the shown ones")
        list.setEntry(a.id, in: id, false)
        XCTAssertEqual(list.entries(in: id).map(\.id), [b.id])
        list.removePlaylist(id)
        XCTAssertNil(list.playlists)
    }

    func testExportTableAndAnkiLink() throws {
        var list = WordList()
        var word = nayamu(meanings: ["to worry", "to be troubled"])
        word.note = "say \"hi\", twice"
        list.save(word, at: seen(series("1"), page: 7, at: 1))
        let csv = WordListExport.table(list.entries, format: .csv).split(separator: "\n")
        XCTAssertEqual(csv[0], "\u{FEFF}Text,Reading,Meaning,Sentence,Source,Note")
        XCTAssertEqual(csv[1], "悩む,なやむ,to worry; to be troubled,悩むんよね？,Sample Series 1 · Chapter 1 · p. 8,\"say \"\"hi\"\", twice\"")
        let tsv = WordListExport.table(list.entries, format: .tsv).split(separator: "\n")
        XCTAssertEqual(tsv[0], "#separator:tab")
        XCTAssertEqual(tsv[3].split(separator: "\t").count, 6)
        XCTAssertEqual(WordListExport.cell("=1+1", .csv), "\"'=1+1\"", "no formulas")
        XCTAssertEqual(WordListExport.cell("-ish", .tsv), "-ish")
        XCTAssertEqual(WordListExport.line(list.entries[0]), "悩む (なやむ): to worry; to be troubled")
        XCTAssertEqual(WordListExport.line(.phrase(text: "そうなん")), "そうなん")
        let url = try XCTUnwrap(WordListExport.ankiURL(list.entries[0]))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(url.scheme, "anki")
        XCTAssertEqual(items.first { $0.name == "fldFront" }?.value, "悩む")
        XCTAssertEqual(items.first { $0.name == "fldBack" }?.value?.hasPrefix("なやむ<br>to worry; to be troubled<br>"), true)
    }

    func testBubbleCropsArePrunedAndGoWithTheProfile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = FileWordListStore(root: root)
        let p = UUID()
        let first = try XCTUnwrap(store.saveCrop(Data("a".utf8), profile: p))
        let stray = try XCTUnwrap(store.saveCrop(Data("b".utf8), profile: p))
        var word = nayamu()
        word.crop = first
        var list = WordList()
        list.save(word, at: seen(series("1"), page: 1, at: 10))
        list.save(nayamu(20), at: seen(series("1"), page: 2, at: 20))
        XCTAssertEqual(list.entries[0].crop, first, "one crop per entry")
        store.pruneCrops(keeping: list, profile: p)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.cropURL(first, profile: p).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.cropURL(stray, profile: p).path))
        store.removeProfile(p)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.cropURL(first, profile: p).path))
    }
}
