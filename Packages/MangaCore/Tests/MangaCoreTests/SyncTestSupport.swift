import Foundation
@testable import MangaCore

/// The cloud several test devices share: the fake iCloud or the fake Drive.
protocol TestCloud: AnyObject {
    /// One device's way in.
    func store(deviceID: String) -> any SyncStore
    /// Every record, merged, by key.
    var all: [SyncRecord] { get }
    /// Writes as some other device would.
    func put(_ record: SyncRecord)
    func wipe()
    /// Change tokens and what devices kept to go with them stop working.
    func expireTokens()
    var status: SyncAccountStatus { get set }
    var failure: SyncStoreError? { get set }
    var saveFailure: SyncStoreError? { get set }
    var serverTime: Date? { get set }
    var beforeSave: (() -> Void)? { get set }
}

extension TestCloud {
    func record(_ key: String) -> SyncRecord? { all.first { $0.key == key } }
}

extension InMemoryCloudStore: TestCloud {
    func store(deviceID: String) -> any SyncStore { client() }
    func expireTokens() { minimumToken = .max }
}

/// One simulated device: its own AppState, logins, sync engine and view of
/// the shared cloud.
final class SyncTestDevice: @unchecked Sendable {
    private let lock = NSLock()
    private var _state: AppState
    let secrets = InMemorySecretStore()
    let persistence: InMemorySyncPersistence
    let client: any SyncStore
    var engine: SyncEngine
    var clock: Date
    /// The state at each backup the engine asked for.
    var backups: [AppState] = []
    var backupError: Error?
    /// A guest session: nothing can be changed here.
    var isGuest = false

    init(cloud: any TestCloud, state: AppState = .initial(), deviceID: String,
         start: Date = Date(timeIntervalSince1970: 1_800_000_000), store: (any SyncStore)? = nil) {
        _state = state
        clock = start
        persistence = InMemorySyncPersistence()
        persistence.journal = SyncJournal(deviceID: deviceID)
        client = store ?? cloud.store(deviceID: deviceID)
        engine = SyncEngine(store: client, persistence: persistence, now: { Date() })
        engine = SyncEngine(store: client, persistence: persistence, now: { [unowned self] in self.now })
    }

    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return clock
    }

    func advance(_ seconds: TimeInterval = 60) {
        lock.lock(); clock += seconds; lock.unlock()
    }

    var state: AppState {
        get { lock.lock(); defer { lock.unlock() }; return _state }
        set { lock.lock(); _state = newValue; lock.unlock() }
    }

    /// Doesn't hold the lock while `body` runs, so it can read `now`.
    func change(_ body: (inout AppState) -> Void) {
        var s = state
        body(&s)
        state = s
    }

    var host: SyncHost {
        SyncHost(currentState: { [unowned self] in self.state },
                 apply: { [unowned self] patch in
                     if self.isGuest { throw GuestIsReading() }
                     var s = self.state
                     let effects = SyncMapper.apply(patch, to: &s)
                     self.state = s
                     effects.applyCredentials(to: self.secrets, servers: s.servers.map(\.id), profiles: s.profiles.map(\.id))
                     return effects
                 },
                 saveBackup: { [unowned self] in
                     if let error = self.backupError { throw error }
                     self.backups.append(self.state)
                 })
    }

    @discardableResult
    func sync(missing: MissingRecords = .ask) async throws -> SyncReport {
        try await engine.sync(host: host, missing: missing)
    }

    /// Simulates relaunching the app (engine reloads persisted sync state).
    func relaunch() {
        engine = SyncEngine(store: client, persistence: persistence, now: { [unowned self] in self.now })
    }

    var profile: UUID { state.activeProfile!.id }
}

enum SyncFixtures {
    static let kavitaURL = URL(string: "http://kavita.example:5000")!
    static let suwayomiURL = URL(string: "http://suwayomi.example:4567")!

    static func series(_ server: UUID, _ id: String, _ title: String = "Fictional Series") -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server, seriesID: id), title: title, coverURL: nil, libraryID: "1")
    }

    /// A state with one profile, one Kavita server, a favorite and progress.
    static func populated() -> AppState {
        var s = AppState.initial()
        let server = ServerConfig(kind: .kavita, name: "Home Kavita", baseURL: kavitaURL)
        s.addServer(server)
        let p = s.activeProfile!.id
        s.setFavorite(series(server.id, "1", "Star Harbor"), true, profile: p, now: Date(timeIntervalSince1970: 1_700_000_000))
        s.recordProgress(SeriesRef(serverID: server.id, seriesID: "1"), chapterID: "c1", page: 20, completed: true,
                         profile: p, now: Date(timeIntervalSince1970: 1_700_000_050))
        s.recordProgress(SeriesRef(serverID: server.id, seriesID: "1"), chapterID: "c2", page: 4, completed: false,
                         profile: p, now: Date(timeIntervalSince1970: 1_700_000_100))
        return s
    }
}
