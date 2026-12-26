import XCTest
@testable import MangaCore

final class DeepLinkTests: XCTestCase {
    let ref = SeriesRef(serverID: UUID(), seriesID: "42")
    let profile = UUID()

    func testSeriesLinkRoundTrips() {
        let link = DeepLink.series(ref, profile: profile)
        XCTAssertEqual(link.url.scheme, "atoreader")
        XCTAssertEqual(link.url.host, "series")
        XCTAssertEqual(DeepLink(url: link.url), link)
    }

    func testReadLinkRoundTrips() {
        let link = DeepLink.read(ref, chapterID: "ch 7/b", page: 12, profile: profile)
        XCTAssertEqual(DeepLink(url: link.url), link)
        let noPage = DeepLink.read(ref, chapterID: "7", page: nil, profile: nil)
        XCTAssertEqual(DeepLink(url: noPage.url), noPage)
    }

    func testRejectsBadLinks() {
        let server = ref.serverID.uuidString
        XCTAssertNil(DeepLink(url: URL(string: "https://series?server=\(server)&series=1")!))
        XCTAssertNil(DeepLink(url: URL(string: "atoreader://series?server=nope&series=1")!))
        XCTAssertNil(DeepLink(url: URL(string: "atoreader://series?server=\(server)")!))
        XCTAssertNil(DeepLink(url: URL(string: "atoreader://read?server=\(server)&series=1")!))
        XCTAssertNil(DeepLink(url: URL(string: "atoreader://other?server=\(server)&series=1")!))
    }

    func testNegativePageClampsToZero() {
        let url = URL(string: "atoreader://read?server=\(ref.serverID.uuidString)&series=1&chapter=c&page=-3")!
        XCTAssertEqual(DeepLink(url: url), .read(SeriesRef(serverID: ref.serverID, seriesID: "1"),
                                                 chapterID: "c", page: 0, profile: nil))
    }
}

final class TopShelfSnapshotTests: XCTestCase {
    let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local")!)

    /// The server answered the Top Shelf's filter and hides nothing.
    var answered: [UUID: Set<String>] { [kavita.id: []] }

    func summary(_ id: String, unread: Int? = nil, cover: Bool = true) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: kavita.id, seriesID: id), title: "Series \(id)",
                      coverURL: cover ? URL(string: "http://kavita.local/api/Image/series-cover?apiKey=SECRET&seriesId=\(id)") : nil,
                      unreadCount: unread, libraryID: "1")
    }

    func read(_ s: inout AppState, _ series: SeriesSummary, chapter: String, page: Int, at t: TimeInterval) {
        let p = s.activeProfile!.id
        s.noteRecentSeries(series, profile: p)
        s.recordProgress(series.ref, chapterID: chapter, page: page, completed: false, profile: p,
                         now: Date(timeIntervalSince1970: t))
    }

    func testEmptyStateHasNoSections() {
        var s = AppState.initial()
        s.addServer(kavita)
        XCTAssertTrue(TopShelfSnapshot.make(from: s).sections.isEmpty)
    }

    func testContinueReadingIsNewestFirstAndLinksIntoTheReader() throws {
        var s = AppState.initial()
        s.addServer(kavita)
        let profile = s.activeProfile!.id
        read(&s, summary("1"), chapter: "c1", page: 3, at: 100)
        read(&s, summary("2"), chapter: "c9", page: 0, at: 200)
        let snap = TopShelfSnapshot.make(from: s, hidden: answered)
        XCTAssertEqual(snap.profileID, profile)
        let section = try XCTUnwrap(snap.sections.first)
        XCTAssertEqual(section.kind, .continueReading)
        XCTAssertEqual(section.items.map(\.title), ["Series 2", "Series 1"])
        XCTAssertEqual(DeepLink(url: section.items[1].playURL),
                       .read(summary("1").ref, chapterID: "c1", page: 3, profile: profile))
        XCTAssertEqual(DeepLink(url: section.items[1].displayURL), .series(summary("1").ref, profile: profile))
    }

    func testFavoritesWithNewChaptersComeFirstAndSkipContinueReading() throws {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        s.setFavorite(summary("1"), true, profile: p, now: Date(timeIntervalSince1970: 1))
        s.setFavorite(summary("2", unread: 0), true, profile: p, now: Date(timeIntervalSince1970: 3))
        s.setFavorite(summary("3", unread: 2), true, profile: p, now: Date(timeIntervalSince1970: 2))
        s.setFavorite(summary("4"), true, profile: p, now: Date(timeIntervalSince1970: 4))
        read(&s, summary("4"), chapter: "x", page: 1, at: 10)
        // A refresh (series detail) found 5 unread chapters.
        let chapters = (1...5).map { Chapter(id: "c\($0)", seriesRef: summary("1").ref, title: "\($0)", number: Double($0), pageCount: 10) }
        let detail = SeriesDetail(summary: summary("1"), synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters)
        s.updateFavorite(from: detail, profile: p)

        let snap = TopShelfSnapshot.make(from: s, hidden: answered)
        let favorites = try XCTUnwrap(snap.sections.first { $0.kind == .favorites })
        XCTAssertEqual(favorites.items.map(\.title), ["Series 1 · 5 new", "Series 3 · 2 new", "Series 2"])
        // A favorite never read opens its series page on Play.
        XCTAssertEqual(DeepLink(url: favorites.items[2].playURL), .series(summary("2").ref, profile: p))
        XCTAssertEqual(snap.sections.first?.kind, .continueReading)
    }

    func testFollowsActiveProfile() {
        var s = AppState.initial()
        s.addServer(kavita)
        let a = s.activeProfile!.id
        s.setFavorite(summary("1"), true, profile: a)
        let b = s.addProfile(name: "B").id
        s.setActiveProfile(b)
        XCTAssertTrue(TopShelfSnapshot.make(from: s).sections.isEmpty)
        s.setActiveProfile(a)
        XCTAssertEqual(TopShelfSnapshot.make(from: s, hidden: answered).sections.count, 1)
    }

    func testContentFilterHidesItemsAndFailsClosed() throws {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        read(&s, summary("2"), chapter: "c", page: 0, at: 2)
        s.setFavorite(summary("3"), true, profile: p)
        s.setFavorite(summary("4"), true, profile: p)
        s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))

        // Series 2 and 4 are hidden on this server.
        let snap = TopShelfSnapshot.make(from: s, hidden: [kavita.id: ["2", "4"]])
        XCTAssertEqual(snap.sections.flatMap(\.items).map(\.title), ["Series 1", "Series 3"])
        // Hidden ids not loaded yet (offline): nothing from that server.
        XCTAssertTrue(TopShelfSnapshot.make(from: s).sections.isEmpty)
        // No filter: everything shows once the server has answered (the Top
        // Shelf's own adult filter always needs an answer).
        s.setContentRules(.none)
        XCTAssertEqual(TopShelfSnapshot.make(from: s, hidden: answered).sections.flatMap(\.items).count, 4)
    }

    func testUnimportedLibraryIsLeftOut() {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        s.setFavorite(summary("2"), true, profile: p)
        s.setSelectedCategories(["9"], profile: p, server: kavita.id)
        XCTAssertTrue(TopShelfSnapshot.make(from: s).sections.isEmpty)
    }

    func testPrivateProfileShowsNothing() {
        var s = AppState.initial()
        s.addServer(kavita)
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        let snap = TopShelfSnapshot.make(from: s, isPrivate: true)
        XCTAssertTrue(snap.sections.isEmpty)
        XCTAssertEqual(snap.profileID, s.activeProfile!.id)
    }

    // MARK: Home's Continue Reading row (server feeds)

    func fed(_ id: String, at t: TimeInterval?) -> SeriesSummary {
        var s = summary(id)
        s.feedDate = t.map { Date(timeIntervalSince1970: $0) }
        return s
    }

    func testServerContinueReadingJoinsByDate() throws {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        read(&s, summary("1"), chapter: "c1", page: 2, at: 100)
        // Read on another device: the server lists it, this app has no progress.
        let snap = TopShelfSnapshot.make(from: s, hidden: answered, homeContinueReading: [fed("5", at: 300), fed("6", at: 50)])
        let section = try XCTUnwrap(snap.sections.first { $0.kind == .continueReading })
        XCTAssertEqual(section.items.map(\.title), ["Series 5", "Series 1", "Series 6"])
        // No local place to resume: Play opens the series page.
        XCTAssertEqual(DeepLink(url: section.items[0].playURL), .series(summary("5").ref, profile: p))
        XCTAssertEqual(DeepLink(url: section.items[1].playURL),
                       .read(summary("1").ref, chapterID: "c1", page: 2, profile: p))
    }

    func testSeriesOnBothListsAppearsOnce() throws {
        var s = AppState.initial()
        s.addServer(kavita)
        read(&s, summary("1"), chapter: "c1", page: 2, at: 100)
        let snap = TopShelfSnapshot.make(from: s, hidden: answered, homeContinueReading: [fed("1", at: nil)])
        XCTAssertEqual(snap.sections.first?.items.map(\.title), ["Series 1"])
    }

    func testNewerServerReadingOpensTheSeriesPage() throws {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        read(&s, summary("1"), chapter: "c1", page: 2, at: 100)
        // The server saw reading after this app's last save: the local place is stale.
        let snap = TopShelfSnapshot.make(from: s, hidden: answered, homeContinueReading: [fed("1", at: 500)])
        let item = try XCTUnwrap(snap.sections.first?.items.first)
        XCTAssertEqual(DeepLink(url: item.playURL), .series(summary("1").ref, profile: p))
    }

    /// Read on elsewhere, then another chapter marked here: the place here is still the older one.
    func testAMarkMadeByHandDoesNotMakeAnOldPlaceWin() throws {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id, ref = summary("1").ref
        read(&s, summary("1"), chapter: "c2", page: 7, at: 100)
        s.markRead(ref, chapterIDs: ["c1"], profile: p, now: Date(timeIntervalSince1970: 900))
        XCTAssertEqual(s.localReadDates(server: kavita.id, profile: p), ["1": Date(timeIntervalSince1970: 100)])
        func play(_ home: [SeriesSummary]) throws -> DeepLink? {
            let snap = TopShelfSnapshot.make(from: s, hidden: answered, homeContinueReading: home)
            return DeepLink(url: try XCTUnwrap(snap.sections.first?.items.first).playURL)
        }
        XCTAssertEqual(try play([fed("1", at: 500)]), .series(ref, profile: p))
        let here = DeepLink.read(ref, chapterID: "c2", page: 7, profile: p)
        XCTAssertEqual(try play([fed("1", at: 100)]), here)
        XCTAssertEqual(try play([]), here)
    }

    func testSeriesRemovedFromContinueReadingStayOff() {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        read(&s, summary("1"), chapter: "c", page: 0, at: 100)
        s.updateBrowse(profile: p) { $0.dismissFromContinueReading(summary("1").ref, at: Date(timeIntervalSince1970: 200)) }
        s.updateBrowse(profile: p) { $0.dismissFromContinueReading(summary("5").ref, at: Date(timeIntervalSince1970: 200)) }
        XCTAssertTrue(TopShelfSnapshot.make(from: s, homeContinueReading: [fed("5", at: 150)]).sections.isEmpty)
        // Reading it again brings it back.
        read(&s, summary("1"), chapter: "c", page: 1, at: 300)
        XCTAssertEqual(TopShelfSnapshot.make(from: s, hidden: answered).sections.first?.items.map(\.title), ["Series 1"])
    }

    // MARK: PIN and content filter

    func testPINProfileShowsNothingEvenFromServerRows() {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        s.setFavorite(summary("2"), true, profile: p)
        let snap = TopShelfSnapshot.make(from: s, isPrivate: true, homeContinueReading: [fed("5", at: 9)])
        XCTAssertTrue(snap.sections.isEmpty)
        XCTAssertTrue(snap.covers.isEmpty)
    }

    func testAnotherProfilesReadingNeverShows() {
        // A PIN profile's reading stays off while another profile is active.
        var s = AppState.initial()
        s.addServer(kavita)
        let open = s.activeProfile!.id
        let locked = s.addProfile(name: "Locked").id
        s.setRequiresPINToOpen(true, profile: locked)
        s.setActiveProfile(locked)
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        s.setActiveProfile(open)
        read(&s, summary("2"), chapter: "c", page: 0, at: 2)
        let items = TopShelfSnapshot.make(from: s, hidden: answered).sections.flatMap(\.items)
        XCTAssertEqual(items.map(\.title), ["Series 2"])
        XCTAssertTrue(items.allSatisfy { DeepLink(url: $0.playURL)?.profile == open })
    }

    func testContentFilterAppliesToServerRowsAndFailsClosed() {
        var s = AppState.initial()
        s.addServer(kavita)
        s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))
        let rows = [fed("5", at: 2), fed("6", at: 1)]
        XCTAssertEqual(TopShelfSnapshot.make(from: s, hidden: [kavita.id: ["5"]], homeContinueReading: rows)
                        .sections.flatMap(\.items).map(\.title), ["Series 6"])
        XCTAssertTrue(TopShelfSnapshot.make(from: s, homeContinueReading: rows).sections.isEmpty)
    }

    func testServerRowsFromUnimportedLibraryOrRemovedServerAreLeftOut() {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        var gone = fed("7", at: 5)
        gone.ref = SeriesRef(serverID: UUID(), seriesID: "7")
        s.setSelectedCategories(["9"], profile: p, server: kavita.id)
        XCTAssertTrue(TopShelfSnapshot.make(from: s, homeContinueReading: [fed("5", at: 1), gone]).sections.isEmpty)
    }

    func testRemovedServerDropsItems() {
        var s = AppState.initial()
        s.addServer(kavita)
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        s.removeServer(kavita.id)
        XCTAssertTrue(TopShelfSnapshot.make(from: s).sections.isEmpty)
        XCTAssertEqual(s.profileData[s.activeProfile!.id.uuidString]?.recentSeries?.count, 0)
    }

    func testResetProgressLeavesContinueReading() {
        var s = AppState.initial()
        s.addServer(kavita)
        read(&s, summary("1"), chapter: "", page: 0, at: 1)
        XCTAssertTrue(s.continueReading(profile: s.activeProfile!.id).isEmpty)
    }

    func testCoverFileNamesHideTheAPIKey() {
        let a = TopShelfSnapshot.coverFileName(for: URL(string: "http://k/api/Image/series-cover?seriesId=1&apiKey=AAA")!)
        let b = TopShelfSnapshot.coverFileName(for: URL(string: "http://k/api/Image/series-cover?seriesId=1&apiKey=BBB")!)
        let c = TopShelfSnapshot.coverFileName(for: URL(string: "http://k/api/Image/series-cover?seriesId=2&apiKey=AAA")!)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
        XCTAssertFalse(a.contains("AAA"))
        XCTAssertEqual(a, TopShelfSnapshot.coverFileName(for: URL(string: "http://k/api/Image/series-cover?seriesId=1")!))
        XCTAssertTrue(a.hasSuffix(".jpg"))
    }

    func testRecentSeriesIsCapped() {
        var s = AppState.initial()
        s.addServer(kavita)
        for i in 0..<(AppState.recentSeriesLimit + 15) {
            read(&s, summary("\(i)"), chapter: "c", page: 0, at: TimeInterval(i))
        }
        let recent = s.profileData[s.activeProfile!.id.uuidString]?.recentSeries ?? [:]
        XCTAssertLessThanOrEqual(recent.count, AppState.recentSeriesLimit + 1)
        XCTAssertNotNil(recent[summary("\(AppState.recentSeriesLimit + 14)").ref.storageKey])
    }

    func testNoteRecentSeriesKeepsKnownFields() {
        var s = AppState.initial()
        let p = s.activeProfile!.id
        s.noteRecentSeries(summary("1"), profile: p)
        var thin = summary("1", cover: false)
        thin.libraryID = nil
        s.noteRecentSeries(thin, profile: p)
        let kept = s.knownSummary(thin.ref, profile: p)
        XCTAssertNotNil(kept?.coverURL)
        XCTAssertEqual(kept?.libraryID, "1")
    }

    func testOldStateWithoutNewFieldsDecodes() throws {
        let json = #"{"version":1,"profiles":[{"id":"8E3A2C4B-1F0D-4C55-9C1E-2B7A5D9E0F11","name":"Me","symbol":"person.fill","colorIndex":0}],"servers":[],"profileData":{"8E3A2C4B-1F0D-4C55-9C1E-2B7A5D9E0F11":{"serverSettings":{},"favorites":[],"progress":{},"defaultReaderSettings":\#(String(data: try JSONEncoder().encode(ReaderSettings.default), encoding: .utf8)!),"readerOverrides":{}}}}"#
        let s = try JSONDecoder().decode(AppState.self, from: Data(json.utf8))
        XCTAssertNil(s.rememberedProfileID)
        XCTAssertNil(s.profileData.values.first?.recentSeries)
    }

    func testStoreSkipsUnchangedWritesAndPrunesCovers() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TopShelfStore(directory: dir)
        var s = AppState.initial()
        s.addServer(kavita)
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        let snap = TopShelfSnapshot.make(from: s, hidden: answered)
        XCTAssertTrue(try store.save(snap))
        XCTAssertFalse(try store.save(snap))
        XCTAssertEqual(store.load(), withoutCoverURLs(snap))

        let file = try XCTUnwrap(snap.covers.first?.file)
        try store.saveCover(Data([1, 2, 3]), file: file)
        try store.saveCover(Data([4]), file: "stale.jpg")
        store.pruneCovers(keeping: [file])
        XCTAssertTrue(store.hasCover(file))
        XCTAssertFalse(store.hasCover("stale.jpg"))
    }

    /// A cover saved over a day ago is made again: it may have been
    /// replaced on the server. The old one shows until then.
    func testCoversAreMadeAgainAfterADay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TopShelfStore(directory: dir)
        XCTAssertTrue(store.needsCover("a.jpg"))
        try store.saveCover(Data([1]), file: "a.jpg")
        XCTAssertFalse(store.needsCover("a.jpg"))
        try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSinceNow: -2 * 86_400)],
                                              ofItemAtPath: store.coverURL("a.jpg").path)
        XCTAssertTrue(store.needsCover("a.jpg"))
        XCTAssertTrue(store.hasCover("a.jpg"))
        try store.saveCover(Data([2]), file: "a.jpg")
        XCTAssertFalse(store.needsCover("a.jpg"))
    }

    func testStoreKeepsTheSnapshotInDefaults() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "TopShelfTests.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: dir)
            UserDefaults().removePersistentDomain(forName: suite)
        }
        let store = TopShelfStore(directory: dir, defaultsSuite: suite)
        var s = AppState.initial()
        s.addServer(kavita)
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        let snap = TopShelfSnapshot.make(from: s, hidden: answered)
        XCTAssertTrue(try store.save(snap))
        XCTAssertFalse(try store.save(snap))
        // Nothing written outside Caches: the snapshot isn't a file.
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.snapshotURL.path))
        XCTAssertEqual(TopShelfStore(directory: dir, defaultsSuite: suite).load(), withoutCoverURLs(snap))
    }

    /// What a saved snapshot loads as: the cover URLs stay in memory.
    func withoutCoverURLs(_ snap: TopShelfSnapshot) -> TopShelfSnapshot {
        var out = snap
        for i in out.sections.indices {
            for j in out.sections[i].items.indices { out.sections[i].items[j].coverURL = nil }
        }
        return out
    }

    // MARK: No login secrets in the App Group (audit A-07)

    func testSavedSnapshotNeverContainsTheCoverURLOrAPIKey() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TopShelfStore(directory: dir)
        var s = AppState.initial()
        s.addServer(kavita)
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        s.setFavorite(summary("2"), true, profile: s.activeProfile!.id)
        // Loaded as at launch.
        s = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(s))
        let snap = TopShelfSnapshot.make(from: s, hidden: answered)
        // In memory the app still knows where to download each cover.
        XCTAssertEqual(snap.covers.count, 2)
        XCTAssertFalse(snap.covers.contains { $0.url.absoluteString.contains("SECRET") })
        try store.save(snap)
        let json = try String(contentsOf: store.snapshotURL, encoding: .utf8)
        XCTAssertFalse(json.contains("SECRET"))
        XCTAssertFalse(json.lowercased().contains("apikey"))
        XCTAssertFalse(json.contains("coverURL"))
        // The extension still finds the cover files.
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.sections.flatMap(\.items).compactMap(\.coverFile),
                       snap.sections.flatMap(\.items).compactMap(\.coverFile))
        XCTAssertTrue(loaded.covers.isEmpty)
    }

    func testSnapshotSavedByAnOlderBuildLosesItsKeyOnTheNextSave() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TopShelfStore(directory: dir)
        let old = #"{"profileID":null,"sections":[{"kind":"continueReading","title":"Continue Reading","items":[{"id":"a","serverID":"8E3A2C4B-1F0D-4C55-9C1E-2B7A5D9E0F11","title":"T","coverFile":"x.jpg","coverURL":"http:\/\/k\/c?apiKey=SECRET","displayURL":"mangareader:\/\/s","playURL":"mangareader:\/\/r"}]}]}"#
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(old.utf8).write(to: store.snapshotURL)
        let loaded = try XCTUnwrap(store.load())
        XCTAssertNil(loaded.sections.first?.items.first?.coverURL)
        XCTAssertEqual(loaded.sections.first?.items.first?.coverFile, "x.jpg")
        // Same content, but the bytes differ, so the save rewrites it.
        XCTAssertTrue(try store.save(loaded))
        XCTAssertFalse(try String(contentsOf: store.snapshotURL, encoding: .utf8).contains("SECRET"))
    }

    func testSharedStoreWritesOnlyUnderCaches() {
        // tvOS refuses writes outside Library/Caches, App Group included.
        guard let store = TopShelfStore.shared else { return }
        XCTAssertTrue(store.coversDirectory.path.contains("/Library/Caches/"))
        XCTAssertEqual(store.defaultsSuite, AppGroup.identifier)
    }

    // MARK: No adult content, whatever the settings

    func testSafetyFilterHidesAdultTermsAndRatingsOnTopOfTheProfileFilter() {
        let f = TopShelfSafety.filter(.none)
        XCTAssertTrue(f.needsGate)
        XCTAssertTrue(f.hiddenGenres.contains("Hentai"))
        XCTAssertTrue(f.hiddenTags.contains("Ecchi"))
        XCTAssertEqual(f.maxAgeRating, .teen)
        // Blurred on Home is hidden on the Top Shelf; a stricter limit stays.
        var base = ContentFilter(maxAgeRating: .everyone, blurredGenres: ["Horror"])
        base.blurredCategoryIDs = ["7"]
        let strict = TopShelfSafety.filter(base)
        XCTAssertTrue(strict.hiddenGenres.contains("Horror"))
        XCTAssertTrue(strict.blurredGenres.isEmpty)
        XCTAssertEqual(strict.maxAgeRating, .everyone)
        XCTAssertEqual(strict.hiddenCategoryIDs, ["7"])
        // A looser profile limit can't loosen it.
        XCTAssertEqual(TopShelfSafety.filter(ContentFilter(maxAgeRating: .x18Plus)).maxAgeRating, .teen)
    }

    func testAdultSeriesNeverShowEvenWithNoContentSettings() throws {
        var s = AppState.initial()
        s.addServer(kavita)
        let p = s.activeProfile!.id
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        read(&s, summary("2"), chapter: "c", page: 0, at: 2)
        s.setFavorite(summary("3"), true, profile: p)
        // The profile has no content filter at all.
        XCTAssertFalse(s.contentFilter(profile: p, server: kavita.id).isActive)
        // The server says series 2 and 3 match the Top Shelf's adult filter.
        let snap = TopShelfSnapshot.make(from: s, gates: [kavita.id: SeriesGate(hidden: ["2", "3"])],
                                         homeContinueReading: [fed("2", at: 9)])
        XCTAssertEqual(snap.sections.flatMap(\.items).map(\.title), ["Series 1"])
    }

    func testServerThatCantAnswerPutsNothingOnTheTopShelf() {
        // Offline, or no genre data (plain OPDS): fail closed even with no
        // content settings.
        var s = AppState.initial()
        s.addServer(kavita)
        read(&s, summary("1"), chapter: "c", page: 0, at: 1)
        XCTAssertTrue(TopShelfSnapshot.make(from: s).sections.isEmpty)
        XCTAssertTrue(TopShelfSnapshot.make(from: s, gates: [:]).sections.isEmpty)
    }
}

final class TopShelfGateCacheTests: XCTestCase {
    let a = UUID(), b = UUID()
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let gate = SeriesGate(hidden: ["1"], blurred: [])

    func testGateIsReusedForTheSameKeyWithinItsLifetime() {
        var cache = TopShelfGateCache(lifetime: 600)
        cache.store(gate, for: a, key: "k", now: t0)
        XCTAssertEqual(cache.gate(for: a, key: "k", now: t0.addingTimeInterval(599)), gate)
        XCTAssertNil(cache.gate(for: a, key: "k", now: t0.addingTimeInterval(600)), "expired")
        XCTAssertNil(cache.gate(for: a, key: "changed", now: t0), "server, login or filter changed")
    }

    /// Adding a server asks only that server; the others keep their gates
    /// (2026-12-06: added servers never reached the Top Shelf).
    func testAddingAServerKeepsTheOthersGates() {
        var cache = TopShelfGateCache(lifetime: 600)
        cache.store(gate, for: a, key: "k", now: t0)
        cache.keep(only: [a, b])
        XCTAssertEqual(cache.gate(for: a, key: "k", now: t0), gate)
        XCTAssertNil(cache.gate(for: b, key: "k", now: t0))
    }

    func testRemovedServersAreDropped() {
        var cache = TopShelfGateCache(lifetime: 600)
        cache.store(gate, for: a, key: "k", now: t0)
        cache.store(gate, for: b, key: "k", now: t0)
        cache.keep(only: [b])
        XCTAssertEqual(cache.count, 1)
        XCTAssertNil(cache.gate(for: a, key: "k", now: t0))
    }

    /// Kavita reports unread *pages* in `unreadCount`: the Top Shelf's
    /// "new chapters" never shows that as chapters.
    func testPageCountsArentChapterCounts() {
        var kavita = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "K", coverURL: nil,
                                   unreadCount: 1240)
        kavita.pageCount = 1300
        kavita.pagesRead = 60
        XCTAssertNil(kavita.unreadChapterCount)
        XCTAssertEqual(Favorite(series: kavita).newChapterCount, 0)
        kavita.unreadChapters = 3
        XCTAssertEqual(Favorite(series: kavita).newChapterCount, 3)
        let suwayomi = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "2"), title: "S", coverURL: nil,
                                     unreadCount: 4)
        XCTAssertEqual(suwayomi.unreadChapterCount, 4, "a listing without pages counts chapters")
        var demo = suwayomi
        demo.pageCount = 200
        XCTAssertEqual(demo.unreadChapterCount, 4, "a page total without pages read still counts chapters")
    }
}
