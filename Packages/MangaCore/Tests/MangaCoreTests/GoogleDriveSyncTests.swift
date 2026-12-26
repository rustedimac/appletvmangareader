import XCTest
@testable import MangaCore

/// `SyncEngineTests` on Google Drive.
final class DriveSyncEngineTests: SyncEngineTests {
    override var reportsConflicts: Bool { false }
    override func makeCloud() -> any TestCloud { FakeDrive() }

    /// Emptying Drive deletes this device's own file: nothing goes up again.
    override func testChangesStillUploadAfterTheCloudIsEmptied() async throws {
        let (a, _) = try await pair()
        cloud.wipe()
        a.advance()
        var p = a.state.profiles[0]; p.colorIndex = 5
        a.change { $0.updateProfile(p) }
        do {
            try await a.sync()
            XCTFail("should be off")
        } catch {
            XCTAssertEqual(error as? SyncStoreError, .syncedDataDeleted)
        }
        XCTAssertTrue(cloud.all.isEmpty)
    }
}

/// `SyncSafetyTests` on Google Drive.
final class DriveSyncSafetyTests: SyncSafetyTests {
    override func makeCloud() -> any TestCloud { FakeDrive() }
}

/// What only `GoogleDriveSyncStore` does: one file per device, its ID, its
/// version, and Google's answers.
final class GoogleDriveSyncTests: XCTestCase {
    let drive = FakeDrive()

    func record(_ key: String, _ value: String?, at seconds: TimeInterval = 0, by device: String) -> SyncRecord {
        SyncRecord(key: "future/\(key)", kind: SyncKind("future"), payload: value.map { Data("\"\($0)\"".utf8) },
                   modifiedAt: Date(timeIntervalSince1970: 1_800_000_000 + seconds), deviceID: device)
    }

    /// A and B, synced, with nothing left to do. B only received, so it has
    /// no file yet.
    func pair() async throws -> (SyncTestDevice, SyncTestDevice) {
        let a = SyncTestDevice(cloud: drive, state: SyncFixtures.populated(), deviceID: "A")
        let b = SyncTestDevice(cloud: drive, deviceID: "B")
        try await a.sync()
        b.advance(5)
        for device in [b, a, b] { try await device.sync() }
        return (a, b)
    }

    func favorite(_ id: String, on device: SyncTestDevice) {
        device.advance()
        device.change { $0.setFavorite(SyncFixtures.series($0.servers[0].id, id), true, profile: device.profile, now: device.now) }
    }

    func assertFails(_ expected: SyncStoreError, _ device: SyncTestDevice, line: UInt = #line) async {
        do {
            try await device.sync()
            XCTFail("expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? SyncStoreError, expected, line: line)
        }
    }

    // MARK: The files

    func testEachDeviceWritesOneFileWithEverything() async throws {
        let (a, b) = try await pair()
        favorite("2", on: b)
        try await b.sync()
        XCTAssertEqual(Set(drive.files.values.map(\.name)), ["ato-sync-A.json.gz", "ato-sync-B.json.gz"])
        XCTAssertEqual(try FakeDrive.records(XCTUnwrap(drive.file(of: "B")).file.content).map(\.key), drive.all.map(\.key),
                       "the merged copy, not only B's changes")
        try await a.sync()
        XCTAssertEqual(a.state.favorites(profile: a.profile).count, 2)
    }

    /// Android and other platforms read these files.
    func testAFileIsStandardGzip() throws {
        let json = Data(String(repeating: "ato-sync ", count: 5000).utf8)
        let file = try Gzip.compress(json)
        XCTAssertLessThan(file.count, 1000)
        XCTAssertEqual(try Gzip.decompress(file), json)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("a.gz"), out = folder.appendingPathComponent("a")
        try file.write(to: source)
        try Gzip.inflate(source, to: out)
        XCTAssertEqual(try Data(contentsOf: out), json)
        for i in [file.count / 2, file.count - 6, file.count - 2] {
            var damaged = file
            damaged[i] ^= 0xff
            XCTAssertThrowsError(try Gzip.decompress(damaged), "byte \(i)")
        }
        XCTAssertThrowsError(try Gzip.decompress(file.prefix(file.count / 2)))
        XCTAssertThrowsError(try Gzip.decompress(Data()))
    }

    func testManyChangesAreOneUpload() async throws {
        let (a, _) = try await pair()
        for i in 0..<450 { favorite("more\(i)", on: a) }
        let before = drive.uploads
        let report = try await a.sync()
        XCTAssertEqual(report.uploaded, 450)
        XCTAssertEqual(drive.uploads, before + 1)
    }

    func testOnlyChangedFilesAreDownloaded() async throws {
        let (a, b) = try await pair()
        drive.put(record("1", "x", by: "C"))
        try await a.sync()
        let before = drive.downloads
        try await a.sync()
        XCTAssertEqual(drive.downloads, before)
        favorite("2", on: b)
        try await b.sync()
        let between = drive.downloads
        try await a.sync()
        XCTAssertEqual(drive.downloads, between + 1, "B's file, not C's or its own")
    }

    func testEveryVersionOfAChangedRecordComesBack() async throws {
        let a = drive.store(deviceID: "A")
        _ = try await a.save([record("1", "a", by: "A"), record("2", "a", by: "A")])
        drive.put(record("1", "b", at: 1, by: "B"))
        let first = try await a.fetchChanges(since: nil)
        XCTAssertEqual(first.records.count, 3)
        drive.put(record("1", nil, at: 2, by: "C"))
        let second = try await a.fetchChanges(since: first.token)
        XCTAssertEqual(Set(second.records), [record("1", "a", by: "A"), record("1", "b", at: 1, by: "B"), record("1", nil, at: 2, by: "C")])
        let third = try await a.fetchChanges(since: second.token)
        XCTAssertEqual(third.records, [])
    }

    func testTheListHasSeveralPages() async throws {
        drive.pageSize = 2
        for device in ["B", "C", "D", "E", "F"] { drive.put(record(device, "x", by: device)) }
        let batch = try await drive.store(deviceID: "A").fetchChanges(since: nil)
        XCTAssertEqual(batch.records.count, 5)
    }

    func testOtherFilesInTheFolderAreLeftAlone() async throws {
        drive.files["notes"] = FakeDrive.File(name: "notes.txt", version: 1, content: Data("hello".utf8))
        _ = try await pair()
        XCTAssertEqual(drive.files["notes"]?.content, Data("hello".utf8))
    }

    // MARK: The shared files

    func testSharedFilesInEveryOrder() async throws {
        for (name, content) in try SyncSharedFilesTests.cases() {
            let files = try XCTUnwrap(content["files"] as? [[String: Any]]).map { try JSONSerialization.data(withJSONObject: $0) }
            for order in SyncSharedFilesTests.orders(files) {
                // Every file at once, and one more file each sync.
                for oneByOne in [false, true] {
                    let drive = FakeDrive(), store = drive.store(deviceID: "Z")
                    var versions: [String: [SyncRecord]] = [:], token: Data?
                    func fetch() async throws {
                        let batch = try await store.fetchChanges(since: token)
                        token = batch.token
                        versions.merge(Dictionary(grouping: batch.records, by: \.key)) { _, all in all }
                    }
                    do {
                        for (i, file) in order.enumerated() {
                            drive.putFile("\(i)", file)
                            if oneByOne { try await fetch() }
                        }
                        try await fetch()
                    } catch {
                        XCTAssertNotNil(content["error"], "\(name): \(error)")
                        guard case .other(let message)? = error as? SyncStoreError else { return XCTFail("\(name): \(error)") }
                        XCTAssertTrue(message.contains("newer version of the app"), message)
                        continue
                    }
                    XCTAssertNil(content["error"], name)
                    let result = versions.values.compactMap { SyncMerge.merge($0) }.sorted { $0.key < $1.key }
                    let expected = try SyncDeviceFile.records(in: JSONSerialization.data(
                        withJSONObject: ["format": "ato-sync", "version": 1, "records": XCTUnwrap(content["expected"])]))
                    XCTAssertEqual(try result.map(SyncSharedFilesTests.comparable), try expected.map(SyncSharedFilesTests.comparable), name)

                    // This device's own file then holds the same, unknown kinds and fields included.
                    let extra = record("extra", "x", by: "Z")
                    _ = try await store.save([extra])
                    let own = try FakeDrive.records(XCTUnwrap(drive.file(of: "Z")).file.content).filter { $0.key != extra.key }
                    XCTAssertEqual(try own.map(SyncSharedFilesTests.comparable), try expected.map(SyncSharedFilesTests.comparable), name)
                }
            }
        }
    }

    func testANewerFormatStopsSyncAndChangesNothing() async throws {
        let (a, _) = try await pair()
        drive.putFile("new", Data(#"{"format":"ato-sync","version":2,"device":"N","records":[]}"#.utf8))
        favorite("2", on: a)
        let files = drive.files.mapValues(\.version), state = a.state
        let expected = SyncStoreError.other("Another device syncs with a newer version of the app. Update this one to sync with Google Drive.")
        await assertFails(expected, a)
        let message = await a.engine.lastError, pending = await a.engine.pendingCount
        XCTAssertEqual(expected, .other(message ?? ""))
        XCTAssertEqual(pending, 0, "found again by the next sync")
        XCTAssertEqual(drive.files.mapValues(\.version), files)
        XCTAssertEqual(a.state, state)
    }

    func testADamagedFileStopsSync() async throws {
        let (a, _) = try await pair()
        drive.files["bad"] = FakeDrive.File(name: "ato-sync-bad.json.gz", version: 99, content: Data("not gzip, but long enough".utf8))
        await assertFails(.other("A sync file in Google Drive is damaged. Nothing was changed."), a)
    }

    // MARK: Receiving

    func testADeviceThatOnlyReceivesDoesNotUpload() async throws {
        let (a, b) = try await pair()
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        // Progress on both sides: merging them gives a value neither file has.
        for (device, chapter) in [(a, "c3"), (b, "c5")] {
            device.advance()
            device.change { $0.recordProgress(ref, chapterID: chapter, page: 9, completed: true, profile: device.profile, now: device.now) }
        }
        try await a.sync()
        try await b.sync()
        let uploads = drive.uploads
        for device in [a, b, a, b, a] {
            let report = try await device.sync()
            XCTAssertEqual(report.uploaded, 0)
        }
        XCTAssertEqual(drive.uploads, uploads)
        for device in [a, b] {
            XCTAssertEqual(device.state.progress(ref, profile: device.profile)?.readChapterIDs, ["c1", "c3", "c5"])
        }
    }

    // MARK: Uploads that fail

    func testTheConnectionDropsBeforeTheFirstUploadArrives() async throws {
        let a = SyncTestDevice(cloud: drive, state: SyncFixtures.populated(), deviceID: "A")
        drive.saveFailure = .network
        await assertFails(.network, a)
        XCTAssertTrue(drive.files.isEmpty)
        drive.saveFailure = nil
        a.relaunch()
        let report = try await a.sync()
        XCTAssertEqual(report.pending, 0)
        XCTAssertEqual(drive.files.count, 1)
        XCTAssertEqual(drive.count("GET drive/v3/files/generateIds"), 1, "the saved ID is used again")
    }

    func testTheConnectionDropsAfterTheFirstUploadArrived() async throws {
        let a = SyncTestDevice(cloud: drive, state: SyncFixtures.populated(), deviceID: "A")
        drive.losesNextAnswer = true
        await assertFails(.network, a)
        a.relaunch()
        let report = try await a.sync()
        XCTAssertEqual(report.pending, 0)
        XCTAssertEqual(drive.uploads, 1, "it's there already")
        XCTAssertEqual(drive.files.count, 1)
    }

    func testARepeatedFirstUploadUpdatesTheFile() async throws {
        let a = SyncTestDevice(cloud: drive, state: SyncFixtures.populated(), deviceID: "A")
        drive.losesNextAnswer = true
        await assertFails(.network, a)
        drive.staleList = [:] // so the device can't see that it arrived
        try await a.sync()
        drive.staleList = nil
        XCTAssertEqual(drive.count("POST upload"), 2)
        XCTAssertEqual(drive.count("PATCH upload"), 1, "after 409 fileIdInUse")
        XCTAssertEqual(drive.files.count, 1)
        let again = try await a.sync()
        XCTAssertEqual(again.uploaded + again.downloaded + again.pending, 0)
    }

    func testALaterUploadWhoseAnswerIsLostIsNotRepeated() async throws {
        let (a, b) = try await pair()
        favorite("2", on: a)
        drive.losesNextAnswer = true
        await assertFails(.network, a)
        let uploads = drive.uploads
        let report = try await a.sync()
        XCTAssertEqual(report.pending, 0)
        XCTAssertEqual(drive.uploads, uploads)
        try await b.sync()
        XCTAssertEqual(b.state.favorites(profile: b.profile).count, 2)
    }

    func testFullStorageKeepsTheChangesWaiting() async throws {
        let (a, _) = try await pair()
        favorite("2", on: a)
        drive.saveFailure = .quotaExceeded
        await assertFails(.quotaExceeded, a)
        let message = await a.engine.lastError, pending = await a.engine.pendingCount
        XCTAssertEqual(message, "Google Drive storage is full.")
        XCTAssertEqual(pending, 1)
        drive.saveFailure = nil
        let report = try await a.sync()
        XCTAssertEqual(report.uploaded, 1)
        XCTAssertEqual(report.pending, 0)
    }

    // MARK: Signing in

    func testARefusedTokenIsNotSignedIn() async throws {
        let (a, _) = try await pair()
        drive.failure = .notSignedIn
        await assertFails(.notSignedIn, a)
        let message = await a.engine.lastError
        XCTAssertEqual(message, "Not signed in to Google Drive.")
        drive.failure = nil
        let report = try await a.sync()
        XCTAssertEqual(report.uploaded + report.downloaded, 0, "nothing is lost or sent again")
    }

    func testWhatGoogleAnswersToARenewal() async throws {
        let answers: [(Error, SyncStoreError)] = [
            (MangaError.http(status: 400, body: #"{"error":"invalid_grant","error_description":"Token has been expired or revoked."}"#), .notSignedIn),
            (MangaError.unauthorized, .notSignedIn), (URLError(.timedOut), .network), (MangaError.http(status: 503, body: ""), .network),
        ]
        for (thrown, expected) in answers {
            let store = GoogleDriveSyncStore(deviceID: "A", keyValue: InMemoryKeyValueStore(), transport: drive, cacheURL: drive.cacheURL("A")) { throw thrown }
            do {
                _ = try await store.accountStatus()
                XCTFail("expected \(expected)")
            } catch {
                XCTAssertEqual(error as? SyncStoreError, expected)
            }
        }
    }

    /// The device's saved file ID belongs to the account it was made in.
    func testAnotherAccountGetsItsOwnFile() async throws {
        let (a, _) = try await pair()
        let first = drive.files
        drive.status = .available(userID: "user-2")
        a.persistence.ledger = SyncLedger() // the engine can't tell that the account changed
        a.relaunch()
        try await a.sync()
        XCTAssertEqual(drive.files.count, 1)
        XCTAssertNil(first[try XCTUnwrap(drive.files.keys.first)])
        drive.status = .available(userID: "user-1")
        try await a.sync()
        XCTAssertEqual(Set(drive.files.keys), Set(first.keys), "back to the file it had")
    }

    // MARK: A list that is out of date

    func testAnOldListDoesNotBringOldValuesBack() async throws {
        let (a, b) = try await pair()
        let old = drive.files
        favorite("2", on: b)
        try await b.sync()
        try await a.sync()
        let state = a.state, uploads = drive.uploads
        for list in [old, [:]] {
            drive.staleList = list
            let report = try await a.sync()
            XCTAssertEqual(report.uploaded + report.downloaded, 0)
        }
        XCTAssertEqual(a.state, state)
        XCTAssertEqual(drive.uploads, uploads)
        // Another device's older version arrives while B's file is missing from the list.
        let key = "favorite/\(a.profile.uuidString)/\(SeriesRef(serverID: a.state.servers[0].id, seriesID: "2").storageKey)"
        drive.put(SyncRecord(key: key, kind: .favorite, payload: nil, modifiedAt: a.now - 9000, deviceID: "C"))
        drive.staleList = drive.files.filter { $0.key != drive.file(of: "B")?.id }
        try await a.sync()
        XCTAssertEqual(a.state, state)
    }

    // MARK: Caches

    func testEmptiedCachesAreRebuiltFromDrive() async throws {
        let (a, b) = try await pair()
        for ledgerToo in [false, true] {
            drive.expireTokens()
            if ledgerToo { a.persistence.ledger = SyncLedger() } // Apple TV keeps it in Caches as well
            a.relaunch()
            favorite("a\(ledgerToo)", on: a)
            try await a.sync()
            XCTAssertEqual(drive.files.count, 1)
            XCTAssertEqual(try FakeDrive.records(XCTUnwrap(drive.file(of: "A")).file.content).map(\.key), drive.all.map(\.key))
            try await b.sync()
            XCTAssertEqual(b.state.favorites(profile: b.profile).count, a.state.favorites(profile: a.profile).count)
        }
    }

    /// The list still says B's old version, but the download gives the new one.
    func testAChangeDownloadedUnderAnOldVersionIsNotMissed() async throws {
        let store = drive.store(deviceID: "A")
        drive.put(record("1", "old", by: "B"))
        let first = try await store.fetchChanges(since: nil)
        let old = drive.files
        let new = record("1", "new", at: 5, by: "B")
        drive.put(new)
        drive.put(record("2", "x", by: "C"))
        drive.staleList = drive.files.merging(old) { _, old in old }
        drive.expireTokens()
        let second = try await store.fetchChanges(since: first.token)
        drive.staleList = nil
        let third = try await store.fetchChanges(since: second.token)
        XCTAssertTrue((second.records + third.records).contains(new))
    }

    // MARK: Delete Synced Data

    func testADeviceWhoseFileWasDeletedTurnsOff() async throws {
        let (a, _) = try await pair()
        favorite("2", on: a)
        let own = try XCTUnwrap(drive.file(of: "A")).id
        drive.put(record("1", "x", by: "C"))
        drive.files[own] = nil
        let left = drive.files.mapValues(\.version), uploads = drive.uploads
        var state = a.state
        state.keepsMarkTimes = nil // sync is off now
        // The next launch too, also after Apple TV emptied Caches.
        for _ in 0..<2 {
            await assertFails(.syncedDataDeleted, a)
            let message = await a.engine.lastError
            XCTAssertEqual(message, "The synced data was deleted from Google Drive. Sync is off on this device.")
            drive.expireTokens()
            a.persistence.ledger = SyncLedger()
            a.relaunch()
        }
        XCTAssertEqual(drive.files.mapValues(\.version), left)
        XCTAssertEqual(drive.uploads, uploads)
        XCTAssertEqual(a.state, state, "the device keeps what it has")

        // Turned on again, it joins like a new device.
        await a.engine.resetLedger()
        try await a.sync()
        XCTAssertNotEqual(try XCTUnwrap(drive.file(of: "A")).id, own)
        XCTAssertEqual(a.state.favorites(profile: a.profile).count, 2)
    }

    /// The list still shows the file: the upload finds out.
    func testAnUploadToADeletedFileDoesNotMakeAnother() async throws {
        let (a, _) = try await pair()
        drive.staleList = drive.files
        drive.wipe()
        favorite("2", on: a)
        await assertFails(.syncedDataDeleted, a)
        XCTAssertTrue(drive.files.isEmpty)
    }

    func testAFileOnlyMissingFromTheListIsNotDeleted() async throws {
        let (a, _) = try await pair()
        favorite("2", on: a)
        drive.staleList = [:]
        let report = try await a.sync()
        XCTAssertEqual(report.uploaded, 1)
        XCTAssertEqual(drive.files.count, 1)
    }

    /// B never had anything to upload, so it has no file of its own to miss. It
    /// remembers the files it read, also when Apple TV emptied its Caches.
    func testADeviceThatOnlyReceivedTurnsOffToo() async throws {
        let (_, b) = try await pair()
        XCTAssertNil(drive.file(of: "B"))
        favorite("2", on: b)
        drive.staleList = [:]
        drive.saveFailure = .network
        await assertFails(.network, b) // only missing from the list: not deleted
        drive.saveFailure = nil
        drive.staleList = nil
        drive.wipe()
        drive.put(record("1", "x", by: "C")) // a device that started again
        drive.expireTokens()
        b.persistence.ledger = SyncLedger()
        b.relaunch()
        await assertFails(.syncedDataDeleted, b)
        await assertFails(.syncedDataDeleted, b)
        XCTAssertNil(drive.file(of: "B"))
    }

    /// The folder was empty all along: nothing was deleted.
    func testAnEmptyFolderIsNotDeletedData() async throws {
        let store = drive.store(deviceID: "A")
        for _ in 0..<2 {
            let batch = try await store.fetchChanges(since: nil)
            XCTAssertEqual(batch.records, [])
        }
        let a = SyncTestDevice(cloud: drive, state: SyncFixtures.populated(), deviceID: "A")
        let report = try await a.sync()
        XCTAssertGreaterThan(report.uploaded, 0)
        XCTAssertEqual(drive.files.count, 1)
    }

    // MARK: Signing in again

    /// A new phone set up from the old one's backup has its device ID and file
    /// ID. Signing in makes it a device of its own.
    func testAPhoneSetUpFromABackupGetsItsOwnFile() async throws {
        let (old, _) = try await pair()
        old.change { $0.profileData[old.profile.uuidString]?.activity = ReadingActivity(deviceID: "log") }
        let file = try XCTUnwrap(drive.file(of: "A")).id
        favorite("waiting", on: old)
        drive.saveFailure = .network
        await assertFails(.network, old)
        drive.saveFailure = nil

        let new = SyncTestDevice(cloud: drive, state: old.state, deviceID: "A", start: old.now, store: drive.copiedStore(of: "A"))
        new.persistence.journal = old.persistence.journal
        new.persistence.ledger = old.persistence.ledger
        new.relaunch()
        try await new.engine.startAsNewDevice(host: new.host)
        let id = await new.engine.deviceID
        XCTAssertNotEqual(id, "A")
        XCTAssertEqual(new.persistence.journal?.deviceID, id)
        XCTAssertEqual(drive.files.keys.sorted(), [file], "the old phone's file is still there")

        // Both read on the same day.
        let ids = [old, new].map { $0.state.profileData[$0.profile.uuidString]?.activity?.deviceID }
        XCTAssertEqual(Set(ids).count, 2)
        for (device, seconds) in [(old, 2400.0), (new, 600.0)] {
            device.change { $0.profileData[device.profile.uuidString]?.activity?.add(ReadingDay(seconds: seconds), at: ReadingActivity.date(fromDayKey: "2027-01-15")!) }
        }

        // Both change something, and sync without seeing each other's upload.
        favorite("old", on: old)
        favorite("new", on: new)
        drive.staleList = drive.files
        try await old.sync()
        try await new.sync()
        drive.staleList = nil
        XCTAssertEqual(new.backups.count, 1, "a first sync")
        XCTAssertEqual(Set(drive.files.values.map(\.name)), ["ato-sync-A.json.gz", "ato-sync-\(id).json.gz"])

        let third = SyncTestDevice(cloud: drive, deviceID: "C")
        for device in [old, new, third] {
            try await device.sync()
            XCTAssertEqual(Set(device.state.favorites(profile: device.profile).map(\.series.ref.seriesID)), ["1", "waiting", "old", "new"])
            XCTAssertEqual(device.state.profileData[device.profile.uuidString]?.activity?.days["2027-01-15"]?.values.map(\.seconds).sorted(), [600, 2400])
        }
    }

    func testWhatWaitsNeverGoesToAnotherAccount() async throws {
        let (a, _) = try await pair()
        let series = a.state.favorites(profile: a.profile)[0].series
        a.advance()
        a.change { $0.setFavorite(series, false, profile: a.profile) }
        drive.saveFailure = .network
        await assertFails(.network, a)
        drive.saveFailure = nil
        XCTAssertEqual(a.persistence.journal?.pending.count, 1)
        try await a.engine.startAsNewDevice(host: a.host)
        drive.status = .available(userID: "user-2")
        try await a.sync()
        XCTAssertFalse(drive.files.isEmpty)
        XCTAssertNil(drive.record("favorite/\(a.profile.uuidString)/\(series.ref.storageKey)"), "a deletion the other account never made")
    }

    // MARK: Google's clock

    /// The list came with the right time; the downloads after it took a while.
    func testASlowDownloadDoesNotMakeTheClockWrong() async throws {
        let (a, b) = try await pair()
        let ref = SeriesRef(serverID: a.state.servers[0].id, seriesID: "1")
        favorite("2", on: b)
        try await b.sync()
        a.advance(600)
        let readAt = a.now
        a.change { $0.recordProgress(ref, chapterID: "c3", page: 9, completed: false, profile: a.profile, now: readAt) }
        drive.serverTime = a.now
        drive.duringDownload = { a.advance(180) }
        try await a.sync()
        XCTAssertNil(drive.duringDownload)
        XCTAssertEqual(a.state.progress(ref, profile: a.profile)?.updatedAt, readAt)
    }
}
