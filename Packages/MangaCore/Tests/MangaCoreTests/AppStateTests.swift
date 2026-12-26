import XCTest
@testable import MangaCore

final class AppStateTests: XCTestCase {
    let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local")!)
    let suwayomi = ServerConfig(kind: .suwayomi, name: "Suwayomi", baseURL: URL(string: "http://suwayomi.local")!)

    func testInitialStateHasOneActiveProfile() {
        let s = AppState.initial()
        XCTAssertEqual(s.profiles.count, 1)
        XCTAssertEqual(s.activeProfile?.id, s.profiles[0].id)
    }

    func testAddingServersSetsSyncDefaults() {
        var s = AppState.initial()
        let owner = s.profiles[0].id
        let second = s.addProfile(name: "Kid").id
        s.addServer(kavita)
        s.addServer(suwayomi)
        XCTAssertTrue(s.serverSettings(profile: owner, server: kavita.id).syncProgressToServer)
        XCTAssertTrue(s.serverSettings(profile: second, server: kavita.id).syncProgressToServer)
        XCTAssertTrue(s.serverSettings(profile: owner, server: suwayomi.id).syncProgressToServer)
        XCTAssertFalse(s.serverSettings(profile: second, server: suwayomi.id).syncProgressToServer)

        // A profile created after the Suwayomi server also defaults to local.
        let third = s.addProfile(name: "Guest").id
        XCTAssertFalse(s.serverSettings(profile: third, server: suwayomi.id).syncProgressToServer)
        XCTAssertTrue(s.serverSettings(profile: third, server: kavita.id).syncProgressToServer)
    }

    /// Suwayomi keeps one progress per server: exactly one profile owns it.
    func testOneProfileOwnsASuwayomiServersProgress() {
        var s = AppState.initial()
        let owner = s.profiles[0].id
        let kid = s.addProfile(name: "Kid").id
        s.addServer(suwayomi)
        // Both turned on the old way, as data from before the picker may be.
        var on = s.serverSettings(profile: kid, server: suwayomi.id)
        on.syncProgressToServer = true
        on.selectedCategoryIDs = ["2"]
        s.setServerSettings(on, profile: kid, server: suwayomi.id)
        XCTAssertEqual(s.progressOwner(of: suwayomi.id), owner, "the first in profile order")

        s.setProgressOwner(kid, server: suwayomi.id)
        XCTAssertEqual(s.profilesSyncing(to: suwayomi.id).map(\.id), [kid])
        XCTAssertEqual(s.serverSettings(profile: kid, server: suwayomi.id).selectedCategoryIDs, ["2"], "other settings stay")
        s.setProgressOwner(nil, server: suwayomi.id)
        XCTAssertNil(s.progressOwner(of: suwayomi.id))
    }

    func testFavoritesAreSeparatePerProfile() {
        var s = AppState.initial()
        s.addServer(kavita)
        let a = s.profiles[0].id
        let b = s.addProfile(name: "B").id
        let series = SeriesSummary(ref: SeriesRef(serverID: kavita.id, seriesID: "7"), title: "Berserk", coverURL: nil)
        s.setFavorite(series, true, profile: a)
        XCTAssertTrue(s.isFavorite(series.ref, profile: a))
        XCTAssertFalse(s.isFavorite(series.ref, profile: b))
        s.setFavorite(series, true, profile: a) // no duplicates
        XCTAssertEqual(s.favorites(profile: a).count, 1)
        s.setFavorite(series, false, profile: a)
        XCTAssertTrue(s.favorites(profile: a).isEmpty)
    }

    func testFavoritesSortedNewestFirst() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        let one = SeriesSummary(ref: SeriesRef(serverID: kavita.id, seriesID: "1"), title: "One", coverURL: nil)
        let two = SeriesSummary(ref: SeriesRef(serverID: kavita.id, seriesID: "2"), title: "Two", coverURL: nil)
        s.setFavorite(one, true, profile: p, now: Date(timeIntervalSince1970: 100))
        s.setFavorite(two, true, profile: p, now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(s.favorites(profile: p).map(\.series.title), ["Two", "One"])
    }

    func testProgressAndLocalOverlay() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        let ref = SeriesRef(serverID: suwayomi.id, seriesID: "3")
        s.recordProgress(ref, chapterID: "10", page: 19, completed: true, profile: p)
        s.recordProgress(ref, chapterID: "11", page: 4, completed: false, profile: p)
        let progress = s.progress(ref, profile: p)
        XCTAssertEqual(progress?.chapterID, "11")
        XCTAssertEqual(progress?.page, 4)
        XCTAssertEqual(progress?.readChapterIDs, ["10"])

        let detail = SeriesDetail(
            summary: SeriesSummary(ref: ref, title: "X", coverURL: nil),
            synopsis: nil, authors: [], genres: [], status: nil,
            chapters: [
                Chapter(id: "10", seriesRef: ref, title: "1", number: 1, pageCount: 20),
                Chapter(id: "11", seriesRef: ref, title: "2", number: 2, pageCount: 20),
            ])
        let merged = s.applyingLocalProgress(to: detail, profile: p)
        XCTAssertTrue(merged.chapters[0].isRead)
        XCTAssertFalse(merged.chapters[1].isRead)
        XCTAssertEqual(merged.chapters[1].lastPageRead, 4)
        XCTAssertEqual(merged.continueChapter?.id, "11")
    }

    func testRemovingServerCleansProfiles() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        s.addServer(kavita)
        s.addServer(suwayomi)
        let ref = SeriesRef(serverID: kavita.id, seriesID: "1")
        let other = SeriesRef(serverID: suwayomi.id, seriesID: "1")
        s.setFavorite(SeriesSummary(ref: ref, title: "A", coverURL: nil), true, profile: p)
        s.setFavorite(SeriesSummary(ref: other, title: "B", coverURL: nil), true, profile: p)
        s.recordProgress(ref, chapterID: "1", page: 1, completed: false, profile: p)
        s.setReaderSettings(.webtoonDefault, for: ref, profile: p)
        s.removeServer(kavita.id)
        XCTAssertNil(s.server(kavita.id))
        XCTAssertEqual(s.favorites(profile: p).map(\.series.ref), [other])
        XCTAssertNil(s.progress(ref, profile: p))
        XCTAssertEqual(s.readerSettings(for: ref, profile: p), .default)
    }

    func testCannotRemoveLastProfile() {
        var s = AppState.initial()
        XCTAssertFalse(s.removeProfile(s.profiles[0].id))
        let b = s.addProfile(name: "B").id
        s.setActiveProfile(b)
        XCTAssertTrue(s.removeProfile(b))
        XCTAssertEqual(s.activeProfileID, s.profiles[0].id)
    }

    func testReaderSettingsOverridePerSeries() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        let a = SeriesRef(serverID: kavita.id, seriesID: "1")
        let b = SeriesRef(serverID: kavita.id, seriesID: "2")
        s.setReaderSettings(.webtoonDefault, for: a, profile: p)
        XCTAssertEqual(s.readerSettings(for: a, profile: p).mode, .webtoon)
        XCTAssertEqual(s.readerSettings(for: b, profile: p).mode, .paged)
        var def = ReaderSettings.default
        def.direction = .leftToRight
        s.setDefaultReaderSettings(def, profile: p)
        XCTAssertEqual(s.readerSettings(for: b, profile: p).direction, .leftToRight)
    }

    func testStateStoreRoundTrip() {
        let backing = InMemoryKeyValueStore()
        let store = StateStore(backing: backing)
        XCTAssertEqual(store.load().profiles.count, 1) // empty -> initial
        var s = AppState.initial()
        s.addServer(kavita)
        s.addProfile(name: "B")
        store.save(s)
        XCTAssertEqual(store.load(), s)
    }

    /// UserDefaults drops a value over the size limit without an error.
    func testStateStoreReportsADroppedSave() {
        final class Dropping: KeyValueStore, @unchecked Sendable {
            func data(forKey key: String) -> Data? { nil }
            func set(_ data: Data?, forKey key: String) {}
        }
        final class Count: @unchecked Sendable { var value = 0 }
        let failures = Count()
        let ok = StateStore(backing: InMemoryKeyValueStore())
        ok.onSaveFailure = { failures.value += 1 }
        ok.save(.initial())
        XCTAssertEqual(failures.value, 0)
        let dropping = StateStore(backing: Dropping())
        dropping.onSaveFailure = { failures.value += 1 }
        dropping.save(.initial())
        XCTAssertEqual(failures.value, 1)
    }

    func testStateThatCouldNotBeReadIsNeverSavedOver() {
        let backing = LockedKeyValueStore()
        var mine = AppState.initial()
        mine.addServer(kavita)
        mine.addProfile(name: "B")
        StateStore(backing: backing).save(mine)

        backing.isLocked = true
        let store = StateStore(backing: backing)
        var empty = store.load()
        XCTAssertEqual(store.lastLoad, .locked)
        empty.installFreeLibraryIfNeeded() // as at launch
        store.save(empty)
        store.saveInBackground(empty)
        store.flush()
        backing.isLocked = false
        store.save(empty) // unlocking isn't enough: memory still holds the empty state
        XCTAssertEqual(store.load(), mine)
        XCTAssertEqual(store.lastLoad, .decoded)

        mine.addProfile(name: "C")
        store.save(mine)
        XCTAssertEqual(store.load(), mine, "saving works again after a real load")
    }

    func testPreferencesFileTellsLockedFromANewInstall() throws {
        let suite = "MangaCoreTests.canRead.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).plist")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: file)
        }
        let store = UserDefaultsStore(defaults: defaults)
        store.file = file
        func write(_ values: [String: Any]) throws {
            try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: file)
        }
        func lock(_ on: Bool) throws {
            try FileManager.default.setAttributes([.posixPermissions: on ? 0 : 0o600], ofItemAtPath: file.path)
        }

        XCTAssertTrue(store.canRead("state"), "no file: a new install")
        try write(["other": "x"])
        XCTAssertTrue(store.canRead("state"), "nothing saved under the key yet")

        try write(["state": Data([1, 2]), "other": "x"])
        try lock(true)
        XCTAssertFalse(store.canRead("state"))
        XCTAssertNil(store.data(forKey: "state"))
        try lock(false)
        XCTAssertTrue(store.canRead("state"))
        XCTAssertEqual(store.data(forKey: "state"), Data([1, 2]), "UserDefaults was still empty: filled from the file")
        XCTAssertEqual(defaults.string(forKey: "other"), "x", "every other setting too")
        try lock(true)
        XCTAssertTrue(store.canRead("state"), "UserDefaults has it: the file isn't needed")
    }

    func testSecretStoreIsPerProfile() {
        let secrets = InMemorySecretStore()
        let a = UUID(), b = UUID()
        secrets.setCredential(ServerCredential(apiKey: "aaa"), profile: a, server: kavita.id)
        secrets.setCredential(ServerCredential(apiKey: "bbb"), profile: b, server: kavita.id)
        XCTAssertEqual(secrets.credential(profile: a, server: kavita.id)?.apiKey, "aaa")
        XCTAssertEqual(secrets.credential(profile: b, server: kavita.id)?.apiKey, "bbb")
        secrets.removeCredentials(server: kavita.id, profiles: [a, b])
        XCTAssertNil(secrets.credential(profile: a, server: kavita.id))
    }
}

/// UserDefaults before the first unlock after a restart: what's saved reads as nothing.
private final class LockedKeyValueStore: KeyValueStore, @unchecked Sendable {
    let saved = InMemoryKeyValueStore()
    var isLocked = false

    func data(forKey key: String) -> Data? { isLocked ? nil : saved.data(forKey: key) }
    func set(_ data: Data?, forKey key: String) { saved.set(data, forKey: key) }
    func canRead(_ key: String) -> Bool { !isLocked }
}

final class CategoryScopeStateTests: XCTestCase {
    func testSelectionIsPerProfilePerServerAndDefaultsToAll() {
        var s = AppState.initial()
        let me = s.activeProfile!.id
        let kid = s.addProfile(name: "Kid").id
        let kavita = ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k")!)
        let suwayomi = ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "http://s")!)
        s.addServer(kavita)
        s.addServer(suwayomi)
        XCTAssertNil(s.selectedCategories(profile: me, server: kavita.id))

        s.setSelectedCategories(["1"], profile: me, server: kavita.id)
        XCTAssertEqual(s.selectedCategories(profile: me, server: kavita.id), ["1"])
        XCTAssertNil(s.selectedCategories(profile: kid, server: kavita.id))
        XCTAssertNil(s.selectedCategories(profile: me, server: suwayomi.id))
        // Keeps the sync setting.
        XCTAssertTrue(s.serverSettings(profile: me, server: kavita.id).syncProgressToServer)
        XCTAssertFalse(s.serverSettings(profile: kid, server: suwayomi.id).syncProgressToServer)
        s.setSelectedCategories(["0"], profile: kid, server: suwayomi.id)
        XCTAssertFalse(s.serverSettings(profile: kid, server: suwayomi.id).syncProgressToServer)
    }

    func testVisibleFavoritesFollowSelection() {
        var s = AppState.initial()
        let me = s.activeProfile!.id
        let kavita = ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k")!)
        s.addServer(kavita)
        let ref = { SeriesRef(serverID: kavita.id, seriesID: $0) }
        s.setFavorite(SeriesSummary(ref: ref("1"), title: "In", coverURL: nil, libraryID: "1"), true, profile: me)
        s.setFavorite(SeriesSummary(ref: ref("2"), title: "Out", coverURL: nil, libraryID: "2"), true, profile: me)
        s.setFavorite(SeriesSummary(ref: ref("3"), title: "Unknown", coverURL: nil), true, profile: me)
        XCTAssertEqual(s.visibleFavorites(profile: me).count, 3)
        s.setSelectedCategories(["1"], profile: me, server: kavita.id)
        XCTAssertEqual(Set(s.visibleFavorites(profile: me).map(\.series.title)), ["In", "Unknown"])
        XCTAssertEqual(s.favorites(profile: me).count, 3, "hidden favorites are kept")
    }

    func testOldSavedStateDecodesWithAllSelected() throws {
        let json = #"{"syncProgressToServer":false}"#
        let settings = try JSONDecoder().decode(ProfileServerSettings.self, from: Data(json.utf8))
        XCTAssertFalse(settings.syncProgressToServer)
        XCTAssertNil(settings.selectedCategoryIDs)
        let summary = #"{"ref":{"serverID":"7C9E6679-7425-40DE-944B-E07FC1F90AE7","seriesID":"1"},"title":"T"}"#
        let decoded = try JSONDecoder().decode(SeriesSummary.self, from: Data(summary.utf8))
        XCTAssertNil(decoded.categoryIDs)
    }

    func testSelectionSurvivesStateStore() {
        let store = StateStore(backing: InMemoryKeyValueStore())
        var s = AppState.initial()
        let server = ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://k")!)
        s.addServer(server)
        s.setSelectedCategories(["2", "4"], profile: s.activeProfile!.id, server: server.id)
        store.save(s)
        XCTAssertEqual(store.load().selectedCategories(profile: s.activeProfile!.id, server: server.id), ["2", "4"])
    }
}
