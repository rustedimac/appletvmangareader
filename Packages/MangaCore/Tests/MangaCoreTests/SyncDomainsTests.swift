import XCTest
@testable import MangaCore

/// Domains added after the first iCloud PR: bookmarks, book reader settings,
/// Favorites sort, webtoon auto-scroll speed and the Free Library removal.
/// All run against the fake iCloud, so they need no Apple Developer
/// membership (docs/ICLOUD.md).
final class SyncDomainsTests: XCTestCase {
    var cloud: InMemoryCloudStore!

    override func setUp() {
        cloud = InMemoryCloudStore()
    }

    func pair() async throws -> (SyncTestDevice, SyncTestDevice) {
        let a = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A")
        let b = SyncTestDevice(cloud: cloud, deviceID: "B")
        try await a.sync()
        b.advance(5)
        try await b.sync()
        return (a, b)
    }

    func bookmark(_ state: AppState, page: Int, createdAt: Date) -> Bookmark {
        let series = SyncFixtures.series(state.servers[0].id, "1", "Star Harbor")
        return Bookmark(series: series, chapterID: "c2", chapterTitle: "Chapter 2", chapterNumber: 2, page: page,
                        createdAt: createdAt)
    }

    // MARK: Bookmarks

    func testBookmarkReachesTheOtherDeviceAndWaitsToUploadThere() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        a.advance()
        let mark = bookmark(a.state, page: 7, createdAt: a.now)
        a.change {
            $0.setBookmark(mark, true, profile: p)
            // A's server already has it.
            $0.markBookmarksUploaded([mark.id], profile: p)
        }
        try await a.sync()
        try await b.sync()
        let got = try XCTUnwrap(b.state.bookmarks(profile: p).first)
        XCTAssertEqual(got.id, mark.id)
        XCTAssertEqual(got.chapterTitle, "Chapter 2")
        XCTAssertTrue(got.needsUpload, "B offers it to its own server until that server confirms it")
        let payload = try XCTUnwrap(cloud.record("bookmark/\(p.uuidString)/\(mark.id)")?.payload)
        XCTAssertFalse(String(decoding: payload, as: UTF8.self).contains("needsUpload"))
    }

    func testServerConfirmationIsNotASyncChange() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        a.advance()
        let mark = bookmark(a.state, page: 3, createdAt: a.now)
        a.change { $0.setBookmark(mark, true, profile: p) }
        try await a.sync()
        try await b.sync()
        b.advance()
        b.change { $0.markBookmarksUploaded([mark.id], profile: p) }
        let report = try await b.sync()
        XCTAssertEqual(report.uploaded, 0)
        XCTAssertEqual(b.state.bookmarks(profile: p).first?.needsUpload, false)
    }

    func testRemovedBookmarkIsRemovedEverywhere() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        a.advance()
        let mark = bookmark(a.state, page: 1, createdAt: a.now)
        a.change { $0.setBookmark(mark, true, profile: p) }
        try await a.sync()
        try await b.sync()
        XCTAssertEqual(b.state.bookmarks(profile: p).count, 1)
        b.advance()
        b.change { $0.setBookmark(mark, false, profile: p) }
        try await b.sync()
        try await a.sync()
        XCTAssertTrue(a.state.bookmarks(profile: p).isEmpty)
    }

    func testBookmarksOnBothDevicesAreKept() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        a.advance()
        b.advance()
        let one = bookmark(a.state, page: 1, createdAt: a.now)
        let two = bookmark(b.state, page: 2, createdAt: b.now)
        a.change { $0.setBookmark(one, true, profile: p) }
        b.change { $0.setBookmark(two, true, profile: p) }
        try await a.sync()
        try await b.sync()
        try await a.sync()
        XCTAssertEqual(Set(a.state.bookmarks(profile: p).map(\.page)), [1, 2])
        XCTAssertEqual(Set(b.state.bookmarks(profile: p).map(\.page)), [1, 2])
    }

    func testJoiningDeviceMovesItsBookmarksToTheSharedServerID() async throws {
        let a = SyncTestDevice(cloud: cloud, state: SyncFixtures.populated(), deviceID: "A")
        try await a.sync()
        // B added the same Kavita itself (its own id) and bookmarked a page.
        var own = AppState.initial()
        let server = ServerConfig(kind: .kavita, name: "Kavita", baseURL: SyncFixtures.kavitaURL)
        own.addServer(server)
        let mark = Bookmark(series: SyncFixtures.series(server.id, "1"), chapterID: "c1", chapterTitle: "One", page: 5,
                            createdAt: Date(timeIntervalSince1970: 1_750_000_000))
        own.setBookmark(mark, true, profile: own.activeProfile!.id)
        let b = SyncTestDevice(cloud: cloud, state: own, deviceID: "B")
        try await b.sync()
        try await a.sync()
        let shared = a.state.servers[0].id
        let p = a.profile
        XCTAssertEqual(b.state.bookmarks(profile: p).map(\.series.ref.serverID), [shared])
        XCTAssertEqual(a.state.bookmarks(profile: p).map(\.page), [5])
    }

    // MARK: Settings

    func testBookAndBrowsingSettingsSync() async throws {
        let (a, b) = try await pair()
        let p = a.profile
        a.advance()
        var book = BookSettings()
        book.columns = 2
        book.justified = !book.justified
        a.change { s in
            var d = s.profileData[p.uuidString]!
            d.bookSettings = book
            d.favoritesSort = FavoritesSort(key: .title, ascending: true)
            d.webtoonAutoScrollLevel = 8
            s.profileData[p.uuidString] = d
        }
        try await a.sync()
        try await b.sync()
        let d = try XCTUnwrap(b.state.profileData[p.uuidString])
        XCTAssertEqual(d.bookSettings, book)
        XCTAssertEqual(d.favoritesSort, FavoritesSort(key: .title, ascending: true))
        XCTAssertEqual(d.webtoonAutoScrollLevel, 8)

        // Going back to the default sort travels too.
        b.advance()
        b.change { $0.profileData[p.uuidString]?.favoritesSort = .default }
        try await b.sync()
        try await a.sync()
        XCTAssertEqual(a.state.profileData[p.uuidString]?.favoritesSort, .default)
    }

    func testJoiningDevicesDefaultSortDoesNotOverwriteAChoice() async throws {
        var custom = SyncFixtures.populated()
        custom.profileData[custom.activeProfile!.id.uuidString]?.favoritesSort = FavoritesSort(key: .title, ascending: true)
        let a = SyncTestDevice(cloud: cloud, state: custom, deviceID: "A")
        let b = SyncTestDevice(cloud: cloud, deviceID: "Z")
        try await a.sync()
        b.advance(600)
        try await b.sync()
        try await a.sync()
        XCTAssertEqual(b.state.profileData[b.profile.uuidString]?.favoritesSort.key, .title)
        XCTAssertEqual(a.state.profileData[a.profile.uuidString]?.favoritesSort.key, .title)
    }

    func testContentFilterAndPINSettingStayOnTheDevice() {
        var s = SyncFixtures.populated()
        let p = s.activeProfile!.id
        s.profileData[p.uuidString]?.contentFilter = ContentFilter(hiddenGenres: ["Horror"])
        s.profileData[p.uuidString]?.requiresPINToOpen = true
        let all = SyncMapper.payloads(from: s).values.map { String(decoding: $0.payload, as: UTF8.self) }.joined()
        XCTAssertFalse(all.contains("Horror"))
        XCTAssertFalse(all.contains("requiresPINToOpen"))
    }

    // MARK: Free Library

    func testRemovedFreeLibraryStaysRemovedOnEveryDevice() async throws {
        var withLibrary = SyncFixtures.populated()
        withLibrary.installFreeLibraryIfNeeded()
        let a = SyncTestDevice(cloud: cloud, state: withLibrary, deviceID: "A")
        var fresh = AppState.initial()
        fresh.installFreeLibraryIfNeeded()
        let b = SyncTestDevice(cloud: cloud, state: fresh, deviceID: "B")
        try await a.sync()
        try await b.sync()
        XCTAssertTrue(b.state.hasFreeLibrary)

        a.advance()
        a.change { $0.removeFreeLibrary() }
        try await a.sync()
        b.advance()
        try await b.sync()
        XCTAssertFalse(b.state.hasFreeLibrary)
        XCTAssertEqual(b.state.freeLibraryRemoved, true)

        // B's next launch doesn't bring it back, so A doesn't see it again.
        b.advance()
        b.change { XCTAssertFalse($0.installFreeLibraryIfNeeded()) }
        try await b.sync()
        try await a.sync()
        XCTAssertFalse(a.state.hasFreeLibrary)

        // Restoring it on B restores it on A.
        b.advance()
        b.change { $0.restoreFreeLibrary() }
        try await b.sync()
        try await a.sync()
        XCTAssertTrue(a.state.hasFreeLibrary)
        XCTAssertNil(a.state.freeLibraryRemoved)
    }

    // MARK: Backup

    func testBackupCarriesBookmarksAndSettings() throws {
        var s = SyncFixtures.populated()
        let p = s.activeProfile!.id
        let mark = bookmark(s, page: 9, createdAt: Date(timeIntervalSince1970: 1_750_000_000))
        s.setBookmark(mark, true, profile: p)
        s.profileData[p.uuidString]?.webtoonAutoScrollLevel = 3
        let file = MangaBackup.export(state: s, now: Date(timeIntervalSince1970: 1_800_000_000))
        let records = try MangaBackup.parse(file)

        var target = AppState.initial()
        let patch = MangaBackup.restorePatch(state: target, backup: records)
        let effects = SyncMapper.apply(patch, to: &target)
        let tp = target.activeProfile!.id
        XCTAssertEqual(tp, p, "the backup's profile replaces the fresh 'Me'")
        XCTAssertEqual(target.bookmarks(profile: tp).map(\.id), [mark.id])
        XCTAssertEqual(target.profileData[tp.uuidString]?.webtoonAutoScrollLevel, 3)
        XCTAssertTrue(MangaBackup.summary(effects).contains("1 bookmark"))
    }
}
