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
