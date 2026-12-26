import Foundation
import Observation
import UIKit
import MangaCore

/// Where sync keeps the shared copy.
enum SyncService: String {
    case iCloud, googleDrive

    var title: String { self == .iCloud ? "iCloud" : "Google Drive" }
}

/// Runs sync for the app with the one service the person picked: on launch,
/// when the app comes back to the foreground, a while after local changes or
/// when the app is left, and when a silent push says another device saved
/// something (iCloud only).
///
/// Builds without an iCloud container (no paid Apple Developer membership
/// yet, CI, sideloading) never touch CloudKit, and builds without a Google
/// client ID don't offer Google Drive; the settings screen says so when
/// neither is there.
@MainActor
@Observable
final class CloudSyncController {
    enum Phase: Equatable {
        /// This build has no service.
        case notConfigured
        case off
        case checking
        /// Not signed in, or Google ended the sign-in.
        case noAccount
        case restricted
        case syncing
        case upToDate
        case waiting(String)
        case failed(String)
        /// Many things are missing here: the person says what to do.
        case stopped(SyncStopped)
        /// The synced data was deleted from Google Drive.
        case dataDeleted
    }

    private(set) var phase: Phase
    private(set) var lastSyncAt: Date?
    /// When this device saved its backup from before its first sync.
    private(set) var backupDate: Date?
    /// What this build can sync with.
    let services: [SyncService]
    /// Nil until the person picks one.
    private(set) var service: SyncService?
    let drive = GoogleDriveAccount.shared

    var stopped: SyncStopped? {
        if case .stopped(let stopped) = phase { stopped } else { nil }
    }

    /// Sync waits for the person on its page.
    var needsAnswer: Bool {
        stopped != nil || phase == .dataDeleted
            || phase == .noAccount && service == .googleDrive && drive?.current != nil
    }

    static let serviceKey = "mangareader.sync.service"
    /// tvOS lets apps write only to Caches, which it may empty.
    static let backupURL = FileManager.default.urls(for: Platform.isTV ? .cachesDirectory : .applicationSupportDirectory,
                                                    in: .userDomainMask)[0].appendingPathComponent("BeforeFirstSync.json")
    @ObservationIgnored private let containerIdentifier: String?
    /// One for both services: the engine starts over when the account isn't
    /// the one it last synced with.
    @ObservationIgnored private let persistence: SyncPersistence
    @ObservationIgnored private var cached: (service: SyncService, engine: SyncEngine)?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var again: MissingRecords?
    @ObservationIgnored private var applyingRemote = false
    @ObservationIgnored private var isSigningIn = false
    @ObservationIgnored private var backgroundTime = UIBackgroundTaskIdentifier.invalid

    init(model: AppModel, containerIdentifier: String? = CloudSyncAvailability.containerIdentifier()) {
        self.model = model
        self.containerIdentifier = containerIdentifier
        let hasICloud = UITestingSeed.isUITesting ? UITestingSeed.syncs : containerIdentifier != nil
        let hasDrive = drive != nil
        let services = [SyncService.iCloud, .googleDrive].filter { $0 == .iCloud ? hasICloud : hasDrive }
        self.services = services
        persistence = UITestingSeed.isUITesting ? InMemorySyncPersistence() : DefaultSyncPersistence(keyValue: UserDefaultsStore())
        let picked = UITestingSeed.isUITesting ? UITestingSeed.syncService
            : UserDefaults.standard.string(forKey: Self.serviceKey).flatMap(SyncService.init(rawValue:))
        service = picked.flatMap { services.contains($0) ? $0 : nil }
        phase = services.isEmpty ? .notConfigured : .off
        backupDate = (try? FileManager.default.attributesOfItem(atPath: Self.backupURL.path))?[.modificationDate] as? Date
        if service == .iCloud || service != nil && drive?.current != nil { lastSyncAt = persistence.loadJournal()?.lastSuccessAt }
    }

    private func engine(for service: SyncService) -> SyncEngine {
        if let cached, cached.service == service { return cached.engine }
        let store: SyncStore
        if UITestingSeed.isUITesting {
            let cloud = InMemoryCloudStore()
            cloud.serviceName = service.title
            cloud.status = .available(userID: service.rawValue)
            store = cloud.client()
        } else if service == .iCloud, let containerIdentifier {
            store = CloudKitSyncStore(containerIdentifier: containerIdentifier)
        } else if service == .googleDrive, let drive {
            let journal = persistence.loadJournal() ?? SyncJournal()
            persistence.saveJournal(journal)
            store = GoogleDriveSyncStore(deviceID: journal.deviceID, keyValue: UserDefaultsStore()) { try await drive.accessToken() }
        } else {
            store = LocalOnlySyncStore()
        }
        let new = SyncEngine(store: store, persistence: persistence)
        cached = (service, new)
        return new
    }

    /// Syncs with `new` from now on, or with nothing. Never with two: what
    /// is already in the other service stays there.
    func choose(_ new: SyncService?) {
        guard new != service else { return }
        service = new
        if !UITestingSeed.isUITesting { UserDefaults.standard.set(new?.rawValue, forKey: Self.serviceKey) }
        again = nil
        lastSyncAt = nil
        guard new != nil else { return turnOff(.off) }
        phase = .checking
        syncNow()
    }

    private func turnOff(_ phase: Phase) {
        debounce?.cancel()
        debounce = nil
        self.phase = phase
        model?.applySync(SyncPatch(keepsMarkTimes: false))
    }

    // MARK: Google Drive

    /// Every sign-in makes this a new device: a phone set up from another
    /// one's backup must not write to that phone's file.
    func finishSignIn(_ attempt: GoogleSignIn, callback: URL) async throws {
        guard let drive, let model else { return }
        isSigningIn = true
        defer {
            isSigningIn = false
            syncNow()
        }
        while let running { await running.value }
        try await drive.finish(attempt, callback: callback)
        do {
            try await engine(for: .googleDrive).startAsNewDevice(host: host(model))
        } catch {
            drive.signOut()
            throw error
        }
    }

    func signOutOfGoogleDrive() {
        drive?.signOut()
        lastSyncAt = nil
        turnOff(.noAccount)
    }

    /// The person's answer to `Phase.dataDeleted`: this device's data goes up
    /// as if it never synced.
    func uploadAgain() {
        guard let service else { return }
        phase = .checking
        Task {
            while let running { await running.value }
            await engine(for: service).resetLedger()
            syncNow()
        }
    }

    // MARK: Syncing

    /// Called by `AppModel` after every saved change.
    func stateDidChange() {
        guard let service, !applyingRemote else { return }
        debounce?.cancel()
        // Google Drive gets the whole file each time.
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(service == .googleDrive ? 60 : 5))
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    /// Changes that still wait go up before the app is suspended.
    func appWasLeft() {
        guard debounce != nil else { return }
        syncNow()
        guard running != nil, backgroundTime == .invalid else { return }
        backgroundTime = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endBackgroundTime() }
        Task {
            while let running { await running.value }
            endBackgroundTime()
        }
    }

    private func endBackgroundTime() {
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }

    /// Before this device's first sync changes anything.
    private func saveBackup(of model: AppModel) throws {
        try FileManager.default.createDirectory(at: Self.backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try model.exportBackup().write(to: Self.backupURL, options: .atomic)
        if UITestingSeed.losesFirstBackup { try FileManager.default.removeItem(at: Self.backupURL) }
        backupDate = .now
    }

    private func host(_ model: AppModel) -> SyncHost {
        SyncHost(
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
    }

    /// Syncs now; if a sync is already running, runs once more after it.
    /// `missing`: the person's answer to `Phase.stopped`.
    func syncNow(missing: MissingRecords = .ask) {
        // A guest's state is never synced; the owner's syncs once it ends.
        guard let service, !isSigningIn, let model, !model.isGuest else { return }
        debounce?.cancel()
        debounce = nil
        if running != nil {
            if again == nil || missing != .ask { again = missing }
            return
        }
        guard service != .googleDrive || drive?.current?.needsSignIn == false else {
            phase = .noAccount
            return
        }
        // The question stays on screen while a later sync checks it again.
        let showsProgress = !needsAnswer || missing != .ask
        if showsProgress { phase = .syncing }
        let engine = self.engine(for: service), host = self.host(model)
        running = Task {
            let new: Phase
            do {
                let report = try await engine.sync(host: host, missing: missing)
                switch report.status {
                case .available: new = report.pending > 0 ? .waiting("\(report.pending) changes are waiting to upload.") : .upToDate
                case .noAccount: new = .noAccount
                case .restricted: new = .restricted
                case .notConfigured: new = .notConfigured
                case .temporarilyUnavailable, .unknown: new = .waiting("\(service.title) isn't available right now.")
                }
            } catch {
                new = await outcome(of: error, from: engine)
            }
            let last = await engine.lastSuccessAt
            running = nil
            // Another choice made meanwhile has its own phase.
            if self.service == service, service != .googleDrive || drive?.current != nil {
                lastSyncAt = last
                phase = new
            } else {
                // The sync may have turned this on again.
                model.applySync(SyncPatch(keepsMarkTimes: false))
            }
            if let missing = again {
                again = nil
                syncNow(missing: missing)
            }
        }
    }

    private func outcome(of error: Error, from engine: SyncEngine) async -> Phase {
        if let stopped = error as? SyncStopped { return .stopped(stopped) }
        let message = await engine.lastError ?? error.localizedDescription
        if error is GuestIsReading { return .waiting(message) }
        switch error as? SyncStoreError {
        case .syncedDataDeleted?: return .dataDeleted
        case .notSignedIn?:
            await drive?.checkSignIn()
            return drive?.current?.needsSignIn == true ? .noAccount : .failed(message)
        default: return .failed(message)
        }
    }
}
