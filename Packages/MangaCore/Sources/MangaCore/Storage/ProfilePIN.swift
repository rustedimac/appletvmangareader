import Foundation
#if canImport(CommonCrypto)
import CommonCrypto
#endif
#if canImport(Security)
import Security
#endif

/// How a PIN is entered.
///
/// - `digits`: four digits on the on-screen number pad (the default).
/// - `buttons`: a "blind" sequence of 6 to 10 remote presses (Up, Down,
///   Left, Right, center click). Nothing on screen shows which button was
///   pressed, so someone watching the TV can't read it the way they can
///   follow the highlight across the number pad.
public enum PINKind: String, Codable, Hashable, Sendable, CaseIterable {
    case digits
    case buttons

    /// Anything unreadable (a value from a newer build) is a number PIN,
    /// like every record saved before there was a choice.
    public init(from decoder: Decoder) throws {
        let raw = try? decoder.singleValueContainer().decode(String.self)
        self = raw.flatMap(PINKind.init(rawValue:)) ?? .digits
    }
}

/// One press of a button PIN. The raw value is its letter in the sequence
/// string that gets hashed ("ULSDDR"); the string itself is never stored.
public enum PINButton: Character, Hashable, Sendable, CaseIterable {
    case up = "U"
    case down = "D"
    case left = "L"
    case right = "R"
    case select = "S"
}

/// A salted PBKDF2-SHA256 hash of the PIN. The PIN itself (digits or button
/// sequence) is never stored. Kept in the Keychain (`KeychainPINStore`),
/// never in `AppState`, iCloud or a backup.
public struct PINRecord: Codable, Hashable, Sendable {
    public var salt: Data
    public var hash: Data
    public var iterations: Int
    /// Which entry screen to show. Records from before button PINs have no
    /// `kind` and decode as `.digits`.
    public var kind: PINKind
    /// How many presses a button PIN has, so entry can finish by itself
    /// after the last one. Nil for a number PIN (always four digits).
    public var length: Int?

    public init(salt: Data, hash: Data, iterations: Int, kind: PINKind = .digits, length: Int? = nil) {
        self.salt = salt
        self.hash = hash
        self.iterations = iterations
        self.kind = kind
        self.length = length
    }

    enum CodingKeys: String, CodingKey { case salt, hash, iterations, kind, length }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        salt = try c.decode(Data.self, forKey: .salt)
        hash = try c.decode(Data.self, forKey: .hash)
        iterations = try c.decode(Int.self, forKey: .iterations)
        kind = (try? c.decodeIfPresent(PINKind.self, forKey: .kind)) ?? .digits
        length = kind == .buttons ? try? c.decodeIfPresent(Int.self, forKey: .length) : nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(salt, forKey: .salt)
        try c.encode(hash, forKey: .hash)
        try c.encode(iterations, forKey: .iterations)
        // A number PIN keeps the exact shape older builds wrote and read.
        if kind != .digits {
            try c.encode(kind, forKey: .kind)
            try c.encodeIfPresent(length, forKey: .length)
        }
    }
}

public enum ProfilePIN {
    public static let length = 4
    /// About 40 ms on an Apple TV. A 4-digit PIN can't resist an offline
    /// search however slow the hash, so the real protection is the
    /// Keychain plus the attempt limit; the hash keeps the PIN out of
    /// backups and logs.
    public static let defaultIterations = 100_000

    /// A button PIN is 6 to 10 presses: five buttons give 15,625 sequences
    /// at 6 presses (a 4-digit PIN has 10,000) and 9,765,625 at 10.
    public static let buttonLengths = 6...10
    public static let defaultButtonLength = 6

    /// How many different button PINs there are at this length.
    public static func buttonCombinations(length: Int) -> Int {
        (0..<max(0, length)).reduce(1) { n, _ in n * PINButton.allCases.count }
    }

    /// Digits: exactly four ASCII digits. Buttons: 6 to 10 of U, D, L, R, S.
    public static func isValid(_ pin: String, kind: PINKind = .digits) -> Bool {
        switch kind {
        case .digits:
            return pin.count == length && pin.allSatisfy { $0.isASCII && $0.isNumber }
        case .buttons:
            return buttonLengths.contains(pin.count) && pin.allSatisfy { PINButton(rawValue: $0) != nil }
        }
    }

    public static func makeRecord(_ pin: String, kind: PINKind = .digits, iterations: Int = defaultIterations,
                                  salt: Data? = nil) -> PINRecord? {
        guard isValid(pin, kind: kind) else { return nil }
        let salt = salt ?? randomSalt()
        guard let hash = derive(hashInput(pin, kind: kind), salt: salt, iterations: iterations) else { return nil }
        return PINRecord(salt: salt, hash: hash, iterations: iterations, kind: kind,
                         length: kind == .buttons ? pin.count : nil)
    }

    /// Checks `pin` against a record of either kind. An entry of the other
    /// kind (digits against a button PIN) never matches.
    public static func verify(_ pin: String, against record: PINRecord) -> Bool {
        guard isValid(pin, kind: record.kind),
              let hash = derive(hashInput(pin, kind: record.kind), salt: record.salt, iterations: record.iterations),
              hash.count == record.hash.count else { return false }
        // Constant-time comparison.
        var diff: UInt8 = 0
        for (a, b) in zip(hash, record.hash) { diff |= a ^ b }
        return diff == 0
    }

    /// What goes into the hash. Digits hash as they always did, so PINs set
    /// by older builds keep working; a button sequence gets its own prefix.
    static func hashInput(_ pin: String, kind: PINKind) -> String {
        kind == .buttons ? "buttons:" + pin : pin
    }

    static func randomSalt() -> Data {
        var rng = SystemRandomNumberGenerator()
        return Data((0..<16).map { _ in UInt8.random(in: .min ... .max, using: &rng) })
    }

    static func derive(_ pin: String, salt: Data, iterations: Int) -> Data? {
        #if canImport(CommonCrypto)
        guard iterations > 0 else { return nil }
        let password = Array(pin.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { saltBytes -> Int32 in
            password.withUnsafeBufferPointer { pw -> Int32 in
                pw.baseAddress!.withMemoryRebound(to: Int8.self, capacity: password.count) { pwPtr in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pwPtr, password.count,
                                         saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations),
                                         &derived, derived.count)
                }
            }
        }
        return Int(status) == Int(kCCSuccess) ? Data(derived) : nil
        #else
        return nil
        #endif
    }
}

/// Wrong-PIN throttling: five free tries, then a lockout that starts at
/// 30 seconds and doubles with each further miss, up to 15 minutes.
///
/// Saved in the `PINStore` beside the parental PIN (the Keychain on a real
/// device), so force-quitting the app doesn't hand out five fresh tries.
public struct PINAttemptLimiter: Codable, Hashable, Sendable {
    public static let freeAttempts = 5
    public static let firstLockout: TimeInterval = 30
    public static let maxLockout: TimeInterval = 15 * 60

    public private(set) var failures = 0
    public private(set) var lockedUntil: Date?

    public init() {}

    init(failures: Int, lockedUntil: Date?) {
        self.failures = max(0, failures)
        self.lockedUntil = lockedUntil
    }

    enum CodingKeys: String, CodingKey { case failures, lockedUntil }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        failures = max(0, (try? c.decodeIfPresent(Int.self, forKey: .failures)) ?? 0)
        lockedUntil = (try? c.decodeIfPresent(Date.self, forKey: .lockedUntil)) ?? nil
    }

    /// True when there's nothing worth saving (no misses since the last
    /// right PIN).
    public var isClear: Bool { failures == 0 && lockedUntil == nil }

    /// Seconds left before another try is allowed, or nil if allowed now.
    public func lockoutRemaining(now: Date = Date()) -> TimeInterval? {
        guard let lockedUntil, lockedUntil > now else { return nil }
        return lockedUntil.timeIntervalSince(now)
    }

    public mutating func recordFailure(now: Date = Date()) {
        failures += 1
        guard failures >= Self.freeAttempts else { return }
        let doublings = Double(failures - Self.freeAttempts)
        let delay = min(Self.firstLockout * pow(2, doublings), Self.maxLockout)
        lockedUntil = now.addingTimeInterval(delay)
    }

    public mutating func recordSuccess() {
        failures = 0
        lockedUntil = nil
    }

    /// The stricter of this and `other`: the most misses and the latest
    /// lockout end. Used when the last save failed, so a Keychain that
    /// can't be written never gives tries back.
    ///
    /// A lockout can never be longer than `maxLockout`, so one that ends
    /// further out than that (the clock was set back) is cut to
    /// `maxLockout` from `now` instead of locking for hours.
    public func merged(with other: PINAttemptLimiter?, now: Date = Date()) -> PINAttemptLimiter {
        var out = self
        if let other {
            out.failures = max(failures, other.failures)
            switch (lockedUntil, other.lockedUntil) {
            case let (a?, b?): out.lockedUntil = max(a, b)
            case let (nil, b): out.lockedUntil = b
            default: break
            }
        }
        let latest = now.addingTimeInterval(Self.maxLockout)
        if let until = out.lockedUntil, until > latest { out.lockedUntil = latest }
        return out
    }
}

/// The four-digit entry field behind the on-screen keypad.
public struct PINEntry: Hashable, Sendable {
    public private(set) var digits = ""

    public init() {}

    public var isComplete: Bool { digits.count == ProfilePIN.length }

    public mutating func append(_ digit: Int) {
        guard (0...9).contains(digit), !isComplete else { return }
        digits.append(String(digit))
    }

    public mutating func deleteLast() {
        if !digits.isEmpty { digits.removeLast() }
    }

    public mutating func clear() { digits = "" }
}

/// The entry behind the blind button PIN screen: how many presses are in,
/// never shown as anything but a count. It is full after `slots` presses
/// (the stored PIN's length, or the length picked when choosing one).
///
/// One click must be one press: a press that arrives within `debounce` of
/// the one before is a bounce (or the same click reported twice) and is
/// dropped. Holding a button counts once, because only the press going
/// down is fed in, never the repeat.
public struct ButtonPINEntry: Hashable, Sendable {
    public static let debounce: TimeInterval = 0.08

    public let slots: Int
    public private(set) var sequence = ""
    private var lastPressAt: TimeInterval?

    public init(slots: Int) {
        self.slots = min(max(slots, 1), ProfilePIN.buttonLengths.upperBound)
    }

    public var count: Int { sequence.count }
    public var isComplete: Bool { count >= slots }

    /// Adds a press made at `time` (any steady clock, in seconds). Returns
    /// false when it was dropped as a bounce or the entry is already full.
    @discardableResult
    public mutating func append(_ button: PINButton, at time: TimeInterval) -> Bool {
        if let last = lastPressAt, time - last < Self.debounce, time >= last { return false }
        guard !isComplete else { return false }
        lastPressAt = time
        sequence.append(button.rawValue)
        return true
    }

    /// Takes back the last press (Back on the remote, John 2026-12-08).
    /// The next press is never dropped as a bounce of the one taken back.
    public mutating func deleteLast() {
        if !sequence.isEmpty { sequence.removeLast() }
        lastPressAt = nil
    }

    public mutating func clear() {
        sequence = ""
        lastPressAt = nil
    }
}

/// Stores each profile's `PINRecord`, and the wrong-PIN count that goes
/// with the parental PIN.
public protocol PINStore: AnyObject, Sendable {
    func record(profile: UUID) -> PINRecord?
    /// Whether a PIN is set. A PIN that can't be read counts as set.
    func hasPIN(profile: UUID) -> Bool
    /// Returns false when it couldn't be saved; the old record is kept then.
    @discardableResult
    func setRecord(_ record: PINRecord?, profile: UUID) -> Bool
    /// The saved wrong-PIN throttle, or nil when there's none.
    func attemptLimiter() -> PINAttemptLimiter?
    /// Saves the throttle; nil (or a clear one) removes it. Returns false
    /// when it couldn't be saved.
    @discardableResult
    func setAttemptLimiter(_ limiter: PINAttemptLimiter?) -> Bool
}

public extension PINStore {
    func hasPIN(profile: UUID) -> Bool { record(profile: profile) != nil }

    /// Sets or (with nil) removes a profile's PIN. Returns false for a PIN
    /// that isn't valid for its kind (four digits, or 6 to 10 presses), or
    /// one that couldn't be saved (the old PIN still applies then).
    @discardableResult
    func setPIN(_ pin: String?, kind: PINKind = .digits, profile: UUID,
                iterations: Int = ProfilePIN.defaultIterations) -> Bool {
        guard let pin else { return setRecord(nil, profile: profile) }
        guard let record = ProfilePIN.makeRecord(pin, kind: kind, iterations: iterations) else { return false }
        return setRecord(record, profile: profile)
    }

    func verify(_ pin: String, profile: UUID) -> Bool {
        guard let record = record(profile: profile) else { return false }
        return ProfilePIN.verify(pin, against: record)
    }
}

/// The one parental-control PIN for the whole Apple TV. It isn't a profile
/// or account PIN and there's no admin: once set, every profile (and every
/// Apple TV user) asks for this same PIN to change content settings,
/// libraries, servers, profiles or sync, and to open a profile that has
/// "Ask for PIN to Open" on. Stored in a `PINStore` under `id`.
public enum ParentalPIN {
    /// The store key for the parental PIN (never a real profile's id).
    public static let id = UUID(uuidString: "0A4E4741-1000-4000-8000-504152454E54")!

    /// Builds before the parental PIN kept one PIN per profile. When there's
    /// no parental PIN yet, the first old one found becomes it (profiles in
    /// `preferred` first, then `profiles` in order), and every old one is
    /// removed so it can't open anything any more. Returns the profile whose
    /// PIN was carried over, or nil when there was nothing to do.
    @discardableResult
    public static func adoptLegacyPINs(profiles: [UUID], preferred: [UUID] = [], store: PINStore) -> UUID? {
        let order = preferred.filter(profiles.contains) + profiles.filter { !preferred.contains($0) }
        let found = order.first { store.record(profile: $0) != nil }
        if !store.hasParentalPIN, let found, let record = store.record(profile: found) {
            store.setRecord(record, profile: id)
        }
        // An old PIN goes only once it's carried over, so a failed save
        // never leaves no PIN at all.
        guard store.record(profile: id) != nil else { return nil }
        for profile in profiles where store.record(profile: profile) != nil {
            store.setRecord(nil, profile: profile)
        }
        return found
    }
}

public extension PINStore {
    var hasParentalPIN: Bool { hasPIN(profile: ParentalPIN.id) }

    /// How the parental PIN is entered: the number pad unless a button PIN
    /// was chosen when it was set. `.digits` when there's no PIN.
    var parentalPINKind: PINKind { record(profile: ParentalPIN.id)?.kind ?? .digits }

    /// How many presses (or digits) the parental PIN has.
    var parentalPINLength: Int {
        guard let record = record(profile: ParentalPIN.id), record.kind == .buttons else { return ProfilePIN.length }
        return record.length.map { min(max($0, ProfilePIN.buttonLengths.lowerBound), ProfilePIN.buttonLengths.upperBound) }
            ?? ProfilePIN.buttonLengths.upperBound
    }

    /// Sets or (with nil) removes the parental PIN.
    @discardableResult
    func setParentalPIN(_ pin: String?, kind: PINKind = .digits,
                        iterations: Int = ProfilePIN.defaultIterations) -> Bool {
        guard setPIN(pin, kind: kind, profile: ParentalPIN.id, iterations: iterations) else { return false }
        // Setting or removing the PIN is only reachable past the PIN gate or
        // the forgotten-PIN server login, so the old misses no longer count.
        setAttemptLimiter(nil)
        return true
    }

    func verifyParental(_ pin: String) -> Bool { verify(pin, profile: ParentalPIN.id) }
}

public final class InMemoryPINStore: PINStore, @unchecked Sendable {
    private var values: [UUID: PINRecord] = [:]
    private var limiter: PINAttemptLimiter?
    private let lock = NSLock()

    public init() {}

    public func record(profile: UUID) -> PINRecord? {
        lock.lock(); defer { lock.unlock() }
        return values[profile]
    }

    @discardableResult
    public func setRecord(_ record: PINRecord?, profile: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        values[profile] = record
        return true
    }

    public func attemptLimiter() -> PINAttemptLimiter? {
        lock.lock(); defer { lock.unlock() }
        return limiter
    }

    @discardableResult
    public func setAttemptLimiter(_ limiter: PINAttemptLimiter?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        self.limiter = limiter?.isClear == false ? limiter : nil
        return true
    }
}

#if canImport(Security)
/// PIN hashes in the Keychain. They stay on this Apple TV (`ThisDeviceOnly`)
/// and aren't synced. The parental PIN goes in the user-independent
/// keychain (like shared servers), so every Apple TV user has the same one;
/// old per-profile PINs were per user and are only read to carry them over.
/// The wrong-PIN throttle sits beside the parental PIN, in the same
/// keychain, so it outlives a force-quit and is shared by every user.
public final class KeychainPINStore: PINStore, @unchecked Sendable {
    let service: String
    /// Keychain account of the saved `PINAttemptLimiter`.
    static let attemptsAccount = "parental.attempts"

    public init(service: String = "com.rustedimac.MangaReader.pins") {
        self.service = service
    }

    private func query(_ profile: UUID) -> [String: Any] {
        query(account: profile.uuidString, userIndependent: profile == ParentalPIN.id)
    }

    private func query(account: String, userIndependent: Bool) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        #if os(tvOS)
        if userIndependent { q[kSecUseUserIndependentKeychain as String] = true }
        #endif
        return q
    }

    private func read(_ base: [String: Any]) -> (data: Data?, status: OSStatus) {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        return (status == errSecSuccess ? result as? Data : nil, status)
    }

    @discardableResult
    private func write(_ data: Data?, _ base: [String: Any]) -> Bool {
        guard let data else {
            let deleted = SecItemDelete(base as CFDictionary)
            return deleted == errSecSuccess || deleted == errSecItemNotFound
        }
        // Replaced in place: deleting first and then failing to add would
        // leave no PIN, which unlocks everything.
        let updated = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return true }
        var q = base
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        // An update this keychain won't do (e.g. a query option it only
        // takes for add and delete): replace it the old way, so a PIN
        // change never fails where it used to work.
        if updated != errSecItemNotFound { SecItemDelete(base as CFDictionary) }
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    public func record(profile: UUID) -> PINRecord? {
        guard let data = read(query(profile)).data else { return nil }
        return try? JSONDecoder().decode(PINRecord.self, from: data)
    }

    public func hasPIN(profile: UUID) -> Bool { !Self.meansNoPIN(read(query(profile)).status) }

    /// No such item, or a build the Keychain refuses entirely (it can't
    /// have saved one).
    static func meansNoPIN(_ status: OSStatus) -> Bool {
        status == errSecItemNotFound || KeychainSecretStore.usesFallback(status)
    }

    @discardableResult
    public func setRecord(_ record: PINRecord?, profile: UUID) -> Bool {
        guard let record else { return write(nil, query(profile)) }
        guard let data = try? JSONEncoder().encode(record) else { return false }
        return write(data, query(profile))
    }

    public func attemptLimiter() -> PINAttemptLimiter? {
        guard let data = read(query(account: Self.attemptsAccount, userIndependent: true)).data else { return nil }
        return try? JSONDecoder().decode(PINAttemptLimiter.self, from: data)
    }

    @discardableResult
    public func setAttemptLimiter(_ limiter: PINAttemptLimiter?) -> Bool {
        let keep = limiter?.isClear == false ? limiter : nil
        return write(keep.flatMap { try? JSONEncoder().encode($0) },
              query(account: Self.attemptsAccount, userIndependent: true))
    }
}
#endif
