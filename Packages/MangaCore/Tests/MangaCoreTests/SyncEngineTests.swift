import XCTest
@testable import MangaCore

/// On the fake iCloud here; `DriveSyncEngineTests` runs them on Google Drive.
class SyncEngineTests: XCTestCase {
    var cloud: (any TestCloud)!
    /// Drive has no conflicts: what another device saved arrives with the next sync.
    var reportsConflicts: Bool { true }

    func makeCloud() -> any TestCloud { InMemoryCloudStore() }

    override func setUp() {
        cloud = makeCloud()
    }

    /// A syncs a populated state, B joins from a fresh install.
    func pair() async throws -> (SyncTestDevice, SyncTestDevice) {
        let a = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A")
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await a.sync()
        b.advance(5)
        try await b.sync()
        return (a, b)
    }

    func testJoiningDeviceGetsEverythingAndAdoptsTheProfile() async throws {
        let (a, b) = try await pair()
        XCTAssertEqual(b.state.profiles.map(\.id), a.state.profiles.map(\.id), "B's fresh 'Me' becomes A's 'Me'")
        XCTAssertEqual(b.state.servers, a.state.servers)
        let p = b.profile
        XCTAssertEqual(b.state.favorites(profile: p).map(\.series.title), ["Star Harbor"])
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        let progress = try XCTUnwrap(b.state.progress(ref, profile: p))
        XCTAssertEqual(progress.chapterID, "c2")
        XCTAssertEqual(progress.page, 4)
        XCTAssertEqual(progress.readChapterIDs, ["c1"])
        // A second run on either device finds nothing to do.
        let again = try await b.sync()
        XCTAssertEqual(again.uploaded, 0)
        XCTAssertEqual(again.downloaded, 0)
        let againA = try await a.sync()
        XCTAssertEqual(againA.uploaded, 0)
        XCTAssertEqual(againA.downloaded, 0)
    }

    func testFirstDeviceCustomSettingsBeatAJoiningDevicesDefaults() async throws {
        var custom = SyncFixtures.populated()
        var settings = ReaderSettings.default
        settings.mode = .webtoon
        custom.setDefaultReaderSettings(settings, profile: custom.activeProfile!.id)
        let a = SyncTestDevice(cloud: cloud, state: custom, deviceID: "A")
        let b = SyncTestDevice(cloud: cloud, deviceID: "Z") // larger id would win a tie
        try await a.sync()
        try await b.sync()
        XCTAssertEqual(b.state.profileData[b.profile.uuidString]?.defaultReaderSettings.mode, .webtoon)
    }

    func testDeletionPropagates() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        let series = a.state.favorites(profile: p)[0].series
        a.advance()
        a.change { $0.setFavorite(series, false, profile: p) }
        try await a.sync()
        try await b.sync()
        XCTAssertTrue(b.state.favorites(profile: p).isEmpty)
        XCTAssertTrue(cloud.record("favorite/\(p.uuidString)/\(series.ref.storageKey)")?.isDeleted ?? false)
    }

    func testNewestEditWins() async throws {
        let (a, b) = try await pair()
        var pa = a.state.profiles[0]; pa.name = "Alpha"
        var pb = b.state.profiles[0]; pb.name = "Beta"
        a.advance(60)
        a.change { $0.updateProfile(pa) }
        b.advance(120)
        b.change { $0.updateProfile(pb) }
        try await a.sync()
        try await b.sync() // newer edit, merged against A's
        try await a.sync()
        XCTAssertEqual(a.state.profiles[0].name, "Beta")
        XCTAssertEqual(b.state.profiles[0].name, "Beta")
    }

    func testProgressMergesChapterByChapter() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        a.advance(60)
        a.change { $0.recordProgress(ref, chapterID: "c3", page: 30, completed: true, profile: p, now: a.now) }
        b.advance(120)
        b.change { $0.recordProgress(ref, chapterID: "c5", page: 7, completed: false, profile: p, now: b.now) }
        b.change { $0.recordProgress(ref, chapterID: "c4", page: 25, completed: true, profile: p, now: b.now) }
        try await a.sync()
        try await b.sync()
        try await a.sync()
        for device in [a, b] {
            let progress = try XCTUnwrap(device.state.progress(ref, profile: p))
            XCTAssertEqual(progress.readChapterIDs, ["c1", "c3", "c4"])
            XCTAssertEqual(progress.chapterID, "c4", "B's position is newer")
            XCTAssertEqual(progress.page, 25)
        }
    }

    func testMarkingUnreadPropagates() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        let key = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1").storageKey
        a.advance()
        a.change { $0.profileData[p.uuidString]?.progress[key]?.readChapterIDs.remove("c1") }
        try await a.sync()
        try await b.sync()
        XCTAssertEqual(b.state.profileData[p.uuidString]?.progress[key]?.readChapterIDs, [])
        // B still had c1 read, but its mark is older than A's unread.
        try await a.sync()
        XCTAssertEqual(a.state.profileData[p.uuidString]?.progress[key]?.readChapterIDs, [])
    }

    /// A was offline from nine to eleven; B changed the same chapter at ten.
    private func offlineMark(read: Bool) async throws {
        let (a, b) = try await pair()
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        func mark(_ read: Bool, on device: SyncTestDevice) {
            device.change {
                if read { $0.markRead(ref, chapterIDs: ["c5"], profile: device.profile, now: device.now) }
                else { $0.markUnread(ref, chapterIDs: ["c5"], profile: device.profile, now: device.now) }
            }
        }
        a.advance(9 * 3600)
        mark(read, on: a)
        b.advance(10 * 3600)
        mark(!read, on: b)
        try await b.sync()
        a.advance(2 * 3600)
        try await syncAll(a, b)
        for device in [a, b] {
            let progress = try XCTUnwrap(device.state.progress(ref, profile: device.profile))
            XCTAssertEqual(progress.readChapterIDs.contains("c5"), !read)
            XCTAssertEqual(progress.unreadChapterIDs.contains("c5"), read)
        }
        try await assertSettled(a, b)
    }

    func testAReadMadeOfflineLosesToALaterUnread() async throws { try await offlineMark(read: true) }
    func testAnUnreadMadeOfflineLosesToALaterRead() async throws { try await offlineMark(read: false) }

    private func mark(_ chapter: String, read: Bool, on device: SyncTestDevice) {
        let ref = SeriesRef(serverID: device.state.servers[0].id, seriesID: "1")
        device.change {
            if read { $0.markRead(ref, chapterIDs: [chapter], profile: device.profile, now: device.now) }
            else { $0.markUnread(ref, chapterIDs: [chapter], profile: device.profile, now: device.now) }
        }
    }

    private func marks(_ device: SyncTestDevice) throws -> [String: ReadMark] {
        let key = "progress/\(device.profile.uuidString)/\(SeriesRef(serverID: device.state.servers[0].id, seriesID: "1").storageKey)"
        return try XCTUnwrap(cloud.record(key)?.payload.flatMap { SyncMapper.decode(SyncedProgress.self, $0) }).marks
    }

    /// Chapter 5 read at nine and another one at half past ten, both offline.
    /// B marked chapter 5 unread at ten. The first sync at eleven fails.
    private func retry(after fail: (Bool) -> Void) async throws {
        let (a, b) = try await pair()
        a.advance(9 * 3600)
        let nine = a.now
        mark("c5", read: true, on: a)
        b.advance(10 * 3600)
        let ten = b.now
        mark("c5", read: false, on: b)
        try await b.sync()
        a.advance(5400)
        read("c6", on: a)
        let halfPastTen = a.now
        a.advance(1800)
        fail(true)
        do { try await a.sync(); XCTFail("expected a network error") } catch { XCTAssertEqual(error as? SyncStoreError, .network) }
        let kept = try XCTUnwrap(a.state.markTimes.values.first)
        XCTAssertEqual(kept["c6"], halfPastTen, "not sent yet")
        XCTAssertTrue(kept["c5"] == nil || kept["c5"] == nine)
        fail(false)
        a.advance(3600)
        a.relaunch()
        try await a.sync()
        XCTAssertEqual(try marks(a)["c5"], ReadMark(read: false, at: ten), "B's later mark")
        XCTAssertEqual(try marks(a)["c6"], ReadMark(read: true, at: halfPastTen), "not the retry's time")
        XCTAssertTrue(a.state.markTimes.isEmpty, "sent, so not kept")
        try await syncAll(a, b)
        for device in [a, b] { XCTAssertEqual(readChapters(device), ["c1", "c6"]) }
        try await assertSettled(a, b)
    }

    func testMarksKeepTheirTimeWhenTheUploadFails() async throws { try await retry { self.cloud.saveFailure = $0 ? .network : nil } }
    func testMarksKeepTheirTimeWhenTheDownloadFails() async throws { try await retry { self.cloud.failure = $0 ? .network : nil } }

    func testAMarkChangedAndChangedBackCountsFromTheLastTime() async throws {
        let (a, b) = try await pair()
        a.advance(3600)
        mark("c1", read: false, on: a)
        b.advance(2 * 3600)
        mark("c1", read: false, on: b)
        try await b.sync()
        a.advance(2 * 3600)
        mark("c1", read: true, on: a)
        try await syncAll(a, b)
        for device in [a, b] { XCTAssertEqual(readChapters(device), ["c1"]) }
        XCTAssertEqual(try marks(a)["c1"], ReadMark(read: true, at: a.now))
        try await assertSettled(a, b)
    }

    func testUndoCountsFromTheUndo() async throws {
        let (a, _) = try await pair()
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1"), before = a.state.progress(ref, profile: a.profile)
        a.advance(3600)
        mark("c5", read: true, on: a)
        try await a.sync()
        a.advance(60)
        a.change { $0.restoreProgress(ref, before, profile: a.profile, now: a.now) }
        let undone = a.now
        a.advance(600)
        try await a.sync()
        XCTAssertEqual(try marks(a)["c5"], ReadMark(read: false, at: undone))
    }

    /// Series 3 was never opened; its first chapter was marked read by hand.
    func testUndoOfASeriesMarkedUnreadWithoutAPlace() async throws {
        let (a, b) = try await pair()
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "3")
        a.change { $0.markRead(ref, chapterIDs: ["c1"], profile: a.profile, now: a.now) }
        try await syncAll(a, b)
        let before = a.state.progress(ref, profile: a.profile)
        a.advance(60)
        a.change { $0.markSeriesUnread(ref, profile: a.profile, now: a.now) }
        try await syncAll(a, b)
        XCTAssertEqual(b.state.progress(ref, profile: b.profile)?.ignoresServerProgress, true)
        a.advance(6)
        a.change { $0.restoreProgress(ref, before, profile: a.profile, now: a.now) }
        try await syncAll(a, b)
        for device in [a, b] {
            XCTAssertEqual(device.state.progress(ref, profile: device.profile)?.ignoresServerProgress, false)
            XCTAssertEqual(device.state.progress(ref, profile: device.profile)?.readChapterIDs, ["c1"])
        }
        try await assertSettled(a, b)
    }

    func testAMarkMadeDuringTheUploadKeepsItsTime() async throws {
        let (a, _) = try await pair()
        a.advance(3600)
        mark("c5", read: true, on: a)
        cloud.beforeSave = { [unowned self] in
            cloud.beforeSave = nil
            a.advance(30)
            mark("c6", read: true, on: a)
            mark("c5", read: false, on: a)
        }
        try await a.sync()
        let made = a.now
        XCTAssertEqual(a.state.markTimes.values.first, ["c5": made, "c6": made])
        a.advance(600)
        try await a.sync()
        XCTAssertEqual(try marks(a)["c5"], ReadMark(read: false, at: made))
        XCTAssertEqual(try marks(a)["c6"], ReadMark(read: true, at: made))
        XCTAssertTrue(a.state.markTimes.isEmpty)
    }

    /// A's clock is an hour behind the server's.
    func testAMarkMadeWithAWrongClockMovesByTheDifference() async throws {
        let (a, _) = try await pair()
        a.advance(3600)
        let made = a.now
        mark("c5", read: true, on: a)
        a.advance(1800)
        read("c6", on: a)
        a.advance(1800)
        cloud.serverTime = a.now + 3600
        try await a.sync()
        XCTAssertEqual(try marks(a)["c5"], ReadMark(read: true, at: made + 3600))
        XCTAssertEqual(try marks(a)["c6"], ReadMark(read: true, at: made + 5400))

        // Only a mark: the place, dated later by the last sync, stays.
        a.advance(60)
        let later = a.now
        mark("c7", read: true, on: a)
        a.advance(60)
        cloud.serverTime = a.now + 3600
        try await a.sync()
        XCTAssertEqual(try marks(a)["c7"], ReadMark(read: true, at: later + 3600))
    }

    // MARK: The place and marks made by hand

    private func place(_ device: SyncTestDevice) throws -> SyncedProgress {
        let key = "progress/\(device.profile.uuidString)/\(SeriesRef(serverID: device.state.servers[0].id, seriesID: "1").storageKey)"
        return try XCTUnwrap(cloud.record(key)?.payload.flatMap { SyncMapper.decode(SyncedProgress.self, $0) })
    }

    private func open(_ chapter: String, page: Int, on device: SyncTestDevice) {
        let ref = SeriesRef(serverID: device.state.servers[0].id, seriesID: "1")
        device.change { $0.recordProgress(ref, chapterID: chapter, page: page, completed: false, profile: device.profile, now: device.now) }
    }

    /// A read in chapter 4, B later in chapter 6; then A marks `chapter`.
    private func markAfterNewerPlace(_ chapter: String, read: Bool, syncedBefore: Bool) async throws {
        let (a, b) = try await pair()
        a.advance(3600)
        open("c4", page: 3, on: a)
        if syncedBefore { try await a.sync() }
        b.advance(5400)
        open("c6", page: 2, on: b)
        try await b.sync()
        a.advance(3600)
        mark(chapter, read: read, on: a)
        a.advance(600)
        try await syncAll(a, b)
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        for device in [a, b] {
            let progress = try XCTUnwrap(device.state.progress(ref, profile: device.profile))
            XCTAssertEqual(progress.chapterID, "c6")
            XCTAssertEqual(progress.page, 2)
            XCTAssertEqual(progress.readChapterIDs.contains(chapter), read)
            XCTAssertEqual(progress.unreadChapterIDs.contains(chapter), !read)
        }
        try await assertSettled(a, b)
    }

    func testAMarkMadeByHandDoesNotMoveThePlace() async throws { try await markAfterNewerPlace("c2", read: true, syncedBefore: true) }
    func testNorBeforeThePlaceWasSynced() async throws { try await markAfterNewerPlace("c2", read: true, syncedBefore: false) }
    func testMarkingTheOpenChapterUnreadDoesNotMoveThePlace() async throws { try await markAfterNewerPlace("c4", read: false, syncedBefore: true) }

    func testTheOpenChapterMarkedUnreadStartsOver() async throws {
        let (a, b) = try await pair()
        a.advance(3600)
        open("c4", page: 12, on: a)
        let opened = a.now
        try await syncAll(a, b)
        a.advance(3600)
        mark("c4", read: false, on: a)
        try await syncAll(a, b)
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        for device in [a, b] {
            XCTAssertEqual(device.state.progress(ref, profile: device.profile)?.chapterID, "c4")
            XCTAssertEqual(device.state.progress(ref, profile: device.profile)?.page, 0)
        }
        XCTAssertEqual(try place(a).positionAt, opened, "the place keeps its time")
        try await assertSettled(a, b)
    }

    /// Chapter 4 was marked unread, then read again to page 8. B only marks
    /// another chapter, which has a later time.
    private func readAgainAfterUnread() async throws -> (SyncTestDevice, SyncTestDevice) {
        let (a, b) = try await pair()
        a.advance(3600)
        mark("c4", read: false, on: a)
        try await a.sync()
        a.advance(3600)
        open("c4", page: 8, on: a)
        try await syncAll(a, b)
        XCTAssertEqual(try marks(a)["c4"]?.read, false, "the unread mark is still in the file")
        b.advance(3 * 3600)
        mark("c2", read: true, on: b)
        return (a, b)
    }

    private func assertPage(_ page: Int, of chapter: String, on devices: SyncTestDevice..., line: UInt = #line) {
        for device in devices {
            let progress = device.state.progress(SeriesRef(serverID: device.state.servers[0].id, seriesID: "1"), profile: device.profile)
            XCTAssertEqual(progress?.chapterID, chapter, line: line)
            XCTAssertEqual(progress?.page, page, line: line)
        }
    }

    func testALostLedgerKeepsThePageReadAfterAnUnread() async throws {
        let (a, b) = try await readAgainAfterUnread()
        await b.engine.resetLedger()
        b.change { $0.keepMarkTimes(false) } // as a build from before it kept them
        try await syncAll(b, a)
        assertPage(8, of: "c4", on: a, b)
        try await assertSettled(a, b)
    }

    func testABackupKeepsThePageReadAfterAnUnread() async throws {
        let (_, b) = try await readAgainAfterUnread()
        let backup = try MangaBackup.parse(MangaBackup.export(state: b.state, now: b.now))
        b.change { SyncMapper.apply(MangaBackup.restorePatch(state: $0, backup: backup), to: &$0) }
        assertPage(8, of: "c4", on: b)
    }

    /// B's clock is a minute and a half ahead.
    func testReadingRightAfterAnUnreadFromAFastClockKeepsThePage() async throws {
        let (a, b) = try await pair()
        a.advance(3600)
        open("c4", page: 3, on: a)
        try await syncAll(a, b)
        a.advance(3600)
        b.clock = a.now + 90
        mark("c4", read: false, on: b)
        try await b.sync()
        try await a.sync()
        assertPage(0, of: "c4", on: a, b)
        a.advance(60)
        open("c4", page: 8, on: a)
        try await syncAll(a, b, a)
        assertPage(8, of: "c4", on: a, b)
        try await assertSettled(a, b)
    }

    /// The fixture's series 2: B is reading it, A never opened it.
    func testAMarkInASeriesNeverOpenedHasNoPlace() async throws {
        let (a, b) = try await pair()
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "2")
        b.advance(3600)
        b.change { $0.recordProgress(ref, chapterID: "c6", page: 2, completed: false, profile: b.profile, now: b.now) }
        try await b.sync()
        a.advance(7200)
        a.change { $0.markRead(ref, chapterIDs: ["c1"], profile: a.profile, now: a.now) }
        let marked = a.now
        try await syncAll(a, b)
        for device in [a, b] {
            let progress = try XCTUnwrap(device.state.progress(ref, profile: device.profile))
            XCTAssertEqual(progress.chapterID, "c6")
            XCTAssertEqual(progress.readChapterIDs, ["c1"])
            XCTAssertEqual(progress.updatedAt.milliseconds, marked.milliseconds, "the last change, for Last Read")
        }
        // Alone, it says it has none.
        let other = SeriesRef(serverID: ref.serverID, seriesID: "3")
        a.change { $0.markRead(other, chapterIDs: ["c1"], profile: a.profile, now: a.now) }
        try await syncAll(a, b)
        let value = try XCTUnwrap(cloud.record("progress/\(a.profile.uuidString)/\(other.storageKey)")?.payload
            .flatMap { SyncMapper.decode(SyncedProgress.self, $0) })
        XCTAssertEqual(value.positionAt.timeIntervalSinceReferenceDate, -63_114_076_800)
        try await assertSettled(a, b)
    }

    func testMarkTimesAreKeptOnlyWhileSyncing() async throws {
        let alone = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "C")
        mark("c5", read: true, on: alone)
        XCTAssertTrue(alone.state.markTimes.isEmpty)
        XCTAssertNil(alone.state.keepsMarkTimes)
        let (a, _) = try await pair()
        mark("c5", read: true, on: a)
        XCTAssertFalse(a.state.markTimes.isEmpty)
        cloud.status = .noAccount
        try await a.sync()
        XCTAssertTrue(a.state.markTimes.isEmpty, "signed out")
        mark("c6", read: true, on: a)
        XCTAssertTrue(a.state.markTimes.isEmpty)
    }

    func testMarkUnreadAndSeriesUnreadSync() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        a.advance()
        a.change { $0.markUnread(ref, chapterIDs: ["c1"], profile: p, now: a.now) }
        try await a.sync()
        try await b.sync()
        XCTAssertEqual(b.state.progress(ref, profile: p)?.readChapterIDs, [])
        XCTAssertEqual(b.state.progress(ref, profile: p)?.unreadChapterIDs, ["c1"])

        b.advance(120)
        b.change { $0.markSeriesUnread(ref, profile: p, now: b.now) }
        try await b.sync()
        try await a.sync()
        XCTAssertEqual(a.state.progress(ref, profile: p)?.ignoresServerProgress, true)
        XCTAssertEqual(a.state.progress(ref, profile: p)?.readChapterIDs, [])
    }

    func testOfflineChangesWaitWithTheirTime() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        a.advance(60)
        let changedAt = a.now
        let extra = SyncFixtures.series(a.state.servers[0].id, "2", "Paper Moon Express")
        a.change { $0.setFavorite(extra, true, profile: p, now: changedAt) }
        cloud.saveFailure = .network
        do {
            try await a.sync()
            XCTFail("expected a network error")
        } catch {
            XCTAssertEqual(error as? SyncStoreError, .network)
        }
        let pending = await a.engine.pendingCount
        XCTAssertEqual(pending, 1)

        // Relaunch later, back online: the queued change goes up with its
        // original time.
        cloud.saveFailure = nil
        a.advance(3600)
        a.relaunch()
        let report = try await a.sync()
        XCTAssertEqual(report.uploaded, 1)
        XCTAssertEqual(report.pending, 0)
        let key = "favorite/\(p.uuidString)/\(extra.ref.storageKey)"
        XCTAssertEqual(cloud.record(key)?.modifiedAt, changedAt)
        try await b.sync()
        XCTAssertEqual(b.state.favorites(profile: p).count, 2)
    }

    /// A device whose favorite was synced with `apiKey` in its cover address,
    /// then relaunched. Returns the record as it went up. `fetchedBack`: a
    /// later sync already saw it in the cloud's changes; otherwise the first
    /// sync after the relaunch does. `more`: other such favorites.
    private func deviceSyncedWithACoverKey(fetchedBack: Bool = false, more: Int = 0) async throws -> (SyncTestDevice, SyncRecord) {
        let a = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A")
        let server = a.state.servers[0].id
        let series = KeyedCovers.series("7", server: server)
        a.change { state in
            for one in [series] + (0..<more).map({ KeyedCovers.series("more-\($0)", server: server) }) {
                state.setFavorite(one, true, profile: a.profile, now: a.now)
            }
        }
        try await a.sync()
        if fetchedBack { try await a.sync() }
        let record = try XCTUnwrap(cloud.record("favorite/\(a.profile.uuidString)/\(series.ref.storageKey)"))
        XCTAssertTrue(KeyedCovers.holdsKey(try XCTUnwrap(record.payload)))
        let reread = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(a.state))
        a.change { $0 = reread }
        a.advance()
        a.relaunch()
        return (a, record)
    }

    func testCoversSyncedWithTheKeyGoUpAgainWithoutIt() async throws {
        for fetchedBack in [false, true] {
            cloud = makeCloud()
            let (a, before) = try await deviceSyncedWithACoverKey(fetchedBack: fetchedBack)
            let queued = await a.engine.pendingCount
            XCTAssertEqual(queued, 1, "only the records that held a key")
            let report = try await a.sync()
            XCTAssertEqual(report.uploaded, 1)
            XCTAssertEqual(report.pending, 0)
            let after = try XCTUnwrap(cloud.record(before.key))
            XCTAssertFalse(after.isDeleted)
            XCTAssertEqual(after.modifiedAt, before.modifiedAt, "its own date, so it beats nothing newer")
            XCTAssertFalse(cloud.all.compactMap(\.payload).contains(where: KeyedCovers.holdsKey))
            XCTAssertFalse(a.persistence.ledger.synced.values.compactMap(\.payload).contains(where: KeyedCovers.holdsKey))
            XCTAssertEqual(a.persistence.journal?.pending, [:])

            // Done once: neither the next sync nor the next launch sends it again.
            for _ in 0..<2 {
                let again = try await a.sync()
                XCTAssertEqual(again.uploaded, 0)
                a.advance()
                a.relaunch()
            }
        }
    }

    func testANewerChangeElsewhereStillWinsOverTheCleanedCopy() async throws {
        let (a, before) = try await deviceSyncedWithACoverKey()
        cloud.put(SyncRecord(key: before.key, kind: .favorite, payload: nil,
                             modifiedAt: before.modifiedAt + 10, deviceID: "B"))
        try await a.sync()
        XCTAssertEqual(a.state.favorites(profile: a.profile).map(\.series.title), ["Star Harbor"])
        XCTAssertEqual(cloud.record(before.key)?.isDeleted, true)
    }

    /// The cloud's copy differs only by the key, and the device no longer
    /// knows which version it last saw (Caches were emptied).
    func testACleanedCopyThatConflictsReplacesTheCloudsCopy() async throws {
        let (a, before) = try await deviceSyncedWithACoverKey(fetchedBack: true)
        await a.client.reset()
        let report = try await a.sync()
        XCTAssertEqual(report.conflicts, reportsConflicts ? 1 : 0)
        XCTAssertEqual(report.uploaded, 1)
        XCTAssertEqual(report.pending, 0)
        XCTAssertEqual(cloud.record(before.key)?.modifiedAt, before.modifiedAt)
        XCTAssertFalse(cloud.all.compactMap(\.payload).contains(where: KeyedCovers.holdsKey))
        XCTAssertFalse(a.persistence.ledger.synced.values.compactMap(\.payload).contains(where: KeyedCovers.holdsKey))
    }

    /// The journal shares about 1 MB of UserDefaults with the app's state on
    /// Apple TV, so covers to send again wait in the ledger's file instead.
    func testCoversToSendAgainStayOutOfTheJournal() async throws {
        let (a, before) = try await deviceSyncedWithACoverKey(fetchedBack: true, more: 299)
        func assertWaiting(_ when: String, journal: [String] = []) async {
            let pending = await a.engine.pendingCount
            XCTAssertEqual(pending, 300, when)
            XCTAssertEqual(a.persistence.journal.map { $0.pending.keys.sorted() }, journal, when)
            XCTAssertEqual(a.persistence.ledger.synced[before.key]?.modifiedAt, before.modifiedAt, when)
            XCTAssertFalse(a.persistence.ledger.synced.values.compactMap(\.payload).contains(where: KeyedCovers.holdsKey), when)
        }
        await assertWaiting("launched, sync off")
        cloud.status = .noAccount
        try await a.sync()
        await assertWaiting("signed out")
        cloud.status = .available(userID: "user-1")
        cloud.saveFailure = .network
        _ = try? await a.sync()
        await assertWaiting("offline")
        a.relaunch()
        await assertWaiting("launched again")
        // The first batch comes back as conflicts, then the connection drops.
        await a.client.reset()
        cloud.saveFailure = nil
        cloud.beforeSave = { [cloud] in cloud!.saveFailure = .network }
        _ = try? await a.sync()
        await assertWaiting("conflicts, then offline")

        // A change made meanwhile exists nowhere else, so it is queued.
        a.change { $0.setFavorite(KeyedCovers.series("7", server: $0.servers[0].id), false, profile: a.profile) }
        _ = try? await a.sync()
        await assertWaiting("a favorite removed while offline", journal: [before.key])

        cloud.saveFailure = nil
        let report = try await a.sync()
        XCTAssertEqual(report.pending, 0)
        XCTAssertEqual(cloud.record(before.key)?.isDeleted, true)
        XCTAssertFalse(cloud.all.compactMap(\.payload).contains(where: KeyedCovers.holdsKey))
        a.relaunch()
        let again = try await a.sync()
        XCTAssertEqual(again.uploaded, 0)
    }

    /// A ledger that couldn't be read loads as empty: cleaning the queue
    /// must not save that over it.
    func testCleaningTheQueueLeavesALedgerItDidNotChange() async throws {
        let persistence = LedgerSaves()
        var journal = SyncJournal(deviceID: "A")
        journal.pending["favorite/x"] = SyncRecord(key: "favorite/x", kind: .favorite,
                                                   payload: SyncMapper.encode(KeyedCovers.series("7")),
                                                   modifiedAt: Date(timeIntervalSince1970: 5), deviceID: "A")
        persistence.saveJournal(journal)
        _ = SyncEngine(store: cloud.store(deviceID: "A"), persistence: persistence)
        let pending = try XCTUnwrap(persistence.loadJournal()?.pending["favorite/x"])
        XCTAssertFalse(KeyedCovers.holdsKey(try XCTUnwrap(pending.payload)))
        XCTAssertEqual(pending.modifiedAt, Date(timeIntervalSince1970: 5))
        XCTAssertEqual(persistence.ledgerSaves, 0)
    }

    func testSaveRaceIsMergedWithTheCloudVersion() async throws {
        let (a, _) = try await pair()
        let p = a.profile
        var mine = ReaderSettings.default
        mine.mode = .webtoon
        a.advance(60)
        a.change { $0.setDefaultReaderSettings(mine, profile: p) }

        // Another device saves a newer value between A's fetch and save.
        var theirs = ReaderSettings.default
        theirs.direction = .leftToRight
        let key = "readerDefaults/\(p.uuidString)"
        cloud.beforeSave = { [cloud] in
            cloud!.put(SyncRecord(key: key, kind: .readerDefaults, payload: SyncMapper.encode(theirs),
                                  modifiedAt: a.now.addingTimeInterval(30), deviceID: "C"))
        }
        let report = try await a.sync()
        XCTAssertEqual(report.conflicts, reportsConflicts ? 1 : 0)
        if !reportsConflicts { try await a.sync() }
        XCTAssertEqual(a.state.profileData[p.uuidString]?.defaultReaderSettings, theirs)
        XCTAssertEqual(report.pending, 0)
    }

    /// Reading goes on while an upload waits on the network. A conflict
    /// merged from the snapshot taken before the upload must not undo it.
    func testReadingDuringAConflictedUploadIsKept() async throws {
        let (a, _) = try await pair()
        let p = a.profile
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        let key = "progress/\(p.uuidString)/\(ref.storageKey)"
        a.advance(60)
        a.change { $0.recordProgress(ref, chapterID: "c3", page: 5, completed: false, profile: p, now: a.now) }
        let start = a.now
        cloud.beforeSave = { [cloud] in
            // Another device saved first: it finished chapter 5.
            var other = try! XCTUnwrap(cloud!.record(key))
            var value = try! XCTUnwrap(SyncMapper.decode(SyncedProgress.self, other.payload!))
            value.marks["c5"] = ReadMark(read: true, at: start.addingTimeInterval(10))
            other.payload = SyncMapper.encode(value)
            other.modifiedAt = start.addingTimeInterval(10)
            other.deviceID = "C"
            cloud!.put(other)
            // ...and meanwhile this device finished chapter 3.
            a.advance(20)
            a.change { $0.recordProgress(ref, chapterID: "c3", page: 30, completed: true, profile: p, now: a.now) }
            cloud!.beforeSave = nil
        }
        try await a.sync()
        if !reportsConflicts { try await a.sync() }
        let progress = try XCTUnwrap(a.state.progress(ref, profile: p))
        XCTAssertTrue(progress.readChapterIDs.contains("c3"), "finishing chapter 3 during the upload is kept")
        XCTAssertEqual(progress.page, 30)
        XCTAssertTrue(progress.readChapterIDs.contains("c5"), "and the other device's chapter 5 arrives")
    }

    /// Uploads go in batches. A change merged in one must be on this device
    /// before the next one can fail.
    func testAFailedBatchDoesNotUndoAnotherDevicesReading() async throws {
        let cloud = InMemoryCloudStore()
        cloud.batchSize = 1
        self.cloud = cloud
        let (a, b) = try await pair()
        let p = a.profile
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        let key = "progress/\(p.uuidString)/\(ref.storageKey)"
        a.advance(60)
        a.change {
            $0.recordProgress(ref, chapterID: "c3", page: 5, completed: false, profile: p, now: a.now)
            // Goes up after the progress: a later key.
            $0.setReaderSettings(ReaderSettings(halfPageZoom: true), for: ref, profile: p)
        }
        let start = a.now
        cloud.beforeSave = {
            var other = try! XCTUnwrap(cloud.record(key))
            var value = try! XCTUnwrap(SyncMapper.decode(SyncedProgress.self, other.payload!))
            value.marks["c5"] = ReadMark(read: true, at: start.addingTimeInterval(10))
            other.payload = SyncMapper.encode(value)
            other.modifiedAt = start.addingTimeInterval(10)
            other.deviceID = "C"
            cloud.put(other)
            cloud.saveFailure = .network // from the next batch on
        }
        do { try await a.sync(); XCTFail("the second batch fails") } catch {}
        cloud.saveFailure = nil
        a.advance()
        try await a.sync()
        try await b.sync()
        for device in [a, b] {
            XCTAssertEqual(device.state.progress(ref, profile: p)?.readChapterIDs.contains("c5"), true)
        }
    }

    /// A guest session that starts during a sync: what couldn't be changed
    /// here arrives with the next one, and nothing here goes up as older.
    func testWhatAGuestSessionHeldBackArrivesAfterIt() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        let new = SyncFixtures.series(ref.serverID, "8")
        b.advance(60)
        b.change {
            $0.recordProgress(ref, chapterID: "c7", page: 3, completed: true, profile: p, now: b.now)
            $0.setFavorite(new, true, profile: p, now: b.now)
        }
        try await b.sync()
        let before = a.state
        a.advance(120)
        a.isGuest = true
        do { try await a.sync(); XCTFail("a guest is reading") } catch { XCTAssertTrue(error is GuestIsReading) }
        XCTAssertEqual(a.state, before)
        a.isGuest = false
        a.relaunch()
        a.advance()
        try await a.sync()
        try await b.sync()
        for device in [a, b] {
            XCTAssertEqual(device.state.progress(ref, profile: p)?.chapterID, "c7")
            XCTAssertTrue(device.state.isFavorite(new.ref, profile: p))
        }
    }

    /// The same in the middle of an upload.
    func testAGuestSessionDuringAnUploadLosesNothing() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        a.advance(120)
        a.change { $0.recordProgress(ref, chapterID: "c3", page: 5, completed: true, profile: p, now: a.now) }
        let key = "progress/\(p.uuidString)/\(ref.storageKey)"
        cloud.beforeSave = { [cloud] in
            cloud!.beforeSave = nil
            var other = try! XCTUnwrap(cloud!.record(key))
            var value = try! XCTUnwrap(SyncMapper.decode(SyncedProgress.self, other.payload!))
            value.marks["c5"] = ReadMark(read: true, at: b.now)
            other.payload = SyncMapper.encode(value)
            other.modifiedAt = b.now
            other.deviceID = "C"
            cloud!.put(other)
            a.isGuest = true
        }
        do { try await a.sync() } catch { XCTAssertTrue(error is GuestIsReading) }
        a.isGuest = false
        a.advance()
        try await a.sync()
        try await b.sync()
        try await a.sync()
        for device in [a, b] {
            XCTAssertEqual(device.state.progress(ref, profile: p)?.readChapterIDs.isSuperset(of: ["c3", "c5"]), true)
        }
    }

    func testUnknownKindsAreKeptNotDeleted() async throws {
        let (a, _) = try await pair()
        let future = SyncRecord(key: "bookmark/x/1", kind: SyncKind("bookmark"), payload: Data("{\"page\":3}".utf8),
                                modifiedAt: a.now, deviceID: "phone")
        cloud.put(future)
        try await a.sync()
        a.advance()
        try await a.sync()
        XCTAssertEqual(cloud.record(future.key), future)
    }

    func testRemovedServerAlsoRemovesLoginsOnOtherDevice() async throws {
        let (a, b) = try await pair()
        let server = a.state.servers[0].id
        b.secrets.setCredential(ServerCredential(apiKey: "test-key"), profile: b.profile, server: server)
        a.advance()
        a.change { $0.removeServer(server) }
        try await a.sync()
        try await b.sync()
        XCTAssertTrue(b.state.servers.isEmpty)
        XCTAssertNil(b.secrets.credential(profile: b.profile, server: server))
        XCTAssertTrue(b.state.favorites(profile: b.profile).isEmpty)
    }

    func testJoiningDeviceMergesTheSameServerAndKeepsItsLogin() async throws {
        let a = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A")
        try await a.sync()

        var mine = AppState.initial()
        let own = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://KAVITA.example:5000/")!)
        mine.addServer(own)
        let b = SyncTestDevice(cloud: cloud, state: mine, deviceID: "B")
        b.secrets.setCredential(ServerCredential(apiKey: "b-key"), profile: b.profile, server: own.id)
        try await b.sync()

        let shared = a.state.servers[0].id
        XCTAssertEqual(b.state.servers.map(\.id), [shared])
        XCTAssertEqual(b.state.servers[0].name, "Home Kavita", "the cloud's name wins for a joining device")
        XCTAssertEqual(b.secrets.credential(profile: b.profile, server: shared)?.apiKey, "b-key")
        XCTAssertNil(b.secrets.credential(profile: b.profile, server: own.id))
        XCTAssertEqual(b.state.favorites(profile: b.profile).count, 1)
    }

    /// The levels of a server's libraries follow it to the cloud's id.
    func testJoiningDeviceKeepsItsLibraryLevels() async throws {
        let a = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A")
        try await a.sync()

        var mine = AppState.initial()
        let own = ServerConfig(kind: .kavita, name: "Kavita", baseURL: SyncFixtures.kavitaURL)
        mine.addServer(own)
        var rules = ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"]))
        rules.setLevel(.hidden, category: "7", server: own.id)
        rules.setAdult(true, category: "8", server: own.id)
        rules.setUntracked(true, category: "9", server: own.id)
        mine.setContentRules(rules)
        let me = mine.activeProfile!.id
        for library in ["7", "9"] {
            var read = SyncFixtures.series(own.id, "in \(library)")
            read.libraryID = library
            mine.recordProgress(read.ref, chapterID: "c1", page: 2, completed: false, profile: me, series: read)
        }
        let b = SyncTestDevice(cloud: cloud, state: mine, deviceID: "B")
        try await b.sync()

        let shared = a.state.servers[0].id
        XCTAssertNotEqual(shared, own.id)
        var moved = ContentRules(filter: rules.filter)
        moved.setLevel(.hidden, category: "7", server: shared)
        moved.setAdult(true, category: "8", server: shared)
        moved.setUntracked(true, category: "9", server: shared)
        XCTAssertEqual(b.state.rules, moved)
        // So do the series saved with their progress, for Continue Reading.
        let recent = b.state.localContinueReading(server: shared, profile: b.profile)
        XCTAssertEqual(recent.map(\.ref), [SeriesRef(serverID: shared, seriesID: "in 7")], "library 9 is Not Tracked")
    }

    func testExpiredTokenRefetchesEverything() async throws {
        let (a, b) = try await pair()
        a.advance()
        var p = a.state.profiles[0]; p.symbol = "star.fill"
        a.change { $0.updateProfile(p) }
        try await a.sync()
        cloud.expireTokens()
        try await b.sync()
        XCTAssertEqual(b.state.profiles[0].symbol, "star.fill")
    }

    func testDifferentAccountStartsOver() async throws {
        let (a, _) = try await pair()
        cloud.status = .available(userID: "someone-else")
        cloud.wipe()
        let report = try await a.sync()
        XCTAssertGreaterThan(report.uploaded, 0)
        XCTAssertFalse(cloud.all.isEmpty)
    }

    // MARK: Progress that was cleared

    /// The fixture's series 1 on A and B: chapter 1 read, in chapter 2.
    private func cleared(_ device: SyncTestDevice) {
        let key = SeriesRef(serverID: device.state.servers[0].id, seriesID: "1").storageKey
        device.change { $0.profileData[device.profile.uuidString]?.progress[key] = nil }
    }

    private func read(_ chapter: String, on device: SyncTestDevice) {
        let ref = SeriesRef(serverID: device.state.servers[0].id, seriesID: "1")
        device.change { $0.recordProgress(ref, chapterID: chapter, page: 9, completed: true, profile: device.profile, now: device.now) }
    }

    private func readChapters(_ device: SyncTestDevice) -> Set<String> {
        let ref = SeriesRef(serverID: device.state.servers[0].id, seriesID: "1")
        return device.state.progress(ref, profile: device.profile)?.readChapterIDs ?? []
    }

    private func clearedAt(_ device: SyncTestDevice) -> Date? {
        let key = "progress/\(device.profile.uuidString)/\(SeriesRef(serverID: device.state.servers[0].id, seriesID: "1").storageKey)"
        return cloud.record(key)?.payload.flatMap { SyncMapper.decode(SyncedProgress.self, $0) }?.clearedAt
    }

    private func syncAll(_ devices: SyncTestDevice...) async throws {
        for _ in 0..<2 { for device in devices { try await device.sync() } }
    }

    private func assertSettled(_ devices: SyncTestDevice..., line: UInt = #line) async throws {
        for device in devices {
            let again = try await device.sync()
            XCTAssertEqual(again.uploaded + again.downloaded, 0, line: line)
        }
    }

    func testClearedProgressStaysClearedAfterReadingAgain() async throws {
        let (a, b) = try await pair()
        b.advance(60)
        read("c3", on: b) // so B's own file holds the old marks
        try await syncAll(b, a)
        a.advance(600)
        cleared(a)
        try await syncAll(a, b)
        XCTAssertNil(b.state.progress(SeriesRef(serverID: b.state.servers[0].id, seriesID: "1"), profile: b.profile))
        a.advance(600)
        read("c7", on: a)
        try await syncAll(a, b)
        let first = try XCTUnwrap(clearedAt(a))
        for device in [a, b] { XCTAssertEqual(readChapters(device), ["c7"]) }

        // Every later write keeps it, on both devices.
        for (device, chapter) in [(b, "c8"), (a, "c9")] {
            device.advance(1800)
            read(chapter, on: device)
            try await syncAll(device, a, b)
            XCTAssertEqual(clearedAt(a), first)
        }
        for device in [a, b] { XCTAssertEqual(readChapters(device), ["c7", "c8", "c9"]) }
        try await assertSettled(a, b)
        a.relaunch()
        try await assertSettled(a)

        // Cleared again: the later clear counts.
        a.advance(3600)
        cleared(a)
        try await syncAll(a, b)
        a.advance(60)
        read("c1", on: a)
        try await syncAll(a, b)
        for device in [a, b] { XCTAssertEqual(readChapters(device), ["c1"]) }
        XCTAssertGreaterThan(try XCTUnwrap(clearedAt(a)), first)
    }

    /// B was offline while A cleared the series, and read on.
    func testOnlyReadingAfterTheClearSurvivesIt() async throws {
        let (a, b) = try await pair()
        a.advance(300)
        cleared(a)
        try await a.sync()
        b.advance(600)
        read("c2", on: b)
        try await syncAll(b, a)
        for device in [a, b] { XCTAssertEqual(readChapters(device), ["c2"]) }
        a.advance(900)
        read("c5", on: a)
        try await syncAll(a, b)
        for device in [a, b] { XCTAssertEqual(readChapters(device), ["c2", "c5"]) }
        try await assertSettled(a, b)
    }

    /// B changed something about the series before it heard of the clear, but
    /// read nothing after it: its old marks stay old, and nothing is left.
    func testADeviceThatNeverHeardOfTheClearKeepsItsOldDates() async throws {
        let (a, b) = try await pair()
        a.advance(300)
        cleared(a)
        try await a.sync()
        await b.engine.resetLedger() // doesn't know what it last synced
        let report = try await b.sync()
        XCTAssertEqual(report.uploaded, 0)
        for device in [a, b] {
            XCTAssertNil(device.state.progress(SeriesRef(serverID: device.state.servers[0].id, seriesID: "1"), profile: device.profile))
        }
        try await assertSettled(a, b)
    }

    func testARestoredBackupOutlivesTheDeletionBeforeIt() async throws {
        let (a, b) = try await pair()
        let backup = MangaBackup.export(state: a.state), server = a.state.servers[0].id
        a.advance(600)
        a.change { $0.removeServer(server) }
        try await syncAll(a, b)
        XCTAssertTrue(b.state.servers.isEmpty)
        a.advance(600)
        let records = try MangaBackup.parse(backup)
        a.change { SyncMapper.apply(MangaBackup.restorePatch(state: $0, backup: records), to: &$0) }
        try await syncAll(a, b)
        for device in [a, b] {
            XCTAssertEqual(readChapters(device), ["c1"])
            XCTAssertEqual(device.state.progress(SeriesRef(serverID: server, seriesID: "1"), profile: device.profile)?.chapterID, "c2")
        }
        try await assertSettled(a, b)
    }

    /// The clear came from a clock 90 seconds ahead of this device's.
    func testReadingAgainOnASlowerClockStays() async throws {
        let (a, b) = try await pair()
        b.advance(-5 + 90)
        cleared(b)
        try await syncAll(b, a)
        for (seconds, chapter) in [(10.0, "c3"), (10, "c4")] {
            a.advance(seconds)
            read(chapter, on: a)
            try await syncAll(a, b)
        }
        for device in [a, b] {
            XCTAssertEqual(readChapters(device), ["c3", "c4"])
            XCTAssertEqual(device.state.progress(SeriesRef(serverID: device.state.servers[0].id, seriesID: "1"), profile: device.profile)?.chapterID, "c4")
        }
        try await assertSettled(a, b)
    }

    // MARK: Fields this build doesn't know

    /// Another device wrote `futureField`; this one changes the same record.
    func testALocalChangeKeepsFieldsItDoesNotKnow() async throws {
        let (a, b) = try await pair()
        let p = a.profile, server = a.state.servers[0].id
        let keys = ["profile/\(p.uuidString)", "server/\(server.uuidString)", "progress/\(p.uuidString)/\(server.uuidString)|1", "readerDefaults/\(p.uuidString)"]
        for key in keys {
            var record = try XCTUnwrap(cloud.record(key), key)
            var value = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(record.payload)) as? [String: Any])
            value["futureField"] = ["x": 1]
            record.payload = try JSONSerialization.data(withJSONObject: value, options: .sortedKeys)
            record.modifiedAt = max(record.modifiedAt, a.now) + 60
            record.deviceID = "new app"
            cloud.put(record)
        }
        try await syncAll(a, b)
        a.advance(600)
        read("c6", on: a)
        a.change { state in
            var me = state.profiles[0]; me.name = "Renamed"; state.updateProfile(me)
            var home = state.servers[0]; home.name = "Renamed"; state.updateServer(home)
            var settings = ReaderSettings.default; settings.mode = .webtoon; state.setDefaultReaderSettings(settings, profile: p)
        }
        try await syncAll(a, b)
        for key in keys {
            let record = try XCTUnwrap(cloud.record(key))
            XCTAssertEqual(record.deviceID, "A", "\(key) was changed here")
            let value = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(record.payload)) as? [String: Any])
            XCTAssertEqual(value["futureField"] as? [String: Int], ["x": 1], key)
        }
        try await assertSettled(a, b)
    }

    /// Every kind that is an object, from the fixture that sets every field.
    func testEveryKindKeepsFieldsItDoesNotKnow() throws {
        let state = try JSONDecoder().decode(AppState.self, from: SavedJSON.load(SavedFormats.newestAppState))
        var kinds: Set<SyncKind> = []
        for (key, item) in SyncMapper.payloads(from: state) {
            guard var value = (try? JSONSerialization.jsonObject(with: item.payload)) as? [String: Any] else { continue }
            value["futureField"] = [1, 2]
            let old = try JSONSerialization.data(withJSONObject: value)
            kinds.insert(item.kind)
            if item.kind == .readerOverride {
                // Holds every key itself, and an edit changes only its own.
                var new = ReaderSettings.default
                new.mode = .webtoon
                let edited = try XCTUnwrap(SyncMapper.decode(ReaderSettingsOverride.self, old)).recording(from: .default, to: new, base: .default)
                XCTAssertNotNil(edited["futureField"], key)
                continue
            }
            let kept = SyncMapper.keepingUnknownFields(of: old, in: item.payload, kind: item.kind)
            XCTAssertEqual((try JSONSerialization.jsonObject(with: kept) as? [String: Any])?["futureField"] as? [Int], [1, 2], key)
            XCTAssertTrue(SyncMapper.samePayload(item.kind, kept, item.payload), key)
            XCTAssertEqual(SyncMapper.keepingUnknownFields(of: item.payload, in: item.payload, kind: item.kind), item.payload, "nothing unknown: untouched")
        }
        XCTAssertGreaterThan(kinds.count, 9)
    }

    /// Builds of early December saved See All's list as "posterLayout": it is
    /// read, but not written anymore. Switching to Grid must not bring it back.
    func testAnOldFieldThatIsStillReadDoesNotUndoAChange() throws {
        let old = Data(#"{"posterLayout":"list","futureField":[1,2]}"#.utf8)
        let before = try XCTUnwrap(SyncMapper.decode(BrowsePreferences.self, old))
        XCTAssertEqual(before.home.seeAllLayout, .list)
        var changed = before
        changed.home.seeAllLayout = .grid
        let payload = try JSONEncoder().encode(changed)
        let kept = SyncMapper.keepingUnknownFields(of: old, in: payload, kind: .browse)
        XCTAssertTrue(SyncMapper.samePayload(.browse, kept, payload), String(decoding: kept, as: UTF8.self))
        XCTAssertEqual(try XCTUnwrap(SyncMapper.decode(BrowsePreferences.self, kept)).home.seeAllLayout, .grid)
        XCTAssertEqual((try JSONSerialization.jsonObject(with: kept) as? [String: Any])?["futureField"] as? [Int], [1, 2])
    }

    func testBuildsWithoutICloudDoNothing() async throws {
        let device = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A")
        let engine = SyncEngine(store: LocalOnlySyncStore(), persistence: InMemorySyncPersistence())
        let before = device.state
        let report = try await engine.sync(host: device.host)
        XCTAssertEqual(report.status, .notConfigured)
        XCTAssertEqual(device.state, before)
    }

    func testNoAccountDoesNothing() async throws {
        cloud.status = .noAccount
        let device = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A")
        let report = try await device.sync()
        XCTAssertEqual(report.status, .noAccount)
        XCTAssertTrue(cloud.all.isEmpty)
    }

    func testChangesStillUploadAfterTheCloudIsEmptied() async throws {
        let (a, _) = try await pair()
        cloud.wipe()
        // The real store reports a missing zone on fetch; the fake can't, so
        // this covers the "cloud emptied" path: a changed value re-uploads.
        a.advance()
        var p = a.state.profiles[0]; p.colorIndex = 5
        a.change { $0.updateProfile(p) }
        let report = try await a.sync()
        XCTAssertEqual(report.uploaded, 1)
    }
}

/// Counts the ledger's saves.
private final class LedgerSaves: SyncPersistence, @unchecked Sendable {
    private let inner = InMemorySyncPersistence()
    private(set) var ledgerSaves = 0

    func loadLedger() -> SyncLedger { inner.loadLedger() }
    func saveLedger(_ ledger: SyncLedger) { ledgerSaves += 1; inner.saveLedger(ledger) }
    func loadJournal() -> SyncJournal? { inner.loadJournal() }
    func saveJournal(_ journal: SyncJournal) { inner.saveJournal(journal) }
}
