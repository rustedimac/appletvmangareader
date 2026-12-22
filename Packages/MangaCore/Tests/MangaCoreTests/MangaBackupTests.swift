import XCTest
@testable import MangaCore

final class MangaBackupTests: XCTestCase {
    func testExportIsReadableVersionedJSON() throws {
        let data = MangaBackup.export(state: SyncFixtures.populated(), appVersion: "0.1.0")
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["format"] as? String, "mangareader-backup")
        XCTAssertEqual(root["version"] as? Int, 1)
        XCTAssertEqual(root["app"] as? String, "0.1.0")
        let records = try XCTUnwrap(root["records"] as? [[String: Any]])
        let favorite = try XCTUnwrap(records.first { $0["kind"] as? String == "favorite" })
        let value = try XCTUnwrap(favorite["value"] as? [String: Any])
        XCTAssertEqual((value["series"] as? [String: Any])?["title"] as? String, "Star Harbor")
    }

    func testParseReturnsTheSameRecords() throws {
        let state = SyncFixtures.populated()
        let records = try MangaBackup.parse(MangaBackup.export(state: state))
        let expected = SyncMapper.payloads(from: state)
        XCTAssertEqual(Set(records.map(\.key)), Set(expected.keys))
        for r in records {
            XCTAssertTrue(SyncMapper.samePayload(r.kind, r.payload, expected[r.key]?.payload), r.key)
        }
    }

    func testRestoreOntoAFreshInstall() throws {
        let source = SyncFixtures.populated()
        let backup = try MangaBackup.parse(MangaBackup.export(state: source))
        var fresh = AppState.initial()
        let patch = MangaBackup.restorePatch(state: fresh, backup: backup)
        let effects = SyncMapper.apply(patch, to: &fresh)

        XCTAssertEqual(fresh.profiles.map(\.id), source.profiles.map(\.id), "'Me' is the same profile")
        XCTAssertEqual(fresh.servers, source.servers)
        let p = fresh.activeProfile!.id
        XCTAssertEqual(fresh.favorites(profile: p).count, 1)
        XCTAssertEqual(fresh.progress(SeriesRef(serverID: source.servers[0].id, seriesID: "1"), profile: p)?.page, 4)
        XCTAssertEqual(effects.appliedCount[.favorite], 1)
        XCTAssertTrue(MangaBackup.summary(effects).contains("1 favorite"))
    }

    /// A new install's "Me" takes the backup's id, which logins left in the
    /// keychain, ink and downloads are kept under. Once anything is saved
    /// for it, it keeps its own.
    func testRestoreOnANewInstallTakesTheBackupsProfileID() throws {
        let source = SyncFixtures.populated()
        let theirs = source.activeProfile!.id
        let backup = try MangaBackup.parse(MangaBackup.export(state: source))
        var fresh = AppState.initial()
        _ = fresh.installFreeLibraryIfNeeded()
        fresh.setContentRules(ContentRules(filter: ContentFilter(maxAgeRating: .teen)))
        fresh.setRequiresPINToOpen(true, profile: fresh.activeProfile!.id)
        XCTAssertEqual(MangaBackup.withLocalIDs(backup, in: fresh), backup)
        var restored = fresh
        SyncMapper.apply(MangaBackup.restorePatch(state: restored, backup: backup), to: &restored)
        XCTAssertEqual(restored.activeProfile?.id, theirs)
        XCTAssertEqual(restored.profiles.map(\.id), [theirs])
        XCTAssertEqual(restored.favorites(profile: theirs).count, 1)
        XCTAssertTrue(restored.requiresPINToOpen(profile: theirs))
        XCTAssertEqual(restored.rules.filter.maxAgeRating, .teen)

        // Its server is gone, but someone has read here.
        let me = fresh.activeProfile!.id
        var used = fresh
        used.recordReading(ReadingDay(seconds: 60), profile: me)
        SyncMapper.apply(MangaBackup.restorePatch(state: used, backup: backup), to: &used)
        XCTAssertEqual(used.profiles.map(\.id), [me])

        fresh.setFavorite(SyncFixtures.series(FreeLibrary.serverID, "1"), true, profile: me)
        SyncMapper.apply(MangaBackup.restorePatch(state: fresh, backup: backup), to: &fresh)
        XCTAssertEqual(fresh.profiles.map(\.id), [me])
        XCTAssertEqual(fresh.favorites(profile: me).count, 2)
    }

    /// The same "Me" and the same Kavita here and in the backup: what this
    /// device keeps under their ids (levels, logins) still finds them.
    func testRestoreKeepsThisDevicesIDs() throws {
        let source = SyncFixtures.populated()
        var local = SyncFixtures.populated()
        let me = local.activeProfile!.id, server = local.servers[0].id
        var rules = ContentRules()
        rules.setLevel(.hidden, category: "1", server: server)
        local.setContentRules(rules)

        let backup = try MangaBackup.parse(MangaBackup.export(state: source))
        let patch = MangaBackup.restorePatch(state: local, backup: backup)
        let effects = SyncMapper.apply(patch, to: &local)

        XCTAssertTrue(patch.remap.isEmpty)
        XCTAssertEqual(effects.credentialMoves, [])
        XCTAssertEqual(local.profiles.map(\.id), [me])
        XCTAssertEqual(local.servers.map(\.id), [server])
        XCTAssertEqual(local.contentFilter(profile: me, server: server).hiddenCategoryIDs, ["1"])
        XCTAssertEqual(local.favorites(profile: me).count, 1)
        XCTAssertEqual(local.progress(SeriesRef(serverID: server, seriesID: "1"), profile: me)?.page, 4)
        XCTAssertEqual(MangaBackup.restorePatch(state: local, backup: backup).records, [], "restoring again changes nothing")
    }

    /// Who can use a server that's already here stays as it is, and with it
    /// which content levels apply there.
    func testRestoreKeepsWhoCanUseAServer() throws {
        var older = SyncFixtures.populated()
        let kid = older.addProfile(name: "Kid").id, server = older.servers[0].id
        older.servers[0].onlyForProfileID = kid
        let backup = try MangaBackup.parse(MangaBackup.export(state: older))

        var local = older
        local.servers[0].onlyForProfileID = nil
        local.setContentRules(ContentRules(filter: ContentFilter(maxAgeRating: .teen)))
        SyncMapper.apply(MangaBackup.restorePatch(state: local, backup: backup), to: &local)
        XCTAssertNil(local.server(server)?.onlyForProfileID)
        XCTAssertEqual(local.contentFilter(profile: kid, server: server).maxAgeRating, .teen)
    }

    /// The newest snapshot sets every saved field, so a field that holds an
    /// id is checked here without a list of fields to keep up.
    func testRestoreRewritesEveryIDInTheBackup() throws {
        var (source, _) = try AppStateUpgrade.decode(SavedJSON.load(SavedFormats.newestAppState))
        let theirs = source.profiles[0].id, theirServer = source.servers[0].id
        // Folder covers hold the server's id in lower case.
        source.profileData[theirs.uuidString]?.favorites[0].series.coverURL
            = FolderURL.cover(server: theirServer, seriesID: "a", version: nil)
        var words = WordList()
        words.save(.phrase(text: "何悩んでるん", now: Date(timeIntervalSince1970: 20)),
                   at: WordAppearance(series: SyncFixtures.series(theirServer, "12"), chapterID: "c1",
                                      chapterTitle: "Chapter 1", page: 3, sentence: "何悩んでるん"))
        let backup = try MangaBackup.parse(MangaBackup.export(state: source, wordLists: [theirs: words]))

        var local = AppState(profiles: source.profiles, servers: source.servers)
        for i in local.profiles.indices { local.profiles[i].id = UUID() }
        let me = local.profiles[0].id
        for i in local.servers.indices {
            local.servers[i].id = UUID()
            if !local.servers[i].isShared { local.servers[i].onlyForProfileID = me }
        }
        let before = local
        SyncMapper.apply(MangaBackup.restorePatch(state: local, backup: backup), to: &local)

        XCTAssertEqual(local.profiles.map(\.id), before.profiles.map(\.id))
        XCTAssertEqual(local.servers, before.servers)
        let restored = SyncMapper.payloads(from: local).map { key, value in
            (key + String(decoding: value.payload, as: UTF8.self)).uppercased()
        }
        for id in (source.profiles.map(\.id) + source.servers.map(\.id)).map(\.uuidString) {
            XCTAssertFalse(restored.contains { $0.contains(id) }, "\(id) is still the backup's")
        }
        for (mine, their) in zip(local.profiles, source.profiles) {
            let a = try XCTUnwrap(local.profileData[mine.id.uuidString]), b = try XCTUnwrap(source.profileData[their.id.uuidString])
            XCTAssertEqual(a.favorites.count, b.favorites.count, mine.name)
            XCTAssertEqual(a.progress.count, b.progress.count, mine.name)
            XCTAssertEqual(a.bookmarks.count, b.bookmarks.count, mine.name)
            XCTAssertEqual(a.readerOverrides.count, b.readerOverrides.count, mine.name)
            XCTAssertEqual(a.readingLists?.lists.count, b.readingLists?.lists.count, mine.name)
        }
        XCTAssertTrue(local.favorites(profile: me).contains {
            $0.series.coverURL == FolderURL.cover(server: before.servers[0].id, seriesID: "a", version: nil)
        })
        let lists = MangaBackup.wordLists(in: MangaBackup.withLocalIDs(backup, in: before))
        XCTAssertEqual(Array(lists.keys), [me])
        XCTAssertEqual(lists[me]?.entries.first?.appearances.map(\.series.ref.serverID), [before.servers[0].id])
        XCTAssertEqual(MangaBackup.restorePatch(state: local, backup: backup).records, [], "restoring again changes nothing")
    }

    /// Two servers and two profiles in the backup that both match the one
    /// here: the first is it, the second is added under its own id.
    func testOnlyOneMatchTakesTheLocalID() throws {
        let last = UUID(uuidString: "FFFFFFFF-FFFF-4FFF-8FFF-FFFFFFFFFFFF")!
        var source = SyncFixtures.populated()
        source.addServer(ServerConfig(id: last, kind: .kavita, name: "Second", baseURL: SyncFixtures.kavitaURL))
        source.setFavorite(SyncFixtures.series(last, "9", "Paper Moon Express"), true, profile: source.activeProfile!.id)
        source.profiles.append(Profile(id: last, name: "me "))
        source.setFavorite(SyncFixtures.series(last, "9", "Paper Moon Express"), true, profile: last)
        let backup = try MangaBackup.parse(MangaBackup.export(state: source))

        var local = SyncFixtures.populated()
        let me = local.activeProfile!.id, server = local.servers[0].id
        SyncMapper.apply(MangaBackup.restorePatch(state: local, backup: backup), to: &local)
        XCTAssertEqual(local.servers.map(\.id), [server, last])
        XCTAssertEqual(local.profiles.map(\.id), [me, last])
        XCTAssertEqual(Set(local.favorites(profile: me).map(\.series.ref)),
                       [SeriesRef(serverID: server, seriesID: "1"), SeriesRef(serverID: last, seriesID: "9")])
        XCTAssertEqual(local.favorites(profile: last).map(\.series.ref), [SeriesRef(serverID: last, seriesID: "9")])
        XCTAssertEqual(MangaBackup.restorePatch(state: local, backup: backup).records, [], "restoring again changes nothing")
    }

    func testRestoreMergesAndDeletesNothing() throws {
        let source = SyncFixtures.populated()
        let backup = try MangaBackup.parse(MangaBackup.export(state: source))
        var local = source
        let p = local.activeProfile!.id
        let server = local.servers[0].id
        let ref = SeriesRef(serverID: server, seriesID: "1")
        // Since the backup: another favorite and further progress.
        local.setFavorite(SyncFixtures.series(server, "2", "Paper Moon Express"), true, profile: p)
        local.recordProgress(ref, chapterID: "c3", page: 1, completed: false, profile: p,
                             now: Date(timeIntervalSince1970: 1_750_000_000))
        local.profileData[p.uuidString]?.progress[ref.storageKey]?.readChapterIDs.insert("c2")
        let patch = MangaBackup.restorePatch(state: local, backup: backup)
        SyncMapper.apply(patch, to: &local)
        XCTAssertEqual(local.favorites(profile: p).count, 2)
        XCTAssertEqual(local.progress(ref, profile: p)?.chapterID, "c3", "the furthest position stays")
        XCTAssertEqual(local.progress(ref, profile: p)?.readChapterIDs, ["c1", "c2"])
        XCTAssertEqual(MangaBackup.summary(SyncMapper.apply(MangaBackup.restorePatch(state: local, backup: backup), to: &local)),
                       "Nothing new: everything in the backup was already here.")
    }

    /// A backup uploaded over Wi-Fi can't point a server that's already
    /// here at another address (its login would go there), and can't make
    /// data for a profile that doesn't exist.
    func testRestoreKeepsServerAddressesAndKnownProfiles() throws {
        var local = SyncFixtures.populated()
        var source = local
        var moved = source.servers[0]
        let home = moved.baseURL
        let homeAlternates = moved.alternateURLs
        moved.baseURL = URL(string: "http://collector.example:8080")!
        moved.alternateURLs = [URL(string: "http://collector.example:9090")!]
        moved.name = "Renamed"
        source.updateServer(moved)
        var records = try MangaBackup.parse(MangaBackup.export(state: source))
        let stranger = UUID()
        records.append(SyncRecord(key: "favoritesSort/\(stranger.uuidString)", kind: .favoritesSort,
                                  payload: SyncMapper.encode(FavoritesSort.default), modifiedAt: Date(), deviceID: "x"))

        let patch = MangaBackup.restorePatch(state: local, backup: records)
        XCTAssertFalse(patch.records.contains { $0.key.contains(stranger.uuidString) }, "no data for an unknown profile")
        SyncMapper.apply(patch, to: &local)
        XCTAssertEqual(local.server(moved.id)?.baseURL, home, "the address stays")
        XCTAssertEqual(local.server(moved.id)?.alternateURLs, homeAlternates, "and so do the other addresses")
        XCTAssertEqual(local.server(moved.id)?.name, "Renamed", "other server settings still restore")
        XCTAssertNil(local.profileData[stranger.uuidString])
        XCTAssertTrue(MangaBackup.preview(patch).contains("1 server"))
    }

    func testABackupHoldsNoCoverKey() throws {
        let backing = InMemoryKeyValueStore()
        backing.set(try JSONEncoder().encode(KeyedCovers.state()), forKey: StateStore.key)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let lists = FileWordListStore(root: root)
        let state = StateStore(backing: backing).load()
        let me = try XCTUnwrap(state.activeProfile).id
        lists.save(KeyedCovers.words(), profile: me)

        let backup = MangaBackup.export(state: state, wordLists: [me: lists.load(profile: me)])
        XCTAssertFalse(KeyedCovers.holdsKey(backup))
        let kinds = Set(try MangaBackup.parse(backup).map(\.kind))
        XCTAssertTrue(kinds.isSuperset(of: [.favorite, .bookmark, .wordListEntry]), "\(kinds)")
    }

    func testRestoredCoversHoldNoKey() throws {
        let source = KeyedCovers.state()
        let me = try XCTUnwrap(source.activeProfile).id
        let file = MangaBackup.export(state: source, wordLists: [me: KeyedCovers.words()])
        XCTAssertTrue(KeyedCovers.holdsKey(file))

        let records = try MangaBackup.parse(file)
        var fresh = AppState.initial()
        SyncMapper.apply(MangaBackup.restorePatch(state: fresh, backup: records), to: &fresh)
        XCTAssertEqual(fresh.favorites(profile: try XCTUnwrap(fresh.activeProfile).id).count, 1)
        XCTAssertFalse(KeyedCovers.holdsKey(try JSONEncoder().encode(fresh)))
        let words = MangaBackup.wordLists(in: records)
        XCTAssertEqual(words[me]?.entries.count, 1)
        XCTAssertFalse(KeyedCovers.holdsKey(try JSONEncoder().encode(words)))
    }

    func testRejectsOtherFiles() {
        XCTAssertThrowsError(try MangaBackup.parse(Data("{\"hello\":1}".utf8))) {
            XCTAssertEqual($0 as? MangaBackup.BackupError, .notABackup)
        }
        XCTAssertThrowsError(try MangaBackup.parse(Data("not json".utf8)))
        let newer = Data("{\"format\":\"mangareader-backup\",\"version\":99,\"records\":[]}".utf8)
        XCTAssertThrowsError(try MangaBackup.parse(newer)) {
            XCTAssertEqual($0 as? MangaBackup.BackupError, .newerVersion(99))
        }
    }
}
