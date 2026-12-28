import Foundation
#if canImport(Security)
import Security
#endif

// MARK: Tokens (Keychain only)

/// Tracker sign-ins, per profile and service. Only ever in the Keychain
/// (its own service, never the user-independent one the Apple TV users
/// share), never in `AppState`, iCloud or backups.
public protocol TrackerTokenStore: AnyObject, Sendable {
    func token(profile: UUID, service: TrackerService) -> TrackerToken?
    func setToken(_ token: TrackerToken?, profile: UUID, service: TrackerService)
}

public extension TrackerTokenStore {
    static func account(profile: UUID, service: TrackerService) -> String {
        "\(profile.uuidString)|\(service.rawValue)"
    }

    /// Signs a profile out of every tracker (the profile was removed).
    func removeTokens(profile: UUID) {
        for service in TrackerService.allCases { setToken(nil, profile: profile, service: service) }
    }

    /// Writes and reads back, so a Keychain that drops writes is reported.
    func saveToken(_ token: TrackerToken, profile: UUID, service: TrackerService) throws {
        setToken(token, profile: profile, service: service)
        guard self.token(profile: profile, service: service) == token else {
            throw CredentialSaveError(status: (self as? KeychainStatusReporting)?.lastStatus)
        }
    }
}

public final class InMemoryTrackerTokenStore: TrackerTokenStore, @unchecked Sendable {
    private var values: [String: TrackerToken] = [:]
    private let lock = NSLock()

    public init() {}

    public func token(profile: UUID, service: TrackerService) -> TrackerToken? {
        lock.withLock { values[Self.account(profile: profile, service: service)] }
    }

    public func setToken(_ token: TrackerToken?, profile: UUID, service: TrackerService) {
        lock.withLock { values[Self.account(profile: profile, service: service)] = token }
    }
}

/// Tokens in a JSON file in the app's own container, excluded from
/// backups: only for builds that can't use the Keychain at all (see
/// `KeychainSecretStore`), never in a properly signed build.
public final class FileTrackerTokenStore: TrackerTokenStore, @unchecked Sendable {
    let url: URL
    private let lock = NSLock()

    public init(url: URL) { self.url = url }

    public static func appDefault() -> FileTrackerTokenStore? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return FileTrackerTokenStore(url: dir.appendingPathComponent("tracker-tokens.json"))
    }

    private func load() -> [String: TrackerToken] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Lossy<TrackerToken>].self, from: data))?.compactMapValues(\.value) ?? [:]
    }

    public func token(profile: UUID, service: TrackerService) -> TrackerToken? {
        lock.withLock { load()[Self.account(profile: profile, service: service)] }
    }

    public func setToken(_ token: TrackerToken?, profile: UUID, service: TrackerService) {
        lock.withLock {
            var all = load()
            let key = Self.account(profile: profile, service: service)
            guard all[key] != token else { return }
            all[key] = token
            if all.isEmpty {
                try? FileManager.default.removeItem(at: url)
                return
            }
            guard let data = try? JSONEncoder().encode(all) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try data.write(to: url, options: [.atomic, .completeFileProtection])
            } catch {
                try? data.write(to: url, options: [.atomic])
            }
            var target = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? target.setResourceValues(values)
        }
    }
}

#if canImport(Security)
/// The Keychain store every build uses. Same write pattern as
/// `KeychainSecretStore`: update in place, add when missing, fall back to
/// a file only when the build has no Keychain access.
public final class KeychainTrackerTokenStore: TrackerTokenStore, KeychainStatusReporting, @unchecked Sendable {
    let service: String
    let fallback: TrackerTokenStore?
    private let lock = NSLock()
    private var _lastStatus: Int32?
    public var lastStatus: Int32? { lock.withLock { _lastStatus } }

    public init(service: String = "com.rustedimac.MangaReader.trackers",
                fallback: TrackerTokenStore? = FileTrackerTokenStore.appDefault()) {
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

    public func token(profile: UUID, service tracker: TrackerService) -> TrackerToken? {
        var q = query(Self.account(profile: profile, service: tracker))
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data,
           let token = try? JSONDecoder().decode(TrackerToken.self, from: data) {
            return token
        }
        return fallback?.token(profile: profile, service: tracker)
    }

    public func setToken(_ token: TrackerToken?, profile: UUID, service tracker: TrackerService) {
        let account = Self.account(profile: profile, service: tracker)
        guard let token, let data = try? JSONEncoder().encode(token) else {
            _ = record(SecItemDelete(query(account) as CFDictionary))
            fallback?.setToken(nil, profile: profile, service: tracker)
            return
        }
        // This device only: a tracker sign-in never goes to iCloud Keychain
        // or another device's backup.
        let attributes: [String: Any] = [kSecValueData as String: data,
                                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = record(SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary))
        if status == errSecItemNotFound {
            var q = query(account)
            q.merge(attributes) { $1 }
            status = record(SecItemAdd(q as CFDictionary, nil))
        }
        if status == errSecSuccess {
            fallback?.setToken(nil, profile: profile, service: tracker)
        } else if KeychainSecretStore.usesFallback(status), let fallback {
            fallback.setToken(token, profile: profile, service: tracker)
            if fallback.token(profile: profile, service: tracker) == token { _ = record(errSecSuccess) }
        }
    }
}
#endif

// MARK: Accounts, links and the push queue (not secret)

/// One profile's tracker data: who is signed in, which series are linked
/// to which entries, and pushes waiting to go out.
public struct TrackerProfileData: Codable, Hashable, Sendable {
    /// Keyed by `TrackerService.rawValue`.
    public var accounts: [String: TrackerAccount]
    /// Keyed by `SeriesRef.storageKey`, then `TrackerService.rawValue`.
    public var links: [String: [String: TrackerLink]]
    public var pending: [TrackerPush]
    /// "Update progress automatically". Nil = on.
    public var autoUpdate: Bool?

    public init(accounts: [String: TrackerAccount] = [:], links: [String: [String: TrackerLink]] = [:],
                pending: [TrackerPush] = [], autoUpdate: Bool? = nil) {
        self.accounts = accounts
        self.links = links
        self.pending = pending
        self.autoUpdate = autoUpdate
    }

    private enum CodingKeys: String, CodingKey { case accounts, links, pending, autoUpdate }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accounts = c.tolerantDictionary(.accounts)
        // One unreadable link loses only that link.
        let raw: [String: [String: Lossy<TrackerLink>]] = c.tolerant(.links, default: [:])
        links = raw.mapValues { $0.compactMapValues(\.value) }.filter { !$0.value.isEmpty }
        pending = c.tolerantArray(.pending)
        autoUpdate = c.tolerant(.autoUpdate)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(accounts, forKey: .accounts)
        try c.encode(links, forKey: .links)
        try c.encode(pending, forKey: .pending)
        try c.encodeIfPresent(autoUpdate, forKey: .autoUpdate)
    }
}

/// Every profile's `TrackerProfileData`, in UserDefaults next to (not in)
/// `AppState`. Device-local: not in iCloud sync or backups yet.
public final class TrackerStore: @unchecked Sendable {
    public static let key = "mangareader.trackers.v1"
    /// Queued pushes kept per profile.
    public static let pendingLimit = 100

    private let backing: KeyValueStore
    private let lock = NSLock()
    private var cache: [String: TrackerProfileData]?

    public init(backing: KeyValueStore) {
        self.backing = backing
    }

    public func data(profile: UUID) -> TrackerProfileData {
        lock.withLock { load()[profile.uuidString] ?? TrackerProfileData() }
    }

    public func update(profile: UUID, _ body: (inout TrackerProfileData) -> Void) {
        lock.withLock {
            var all = load()
            var data = all[profile.uuidString] ?? TrackerProfileData()
            body(&data)
            if data.pending.count > Self.pendingLimit {
                data.pending.removeFirst(data.pending.count - Self.pendingLimit)
            }
            all[profile.uuidString] = data == TrackerProfileData() ? nil : data
            cache = all
            backing.set(all.isEmpty ? nil : try? JSONEncoder().encode(all), forKey: Self.key)
        }
    }

    /// Forgets a removed profile's accounts, links and queue.
    public func remove(profile: UUID) {
        lock.withLock {
            var all = load()
            guard all.removeValue(forKey: profile.uuidString) != nil else { return }
            cache = all
            backing.set(all.isEmpty ? nil : try? JSONEncoder().encode(all), forKey: Self.key)
        }
    }

    /// Forgets a removed server's links and queued pushes, for every
    /// profile. Sign-ins stay.
    public func removeServer(_ id: UUID) {
        lock.withLock {
            let all = load(), prefix = id.uuidString + "|"
            let kept = all.mapValues { data in
                var data = data
                data.links = data.links.filter { !$0.key.hasPrefix(prefix) }
                data.pending.removeAll { $0.seriesKey.hasPrefix(prefix) }
                return data
            }.filter { $0.value != TrackerProfileData() }
            guard kept != all else { return }
            cache = kept
            backing.set(kept.isEmpty ? nil : try? JSONEncoder().encode(kept), forKey: Self.key)
        }
    }

    private func load() -> [String: TrackerProfileData] {
        if let cache { return cache }
        let decoded = backing.data(forKey: Self.key).map(Self.decode) ?? [:]
        cache = decoded
        return decoded
    }

    /// One unreadable profile loses only that profile's tracker data.
    static func decode(_ data: Data) -> [String: TrackerProfileData] {
        ((try? JSONDecoder().decode([String: Lossy<TrackerProfileData>].self, from: data)) ?? [:]).compactMapValues(\.value)
    }
}

public extension TrackerProfileData {
    func links(for ref: SeriesRef) -> [TrackerService: TrackerLink] {
        var result: [TrackerService: TrackerLink] = [:]
        for (key, link) in links[ref.storageKey] ?? [:] {
            if let s = TrackerService(rawValue: key) { result[s] = link }
        }
        return result
    }

    mutating func setLink(_ link: TrackerLink?, service: TrackerService, for ref: SeriesRef) {
        var forSeries = links[ref.storageKey] ?? [:]
        forSeries[service.rawValue] = link
        links[ref.storageKey] = forSeries.isEmpty ? nil : forSeries
        if link == nil { pending.removeAll { $0.service == service && $0.seriesKey == ref.storageKey } }
    }

    /// Hide Activity: what waits for `ref` isn't sent any more. Its links stay.
    mutating func forgetPending(for ref: SeriesRef) {
        pending.removeAll { $0.seriesKey == ref.storageKey }
    }

    /// Queues a push, replacing any older one for the same series and
    /// service (the newer target is at least as far along, or the person
    /// relinked). Books are one by one, so the older push's stay on it.
    mutating func queue(_ push: TrackerPush) {
        var push = push
        for old in pending where old.service == push.service && old.seriesKey == push.seriesKey && old.mediaID == push.mediaID {
            push.target.chapters = push.target.chapters ?? old.target.chapters
            push.target.volumes = push.target.volumes ?? old.target.volumes
            push.target.stars = push.target.stars ?? old.target.stars
            guard let books = old.target.books else { continue }
            push.target.books = Set(books).union(push.target.books ?? []).sorted()
        }
        pending.removeAll { $0.service == push.service && $0.seriesKey == push.seriesKey }
        pending.append(push)
    }

    /// A rating taken back before it went out.
    mutating func forgetStars(for ref: SeriesRef) {
        for i in pending.indices where pending[i].seriesKey == ref.storageKey { pending[i].target.stars = nil }
        pending.removeAll { $0.seriesKey == ref.storageKey && $0.target.isEmpty }
    }

    /// Takes a push off the queue once the tracker has it, unless a newer
    /// one replaced it meanwhile.
    mutating func clear(_ push: TrackerPush) {
        pending.removeAll { $0.service == push.service && $0.seriesKey == push.seriesKey && $0.at <= push.at }
    }

    /// Signed in and the token still works, as far as the app knows.
    func isActive(_ service: TrackerService) -> Bool {
        accounts[service.rawValue].map { !$0.needsSignIn } ?? false
    }

    var updatesAutomatically: Bool { autoUpdate ?? true }

    /// Signs out of one service: the account and its queued pushes go,
    /// links stay (signing back in picks them up again).
    mutating func signOut(_ service: TrackerService) {
        accounts[service.rawValue] = nil
        pending.removeAll { $0.service == service }
    }
}
