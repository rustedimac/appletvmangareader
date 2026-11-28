import XCTest
@testable import MangaCore

/// Servers for all users or for one profile only, and a profile turning a
/// server off for itself (docs/SERVERS.md, "All users or just you").
final class ServerScopeTests: XCTestCase {
    let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local")!)
    let suwayomi = ServerConfig(kind: .suwayomi, name: "Suwayomi", baseURL: URL(string: "http://suwayomi.local")!)

    private func series(_ server: ServerConfig, _ id: String = "1") -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Star Harbor", coverURL: nil)
    }

    // MARK: Saved data

    func testServersSavedBeforeScopeAreForEveryone() throws {
        let json = #"{"id":"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A","kind":"kavita","name":"K","baseURL":"http://k.local"}"#
        let server = try JSONDecoder().decode(ServerConfig.self, from: Data(json.utf8))
        XCTAssertNil(server.onlyForProfileID)
        XCTAssertTrue(server.isShared)
        let settings = try JSONDecoder().decode(ProfileServerSettings.self, from: Data(#"{"syncProgressToServer":true}"#.utf8))
        XCTAssertFalse(settings.isTurnedOff)
    }

    func testScopeIsSavedOnlyWhenSet() throws {
        let shared = try JSONSerialization.jsonObject(with: JSONEncoder().encode(kavita)) as? [String: Any]
        XCTAssertNil(shared?["onlyForProfileID"], "older builds read the same JSON")
        var mine = kavita
        mine.onlyForProfileID = UUID()
        let data = try JSONEncoder().encode(mine)
        XCTAssertEqual(try JSONDecoder().decode(ServerConfig.self, from: data), mine)
        let on = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ProfileServerSettings())) as? [String: Any]
        XCTAssertNil(on?["turnedOff"])
    }

    func testUnreadableScopeFallsBackToEveryone() throws {
        let json = #"{"id":"5A1D2C3B-AAAA-4E5F-8A9B-00000000000A","kind":"kavita","name":"K","baseURL":"http://k.local","onlyForProfileID":42}"#
        let server = try JSONDecoder().decode(ServerConfig.self, from: Data(json.utf8))
        XCTAssertTrue(server.isShared, "the server is kept, not dropped")
    }

    // MARK: Who sees what

    func testOnlyTheOwnerSeesAServerForThemOnly() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        let kid = s.addProfile(name: "Kid").id
        var mine = kavita
        mine.onlyForProfileID = me
        s.addServer(mine)
        s.addServer(suwayomi)
        XCTAssertEqual(s.servers(availableTo: me).map(\.id), [mine.id, suwayomi.id])
        XCTAssertEqual(s.servers(availableTo: kid).map(\.id), [suwayomi.id])
        XCTAssertEqual(s.servers(shownTo: kid).map(\.id), [suwayomi.id])
        XCTAssertTrue(s.hidesServer(mine.id, from: kid))
        XCTAssertFalse(s.hidesServer(mine.id, from: me))
    }

    func testServerWhoseProfileIsGoneIsEveryones() {
        var s = AppState.initial()
        var orphan = kavita
        orphan.onlyForProfileID = UUID()
        s.addServer(orphan)
        XCTAssertEqual(s.servers(availableTo: s.profiles[0].id), [orphan])
    }

    func testScopeCanChangeBothWays() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        let kid = s.addProfile(name: "Kid").id
        s.addServer(kavita)
        s.setServerScope(kavita.id, onlyFor: me)
        XCTAssertTrue(s.servers(availableTo: kid).isEmpty)
        s.setServerScope(kavita.id, onlyFor: nil)
        XCTAssertEqual(s.servers(availableTo: kid).map(\.id), [kavita.id])
    }

    func testTurnedOffServerStaysInSettingsButHidesEverywhereElse() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        let kid = s.addProfile(name: "Kid").id
        s.addServer(kavita)
        s.addServer(suwayomi)
        s.setFavorite(series(kavita), true, profile: me)
        s.setFavorite(series(suwayomi), true, profile: me)
        s.setServerTurnedOff(true, profile: me, server: kavita.id)

        XCTAssertEqual(s.servers(availableTo: me).map(\.id), [kavita.id, suwayomi.id])
        XCTAssertEqual(s.servers(shownTo: me).map(\.id), [suwayomi.id])
        XCTAssertEqual(s.visibleFavorites(profile: me).map(\.series.ref.serverID), [suwayomi.id])
        // Only this profile.
        XCTAssertEqual(s.servers(shownTo: kid).map(\.id), [kavita.id, suwayomi.id])

        s.setServerTurnedOff(false, profile: me, server: kavita.id)
        XCTAssertNil(s.serverSettings(profile: me, server: kavita.id).turnedOff)
        XCTAssertEqual(s.visibleFavorites(profile: me).count, 2)
    }

    func testTurningOffKeepsLibrarySelection() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        s.addServer(kavita)
        s.setSelectedCategories(["1"], profile: me, server: kavita.id)
        s.setServerTurnedOff(true, profile: me, server: kavita.id)
        XCTAssertEqual(s.selectedCategories(profile: me, server: kavita.id), ["1"])
    }

    func testContinueReadingAndTopShelfSkipHiddenServers() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        s.addServer(kavita)
        s.recordProgress(series(kavita).ref, chapterID: "c1", page: 2, completed: false, profile: me)
        s.noteRecentSeries(series(kavita), profile: me)
        XCTAssertEqual(s.continueReading(profile: me).count, 1)
        s.setServerTurnedOff(true, profile: me, server: kavita.id)
        XCTAssertTrue(s.continueReading(profile: me).isEmpty)
        XCTAssertTrue(TopShelfSnapshot.make(from: s).sections.isEmpty)
    }

    func testRemovingAProfileRemovesItsOwnServers() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        let kid = s.addProfile(name: "Kid").id
        var kids = kavita
        kids.onlyForProfileID = kid
        s.addServer(kids)
        s.addServer(suwayomi)
        s.setFavorite(series(kids), true, profile: kid)
        XCTAssertEqual(s.serversOnlyFor(kid), [kids])
        s.removeProfile(kid)
        XCTAssertEqual(s.servers.map(\.id), [suwayomi.id])
        XCTAssertEqual(s.servers(availableTo: me).map(\.id), [suwayomi.id])
    }

    func testWelcomeIgnoresOtherProfilesPrivateServers() {
        var s = AppState.initial()
        let kid = s.addProfile(name: "Kid").id
        var mine = kavita
        mine.onlyForProfileID = s.profiles[0].id
        s.addServer(mine)
        XCTAssertFalse(Welcome.shouldShow(s, profile: s.profiles[0].id))
        XCTAssertTrue(Welcome.shouldShow(s, profile: kid), "the kid has nothing of their own to read yet")
    }

    func testGuestGetsNeitherHostsPrivateNorTurnedOffServers() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        var mine = kavita
        mine.onlyForProfileID = me
        s.addServer(mine)
        s.addServer(suwayomi)
        let off = ServerConfig(kind: .komga, name: "Komga", baseURL: URL(string: "http://komga.local")!)
        s.addServer(off)
        s.setServerTurnedOff(true, profile: me, server: off.id)
        let guest = GuestSession(hostProfileID: me).makeState(from: s)
        XCTAssertEqual(guest.servers.map(\.id), [suwayomi.id])
    }

    // MARK: Apple TV users (shared directory)

    func testPrivateServersNeverJoinTheSharedDirectory() {
        var a = AppState.initial()
        var mine = kavita
        mine.onlyForProfileID = a.profiles[0].id
        a.addServer(mine)
        a.addServer(suwayomi)
        var dir = SharedServerDirectory()
        dir.upsert(a.servers)
        XCTAssertEqual(dir.servers.map(\.id), [suwayomi.id])
        dir.record(before: [], after: a.servers)
        XCTAssertEqual(dir.servers.map(\.id), [suwayomi.id])
        dir.offerCredential(ServerCredential(apiKey: "k"), for: mine.id)
        XCTAssertNil(dir.credential(for: mine.id), "a private login is never shared")
    }

    func testMakingASharedServerPrivateRemovesItForOthersOnly() {
        var a = AppState.initial()
        var b = AppState.initial()
        a.addServer(kavita)
        var dir = SharedServerDirectory()
        dir.record(before: [], after: a.servers)
        dir.offerCredential(ServerCredential(apiKey: "k"), for: kavita.id)
        b.adopt(dir)
        XCTAssertEqual(b.servers.map(\.id), [kavita.id])

        // A makes it theirs only.
        let before = a.servers
        a.setServerScope(kavita.id, onlyFor: a.profiles[0].id)
        dir.record(before: before, after: a.servers)
        XCTAssertTrue(dir.servers.isEmpty)
        XCTAssertNil(dir.credential(for: kavita.id))

        // B loses it; A keeps it on their next launch.
        XCTAssertEqual(b.adopt(dir), [kavita.id])
        XCTAssertTrue(b.servers.isEmpty)
        XCTAssertEqual(a.adopt(dir), [])
        XCTAssertEqual(a.servers.map(\.id), [kavita.id])
        XCTAssertFalse(a.servers[0].isShared)
    }

    func testSharingAPrivateServerAgainReachesEveryone() {
        var a = AppState.initial()
        var b = AppState.initial()
        a.addServer(kavita)
        var dir = SharedServerDirectory()
        dir.record(before: [], after: a.servers)
        var before = a.servers
        a.setServerScope(kavita.id, onlyFor: a.profiles[0].id)
        dir.record(before: before, after: a.servers)

        before = a.servers
        a.setServerScope(kavita.id, onlyFor: nil)
        dir.record(before: before, after: a.servers)
        XCTAssertFalse(dir.removedServerIDs.contains(kavita.id))
        XCTAssertEqual(dir.servers.map(\.id), [kavita.id])
        b.adopt(dir)
        XCTAssertEqual(b.servers.map(\.id), [kavita.id])
    }

    func testAdoptNeverOverwritesAPrivateServer() {
        var a = AppState.initial()
        var mine = kavita
        mine.onlyForProfileID = a.profiles[0].id
        a.addServer(mine)
        // A stale directory still lists the server as shared.
        var stale = kavita
        stale.name = "Renamed"
        a.adopt(SharedServerDirectory(servers: [stale]))
        XCTAssertEqual(a.servers, [mine])
    }

    // MARK: iCloud

    func testScopeAndTurnedOffSync() {
        var source = AppState.initial()
        let me = source.profiles[0].id
        var mine = kavita
        mine.onlyForProfileID = me
        source.addServer(mine)
        source.addServer(suwayomi)
        source.setServerTurnedOff(true, profile: me, server: suwayomi.id)
        let records = SyncMapper.payloads(from: source).map { key, item in
            SyncRecord(key: key, kind: item.kind, payload: item.payload, modifiedAt: Date(), deviceID: "t")
        }
        var target = AppState()
        SyncMapper.apply(SyncPatch(records: records), to: &target)
        XCTAssertEqual(target.server(mine.id)?.onlyForProfileID, me)
        XCTAssertTrue(target.serverSettings(profile: me, server: suwayomi.id).isTurnedOff)
    }

    func testRemappedProfileKeepsItsServers() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        var mine = kavita
        mine.onlyForProfileID = me
        s.addServer(mine)
        let newMe = UUID()
        SyncRemap(profiles: [me: newMe]).apply(to: &s)
        XCTAssertEqual(s.server(mine.id)?.onlyForProfileID, newMe)
        XCTAssertEqual(s.servers(availableTo: newMe).map(\.id), [mine.id])
    }
}
