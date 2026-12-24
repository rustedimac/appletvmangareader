import XCTest
@testable import MangaCore

/// What keeps a sync from losing or leaking things: the question before many
/// deletions, the backup before the first sync, corrected clocks, and what
/// never leaves the device.
///
/// On the fake iCloud here; `DriveSyncSafetyTests` runs them on Google Drive.
class SyncSafetyTests: XCTestCase {
    lazy var cloud = makeCloud()

    func makeCloud() -> any TestCloud { InMemoryCloudStore() }

    /// A synced device with `count` favorites besides the fixture's one.
    func device(favorites count: Int) async throws -> SyncTestDevice {
        var state = SyncFixtures.populated()
        for i in 0..<count {
            state.setFavorite(SyncFixtures.series(state.servers[0].id, "more\(i)"), true, profile: state.activeProfile!.id)
        }
        let device = SyncTestDevice(cloud: cloud, state: state, deviceID: "A")
        try await device.sync()
        device.advance()
        return device
    }

    func removeFavorites(_ count: Int, on device: SyncTestDevice) {
        device.change { state in
            for favorite in state.favorites(profile: device.profile).prefix(count) {
                state.setFavorite(favorite.series, false, profile: device.profile)
            }
        }
    }

    // MARK: Many deletions

    func testManyDeletionsStopAndAsk() async throws {
        let a = try await device(favorites: 40)
        let before = cloud.all
        removeFavorites(30, on: a)
        do {
            try await a.sync()
            XCTFail("should ask")
        } catch let stopped as SyncStopped {
            XCTAssertEqual(stopped.missing, 30)
            XCTAssertEqual(stopped.total, before.count)
        }
        XCTAssertEqual(cloud.all, before)
        let message = await a.engine.lastError
        XCTAssertEqual(message, "30 of \(before.count) synced items are missing here. Nothing was changed.")

        try await a.sync(missing: .delete)
        XCTAssertEqual(cloud.all.filter(\.isDeleted).count, 30)
        let again = try await a.sync()
        XCTAssertEqual(again.uploaded, 0)
    }

    func testPutBackRestoresWhatIsMissing() async throws {
        let a = try await device(favorites: 40)
        let before = cloud.all, favorites = Set(a.state.favorites(profile: a.profile).map(\.series.ref))
        removeFavorites(30, on: a)
        try await a.sync(missing: .putBack)
        XCTAssertEqual(Set(a.state.favorites(profile: a.profile).map(\.series.ref)), favorites)
        XCTAssertEqual(cloud.all.filter { !$0.isDeleted }.count, before.count)
        let again = try await a.sync()
        XCTAssertEqual(again.uploaded + again.downloaded, 0)
    }

    /// Removing a server also takes its series out of lists and layouts, which
    /// are changed, not missing.
    func testPutBackRestoresWhatARemovedServerTookFromLists() async throws {
        let a = try await device(favorites: 40)
        let p = a.profile, server = a.state.servers[0].id
        a.change { state in
            let list = state.createReadingList(named: "Weekend", profile: p, now: a.now)!.id
            for i in 0..<5 { state.setSeries(SyncFixtures.series(server, "more\(i)"), inReadingList: list, true, profile: p, now: a.now) }
            state.updateBrowse(profile: p) { $0.seriesGroupsByVolume[SeriesRef(serverID: server, seriesID: "1").storageKey] = false }
        }
        try await a.sync()
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        for more in [0, 2] {
            a.advance()
            let items = a.state.readingLists(profile: p)[0].items
            a.change { $0.removeServer(server) }
            do {
                try await a.sync()
                XCTFail("should ask")
            } catch { XCTAssertTrue(error is SyncStopped) }
            // Changed before answering: that stays too.
            let other = ServerConfig(kind: .komga, name: "Other", baseURL: URL(string: "http://komga.example")!)
            a.change { state in
                let list = state.readingLists(profile: p)[0].id
                for i in 0..<more { state.setSeries(SyncFixtures.series(other.id, "new\(i)"), inReadingList: list, true, profile: p, now: a.now) }
            }
            try await a.sync(missing: .putBack)
            try await b.sync()
            for device in [a, b] {
                let list = device.state.readingLists(profile: p)[0]
                XCTAssertEqual(list.items.count, 5 + more)
                XCTAssertTrue(items.allSatisfy { list.contains($0.ref) })
                if more == 0 { XCTAssertEqual(list.items, items, "in the same order") }
                XCTAssertEqual(device.state.browse(profile: p).seriesGroupsByVolume.count, 1)
                XCTAssertEqual(device.state.favorites(profile: p).count, 41)
            }
        }
        let again = try await a.sync()
        XCTAssertEqual(again.uploaded + again.downloaded, 0)
    }

    /// A sitting keeps its series, and one added before the answer stays.
    func testPutBackNamesTheSittingsAgain() async throws {
        var state = SyncFixtures.populated()
        let p = state.activeProfile!.id, server = state.servers[0].id
        let day = "2026-12-20", ref = SeriesRef(serverID: server, seriesID: "1")
        func sitting(_ series: String, _ start: Int) -> SyncMapper.SyncedSession {
            SyncMapper.SyncedSession(series: series, session: ReadingSession(series: 0, start: start, end: start + 5, seconds: 60, pages: 3, chapters: 0, metres: 0))
        }
        func record(_ list: [SyncMapper.SyncedSession]) -> SyncRecord {
            SyncRecord(key: "readingSessions/\(p.uuidString)/\(day)|D", kind: .readingSessions, payload: SyncMapper.encode(list),
                       modifiedAt: .now, deviceID: "A")
        }
        SyncMapper.apply(SyncPatch(records: [record([sitting(ref.storageKey, 10)])]), to: &state)
        let synced = SyncMapper.payloads(from: state).map {
            SyncRecord(key: $0.key, kind: $0.value.kind, payload: $0.value.payload, modifiedAt: .now, deviceID: "A")
        }
        state.removeServer(server)
        // One of them is from a server that stays on this device.
        let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/api/opds/some-key")!)
        state.addServer(shelf)
        let kept = SeriesRef(serverID: shelf.id, seriesID: "2").storageKey
        SyncMapper.apply(SyncPatch(records: [record([sitting("", 10), sitting(kept, 50)])]), to: &state)
        SyncMapper.apply(SyncPatch(records: synced.filter { $0.kind == .server }), to: &state)
        let back = SyncMapper.puttingBack([server], asIn: synced, into: state).filter { $0.kind == .readingSessions }
        XCTAssertEqual(back.compactMap { SyncMapper.decode([SyncMapper.SyncedSession].self, $0.payload!) }.flatMap { $0 }.map(\.series), [ref.storageKey, kept])
    }

    /// The server was added again, and read from, before the answer.
    func testPutBackKeepsWhatWasReadSince() async throws {
        let a = try await device(favorites: 40)
        let p = a.profile, server = a.state.servers[0]
        let ref = SeriesRef(serverID: server.id, seriesID: "1")
        for lostEverything in [false, true] {
            a.advance()
            if lostEverything { a.state = .initial() } else { a.change { $0.removeServer(server.id) } }
            let again = ServerConfig(kind: server.kind, name: "Added again", baseURL: server.baseURL)
            let chapter = lostEverything ? "c10" : "c9"
            a.change {
                $0.addServer(again)
                $0.recordProgress(SeriesRef(serverID: again.id, seriesID: "1"), chapterID: chapter, page: 7, completed: true,
                                  profile: a.profile, now: a.now)
            }
            do {
                try await a.sync()
                XCTFail("should ask")
            } catch { XCTAssertTrue(error is SyncStopped) }
            try await a.sync(missing: .putBack)
            XCTAssertEqual(a.state.servers.map(\.id), [server.id])
            XCTAssertEqual(a.state.progress(ref, profile: p)?.chapterID, chapter)
            XCTAssertEqual(a.state.progress(ref, profile: p)?.readChapterIDs, lostEverything ? ["c1", "c9", "c10"] : ["c1", "c9"])
            XCTAssertEqual(a.state.favorites(profile: p).count, 41)
            let b = SyncTestDevice(cloud: cloud, deviceID: "new\(lostEverything)")
            try await b.sync()
            XCTAssertEqual(b.state.progress(ref, profile: p)?.chapterID, chapter, "and it's uploaded")
        }
    }

    /// A backup from earlier the same day, as the one before the first sync is.
    func testRestoringKeepsTheLongerReadingDay() {
        var state = SyncFixtures.populated()
        let p = state.activeProfile!.id.uuidString
        func day(_ seconds: Int, series: String = "") -> [SyncRecord] {
            let sitting = SyncMapper.SyncedSession(series: series, session: ReadingSession(series: 0, start: 600, end: 700, seconds: Double(seconds), pages: 1, chapters: 0, metres: 0))
            return [SyncRecord(key: "readingDay/\(p)/2026-12-20|D", kind: .readingDay, payload: Data(#"{"seconds":\#(seconds),"pages":1,"chapters":0}"#.utf8),
                               modifiedAt: .now, deviceID: "backup"),
                    SyncRecord(key: "readingSessions/\(p)/2026-12-20|D", kind: .readingSessions, payload: SyncMapper.encode([sitting]),
                               modifiedAt: .now, deviceID: "backup")]
        }
        SyncMapper.apply(SyncPatch(records: day(4200)), to: &state)
        XCTAssertEqual(MangaBackup.restorePatch(state: state, backup: day(600)).records, [])
        XCTAssertEqual(MangaBackup.restorePatch(state: state, backup: day(6000)).records.count, 2)
        // Same time, but the backup still knows the series.
        let named = day(4200, series: "x|1")
        XCTAssertEqual(MangaBackup.restorePatch(state: state, backup: named).records.map(\.payload), [named[1].payload])
        // Or the names are here and the backup, from when the server stayed here, has none.
        SyncMapper.apply(SyncPatch(records: named), to: &state)
        XCTAssertEqual(MangaBackup.restorePatch(state: state, backup: day(4200)).records, [])
    }

    /// The device lost its data and started over with a new "Me".
    func testPutBackAfterLosingEverythingMakesNoSecondProfile() async throws {
        let a = try await device(favorites: 40)
        let p = a.profile
        a.state = .initial()
        XCTAssertNotEqual(a.profile, p)
        do {
            try await a.sync()
            XCTFail("should ask")
        } catch { XCTAssertTrue(error is SyncStopped) }
        try await a.sync(missing: .putBack)
        XCTAssertEqual(a.state.profiles.map(\.id), [p])
        XCTAssertEqual(a.profile, p)
        XCTAssertEqual(a.state.favorites(profile: p).count, 41)
        XCTAssertEqual(cloud.all.filter { $0.kind == .profile && !$0.isDeleted }.count, 1)
    }

    /// 30 are missing here, and another device deletes 12 of them meanwhile.
    func testTheQuestionStaysWhenAnotherDeviceDeletedSome() async throws {
        let a = try await device(favorites: 40)
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        b.advance()
        removeFavorites(30, on: a)
        removeFavorites(12, on: b)
        try await b.sync()
        for _ in 0..<2 {
            do {
                try await a.sync()
                XCTFail("should ask")
            } catch let stopped as SyncStopped { XCTAssertEqual(stopped.missing, 18) }
        }
        try await a.sync(missing: .putBack)
        try await b.sync()
        for device in [a, b] { XCTAssertEqual(device.state.favorites(profile: device.profile).count, 29) }
    }

    /// Every saved field follows a server that takes another id.
    func testNoFieldStaysUnderAServersOldID() throws {
        let saved = try JSONDecoder().decode(AppState.self, from: SavedJSON.load(SavedFormats.newestAppState))
        for server in saved.servers {
            var state = saved
            let id = UUID()
            SyncRemap(servers: [server.id: id]).apply(to: &state)
            let before = SyncMapper.payloads(from: saved), after = SyncMapper.payloads(from: state)
            XCTAssertEqual(before.count, after.count)
            for (key, item) in before {
                let moved = after[key.replacingOccurrences(of: server.id.uuidString, with: id.uuidString)]
                let expected = String(decoding: item.payload, as: UTF8.self).replacingOccurrences(of: server.id.uuidString, with: id.uuidString)
                XCTAssertTrue(SyncMapper.samePayload(item.kind, Data(expected.utf8), moved?.payload), key)
            }
        }
    }

    func testDeletionsAnotherDeviceMadeTooDoNotAsk() async throws {
        let a = try await device(favorites: 40)
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        b.advance()
        for device in [a, b] { removeFavorites(30, on: device) }
        try await a.sync(missing: .delete)
        try await b.sync()
        XCTAssertEqual(b.state.favorites(profile: b.profile).count, 11)
    }

    func testTwentyDeletionsOrAQuarterDoNotAsk() async throws {
        let a = try await device(favorites: 40)
        removeFavorites(20, on: a) // more than a quarter, but not more than 20
        try await a.sync()
        XCTAssertEqual(cloud.all.filter(\.isDeleted).count, 20)
    }

    func testMoreThanTwentyInALargeLibraryDoNotAsk() async throws {
        let a = try await device(favorites: 200)
        removeFavorites(30, on: a)
        try await a.sync()
        XCTAssertEqual(cloud.all.filter(\.isDeleted).count, 30)
    }

    // MARK: The backup

    func testOnlyTheFirstSyncSavesABackup() async throws {
        _ = try await device(favorites: 0)
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        let before = b.state
        try await b.sync()
        XCTAssertEqual(b.backups, [before], "from before anything changed")
        XCTAssertNotEqual(b.state, before)
        try await b.sync()
        // Only the ledger is lost: the first backup is the one to keep.
        await b.engine.resetLedger()
        try await b.sync()
        XCTAssertEqual(b.backups.count, 1)
        cloud.status = .available(userID: "user-2")
        try await b.sync()
        XCTAssertEqual(b.backups.count, 2, "the first sync with another account")
    }

    func testNothingSyncsWithoutTheBackup() async throws {
        _ = try await device(favorites: 0)
        let cloudBefore = cloud.all
        let b = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "B")
        let before = b.state
        b.backupError = CocoaError(.fileWriteOutOfSpace)
        do {
            try await b.sync()
            XCTFail("should stop")
        } catch {}
        XCTAssertEqual(b.state, before)
        XCTAssertEqual(cloud.all, cloudBefore)
        b.backupError = nil
        try await b.sync()
        XCTAssertEqual(b.backups, [before])
    }

    // MARK: Clocks

    func testEveryStampIsInWholeMilliseconds() async throws {
        let a = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A",
                               start: Date(timeIntervalSince1970: 1_800_000_000.123_456))
        try await a.sync()
        a.advance(0.987_654)
        removeFavorites(1, on: a)
        try await a.sync()
        for record in cloud.all {
            XCTAssertEqual(record.modifiedAt, Date(milliseconds: record.modifiedAt.milliseconds), record.key)
        }
    }

    func testAWrongClockIsCorrectedByTheServers() async throws {
        for offBy in [-7200.0, 7200] {
            let cloud = makeCloud()
            let right = Date(timeIntervalSince1970: 1_800_000_000)
            cloud.serverTime = right
            let a = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A", start: right + offBy)
            try await a.sync()
            let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
            a.change { $0.recordProgress(ref, chapterID: "c3", page: 9, completed: true, profile: a.profile, now: a.now) }
            removeFavorites(1, on: a)
            try await a.sync()
            let changed = cloud.all.filter { $0.isDeleted || $0.kind == .progress }
            XCTAssertEqual(changed.count, 2)
            for record in changed { XCTAssertEqual(record.modifiedAt.timeIntervalSince(right), 0, accuracy: 1, "off by \(offBy)") }
            let place = try XCTUnwrap(a.state.progress(ref, profile: a.profile))
            XCTAssertEqual(place.chapterID, "c3")
            XCTAssertEqual(place.updatedAt.timeIntervalSince(right), 0, accuracy: 1, "off by \(offBy)")
            let again = try await a.sync()
            XCTAssertEqual(again.uploaded + again.downloaded, 0, "off by \(offBy)")
        }
    }

    func testAStoppedSyncDoesNotMoveThePlace() async throws {
        let a = try await device(favorites: 40)
        cloud.serverTime = a.now - 7200
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        a.change { $0.recordProgress(ref, chapterID: "c3", page: 9, completed: false, profile: a.profile, now: a.now) }
        removeFavorites(30, on: a)
        let before = a.state
        for _ in 0..<3 { _ = try? await a.sync() }
        XCTAssertEqual(a.state, before)
        try await a.sync(missing: .delete)
        let place = try XCTUnwrap(a.state.progress(ref, profile: a.profile))
        XCTAssertEqual(place.updatedAt.timeIntervalSince(a.now - 7200), 0, accuracy: 1)
    }

    // MARK: The store's own limits and name

    func testTheStoreSetsBatchSizeAndName() async throws {
        let state = SyncFixtures.populated()
        let records = SyncMapper.payloads(from: state).count
        for (size, calls) in [(3, (records + 2) / 3), (.max, 1)] {
            let cloud = InMemoryCloudStore()
            cloud.batchSize = size
            cloud.serviceName = "Test Cloud"
            let a = SyncTestDevice(cloud: cloud, state: state, deviceID: "A")
            try await a.sync()
            XCTAssertEqual(cloud.saveCalls, calls)
            XCTAssertEqual(cloud.all.count, records)
            cloud.failure = .notSignedIn
            _ = try? await a.sync()
            cloud.failure = nil
            cloud.saveFailure = .quotaExceeded
            removeFavorites(1, on: a)
            _ = try? await a.sync()
            let message = await a.engine.lastError
            XCTAssertEqual(message, "Test Cloud storage is full.")
        }
    }

    // MARK: Servers that stay here

    func testAddressesThatHoldAKey() {
        for address in ["http://shelf.example/api/opds/some-key", "http://shelf.example/opds?apiKey=alice",
                        "http://reader:pass@shelf.example/opds", "http://shelf.example/opds?access_token=x",
                        "http://shelf.example/f/a1b2c3d4e5f6a7b8/feed"] {
            XCTAssertTrue(URL(string: address)!.holdsKey, address)
        }
        for address in ["http://shelf.example:8080/opds", "http://shelf.example/opds/v1.2/catalog", "http://shelf.example/api/opds/v1.2",
                        "http://shelf.example/api/opds/v1.2/", "http://shelf.example/opds?author=ada",
                        "http://shelf.example/opds?key=", "http://shelf.example/opds?keyword=manga", "http://shelf.example/library/science-fiction-2024"] {
            XCTAssertFalse(URL(string: address)!.holdsKey, address)
        }
    }

    func testAServerWithAKeyInItsAddressStaysHere() async throws {
        let a = try await device(favorites: 0)
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        let p = a.profile, home = a.state.servers[0].id
        let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/api/opds/some-key")!)
        let kept = SyncFixtures.series(shelf.id, "http://shelf.example/api/opds/some-key/series/1", "Kept Here")
        var list: UUID!
        a.change { state in
            state.addServer(shelf)
            state.setFavorite(kept, true, profile: p)
            state.recordProgress(kept.ref, chapterID: "k1", page: 2, completed: false, profile: p, now: a.now)
            list = state.createReadingList(named: "Weekend", profile: p, now: a.now)!.id
            state.setSeries(SyncFixtures.series(home, "1"), inReadingList: list, true, profile: p, now: a.now)
            state.setSeries(kept, inReadingList: list, true, profile: p, now: a.now)
            state.updateBrowse(profile: p) {
                $0.seriesBookmarksSection[kept.ref.storageKey] = .collapsed
                $0.seriesGroupsByVolume[kept.ref.storageKey] = false
                $0.seriesChapterLayout[kept.ref.storageKey] = .grid
            }
        }
        let layout = a.state.browse(profile: p)
        try await a.sync()
        let backup = MangaBackup.export(state: a.state)
        for data in try cloud.all.compactMap(\.payload) + [backup] {
            let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
            XCTAssertFalse(text.contains("some-key") || text.contains(shelf.id.uuidString), text)
        }

        // Another device changes the list; what was kept here is still in it.
        try await b.sync()
        XCTAssertEqual(b.state.readingLists(profile: p).map(\.items.count), [1])
        b.advance(300)
        b.change {
            $0.setSeries(SyncFixtures.series(home, "2"), inReadingList: list, true, profile: p, now: b.now)
            $0.updateBrowse(profile: p) { $0.seriesGroupsByVolume["other"] = false }
        }
        try await b.sync()
        try await a.sync()
        XCTAssertEqual(Set(a.state.readingLists(profile: p)[0].items.map(\.ref.seriesID)), ["1", "2", kept.ref.seriesID])
        XCTAssertTrue(a.state.isFavorite(kept.ref, profile: p))
        XCTAssertEqual(a.state.progress(kept.ref, profile: p)?.chapterID, "k1")
        let browse = a.state.browse(profile: p)
        XCTAssertEqual(browse.seriesGroupsByVolume, ["other": false, kept.ref.storageKey: false])
        XCTAssertEqual(browse.seriesBookmarksSection, layout.seriesBookmarksSection)
        XCTAssertEqual(browse.seriesChapterLayout, layout.seriesChapterLayout)
        let again = try await a.sync()
        XCTAssertEqual(again.uploaded + again.downloaded, 0)
    }

    /// Count in Stats off on this device doesn't take time from the others.
    func testLeavingASeriesOutOfStatsSendsTheSameDays() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/api/opds/some-key")!)
        let ref = SeriesRef(serverID: shelf.id, seriesID: "1")
        state.addServer(shelf)
        state.recordReading(ReadingDay(seconds: 600, pages: 20, chapters: 1), series: ref, profile: p)
        XCTAssertEqual(state.serversKeptOnThisDevice, [shelf.id])
        let days = state.toSync(alreadyIn: [:]).profileData[p.uuidString]?.activity?.days
        XCTAssertEqual(days?.count, 1)
        state.setCountsInStats(false, ref, profile: p)
        XCTAssertEqual(state.toSync(alreadyIn: [:]).profileData[p.uuidString]?.activity?.days, days)
    }

    /// A build from before servers were kept here uploaded this one.
    func testOldCopiesOfAKeptServerNeverReplaceWhatIsHere() async throws {
        let a = try await device(favorites: 0)
        let p = a.profile
        let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/api/opds/some-key")!)
        let ref = SeriesRef(serverID: shelf.id, seriesID: "1")
        a.change {
            $0.addServer(shelf)
            $0.recordProgress(ref, chapterID: "k9", page: 2, completed: false, profile: p, now: a.now)
        }
        let old = SyncedProgress(chapterID: "k1", page: 5, positionAt: a.now - 500, marks: [:])
        let key = "progress/\(p.uuidString)/\(ref.storageKey)"
        cloud.put(SyncRecord(key: key, kind: .progress, payload: SyncMapper.encode(old), modifiedAt: a.now - 500, deviceID: "B"))
        cloud.put(SyncRecord(key: "server/\(shelf.id.uuidString)", kind: .server, payload: nil, modifiedAt: a.now, deviceID: "B"))
        a.persistence.journal?.pending["favorite/\(p.uuidString)/\(ref.storageKey)"] =
            SyncRecord(key: "favorite/\(p.uuidString)/\(ref.storageKey)", kind: .favorite, payload: nil, modifiedAt: a.now, deviceID: "A")
        a.relaunch()
        let report = try await a.sync()
        XCTAssertEqual(report.pending, 0, "what an older build queued doesn't wait forever")
        XCTAssertEqual(a.state.progress(ref, profile: p)?.chapterID, "k9")
        XCTAssertNotNil(a.state.server(shelf.id))
        a.advance()
        a.change { $0.removeServer(shelf.id) }
        try await a.sync()
        XCTAssertEqual(cloud.record(key)?.isDeleted, true, "removing the server removes the old copy")
    }

    /// The newest fixture sets every saved field, so a new one that names a
    /// server and isn't kept back fails here.
    func testNoFieldNamesAKeptServerAndNoneIsLost() throws {
        let saved = try JSONDecoder().decode(AppState.self, from: SavedJSON.load(SavedFormats.newestAppState))
        XCTAssertFalse(saved.servers.isEmpty)
        for i in saved.servers.indices {
            var state = saved
            state.servers[i].kind = .opds
            state.servers[i].baseURL = URL(string: "http://shelf.example/api/opds/some-key")!
            let id = state.servers[i].id.uuidString
            let sent = SyncMapper.payloads(from: state)
            for (key, item) in sent {
                XCTAssertFalse(key.contains(id) || String(decoding: item.payload, as: UTF8.self).contains(id), key)
            }
            XCTAssertFalse(String(decoding: MangaBackup.export(state: state), as: UTF8.self).contains(id))
            // The same records from another device.
            var after = state
            SyncMapper.apply(SyncPatch(records: sent.map {
                SyncRecord(key: $0.key, kind: $0.value.kind, payload: $0.value.payload, modifiedAt: .now, deviceID: "B")
            }), to: &after)
            let mine = SyncMapper.payloads(from: state, keptHere: true), now = SyncMapper.payloads(from: after, keptHere: true)
            XCTAssertEqual(Set(mine.keys), Set(now.keys))
            // A list gets its series back at the end, and only this device
            // writes its own sittings.
            for (key, item) in mine where item.kind != .readingList && item.kind != .readingSessions {
                XCTAssertTrue(SyncMapper.samePayload(item.kind, item.payload, now[key]?.payload), key)
            }
        }
    }

    /// A login goes into the server's address here and out again. Meanwhile
    /// another device read on, added a favorite and removed one.
    func testWhatOthersDidWhileAServerWasKeptHereArrivesAfterwards() async throws {
        let a = try await device(favorites: 1)
        let other = ServerConfig(kind: .komga, name: "Other", baseURL: URL(string: "http://komga.example")!)
        let others = (0..<30).map { SyncFixtures.series(other.id, "other\($0)") }
        let p = a.profile, plain = a.state.servers[0], ref = SeriesRef(serverID: plain.id, seriesID: "1")
        let bookmark = Bookmark(series: SyncFixtures.series(plain.id, "1"), chapterID: "c1", chapterTitle: "One", page: 3, createdAt: a.now)
        func setWebtoon(_ direction: ReadingDirection, on device: SyncTestDevice) {
            var settings = ReaderSettings.default
            (settings.mode, settings.direction) = (.webtoon, direction)
            device.change { $0.setReaderSettings(settings, for: ref, profile: p) }
        }
        a.change { state in
            state.addServer(other)
            others.forEach { state.setFavorite($0, true, profile: a.profile, now: a.now) }
            state.setBookmark(bookmark, true, profile: p)
        }
        setWebtoon(.rightToLeft, on: a)
        try await a.sync()
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        let gone = SyncFixtures.series(plain.id, "more0")
        func setAddress(_ address: String) {
            var server = plain
            server.baseURL = URL(string: address)!
            a.change { $0.updateServer(server) }
        }
        setAddress("http://reader:pass@kavita.example:5000")
        try await a.sync()
        // The cloud also sent back what this device uploaded: that's no news.
        a.change { $0.setBookmarkNote("Look closer", bookmarkID: bookmark.id, profile: p) }
        b.advance(600)
        setWebtoon(.leftToRight, on: b)
        b.change {
            $0.setFavorite(SyncFixtures.series(plain.id, "new"), true, profile: p, now: b.now)
            $0.setFavorite(gone, false, profile: p, now: b.now)
            for chapter in ["c3", "c4"] { $0.recordProgress(ref, chapterID: chapter, page: 9, completed: true, profile: p, now: b.now) }
        }
        try await b.sync()
        try await a.sync()
        XCTAssertEqual(a.state.progress(ref, profile: p)?.chapterID, "c2", "nothing arrives for a server kept here")
        a.advance(1200)
        setAddress("http://kavita.example:5001")
        // A sync that stops to ask doesn't forget it.
        a.change { state in others.forEach { state.setFavorite($0, false, profile: p) } }
        do {
            try await a.sync()
            XCTFail("should ask")
        } catch { XCTAssertTrue(error is SyncStopped) }
        try await a.sync(missing: .delete)
        for device in [b, a] { try await device.sync() }
        for device in [a, b] {
            XCTAssertEqual(Set(device.state.favorites(profile: p).map(\.series.ref.seriesID)), ["1", "new"])
            XCTAssertEqual(device.state.progress(ref, profile: p)?.chapterID, "c4")
            XCTAssertEqual(device.state.progress(ref, profile: p)?.readChapterIDs, ["c1", "c3", "c4"])
            XCTAssertEqual(device.state.bookmarks(profile: p).map(\.note), ["Look closer"])
            XCTAssertEqual(device.state.readerSettings(for: ref, profile: p).direction, .leftToRight, "changed on B only")
            XCTAssertEqual(device.state.server(plain.id)?.baseURL.absoluteString, "http://kavita.example:5001", "the edit made last")
        }
        let again = try await a.sync()
        XCTAssertEqual(again.uploaded + again.downloaded, 0)
    }

    /// The cloud's lists keep what they have of a server that stays here now.
    /// Nothing new of it goes there.
    func testAServerKeptHereLaterStaysInTheListsOfOtherDevices() async throws {
        let a = try await device(favorites: 0)
        let p = a.profile, plain = a.state.servers[0]
        let day = "2026-12-20"
        a.change { state in
            let list = state.createReadingList(named: "Weekend", profile: p, now: a.now)!.id
            for i in 0..<5 { state.setSeries(SyncFixtures.series(plain.id, "\(i)"), inReadingList: list, true, profile: p, now: a.now) }
            state.updateBrowse(profile: p) {
                $0.seriesGroupsByVolume["\(plain.id.uuidString)|1"] = false
                // Newest first, from two servers.
                $0.caughtUp = [(plain.id, "1", 30.0), (UUID(), "x", 20), (plain.id, "2", 10)].map {
                    CaughtUpEntry(series: SyncFixtures.series($0.0, $0.1), chapterCount: 1, caughtUpAt: a.now + $0.2)
                }
            }
            state.profileData[p.uuidString]?.bookSettings = BookSettings().withDirection(.rightToLeft, for: SeriesRef(serverID: plain.id, seriesID: "1"))
            var log = state.profileData[p.uuidString]?.activity ?? ReadingActivity()
            log.sessions[day] = ["D": [ReadingSession(series: log.index(forSeries: "\(plain.id.uuidString)|1"), start: 60, end: 70, seconds: 60, pages: 3, chapters: 0, metres: 0)]]
            state.profileData[p.uuidString]?.activity = log
        }
        try await a.sync()
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        let before = cloud.all.filter { $0.kind != .server }
        a.advance()
        var server = plain
        server.baseURL = URL(string: "http://reader:pass@kavita.example:5000")!
        a.change { $0.updateServer(server) }
        for device in [a, b, a] { try await device.sync() }
        XCTAssertEqual(cloud.all.filter { $0.kind != .server }, before, "nothing changed for the others")

        // Added, removed and changed here: only the removal goes out.
        a.advance()
        a.change { state in
            let list = state.readingLists(profile: p)[0].id
            state.setSeries(SyncFixtures.series(plain.id, "only here"), inReadingList: list, true, profile: p, now: a.now)
            state.setSeries(SyncFixtures.series(plain.id, "4"), inReadingList: list, false, profile: p, now: a.now)
            state.updateBrowse(profile: p) {
                $0.seriesGroupsByVolume["\(plain.id.uuidString)|2"] = false
                $0.seriesGroupsByVolume["\(plain.id.uuidString)|1"] = true
            }
            state.profileData[p.uuidString]?.bookSettings = BookSettings().withDirection(.leftToRight, for: SeriesRef(serverID: plain.id, seriesID: "1"))
        }
        // Another device's change arrives with the old choices in it.
        b.advance(600)
        b.change { state in
            state.updateBrowse(profile: p) {
                $0.seriesGroupsByVolume["other"] = false
                $0.seriesGroupsByVolume["\(plain.id.uuidString)|new on B"] = false
            }
            let book = state.profileData[p.uuidString]?.bookSettings
            state.profileData[p.uuidString]?.bookSettings = book?.withWordsPerMinute(300, for: SeriesRef(serverID: UUID(), seriesID: "x"))
        }
        for device in [a, b, a] { try await device.sync() }
        XCTAssertEqual(a.state.browse(profile: p).seriesGroupsByVolume, ["other": false, "\(plain.id.uuidString)|1": true, "\(plain.id.uuidString)|2": false,
                                                                                     "\(plain.id.uuidString)|new on B": false])
        XCTAssertEqual(a.state.browse(profile: p).caughtUp.map(\.series.ref.seriesID), ["1", "x", "2"])
        XCTAssertEqual(a.state.profileData[p.uuidString]?.bookSettings?.seriesDirection(for: SeriesRef(serverID: plain.id, seriesID: "1")), .leftToRight)
        XCTAssertEqual(a.state.profileData[p.uuidString]?.bookSettings?.seriesWordsPerMinute.count, 1)
        XCTAssertEqual(b.state.readingLists(profile: p)[0].items.map(\.ref.seriesID).sorted(), ["0", "1", "2", "3"])
        XCTAssertEqual(b.state.browse(profile: p).seriesGroupsByVolume, ["other": false, "\(plain.id.uuidString)|1": false, "\(plain.id.uuidString)|new on B": false])
        XCTAssertEqual(b.state.profileData[p.uuidString]?.activity?.sessions(on: day).compactMap { b.state.profileData[p.uuidString]?.activity?.seriesKey(of: $0) },
                       ["\(plain.id.uuidString)|1"])
        XCTAssertEqual(Set(a.state.readingLists(profile: p)[0].items.map(\.ref.seriesID)), ["0", "1", "2", "3", "only here"])
        XCTAssertFalse(String(decoding: MangaBackup.export(state: a.state), as: UTF8.self).contains(plain.id.uuidString), "a backup has none of it")
        let again = try await a.sync()
        XCTAssertEqual(again.uploaded + again.downloaded, 0)
    }

    /// A removed the server while B kept it here and read on.
    func testAServerStillInUseHereOutlivesItsRemovalElsewhere() async throws {
        let a = try await device(favorites: 3)
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        let p = a.profile, plain = b.state.servers[0], ref = SeriesRef(serverID: plain.id, seriesID: "1")
        func setAddress(_ address: String) {
            var server = plain
            server.baseURL = URL(string: address)!
            b.change { $0.updateServer(server) }
        }
        setAddress("http://reader:pass@kavita.example:5000")
        try await b.sync()
        a.advance(600)
        a.change { $0.removeServer(plain.id) }
        try await a.sync(missing: .delete)
        try await b.sync()
        b.advance(1200)
        b.change { $0.recordProgress(ref, chapterID: "c5", page: 1, completed: true, profile: p, now: b.now) }
        setAddress("http://kavita.example:5000")
        for device in [b, a, b] { try await device.sync() }
        for device in [a, b] {
            XCTAssertEqual(device.state.servers.map(\.id), [plain.id])
            XCTAssertEqual(device.state.favorites(profile: p).count, 4)
            XCTAssertEqual(device.state.progress(ref, profile: p)?.readChapterIDs, ["c1", "c5"])
        }
        let again = try await b.sync()
        XCTAssertEqual(again.uploaded + again.downloaded, 0)
    }

    /// Whatever was saved from the old address keeps the server here.
    func testAnyTraceOfTheOldAddressKeepsTheServerHere() throws {
        let json = #"{"title":"One","file":"http://shelf.example/1.cbz?token=some-key","authors":[]}"#
        let chapter = try JSONDecoder().decode(OPDSBook.self, from: Data(json.utf8)).chapterID
        let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/opds")!)
        let ref = SeriesRef(serverID: shelf.id, seriesID: "f:http://shelf.example/api/opds/some-key/1"), series = SyncFixtures.series(shelf.id, ref.seriesID)
        var settings = ReaderSettings.default
        settings.mode = .webtoon
        let traces: [(inout AppState, UUID) -> Void] = [
            { $0.setFavorite(series, true, profile: $1) },
            { $0.setReaderSettings(settings, for: ref, profile: $1) },
            { $0.updateBrowse(profile: $1) { $0.seriesChapterLayout[ref.storageKey] = .grid } },
            { $0.updateBrowse(profile: $1) { $0.seriesGroupsByVolume[ref.storageKey] = false } },
            { $0.updateBrowse(profile: $1) { $0.seriesBookmarksSection[ref.storageKey] = .collapsed } },
            { $0.updateBrowse(profile: $1) { $0.caughtUp = [CaughtUpEntry(series: series, chapterCount: 1, caughtUpAt: .now)] } },
            { $0.profileData[$1.uuidString]?.bookSettings = BookSettings().withDirection(.leftToRight, for: ref) },
            { $0.recordProgress(SeriesRef(serverID: shelf.id, seriesID: "f:http://shelf.example/opds/1"), chapterID: chapter, page: 1, completed: false, profile: $1, now: .now) },
            { $0.recordProgress(SeriesRef(serverID: shelf.id, seriesID: "f:http://shelf.example/opds/1"), chapterID: chapter, page: 9, completed: true, profile: $1, now: .now) },
            { $0.setBookmark(Bookmark(series: SyncFixtures.series(shelf.id, "f:http://shelf.example/opds/1"), chapterID: chapter, chapterTitle: "One", page: 1), true, profile: $1) },
            { state, p in
                let plain = SyncFixtures.series(shelf.id, "f:http://shelf.example/opds/1")
                state.setFavorite(plain, true, profile: p, now: .now - 100)
                let new = [("c1", -500.0), (chapter, -10)].map {
                    Chapter(id: $0.0, seriesRef: plain.ref, title: "", number: 1, pageCount: 9, lastPageRead: 0, isRead: false, updatedAt: .now + $0.1, format: nil)
                }
                state.updateFavorite(from: SeriesDetail(summary: plain, synopsis: nil, authors: [], genres: [], status: nil, chapters: new), profile: p)
            },
            { state, p in
                var choice = ProfileServerSettings()
                choice.selectedCategoryIDs = ["http://shelf.example/api/opds/some-key/new"]
                state.setServerSettings(choice, profile: p, server: shelf.id)
            },
            { $0.updateBrowse(profile: $1) { $0.libraries["\(shelf.id.uuidString)|http://shelf.example/api/opds/some-key/new"] = LibraryOptions() } },
            { state, p in
                var plain = SyncFixtures.series(shelf.id, "f:http://shelf.example/opds/1")
                plain.libraryID = "http://shelf.example/api/opds/some-key/new"
                state.setFavorite(plain, true, profile: p)
            },
            { state, p in
                var log = ReadingActivity()
                log.add(ReadingDay(seconds: 60), series: ref.storageKey, at: .now)
                state.profileData[p.uuidString]?.activity = log
            },
        ]
        for (i, leave) in traces.enumerated() {
            var state = SyncFixtures.populated()
            state.addServer(shelf)
            XCTAssertEqual(state.serversKeptOnThisDevice, [])
            leave(&state, state.activeProfile!.id)
            XCTAssertEqual(state.serversKeptOnThisDevice, [shelf.id], "trace \(i)")
        }
        // A feed at /api/opds itself: what follows is an id.
        var state = SyncFixtures.populated()
        let archive = ServerConfig(kind: .opds, name: "Archive", baseURL: URL(string: "http://archive.example/api/opds")!)
        state.addServer(archive)
        state.setFavorite(SyncFixtures.series(archive.id, "f:http://archive.example/api/opds/28697b96f0ac5858be2614ed10ca47742c9522fd"), true, profile: state.activeProfile!.id)
        XCTAssertEqual(state.serversKeptOnThisDevice, [])
    }

    /// Saved covers still have the login that was in the server's address.
    func testALoginInASavedCoverIsNotSent() async throws {
        let a = try await device(favorites: 0)
        let p = a.profile
        var series = SyncFixtures.series(a.state.servers[0].id, "covered")
        series.coverURL = URL(string: "http://reader:some-pass@kavita.example:5000/cover?seriesId=1")
        a.change { state in
            state.setFavorite(series, true, profile: p, now: a.now)
            state.setBookmark(Bookmark(series: series, chapterID: "c1", chapterTitle: "One", page: 1), true, profile: p)
            state.updateBrowse(profile: p) { $0.caughtUp = [CaughtUpEntry(series: series, chapterCount: 1, caughtUpAt: a.now)] }
            let list = state.createReadingList(named: "Weekend", profile: p, now: a.now)!.id
            state.setSeries(series, inReadingList: list, true, profile: p, now: a.now)
        }
        try await a.sync()
        var keyed = series
        keyed.coverURL = URL(string: "http://kavita.example:5000/api/Image/series-cover?seriesId=1&apiKey=some-pass")
        let word = WordListEntry(id: "ja|harbor", kind: .word, language: "ja", text: "harbor", meanings: ["a port"], meaningLanguage: "en",
                                 appearances: [WordAppearance(series: series, chapterID: "c1", chapterTitle: "One", page: 1, sentence: "The harbor."),
                                               WordAppearance(series: keyed, chapterID: "c2", chapterTitle: "Two", page: 1, sentence: "A harbor.")])
        for data in cloud.all.compactMap(\.payload) + [MangaBackup.export(state: a.state, wordLists: [p: WordList(entries: [word])])] {
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("some-pass"))
        }
        XCTAssertEqual(a.state.favorites(profile: p).first { $0.series.ref == series.ref }?.series.coverURL, series.coverURL, "it still loads here")
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        XCTAssertEqual(b.state.favorites(profile: p).first { $0.series.ref == series.ref }?.series.coverURL?.absoluteString, "http://kavita.example:5000/cover?seriesId=1")
        for device in [a, b] {
            let again = try await device.sync()
            XCTAssertEqual(again.uploaded + again.downloaded, 0)
        }
    }

    /// Another device puts its Home and book settings back to default.
    func testAResetElsewhereLeavesTheLayoutOfAServerKeptHere() async throws {
        let a = try await device(favorites: 0)
        let p = a.profile, shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/opds?apiKey=some-key")!)
        let ref = SeriesRef(serverID: shelf.id, seriesID: "f:http://shelf.example/series/1")
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await b.sync()
        a.change { state in
            state.addServer(shelf)
            state.updateBrowse(profile: p) { $0.seriesGroupsByVolume[ref.storageKey] = false }
            state.profileData[p.uuidString]?.bookSettings = BookSettings().withDirection(.rightToLeft, for: ref)
        }
        let before = cloud.all
        try await a.sync()
        XCTAssertEqual(cloud.all, before, "nothing but what stays here: no change for the others")
        for large in [true, false] {
            b.advance(600)
            b.change { state in
                state.updateBrowse(profile: p) { $0.seriesGroupsByVolume = large ? ["other": false] : [:] }
                state.profileData[p.uuidString]?.bookSettings = large ? BookSettings().withWordsPerMinute(300, for: SeriesRef(serverID: UUID(), seriesID: "x")) : nil
            }
            try await b.sync()
            try await a.sync()
            XCTAssertEqual(a.state.browse(profile: p).seriesGroupsByVolume[ref.storageKey], false)
            XCTAssertEqual(a.state.profileData[p.uuidString]?.bookSettings?.seriesDirection(for: ref), .rightToLeft)
            let again = try await a.sync()
            XCTAssertEqual(again.uploaded + again.downloaded, 0)
        }
    }

    /// Two people whose names differ only in case.
    func testPutBackNeverMergesTwoPeople() async throws {
        let a = try await device(favorites: 0)
        a.change { state in
            for name in ["Sam", "sam"] { state.addProfile(name: name, symbol: "star.fill", colorIndex: 1) }
            let sam = state.profiles[1].id
            for i in 0..<60 { state.setFavorite(SyncFixtures.series(state.servers[0].id, "s\(i)"), true, profile: sam) }
        }
        try await a.sync()
        let ids = a.state.profiles.map(\.id)
        a.advance()
        a.change { $0.removeProfile(ids[1]) }
        do {
            try await a.sync()
            XCTFail("should ask")
        } catch { XCTAssertTrue(error is SyncStopped) }
        try await a.sync(missing: .putBack)
        XCTAssertEqual(Set(a.state.profiles.map(\.id)), Set(ids))
        XCTAssertEqual(a.state.favorites(profile: ids[1]).count, 60)
        XCTAssertEqual(a.state.favorites(profile: ids[2]).count, 0)
    }

    /// Builds from before put entries that name a key in the cloud.
    func testAnEntryThatNamesAKeyIsNotSentAgain() throws {
        var state = SyncFixtures.populated()
        let p = state.activeProfile!.id
        let address = URL(string: "http://shelf.example/f/a1b2c3d4e5f6a7b8/feed")!
        let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: address)
        let fine = ["f:http://shelf.example/series/1", "f:http://shelf.example/opds/Star%20Harbor%20v01%20c002",
                    "f:http://shelf.example/28697b96f0ac5858be2614ed10ca47742c9522fd", "f:http://shelf.example/series/3f2b9c1e-7a4d-4e6b-9c0d-1a2b3c4d5e6f"]
        let json = #"{"title":"One","file":"http://shelf.example/api/opds/some-key/file/1.cbz","authors":[]}"#
        let named = ["f:\(address.absoluteString)/1", "f:http://shelf.example/api/opds/some-key/1", "f:http://shelf.example/opds?apiKey=some-key",
                     OPDSSeriesID.book(try JSONDecoder().decode(OPDSBook.self, from: Data(json.utf8))).rawValue]
        var covered = SyncFixtures.series(shelf.id, "f:http://shelf.example/series/2")
        covered.coverURL = URL(string: "http://shelf.example/cover?token=some-key")
        state.addServer(shelf)
        let list = state.createReadingList(named: "Weekend", profile: p, now: .now)!.id
        for id in fine + named { state.setSeries(SyncFixtures.series(shelf.id, id), inReadingList: list, true, profile: p, now: .now) }
        state.setSeries(covered, inReadingList: list, true, profile: p, now: .now)
        state.updateBrowse(profile: p) { for id in fine + named { $0.seriesGroupsByVolume["\(shelf.id.uuidString)|\(id)"] = false } }
        let synced = SyncMapper.payloads(from: state, keptHere: true).reduce(into: [:]) {
            $0[$1.key] = SyncRecord(key: $1.key, kind: $1.value.kind, payload: $1.value.payload, modifiedAt: .distantPast, deviceID: "old")
        }
        let sent = SyncMerge.localRecords(state: state, reference: synced, deviceID: "A", now: .now, joining: false)
        let listed = try XCTUnwrap(sent["readingList/\(p.uuidString)/\(list.uuidString)"]?.payload.flatMap { SyncMapper.decode(SyncedReadingList.self, $0) })
        XCTAssertEqual(Set(listed.items.map(\.series.ref.seriesID)), Set(fine))
        let browse = try XCTUnwrap(sent["browse/\(p.uuidString)"]?.payload.flatMap { SyncMapper.decode(BrowsePreferences.self, $0) })
        XCTAssertEqual(Set(browse.seriesGroupsByVolume.keys), Set(fine.map { "\(shelf.id.uuidString)|\($0)" }))
    }

    /// A login goes into the address of a feed right at /api/opds.
    func testAFeedsOwnIDsStayInSyncedLists() throws {
        var state = SyncFixtures.populated()
        let p = state.activeProfile!.id
        var archive = ServerConfig(kind: .opds, name: "Archive", baseURL: URL(string: "http://archive.example/api/opds")!)
        state.addServer(archive)
        let list = state.createReadingList(named: "Weekend", profile: p, now: .now)!.id
        let id = "f:http://archive.example/api/opds/28697b96f0ac5858be2614ed10ca47742c9522fd"
        state.setSeries(SyncFixtures.series(archive.id, id), inReadingList: list, true, profile: p, now: .now)
        let synced = SyncMerge.localRecords(state: state, reference: [:], deviceID: "A", now: .now, joining: false)
        archive.baseURL = URL(string: "http://reader:pass@archive.example/api/opds")!
        state.updateServer(archive)
        XCTAssertEqual(state.serversKeptOnThisDevice, [archive.id])
        let key = "readingList/\(p.uuidString)/\(list.uuidString)"
        XCTAssertNotNil(synced[key])
        XCTAssertEqual(SyncMerge.localRecords(state: state, reference: synced, deviceID: "A", now: .now + 9, joining: false)[key], synced[key])
    }

    /// Series saved under the old address still hold what was in it.
    func testAServerStaysHereWhileItsSeriesNameTheOldAddress() throws {
        var state = SyncFixtures.populated()
        let p = state.activeProfile!.id
        let json = #"{"title":"One","file":"http://shelf.example/api/opds/some-key/file/1.cbz","authors":[]}"#
        let book = try JSONDecoder().decode(OPDSBook.self, from: Data(json.utf8))
        for (id, stays) in [("f:http://shelf.example/opds/series/1?apiKey=some-key", true), ("f:http://shelf.example/api/opds/some-key/x", true),
                            (OPDSSeriesID.book(book).rawValue, true), ("f:http://shelf.example/opds/series/1", false),
                            ("f:http://shelf.example/opds/series/3f2b9c1e-7a4d-4e6b-9c0d-1a2b3c4d5e6f", false)] {
            let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/opds")!)
            state.addServer(shelf)
            state.recordProgress(SeriesRef(serverID: shelf.id, seriesID: id), chapterID: "k1", page: 1, completed: false, profile: p, now: .now)
            XCTAssertEqual(state.serversKeptOnThisDevice.contains(shelf.id), stays, id)
        }
    }

    func testEveryAddressInABookIsLookedAt() throws {
        let fields = ["title", "stream", "divina", "file", "fileType", "cover", "summary"].map { "\"\($0)\":\"http://shelf.example/\($0)\"" }
        let book = try JSONDecoder().decode(OPDSBook.self, from: Data("{\(fields.joined(separator: ",")),\"authors\":[]}".utf8))
        let texts = Mirror(reflecting: book).children.filter { "\(type(of: $0.value))".contains("String") && $0.label != "authors" }
        XCTAssertEqual(texts.count, fields.count, "A new text field: add it to OPDSSeriesID.texts and here")
        XCTAssertEqual(OPDSSeriesID.texts(OPDSSeriesID.book(book).rawValue).count, fields.count)
    }

    /// Builds before servers were kept here put them in backups.
    func testAnOldBackupOfAKeptServerDoesNotUndoReading() {
        var state = SyncFixtures.populated()
        let p = state.activeProfile!.id
        let shelf = ServerConfig(kind: .opds, name: "Shelf", baseURL: URL(string: "http://shelf.example/api/opds/some-key")!)
        let ref = SeriesRef(serverID: shelf.id, seriesID: "1"), now = Date(timeIntervalSince1970: 1_800_000_000)
        state.addServer(shelf)
        state.recordProgress(ref, chapterID: "k9", page: 2, completed: true, profile: p, now: now)
        let old = SyncedProgress(chapterID: "k1", page: 5, positionAt: now - 500, marks: ["k1": ReadMark(read: true, at: now - 500)])
        let record = SyncRecord(key: "progress/\(p.uuidString)/\(ref.storageKey)", kind: .progress,
                                payload: SyncMapper.encode(old), modifiedAt: now - 500, deviceID: "backup")
        SyncMapper.apply(MangaBackup.restorePatch(state: state, backup: [record]), to: &state)
        XCTAssertEqual(state.progress(ref, profile: p)?.chapterID, "k9")
        XCTAssertEqual(state.progress(ref, profile: p)?.readChapterIDs, ["k1", "k9"])
    }

    // MARK: Lists without an order

    func testAListWithoutAnOrderCanBeDuplicated() throws {
        var state = AppState.initial()
        let p = state.activeProfile!.id, id = UUID()
        let json = #"{"name":"Weekend","items":[],"createdAt":0}"#
        SyncMapper.apply(SyncPatch(records: [SyncRecord(key: "readingList/\(p.uuidString)/\(id.uuidString)", kind: .readingList,
                                                        payload: Data(json.utf8), modifiedAt: .now, deviceID: "B")]), to: &state)
        XCTAssertNotNil(state.duplicateReadingList(id, profile: p))
        XCTAssertEqual(state.readingLists(profile: p).count, 2)
    }

    // MARK: Library choice

    func testSettingsWithoutALibraryChoiceKeepTheDevicesOwn() throws {
        var state = SyncFixtures.populated()
        let p = state.activeProfile!.id, server = state.servers[0].id
        var settings = ProfileServerSettings()
        settings.selectedCategoryIDs = ["1", "4"]
        state.setServerSettings(settings, profile: p, server: server)
        func restore(_ json: String) -> ProfileServerSettings? {
            let record = SyncRecord(key: "serverSettings/\(p.uuidString)/\(server.uuidString)", kind: .serverSettings,
                                    payload: Data(json.utf8), modifiedAt: .now, deviceID: "phone")
            var restored = state
            SyncMapper.apply(MangaBackup.restorePatch(state: restored, backup: [record]), to: &restored)
            XCTAssertEqual(MangaBackup.restorePatch(state: restored, backup: [record]).records, [], "restoring again changes nothing")
            return restored.profileData[p.uuidString]?.serverSettings[server.uuidString]
        }
        let stranger = SyncRecord(key: "serverSettings/\(UUID().uuidString)/\(server.uuidString)", kind: .serverSettings,
                                  payload: Data(#"{"syncProgressToServer":true}"#.utf8), modifiedAt: .now, deviceID: "phone")
        XCTAssertEqual(MangaBackup.restorePatch(state: state, backup: [stranger]).records, [], "no such profile here")
        let silent = restore(#"{"syncProgressToServer":true,"turnedOff":true}"#)
        XCTAssertEqual(silent?.selectedCategoryIDs, ["1", "4"])
        XCTAssertEqual(silent?.turnedOff, true)
        let all = restore(#"{"syncProgressToServer":true,"selectedCategoryIDs":null}"#)
        XCTAssertNotNil(all)
        XCTAssertNil(all?.selectedCategoryIDs, "null: every library")
        XCTAssertTrue(String(decoding: SyncMapper.encode(SyncMapper.SyncedServerSettings(ProfileServerSettings())), as: UTF8.self)
            .contains(#""selectedCategoryIDs":null"#), "all libraries is written out")
    }
}
