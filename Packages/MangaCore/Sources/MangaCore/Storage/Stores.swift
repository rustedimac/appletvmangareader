import Foundation
#if canImport(Security)
import Security
#endif

/// Where non-secret state is persisted. tvOS apps only get durable local
/// storage through UserDefaults (about 1 MB), so state is kept compact.
public protocol KeyValueStore: AnyObject, Sendable {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    /// False while nothing can be read, so nil from `data(forKey:)` doesn't
    /// mean nothing is saved.
    func canRead(_ key: String) -> Bool
}

public extension KeyValueStore {
    func canRead(_ key: String) -> Bool { true }
}

public final class UserDefaultsStore: KeyValueStore, @unchecked Sendable {
    let defaults: UserDefaults
    #if os(tvOS)
    /// An Apple TV has no passcode, so what it saved can always be read.
    var file: URL?
    #else
    /// Where the system keeps `UserDefaults.standard` (tests point it at
    /// their own file).
    var file: URL? = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first.flatMap { library in
        Bundle.main.bundleIdentifier.map { library.appendingPathComponent("Preferences/\($0).plist") }
    }
    #endif

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Until the first unlock after a restart, iOS reads UserDefaults as
    /// empty, just like a new install. The file tells them apart: it's there
    /// but won't open. In a process started that early UserDefaults can stay
    /// empty after the unlock too, so then it's filled from the file.
    public func canRead(_ key: String) -> Bool {
        guard defaults.object(forKey: key) == nil, let file else { return true }
        let saved: Data
        do {
            saved = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return true
        } catch {
            return false
        }
        if let values = try? PropertyListSerialization.propertyList(from: saved, format: nil) as? [String: Any],
           values[key] != nil {
            for (name, value) in values { defaults.set(value, forKey: name) }
        }
        return true
    }

    public func data(forKey key: String) -> Data? { defaults.data(forKey: key) }

    public func set(_ data: Data?, forKey key: String) {
        if let data { defaults.set(data, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

public final class InMemoryKeyValueStore: KeyValueStore, @unchecked Sendable {
    private var values: [String: Data] = [:]
    private let lock = NSLock()

    public init() {}

    public func data(forKey key: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return values[key]
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.lock(); defer { lock.unlock() }
        values[key] = data
    }
}

/// Loads and saves `AppState` as JSON. Never throws saved state away: data
/// from any past version is migrated (see `AppStateUpgrade`), and data that
/// can't be read in full is kept under `backupKey` before anything new is
/// saved over it.
public final class StateStore: @unchecked Sendable {
    public static let key = "mangareader.appstate.v1"
    /// The original bytes of state that couldn't be fully read (less any
    /// `apiKey` in a cover address), kept so a later build can recover them.
    /// Never overwritten once set.
    public static let backupKey = "mangareader.appstate.unreadable"
    /// The newest such bytes when `backupKey` already holds older ones, so a
    /// second damaged save isn't lost either.
    public static let latestBackupKey = "mangareader.appstate.unreadable.latest"
    let backing: KeyValueStore
    /// How the last `load()` went: nil for a fresh install.
    public private(set) var lastLoad: LoadResult?
    /// Called on the save queue when a save didn't stick: the state didn't
    /// encode, or the store dropped it (UserDefaults drops a value over the
    /// platform's size limit without an error). Set once, before saving.
    public var onSaveFailure: (@Sendable () -> Void)?

    public enum LoadResult: Equatable, Sendable {
        case decoded
        /// Some entries were unreadable and left out (original backed up).
        case salvaged
        /// Nothing could be read; started fresh (original backed up).
        case unreadable
        /// Not readable yet (locked since a restart). Nothing saves until
        /// `load()` has really read.
        case locked
    }

    public init(backing: KeyValueStore) {
        self.backing = backing
    }

    public func load() -> AppState {
        flush()
        // Asked before reading: an unlock in between must not pass off an
        // empty read as a new install.
        guard backing.canRead(Self.key) else {
            lastLoad = .locked
            return .initial()
        }
        // Never decoded again, so cleaned here.
        backing.dataWithoutCoverKeys(forKey: Self.backupKey)
        backing.dataWithoutCoverKeys(forKey: Self.latestBackupKey)
        guard let data = backing.dataWithoutCoverKeys(forKey: Self.key) else {
            lastLoad = nil
            return .initial()
        }
        guard case let (state, outcome)? = Self.decode(data), !state.profiles.isEmpty else {
            backUp(data)
            lastLoad = .unreadable
            return .initial()
        }
        if outcome == .salvaged { backUp(data) }
        lastLoad = outcome == .salvaged ? .salvaged : .decoded
        return state
    }

    /// Saves now, after any background save still waiting (which this
    /// newer state replaces).
    public func save(_ state: AppState) {
        pendingLock.lock()
        pending = nil
        pendingLock.unlock()
        saveQueue.sync { write(state) }
    }

    /// Saves on a background queue, so encoding a large state (several ms
    /// for a heavy reader's, on every page turn) stays off the main thread.
    /// Saves keep their order, and only the newest waiting state is written.
    /// `flush()` waits for it (the app calls it when it leaves the screen).
    public func saveInBackground(_ state: AppState) {
        pendingLock.lock()
        let scheduled = pending != nil
        pending = state
        pendingLock.unlock()
        guard !scheduled else { return }
        saveQueue.async { [self] in
            pendingLock.lock()
            let next = pending
            pending = nil
            pendingLock.unlock()
            if let next { write(next) }
        }
    }

    /// Waits until every background save is written.
    public func flush() {
        saveQueue.sync {}
    }

    private let saveQueue = DispatchQueue(label: "com.rustedimac.MangaReader.state-save", qos: .userInitiated)
    private let pendingLock = NSLock()
    private var pending: AppState?

    private func write(_ state: AppState) {
        // Never over a state that couldn't be read.
        guard lastLoad != .locked else { return }
        Signposts.interval("State save") {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            // A failed encode must not erase what's saved.
            guard let data = try? encoder.encode(state) else { onSaveFailure?(); return }
            backing.set(data, forKey: Self.key)
            if backing.data(forKey: Self.key) != data { onSaveFailure?() }
        }
    }

    private static func decode(_ data: Data) -> (AppState, AppStateUpgrade.Outcome)? {
        try? AppStateUpgrade.decode(data)
    }

    private func backUp(_ data: Data) {
        guard let first = backing.data(forKey: Self.backupKey) else {
            backing.set(data, forKey: Self.backupKey)
            return
        }
        // A third full copy only while it fits: Apple TV gives the app's
        // UserDefaults about 1 MB, and the live state must still save.
        if first != data, first.count + data.count <= Self.backupBudget {
            backing.set(data, forKey: Self.latestBackupKey)
        }
    }

    /// The most both backups may take together.
    static let backupBudget = 400_000
}

/// Stores per-profile, per-server credentials.
public protocol SecretStore: AnyObject, Sendable {
    func credential(profile: UUID, server: UUID) -> ServerCredential?
    func setCredential(_ credential: ServerCredential?, profile: UUID, server: UUID)
}

public extension SecretStore {
    static func account(profile: UUID, server: UUID) -> String {
        "\(profile.uuidString)|\(server.uuidString)"
    }

    /// Deletes a server's credentials for every listed profile.
    func removeCredentials(server: UUID, profiles: [UUID]) {
        for p in profiles { setCredential(nil, profile: p, server: server) }
    }

    /// Writes a login and reads it back, so a store that silently drops
    /// writes (a Keychain error) is reported instead of the form closing
    /// as if it had saved.
    func saveCredential(_ login: ServerCredential?, profile: UUID, server: UUID) throws {
        setCredential(login, profile: profile, server: server)
        guard let login else { return }
        guard credential(profile: profile, server: server) == login else {
            throw CredentialSaveError(status: (self as? KeychainStatusReporting)?.lastStatus)
        }
    }
}

/// A login that couldn't be stored on this device.
public struct CredentialSaveError: LocalizedError, Equatable, Sendable {
    /// The Keychain's `OSStatus`, when known.
    public var status: Int32?

    public init(status: Int32? = nil) { self.status = status }

    public var errorDescription: String? {
        let code = status.map { " (Keychain error \($0))" } ?? ""
        return "The login couldn't be saved on this \(DeviceName.current)\(code). Try again, or restart the app."
    }
}

/// Stores that can say why their last write failed.
public protocol KeychainStatusReporting: AnyObject {
    var lastStatus: Int32? { get }
}

public final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private var values: [String: ServerCredential] = [:]
    private let lock = NSLock()

    public init() {}

    public func credential(profile: UUID, server: UUID) -> ServerCredential? {
        lock.lock(); defer { lock.unlock() }
        return values[Self.account(profile: profile, server: server)]
    }

    public func setCredential(_ credential: ServerCredential?, profile: UUID, server: UUID) {
        lock.lock(); defer { lock.unlock() }
        values[Self.account(profile: profile, server: server)] = credential
    }
}

#if canImport(Security)
/// Keychain-backed credentials (generic passwords, JSON-encoded).
///
/// Writes update the existing item in place and only add one when there is
/// none, and every status is kept in `lastStatus` so callers can report a
/// failed save (see `SecretStore.saveCredential`).
///
/// Builds signed without a team (the simulator with "Sign to Run Locally",
/// or no paid Apple Developer membership) can be refused Keychain access
/// with `errSecMissingEntitlement`. Then logins go to `fallback` (a file in
/// the app's own container) so the app still works while developing; a
/// properly signed build never uses it.
public final class KeychainSecretStore: SecretStore, KeychainStatusReporting, @unchecked Sendable {
    let service: String
    let fallback: SecretStore?
    private let lock = NSLock()
    private var _lastStatus: Int32?
    public var lastStatus: Int32? { lock.withLock { _lastStatus } }

    public init(service: String = "com.rustedimac.MangaReader.credentials",
                fallback: SecretStore? = FileSecretStore.appDefault()) {
        self.service = service
        self.fallback = fallback
    }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private func record(_ status: OSStatus) -> OSStatus {
        lock.withLock { _lastStatus = status }
        return status
    }

    public func credential(profile: UUID, server: UUID) -> ServerCredential? {
        var q = query(Self.account(profile: profile, server: server))
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data,
           let credential = try? JSONDecoder().decode(ServerCredential.self, from: data) {
            return credential
        }
        return fallback?.credential(profile: profile, server: server)
    }

    public func setCredential(_ credential: ServerCredential?, profile: UUID, server: UUID) {
        let account = Self.account(profile: profile, server: server)
        guard let credential, let data = try? JSONEncoder().encode(credential) else {
            _ = record(SecItemDelete(query(account) as CFDictionary))
            fallback?.setCredential(nil, profile: profile, server: server)
            return
        }
        let attributes: [String: Any] = [kSecValueData as String: data,
                                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        var status = record(SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary))
        if status == errSecItemNotFound {
            var q = query(account)
            q.merge(attributes) { $1 }
            status = record(SecItemAdd(q as CFDictionary, nil))
        }
        if status == errSecSuccess {
            fallback?.setCredential(nil, profile: profile, server: server)
        } else if Self.usesFallback(status), let fallback {
            fallback.setCredential(credential, profile: profile, server: server)
            if fallback.credential(profile: profile, server: server) == credential { _ = record(errSecSuccess) }
        }
    }

    /// Statuses that mean this build can't use the Keychain at all.
    static func usesFallback(_ status: OSStatus) -> Bool {
        status == errSecMissingEntitlement || status == errSecNotAvailable
    }
}
#endif

/// How the two files with logins are saved: `FileSecretStore`'s and
/// `FileTrackerTokenStore`'s.
enum LoginsFile {
    static func write(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // File protection isn't available everywhere (macOS test hosts,
        // some simulator file systems refuse it), and a refused write used
        // to drop the login silently. Fall back to a plain atomic write.
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            try? data.write(to: url, options: [.atomic])
        }
        keepPrivate(url)
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }

    /// Readable by this user only: a Mac has others. Also a file an earlier
    /// build saved, when its store opens.
    static func keepPrivate(_ url: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Logins in a JSON file in the app's own container, excluded from
/// backups. Only `KeychainSecretStore` uses it, when the build can't use the
/// Keychain (see there).
public final class FileSecretStore: SecretStore, @unchecked Sendable {
    let url: URL
    private let lock = NSLock()

    public init(url: URL) {
        self.url = url
        LoginsFile.keepPrivate(url)
    }

    /// `Library/Application Support/credentials.json` in the app container.
    public static func appDefault() -> FileSecretStore? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return FileSecretStore(url: dir.appendingPathComponent("credentials.json"))
    }

    private func load() -> [String: ServerCredential] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: ServerCredential].self, from: data)) ?? [:]
    }

    public func credential(profile: UUID, server: UUID) -> ServerCredential? {
        lock.withLock { load()[Self.account(profile: profile, server: server)] }
    }

    public func setCredential(_ credential: ServerCredential?, profile: UUID, server: UUID) {
        lock.withLock {
            var all = load()
            let key = Self.account(profile: profile, server: server)
            guard all[key] != credential else { return }
            all[key] = credential
            if all.isEmpty {
                try? FileManager.default.removeItem(at: url)
                return
            }
            guard let data = try? JSONEncoder().encode(all) else { return }
            LoginsFile.write(data, to: url)
        }
    }
}
