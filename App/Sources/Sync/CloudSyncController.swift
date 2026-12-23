import Foundation
import Observation
import MangaCore

/// Runs iCloud sync for the app: on launch, when the app comes back to the
/// foreground, a few seconds after local changes, and when a silent push
/// says another device saved something.
///
/// In builds without an iCloud container (no paid Apple Developer
/// membership yet, CI, sideloading) it uses `LocalOnlySyncStore` and never
/// touches CloudKit; the settings screen explains why sync is off.
@MainActor
@Observable
final class CloudSyncController {
    enum Phase: Equatable {
        /// This build has no iCloud container.
        case notConfigured
        case off
        case checking
        case noAccount
        case restricted
        case syncing
        case upToDate
        case waiting(String)
        case failed(String)
        /// Many things are missing here: the person says what to do.
        case stopped(SyncStopped)
    }

    private(set) var phase: Phase
    private(set) var lastSyncAt: Date?
    private(set) var pendingCount = 0
    /// When this device saved its backup from before its first sync.
    private(set) var backupDate: Date?
    let containerIdentifier: String?

    var isAvailableInBuild: Bool { containerIdentifier != nil }

    var stopped: SyncStopped? {
        if case .stopped(let stopped) = phase { stopped } else { nil }
    }

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { syncNow() } else {
                phase = isAvailableInBuild ? .off : .notConfigured
                model?.applySync(SyncPatch(keepsMarkTimes: false))
            }
        }
    }

    static let enabledKey = "mangareader.icloud.enabled"
    /// tvOS lets apps write only to Caches, which it may empty.
    static let backupURL = FileManager.default.urls(for: Platform.isTV ? .cachesDirectory : .applicationSupportDirectory,
                                                    in: .userDomainMask)[0].appendingPathComponent("BeforeFirstSync.json")
    @ObservationIgnored private let engine: SyncEngine
    @ObservationIgnored private let serviceName: String
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var again: MissingRecords?
    @ObservationIgnored private var applyingRemote = false

    init(model: AppModel, containerIdentifier: String? = CloudSyncAvailability.containerIdentifier()) {
        self.model = model
        let store: SyncStore
        let containerIdentifier = UITestingSeed.syncs ? "uiTesting" : containerIdentifier
        self.containerIdentifier = containerIdentifier
        if UITestingSeed.syncs {
            store = InMemoryCloudStore().client()
        } else if let containerIdentifier, !ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            store = CloudKitSyncStore(containerIdentifier: containerIdentifier)
        } else {
            store = LocalOnlySyncStore()
        }
        let keyValue: KeyValueStore = ProcessInfo.processInfo.arguments.contains("-uiTesting")
            ? InMemoryKeyValueStore() : UserDefaultsStore()
        engine = SyncEngine(store: store, persistence: UITestingSeed.syncs
            ? InMemorySyncPersistence() : DefaultSyncPersistence(keyValue: keyValue))
        serviceName = store.serviceName
        backupDate = (try? FileManager.default.attributesOfItem(atPath: Self.backupURL.path))?[.modificationDate] as? Date
        isEnabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        phase = containerIdentifier == nil ? .notConfigured : .off
        Task { [engine] in
            let last = await engine.lastSuccessAt
            let pending = await engine.pendingCount
            await MainActor.run {
                self.lastSyncAt = last
                self.pendingCount = pending
            }
        }
    }

    /// Called by `AppModel` after every saved change.
    func stateDidChange() {
        guard isAvailableInBuild, isEnabled, !applyingRemote else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    /// Before this device's first sync changes anything.
    private func saveBackup(of model: AppModel) throws {
        try FileManager.default.createDirectory(at: Self.backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try model.exportBackup().write(to: Self.backupURL, options: .atomic)
        if UITestingSeed.losesFirstBackup { try FileManager.default.removeItem(at: Self.backupURL) }
        backupDate = .now
    }

    /// Syncs now; if a sync is already running, runs once more after it.
    /// `missing`: the person's answer to `Phase.stopped`.
    func syncNow(missing: MissingRecords = .ask) {
        // A guest's state is never synced; the owner's syncs once it ends.
        guard isAvailableInBuild, isEnabled, let model, !model.isGuest else { return }
        if running != nil {
            if again == nil || missing != .ask { again = missing }
            return
        }
        // The question stays on screen while a later sync checks it again.
        let showsProgress = stopped == nil || missing != .ask
        if showsProgress { phase = .checking }
        let host = SyncHost(
            currentState: { await MainActor.run { model.savedState } },
            apply: { [weak self] patch in
                try await MainActor.run {
                    if model.isGuest { throw GuestIsReading() }
                    self?.applyingRemote = true
                    defer { self?.applyingRemote = false }
                    return model.applySync(patch)
                }
            },
            saveBackup: { try await self.saveBackup(of: model) })
        running = Task { [engine] in
            do {
                if showsProgress { await MainActor.run { self.phase = .syncing } }
                let report = try await engine.sync(host: host, missing: missing)
                let last = await engine.lastSuccessAt
                await MainActor.run {
                    self.lastSyncAt = last
                    self.pendingCount = report.pending
                    switch report.status {
                    case .available:
                        self.phase = report.pending > 0 ? .waiting("\(report.pending) changes are waiting to upload.") : .upToDate
                    case .noAccount: self.phase = .noAccount
                    case .restricted: self.phase = .restricted
                    case .notConfigured: self.phase = .notConfigured
                    case .temporarilyUnavailable, .unknown: self.phase = .waiting("\(self.serviceName) isn't available right now.")
                    }
                }
            } catch {
                let message = await engine.lastError ?? error.localizedDescription
                let pending = await engine.pendingCount
                await MainActor.run {
                    self.pendingCount = pending
                    self.phase = (error as? SyncStopped).map(Phase.stopped) ?? (error is GuestIsReading ? .waiting(message) : .failed(message))
                }
            }
            await MainActor.run {
                self.running = nil
                // Turned off meanwhile: the sync may have turned this on again.
                if !self.isEnabled { self.model?.applySync(SyncPatch(keepsMarkTimes: false)) }
                if let missing = self.again {
                    self.again = nil
                    self.syncNow(missing: missing)
                }
            }
        }
    }
}
