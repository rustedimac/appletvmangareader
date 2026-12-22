import XCTest
@testable import MangaCore

/// Saved data whose Kavita covers have `apiKey` in their address.
enum KeyedCovers {
    static let server = ServerConfig(id: UUID(uuidString: "5A1D2C3B-AAAA-4E5F-8A9B-0000000000C7")!, kind: .kavita,
                                     name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)

    static func series(_ id: String, server: UUID = server.id) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server, seriesID: id), title: "Paper Moon Express \(id)",
                      coverURL: URL(string: "http://kavita.local:5000/api/Image/series-cover?apiKey=SECRET&seriesId=\(id)"))
    }

    static func detail(_ id: String) -> SeriesDetail {
        SeriesDetail(summary: series(id), synopsis: nil, authors: [], genres: [], status: nil, chapters: [])
    }

    static func words() -> WordList {
        var list = WordList()
        list.save(.phrase(text: "何悩んでるん"),
                  at: WordAppearance(series: series("9"), chapterID: "c1", chapterTitle: "Chapter 1", page: 2,
                                     sentence: "何悩んでるん", date: Date(timeIntervalSince1970: 10)))
        return list
    }

    /// One keyed cover in every place the state keeps a series.
    static func state() -> AppState {
        var s = AppState.initial()
        s.addServer(server)
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        s.mutateData(s.activeProfile!.id) { data in
            data.favorites = [Favorite(series: series("1"), addedAt: day)]
            data.bookmarks = [Bookmark(series: series("2"), chapterID: "c", chapterTitle: "Chapter 1", page: 3, createdAt: day)]
            data.bookHighlights = [BookHighlight(series: series("3"), chapterID: "c", chapterTitle: "Chapter 1", section: 0,
                                                 start: 0, end: 4, text: "Moon", createdAt: day)]
            data.readingLists = ReadingLists(lists: [ReadingList(name: "Trains", items: [ReadingListItem(ref: series("4").ref)])],
                                             series: [series("4").ref.storageKey: series("4")])
            var browse = BrowsePreferences()
            browse.caughtUp = [CaughtUpEntry(series: series("5"), chapterCount: 8, caughtUpAt: day)]
            data.browse = browse
            data.search = SearchPreferences(recents: [RecentSearch(kind: .series, text: "Paper", series: series("6"), date: day)])
            data.recentSeries = [series("7").ref.storageKey: series("7")]
        }
        return s
    }

    static func holdsKey(_ data: Data) -> Bool { data.range(of: Data("SECRET".utf8)) != nil }
}

final class SavedCoverKeyTests: XCTestCase {
    private var root: URL!
    private var support: URL { root.appendingPathComponent("support", isDirectory: true) }
    private var caches: URL { root.appendingPathComponent("caches", isDirectory: true) }

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("SavedCoverKeyTests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: The saved text

    func testOnlyTheKeyLeavesTheText() throws {
        let cover = #"http:\/\/kavita.local\/api\/Image\/series-cover"#
        let cases = [
            // Several covers in one file, slashes escaped as JSONEncoder does.
            (#"["\#(cover)?apiKey=KEY&seriesId=1","\#(cover)?apiKey=KEY&seriesId=2"]"#,
             #"["\#(cover)?seriesId=1","\#(cover)?seriesId=2"]"#),
            ("http://kavita.local/api/Image/chapter-cover?apiKey=KEY&chapterId=1",
             "http://kavita.local/api/Image/chapter-cover?chapterId=1"),
            // A key saved percent-encoded.
            (#"["\#(cover)?apiKey=a%2Bb%2Fc%3D%26-._~&seriesId=1"]"#, #"["\#(cover)?seriesId=1"]"#),
            // The key last, and text cut off inside it.
            (#"["\#(cover)?apiKey=KEY"]"#, #"["\#(cover)?"]"#),
            (#"["\#(cover)?apiKey=KE"#, #"["\#(cover)?"#),
            // Typed in a note: what follows the address stays, the escaped
            // quote and letters outside ASCII included.
            (#"{"note":"<img src=\"\#(cover)?apiKey=KEY\"> & more"}"#, #"{"note":"<img src=\"\#(cover)?\"> & more"}"#),
            (#"{"note":"\#(cover)?apiKey=KEY続き & more"}"#, #"{"note":"\#(cover)?続き & more"}"#),
        ]
        for (saved, expected) in cases {
            let clean = Data(saved.utf8).withoutCoverKeys()
            XCTAssertEqual(clean.map { String(decoding: $0, as: UTF8.self) }, expected)
            XCTAssertNil(clean?.withoutCoverKeys(), "nothing left to take out")
        }
        // A slice counts from its own start.
        let slice = Data("xx-cover?apiKey=KEY&a=1".utf8).dropFirst(2)
        XCTAssertEqual(slice.withoutCoverKeys(), Data("-cover?a=1".utf8))
        XCTAssertNil(Data(#"["\#(cover)?seriesId=1"]"#.utf8).withoutCoverKeys())
        XCTAssertNil(Data().withoutCoverKeys())
    }

    // MARK: App state

    func testSavedStateLosesOnlyTheKey() throws {
        let backing = CountingStore()
        let state = KeyedCovers.state()
        let raw = try JSONEncoder().encode(state)
        let text = String(decoding: raw, as: UTF8.self)
        XCTAssertEqual(text.components(separatedBy: "apiKey=SECRET&").count - 1, 7, "one per place")
        backing.set(raw, forKey: StateStore.key)

        let store = StateStore(backing: backing)
        let loaded = store.load()
        XCTAssertEqual(backing.data(forKey: StateStore.key).map { String(decoding: $0, as: UTF8.self) },
                       text.replacingOccurrences(of: "apiKey=SECRET&", with: ""), "nothing else changes")
        XCTAssertFalse(KeyedCovers.holdsKey(try JSONEncoder().encode(loaded)))
        XCTAssertEqual(loaded.favorites(profile: state.activeProfile!.id).map(\.series.title), ["Paper Moon Express 1"])
        XCTAssertEqual(store.lastLoad, .decoded)
        XCTAssertNil(backing.data(forKey: StateStore.backupKey))

        let writes = backing.writes
        XCTAssertEqual(store.load(), loaded)
        XCTAssertEqual(backing.writes, writes, "written back only when a key was taken out")
    }

    func testKeptUnreadableCopiesLoseTheKeyToo() {
        let backing = CountingStore()
        let cut = #"{"broken":["http:\/\/kavita.local\/api\/Image\/series-cover?apiKey=SECRET&seriesId=1""#
        let bad = Data([0xFF])
        backing.set(Data(cut.utf8) + bad, forKey: StateStore.backupKey)
        backing.set(bad + Data(cut.utf8), forKey: StateStore.latestBackupKey)
        let store = StateStore(backing: backing)
        _ = store.load()
        let clean = Data(cut.replacingOccurrences(of: "apiKey=SECRET&", with: "").utf8)
        XCTAssertEqual(backing.data(forKey: StateStore.backupKey), clean + bad)
        XCTAssertEqual(backing.data(forKey: StateStore.latestBackupKey), bad + clean)
        XCTAssertNil(store.lastLoad)
        XCTAssertNil(backing.data(forKey: StateStore.key), "a state that wasn't read isn't written")
    }

    /// Progress and favorites are found by these ids, so they must stay
    /// exactly as saved.
    func testOtherAddressesAndIDsStayAsSaved() throws {
        var state = AppState.initial()
        let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/opds?apiKey=alice")!)
        state.addServer(shelf)
        let series = SeriesSummary(ref: SeriesRef(serverID: shelf.id, seriesID: "f:http://shelf.example/opds/s1?apiKey=alice"),
                                   title: "Harbor Lights",
                                   coverURL: URL(string: "http://shelf.example/api/image/series-cover?seriesId=1&apiKey=alice"))
        state.setFavorite(series, true, profile: state.activeProfile!.id, now: Date(timeIntervalSince1970: 1_700_000_000))
        let raw = try JSONEncoder().encode(state)
        let backing = CountingStore()
        backing.set(raw, forKey: StateStore.key)
        XCTAssertEqual(StateStore(backing: backing).load(), state)
        XCTAssertEqual(backing.data(forKey: StateStore.key), raw)
        XCTAssertEqual(backing.writes, 1, "only this test's own")
    }

    // MARK: Files

    private struct Files {
        let me = UUID(), kid = UUID()
        let ref = KeyedCovers.series("8").ref
        let words, recent: FileWordListStore
        let downloads: DownloadStore
        let rows: URL
    }

    /// Every file that holds covers, written by the app's own stores.
    private func writeFiles() throws -> Files {
        let lists = support.appendingPathComponent("WordList")
        let files = Files(words: FileWordListStore(root: lists),
                          recent: FileWordListStore(root: lists.appendingPathComponent("Recent")),
                          downloads: DownloadStore(directory: support.appendingPathComponent("Downloads")),
                          rows: caches.appendingPathComponent("HomeRows/rows.json"))
        files.words.save(KeyedCovers.words(), profile: files.me)
        files.words.save(KeyedCovers.words(), profile: files.kid)
        files.recent.save(KeyedCovers.words(), profile: files.me)
        try Data(#"{"cut":"http:\/\/kavita.local\/api\/Image\/series-cover?apiKey=SECRET&seriesId=1"#.utf8)
            .write(to: lists.appendingPathComponent("\(files.me.uuidString).json.unreadable"))
        // A chapter folder beside series.json: its files aren't looked at.
        let key = DownloadKey(serverID: files.ref.serverID, seriesID: files.ref.seriesID, chapterID: "a")
        try files.downloads.saveManifest(DownloadedChapter(chapter: Chapter(id: "a", seriesRef: files.ref, title: "1", number: 1,
                                                                            pageCount: 0), pages: []), for: key)
        files.downloads.saveSeries(KeyedCovers.detail("8"))
        files.downloads.savePage(KeyedCovers.detail("8"))
        let row = HomeRow(feed: .newlyAdded, series: [KeyedCovers.series("1"), KeyedCovers.series("2")])
        try HomeRowsCache.save(["a": .init(rows: [KeyedCovers.server.id: [row]], savedAt: Date(timeIntervalSince1970: 0))],
                               to: files.rows)
        return files
    }

    private func filesWithKey() -> [String] {
        (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { (try? Data(contentsOf: $0)).map(KeyedCovers.holdsKey) ?? false }.map(\.lastPathComponent)
    }

    private var done: Bool {
        FileManager.default.fileExists(atPath: support.appendingPathComponent(".cover-keys-removed").path)
    }

    func testSavedFilesAreCleanedOnce() throws {
        let files = try writeFiles()
        XCTAssertEqual(filesWithKey().count, 7)
        SavedCoverKeys.cleanFilesOnce(support: support, caches: caches)
        XCTAssertEqual(filesWithKey(), [])
        XCTAssertTrue(done)

        for list in [files.words.load(profile: files.me), files.words.load(profile: files.kid), files.recent.load(profile: files.me)] {
            XCTAssertEqual(list.entries.first?.appearances.first?.series.title, "Paper Moon Express 9")
        }
        let cover = URL(string: "http://kavita.local:5000/api/Image/series-cover?seriesId=8")
        XCTAssertEqual(files.downloads.series(files.ref)?.summary.coverURL, cover)
        XCTAssertEqual(files.downloads.page(files.ref)?.summary.coverURL, cover)
        XCTAssertEqual(HomeRowsCache.load(from: files.rows)["a"]?.rows[KeyedCovers.server.id]?.first?.series.map(\.title),
                       ["Paper Moon Express 1", "Paper Moon Express 2"])

        // Once per device: later launches don't read the files again.
        files.downloads.saveSeries(KeyedCovers.detail("8"))
        SavedCoverKeys.cleanFilesOnce(support: support, caches: caches)
        XCTAssertEqual(filesWithKey(), ["series.json"])
    }

    /// A folder stands in for a file that can't be read yet (a locked phone).
    func testAFileThatCannotBeReadIsTriedAgain() throws {
        _ = try writeFiles()
        let locked = support.appendingPathComponent("SeriesPages/\(UUID().uuidString)/x.json")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        SavedCoverKeys.cleanFilesOnce(support: support, caches: caches)
        XCTAssertEqual(filesWithKey(), [], "the others are cleaned")
        XCTAssertFalse(done)

        try FileManager.default.removeItem(at: locked)
        SavedCoverKeys.cleanFilesOnce(support: support, caches: caches)
        XCTAssertTrue(done)
    }
}

/// Counts writes, to see that a read alone never causes one.
private final class CountingStore: KeyValueStore, @unchecked Sendable {
    private let inner = InMemoryKeyValueStore()
    private(set) var writes = 0

    func data(forKey key: String) -> Data? { inner.data(forKey: key) }

    func set(_ data: Data?, forKey key: String) {
        writes += 1
        inner.set(data, forKey: key)
    }
}
