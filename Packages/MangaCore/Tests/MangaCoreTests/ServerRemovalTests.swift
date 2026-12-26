import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Removing a server takes what was saved from it (docs/SERVERS.md,
/// "Removing a server"). Each test saves something from two servers, removes
/// one, and looks for its id in what is left.
final class ServerRemovalTests: XCTestCase {
    private let gone = UUID(), kept = UUID(), me = UUID(), other = UUID()
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("server-removal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func ref(_ server: UUID) -> SeriesRef { SeriesRef(serverID: server, seriesID: "1") }
    private func series(_ server: UUID) -> SeriesSummary { SeriesSummary(ref: ref(server), title: "Tidewater", coverURL: nil) }
    private func chapter(_ server: UUID) -> Chapter { Chapter(id: "c1", seriesRef: ref(server), title: "One", number: 1, pageCount: 3) }
    private func appearance(_ server: UUID) -> WordAppearance {
        WordAppearance(series: series(server), chapterID: "c1", chapterTitle: "One", page: 0, sentence: "潮")
    }

    /// File names and contents in a folder of `root`.
    private func saved(in folder: String) -> String {
        let files = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? []
        return files.map { $0.path + String(decoding: (try? Data(contentsOf: $0)) ?? Data(), as: UTF8.self) }.joined()
    }

    private func assertOnlyKeptIsLeft(_ text: String, _ what: String, line: UInt = #line) {
        XCTAssertFalse(text.contains(gone.uuidString), "\(what): something of the removed server is left", line: line)
        XCTAssertTrue(text.contains(kept.uuidString), "\(what): the other server's went too", line: line)
    }

    /// The newest fixture sets every saved field, so one added later that
    /// names a server fails here until `removeServer` clears it.
    func testTheNewestSnapshotHoldsNothingOfARemovedServer() throws {
        let state = try JSONDecoder().decode(AppState.self, from: SavedJSON.load(SavedFormats.newestAppState))
        XCTAssertGreaterThan(state.servers.count, 1)
        for server in state.servers {
            var after = state
            after.removeServer(server.id)
            let json = String(decoding: try JSONEncoder().encode(after), as: UTF8.self)
            let parts = json.components(separatedBy: server.id.uuidString)
            XCTAssertEqual(parts.count, 1, "\(server.name) is still named after …\(parts[0].suffix(100))")
        }
    }

    func testOnlyTheRemovedServersHighlightsAndSeriesChoicesGo() throws {
        var state = AppState(profiles: [Profile(id: me, name: "Me"), Profile(id: other, name: "Other")])
        for profile in [me, other] {
            var data = ProfileData(bookSettings: BookSettings(), browse: BrowsePreferences())
            data.search = SearchPreferences(recents: [RecentSearch(kind: .query, text: "tide")])
            data.downloads = DownloadPreferences()
            for server in [gone, kept] {
                let key = ref(server).storageKey, bookKey = BookSettings.seriesKey(ref(server))
                data.bookHighlights.append(BookHighlight(series: series(server), chapterID: "c1", chapterTitle: "One",
                                                         section: 0, start: 0, end: 4, text: "tide"))
                data.ratings.append(SeriesRating(series: series(server), stars: 4))
                data.search?.recents.append(RecentSearch(kind: .series, text: "Tidewater", series: series(server)))
                data.bookSettings?.seriesLanguages[bookKey] = "japanese"
                data.bookSettings?.seriesDirections[bookKey] = "rightToLeft"
                data.bookSettings?.seriesWritings[bookKey] = "vertical"
                data.bookSettings?.seriesWordsPerMinute[bookKey] = 300
                data.bookSettings = data.bookSettings?.withSeriesStyle(\.boldText, true, for: ref(server))
                data.browse?.seriesBookmarksSection[key] = .collapsed
                data.browse?.seriesGroupsByVolume[key] = true
                data.browse?.seriesChapterLayout[key] = .grid
                data.downloads?.keepNextUnreadOverrides[key] = 3
                data.downloads?.autoDownloadNewOverrides[key] = true
            }
            state.profileData[profile.uuidString] = data
        }

        state.removeServer(gone)

        for profile in [me, other] {
            let data = try XCTUnwrap(state.profileData[profile.uuidString])
            let key = ref(kept).storageKey, bookKey = BookSettings.seriesKey(ref(kept))
            XCTAssertEqual(data.bookHighlights.map(\.series.ref), [ref(kept)])
            XCTAssertEqual(data.ratings.map(\.series.ref), [ref(kept)])
            XCTAssertEqual(data.search?.recents.map(\.series?.ref), [nil, ref(kept)], "what was typed stays")
            XCTAssertEqual(data.bookSettings?.seriesLanguages.map(\.key), [bookKey])
            XCTAssertEqual(data.bookSettings?.seriesDirections.map(\.key), [bookKey])
            XCTAssertEqual(data.bookSettings?.seriesWritings.map(\.key), [bookKey])
            XCTAssertEqual(data.bookSettings?.seriesWordsPerMinute.map(\.key), [bookKey])
            XCTAssertEqual(data.bookSettings?.seriesStyles.map(\.key), [bookKey])
            XCTAssertEqual(data.browse?.seriesBookmarksSection.map(\.key), [key])
            XCTAssertEqual(data.browse?.seriesGroupsByVolume.map(\.key), [key])
            XCTAssertEqual(data.browse?.seriesChapterLayout.map(\.key), [key])
            XCTAssertEqual(data.downloads?.keepNextUnreadOverrides.map(\.key), [key])
            XCTAssertEqual(data.downloads?.autoDownloadNewOverrides.map(\.key), [key])
        }
    }

    func testPlacesInBooksOnDeckAndTrackerLinksGo() throws {
        let backing = InMemoryKeyValueStore()
        let places = BookPositionStore(backing: backing), deck = OnDeckStore(backing: backing)
        let trackers = TrackerStore(backing: backing)
        for (server, profile) in [(gone, me), (kept, other)] {
            places.setPosition(BookPosition(section: 1, fraction: 0.5), profile: me, chapter: chapter(server))
            deck.setEntry(OnDeckEntry(series: ref(server), title: "Tidewater", author: nil, coverURL: nil, chapterID: "c1",
                                      label: "Chapter 1", format: nil, closedAt: Date()), profile: profile)
        }
        for profile in [me, other] {
            trackers.update(profile: profile) {
                $0.accounts["anilist"] = TrackerAccount(service: .aniList, userID: 7, userName: "Reader")
                for server in [gone, kept] {
                    $0.setLink(TrackerLink(service: .aniList, mediaID: 5, title: "T"), service: .aniList, for: ref(server))
                    $0.queue(TrackerPush(service: .aniList, seriesKey: ref(server).storageKey, mediaID: 5,
                                         target: .init(chapters: 1), at: Date()))
                }
            }
        }

        places.removeServer(gone)
        deck.removeServer(gone)
        trackers.removeServer(gone)

        for key in [BookPositionStore.key, OnDeckStore.key, TrackerStore.key] {
            assertOnlyKeptIsLeft(String(decoding: try XCTUnwrap(backing.data(forKey: key)), as: UTF8.self), key)
        }
        // The stores in use say the same as what they saved.
        XCTAssertNil(places.position(profile: me, chapter: chapter(gone)))
        XCTAssertNotNil(places.position(profile: me, chapter: chapter(kept)))
        XCTAssertNil(deck.entry(profile: me))
        for profile in [me, other] {
            let data = trackers.data(profile: profile)
            XCTAssertEqual(data.links.map(\.key), [ref(kept).storageKey])
            XCTAssertEqual(data.pending.map(\.seriesKey), [ref(kept).storageKey])
            XCTAssertEqual(data.accounts.count, 1, "still signed in")
        }
    }

    /// What can't be read is never saved over.
    func testAnUnreadableStoreIsLeftAlone() {
        let backing = InMemoryKeyValueStore(), damaged = Data("not json".utf8)
        let keys = [BookPositionStore.key, OnDeckStore.key, TrackerStore.key]
        for key in keys { backing.set(damaged, forKey: key) }
        BookPositionStore(backing: backing).removeServer(gone)
        OnDeckStore(backing: backing).removeServer(gone)
        TrackerStore(backing: backing).removeServer(gone)
        for key in keys { XCTAssertEqual(backing.data(forKey: key), damaged, key) }
    }

    /// The pace of each series goes, read as pictures or as a book; how fast
    /// the profile reads stays.
    func testReadingPaceOfItsSeriesGoes() throws {
        let suite = "server-removal-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingPaceStore(defaults: defaults)
        for profile in [me, other] {
            var book = ReadingPaceBook()
            for server in [gone, kept] {
                book.add(seconds: 9, pages: 1, series: ReadingPaceBook.key(serverID: server, seriesID: "1"), mode: .paged, now: 1)
                book.add(seconds: 9, pages: 1, series: ReadingPaceBook.bookKey(serverID: server, seriesID: "1"),
                         bucket: ReadingPaceBook.bookBucket, now: 1)
            }
            store.save(book, profile: profile)
        }

        store.removeServer(gone, profiles: [me, other])

        for profile in [me, other] {
            let book = store.book(profile: profile)
            XCTAssertEqual(Set(book.series.keys), [ReadingPaceBook.key(serverID: kept, seriesID: "1"),
                                                   ReadingPaceBook.bookKey(serverID: kept, seriesID: "1")])
            XCTAssertEqual(book.overall.values.map(\.samples.count), [2, 2])
        }
    }

    func testDrawingsGoFromEveryProfile() throws {
        let store = FileAnnotationStore(root: root.appendingPathComponent("Annotations"))
        for profile in [me, other] {
            for server in [gone, kept] {
                var session = AnnotationSession(store: store, profile: profile,
                                                key: AnnotationBookKey(series: ref(server), chapterID: "c1"))
                session.setInk(Data([1]), page: 0)
            }
        }
        // A book whose index can't be read may be another server's.
        let unknown = store.root.appendingPathComponent("\(me.uuidString)/unknown")
        try FileManager.default.createDirectory(at: unknown, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: unknown.appendingPathComponent(FileAnnotationStore.indexName))

        store.removeServer(gone)

        assertOnlyKeptIsLeft(saved(in: "Annotations"), "drawings")
        for profile in [me, other] { XCTAssertEqual(store.books(profile: profile).map(\.key.series), [ref(kept)]) }
        let left = try FileManager.default.contentsOfDirectory(atPath: store.root.appendingPathComponent(me.uuidString).path)
        XCTAssertEqual(left.count, 2, "the other server's book and the unreadable one")
        XCTAssertTrue(FileManager.default.fileExists(atPath: unknown.path))
    }

    /// The words stay, without the pages they were saved from there and the
    /// picture, which may be of one of those pages.
    func testSavedWordsStayWithoutTheirPageAndPicture() throws {
        let store = FileWordListStore(root: root.appendingPathComponent("WordList"))
        for profile in [me, other] {
            var list = WordList()
            for (text, servers) in [("潮", [gone]), ("海", [kept]), ("波", [gone, kept])] {
                var entry = WordListEntry.phrase(text: text)
                entry.crop = store.saveCrop(Data([1]), profile: profile)
                for server in servers { list.save(entry, at: appearance(server)) }
                list.setNote("note", for: entry.id)
            }
            store.save(list, profile: profile)
        }

        store.removeServer(gone, profiles: [me, other])

        assertOnlyKeptIsLeft(saved(in: "WordList"), "saved words")
        for profile in [me, other] {
            let list = store.load(profile: profile)
            XCTAssertEqual(Set(list.entries.map(\.text)), ["潮", "海", "波"])
            XCTAssertEqual(list.entries.map(\.note), ["note", "note", "note"])
            for entry in list.entries {
                XCTAssertEqual(entry.appearances.map(\.series.ref), entry.text == "潮" ? [] : [ref(kept)])
            }
            let pictures = list.entries.compactMap(\.crop)
            XCTAssertEqual(pictures, list.entries.filter { $0.text == "海" }.compactMap(\.crop), "only the other server's word keeps one")
            XCTAssertEqual(pictures.count, 1)
            let files = try FileManager.default.contentsOfDirectory(atPath: store.root.appendingPathComponent("Crops/\(profile.uuidString)").path)
            XCTAssertEqual(files, pictures)
        }
    }

    /// A list that couldn't be read loads empty: its pictures stay with it.
    func testAnUnreadableWordListKeepsItsPictures() throws {
        let store = FileWordListStore(root: root)
        let crop = try XCTUnwrap(store.saveCrop(Data([1]), profile: me))
        let file = root.appendingPathComponent("\(me.uuidString).json")
        try Data("not json".utf8).write(to: file)
        store.removeServer(gone, profiles: [me])
        XCTAssertEqual(try Data(contentsOf: file), Data("not json".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.cropURL(crop, profile: me).path))
    }

    func testWhatAutoDownloadSawGoes() {
        var ledger = AutoDownloadLedger()
        for profile in [me, other] {
            for server in [gone, kept] { ledger[profile, ref(server)] = .init(known: ["c1"], checkedAt: Date()) }
        }
        ledger.removeServer(gone)
        for profile in [me, other] {
            XCTAssertNil(ledger[profile, ref(gone)])
            XCTAssertNotNil(ledger[profile, ref(kept)])
        }
    }

    /// The waiting notification may name a series that is gone, so it goes
    /// too: what else was in it isn't counted as sent.
    func testAWaitingNotificationIsMadeAgainWithoutIt() throws {
        func updates(_ servers: [UUID], _ chapters: [String]) -> [FavoriteUpdate] {
            servers.map { server in
                FavoriteUpdate(series: series(server), chapters: chapters.map {
                    FavoriteUpdates.Item(Chapter(id: $0, seriesRef: ref(server), title: $0, number: 1, pageCount: 1))
                })
            }
        }
        var settings = ChapterNotificationSettings()
        settings.isOn = true
        var ledger = ChapterNotificationLedger()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for (profile, servers) in [(me, [gone, kept]), (other, [kept])] {
            _ = ledger.plan(updates(servers, ["c1"]), settings: settings, profile: profile, now: start)
            let plan = ledger.plan(updates(servers, ["c1", "c2"]), settings: settings, profile: profile, now: start + 60)
            XCTAssertEqual(plan.next?.rows.count, servers.count)
        }

        var sent = ledger
        XCTAssertEqual(ledger.removeServer(gone, now: start + 120), [me], "only their notification may name it")

        assertOnlyKeptIsLeft(String(decoding: try JSONEncoder().encode(ledger), as: UTF8.self), "notifications")
        // Two days on, past the time it would have gone out.
        let later = start + 2 * 86_400
        let mine = ledger.plan(updates([kept], ["c1", "c2"]), settings: settings, profile: me, now: later)
        XCTAssertEqual(mine.next?.rows.first?.chapters.map(\.id), ["c2"])
        let others = ledger.plan(updates([kept], ["c1", "c2"]), settings: settings, profile: other, now: later)
        XCTAssertNil(others.next, "the other profile's went out")
        // Removed after it went out: nothing is told twice.
        _ = sent.removeServer(gone, now: later)
        XCTAssertNil(sent.plan(updates([kept], ["c1", "c2"]), settings: settings, profile: me, now: later).next)
    }

    /// A read that ends after the server is gone doesn't bring its file back.
    func testFolderMetadataGoesAndStaysGone() async {
        let store = FolderMetadataStore(directory: root.appendingPathComponent("FolderMetadata"))
        for server in [gone, kept] { await store.set(ComicInfo(), server: server, series: "s", version: "1") }
        await store.save()

        await store.forget(gone)
        await store.set(ComicInfo(), server: gone, series: "late", version: "1")
        await store.save()

        assertOnlyKeptIsLeft(saved(in: "FolderMetadata"), "folder metadata")
        let left = await store.info(server: gone, series: "s", version: "1")
        XCTAssertNil(left)
    }

    func testCachesWithHashedNamesEmpty() async {
        let covers = BookCoverStore(directory: root.appendingPathComponent("covers"), limit: 1 << 20)
        covers.store(Data([1]), for: "k")
        XCTAssertNotNil(covers.cover(for: "k"))
        covers.removeAll()
        XCTAssertNil(covers.cover(for: "k"))

        let outlines = PDFOutlineLoader(directory: root.appendingPathComponent("outlines"))
        await outlines.save([PDFOutlineEntry(title: "One", page: 0)], key: "k")
        await outlines.removeAll()
        let outline = await outlines.saved("k")
        XCTAssertNil(outline)

        #if canImport(CoreGraphics)
        let texts = PDFTextLoader(directory: root.appendingPathComponent("texts"))
        await texts.save(["One"], key: "k")
        await texts.removeAll()
        let text = await texts.saved("k")
        XCTAssertNil(text)
        #endif
    }

    /// Unpacked books go; one still being fetched, maybe for another server,
    /// still opens.
    func testUnpackedBooksGoButNotOneBeingFetched() async throws {
        let archives = LocalArchiveCache(directory: root)
        let transport = HeldTransport()
        func request(_ name: String) -> URLRequest { URLRequest(url: URL(string: "http://books.test/\(name).txt")!) }
        _ = try await archives.text(for: request("a"), transport: transport)
        transport.hold()
        let fetching = Task { try await archives.text(for: request("b"), transport: transport) }
        while transport.downloads < 2 { try await Task.sleep(for: .milliseconds(5)) }

        await archives.removeAll()
        transport.release()

        let text = try await fetching.value
        XCTAssertEqual(text, "Hello")
        _ = try await archives.text(for: request("a"), transport: transport)
        XCTAssertEqual(transport.downloads, 3, "the first book wasn't there any more")
    }
}

/// Writes "Hello" as every file it downloads, and answers once it isn't held.
private final class HeldTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var held = false
    private var count = 0
    var downloads: Int { lock.withLock { count } }

    func hold() { lock.withLock { held = true } }
    func release() { lock.withLock { held = false } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw MangaError.notFound }

    func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        try Data("Hello".utf8).write(to: file)
        lock.withLock { count += 1 }
        while lock.withLock({ held }) { try await Task.sleep(for: .milliseconds(5)) }
        return HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    }
}
