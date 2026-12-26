import XCTest
@testable import MangaCore

final class ProfilePINTests: XCTestCase {
    func testValidation() {
        XCTAssertTrue(ProfilePIN.isValid("0000"))
        XCTAssertTrue(ProfilePIN.isValid("1234"))
        XCTAssertFalse(ProfilePIN.isValid("123"))
        XCTAssertFalse(ProfilePIN.isValid("12345"))
        XCTAssertFalse(ProfilePIN.isValid("12a4"))
        XCTAssertFalse(ProfilePIN.isValid("١٢٣٤"), "non-ASCII digits are rejected")
        XCTAssertNil(ProfilePIN.makeRecord("12"))
    }

    func testHashVerifiesAndNeverStoresThePIN() throws {
        let record = try XCTUnwrap(ProfilePIN.makeRecord("4821", iterations: 1000))
        XCTAssertTrue(ProfilePIN.verify("4821", against: record))
        XCTAssertFalse(ProfilePIN.verify("4822", against: record))
        XCTAssertFalse(ProfilePIN.verify("482", against: record))
        XCTAssertEqual(record.hash.count, 32)
        XCTAssertEqual(record.salt.count, 16)
        let json = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
        XCTAssertFalse(json.contains("4821"))
    }

    func testSaltsDiffer() throws {
        let a = try XCTUnwrap(ProfilePIN.makeRecord("1111", iterations: 1000))
        let b = try XCTUnwrap(ProfilePIN.makeRecord("1111", iterations: 1000))
        XCTAssertNotEqual(a.salt, b.salt)
        XCTAssertNotEqual(a.hash, b.hash)
    }

    func testKnownVector() throws {
        // Published PBKDF2-HMAC-SHA256 test vector: "password", "salt", 1 iteration.
        let derived = try XCTUnwrap(ProfilePIN.derive("password", salt: Data("salt".utf8), iterations: 1))
        XCTAssertEqual(derived.map { String(format: "%02x", $0) }.joined(),
                       "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
    }

    func testDefaultIterationsVerify() throws {
        let record = try XCTUnwrap(ProfilePIN.makeRecord("9090"))
        XCTAssertEqual(record.iterations, ProfilePIN.defaultIterations)
        XCTAssertTrue(ProfilePIN.verify("9090", against: record))
    }

    func testStore() {
        let store = InMemoryPINStore()
        let p = UUID()
        XCTAssertFalse(store.hasPIN(profile: p))
        XCTAssertFalse(store.verify("1111", profile: p))
        XCTAssertFalse(store.setPIN("abc", profile: p, iterations: 10))
        XCTAssertTrue(store.setPIN("1111", profile: p, iterations: 10))
        XCTAssertTrue(store.hasPIN(profile: p))
        XCTAssertTrue(store.verify("1111", profile: p))
        XCTAssertFalse(store.verify("2222", profile: p))
        store.setPIN(nil, profile: p)
        XCTAssertFalse(store.hasPIN(profile: p))
    }

    func testLimiterLocksOutAndBacksOff() {
        var limiter = PINAttemptLimiter()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        for _ in 0..<4 { limiter.recordFailure(now: t0) }
        XCTAssertNil(limiter.lockoutRemaining(now: t0))
        limiter.recordFailure(now: t0)
        XCTAssertEqual(limiter.lockoutRemaining(now: t0), 30)
        XCTAssertNil(limiter.lockoutRemaining(now: t0.addingTimeInterval(31)))
        limiter.recordFailure(now: t0)
        XCTAssertEqual(limiter.lockoutRemaining(now: t0), 60)
        for _ in 0..<20 { limiter.recordFailure(now: t0) }
        XCTAssertEqual(limiter.lockoutRemaining(now: t0), PINAttemptLimiter.maxLockout)
        limiter.recordSuccess()
        XCTAssertNil(limiter.lockoutRemaining(now: t0))
        XCTAssertEqual(limiter.failures, 0)
    }

    func testEntry() {
        var e = PINEntry()
        e.append(1); e.append(2); e.deleteLast(); e.append(3)
        XCTAssertEqual(e.digits, "13")
        e.append(10)
        XCTAssertEqual(e.digits, "13")
        e.append(4); e.append(5); e.append(6)
        XCTAssertEqual(e.digits, "1345")
        XCTAssertTrue(e.isComplete)
        e.clear()
        XCTAssertEqual(e.digits, "")
        e.deleteLast()
        XCTAssertEqual(e.digits, "")
    }

    func testLocks() {
        let store = InMemoryPINStore()
        let me = UUID(), kid = UUID()
        var locks = ProfileLocks()
        let t0 = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(locks.isUnlocked(me, store: store), "no parental PIN, nothing to unlock")

        store.setParentalPIN("1111", iterations: 10)
        XCTAssertFalse(locks.isUnlocked(me, store: store))
        XCTAssertFalse(locks.isUnlocked(kid, store: store), "one PIN covers every profile")
        XCTAssertEqual(locks.attempt("3333", opening: me, store: store, now: t0), .wrong(triesLeft: 4))
        XCTAssertEqual(locks.attempt("1111", opening: me, store: store, now: t0), .unlocked(me))
        XCTAssertTrue(locks.isUnlocked(me, store: store))
        XCTAssertFalse(locks.isUnlocked(kid, store: store), "opening one profile doesn't open the others")
        XCTAssertEqual(locks.attempt("1111", store: store, now: t0), .unlocked(ParentalPIN.id))

        locks.lockAll()
        XCTAssertFalse(locks.isUnlocked(me, store: store))

        for _ in 0..<4 { _ = locks.attempt("0000", opening: me, store: store, now: t0) }
        XCTAssertEqual(locks.attempt("0000", opening: me, store: store, now: t0), .lockedOut(seconds: 30))
        XCTAssertEqual(locks.attempt("1111", opening: me, store: store, now: t0.addingTimeInterval(10)),
                       .lockedOut(seconds: 20), "even the right PIN waits out a lockout")
        XCTAssertEqual(locks.attempt("1111", opening: me, store: store, now: t0.addingTimeInterval(31)), .unlocked(me))
    }

    /// Older builds kept one PIN per profile; the preferred one (or the first)
    /// becomes the parental PIN and the old ones stop working.
    func testLegacyProfilePINsBecomeTheParentalPIN() {
        let store = InMemoryPINStore()
        let me = UUID(), kid = UUID(), other = UUID()
        store.setPIN("3333", profile: kid, iterations: 10)
        store.setPIN("1111", profile: me, iterations: 10)
        XCTAssertEqual(ParentalPIN.adoptLegacyPINs(profiles: [kid, me, other], preferred: [me], store: store), me)
        XCTAssertTrue(store.verifyParental("1111"))
        XCTAssertFalse(store.verifyParental("3333"))
        XCTAssertFalse(store.hasPIN(profile: me))
        XCTAssertFalse(store.hasPIN(profile: kid))

        // Without a preference, the first profile in order wins.
        let plain = InMemoryPINStore()
        plain.setPIN("3333", profile: kid, iterations: 10)
        plain.setPIN("1111", profile: me, iterations: 10)
        XCTAssertEqual(ParentalPIN.adoptLegacyPINs(profiles: [kid, me], store: plain), kid)
        XCTAssertTrue(plain.verifyParental("3333"))

        // An existing parental PIN is kept; leftovers are still removed.
        let set = InMemoryPINStore()
        set.setParentalPIN("5555", iterations: 10)
        set.setPIN("1111", profile: me, iterations: 10)
        ParentalPIN.adoptLegacyPINs(profiles: [me], store: set)
        XCTAssertTrue(set.verifyParental("5555"))
        XCTAssertFalse(set.hasPIN(profile: me))

        // Nothing to do.
        XCTAssertNil(ParentalPIN.adoptLegacyPINs(profiles: [me], store: InMemoryPINStore()))
    }

    func testLockingBumpsTheGeneration() {
        var locks = ProfileLocks()
        let start = locks.generation
        locks.markUnlocked(UUID())
        XCTAssertEqual(locks.generation, start, "unlocking doesn't close open visits")
        locks.lock(UUID())
        XCTAssertEqual(locks.generation, start + 1)
        locks.lockAll()
        XCTAssertEqual(locks.generation, start + 2)
    }

    /// Content & PIN and the other settings gates ask on every visit, even
    /// when the profile was unlocked this session.
    func testVisitAsksEveryTimeEvenWhenTheSessionIsUnlocked() {
        let store = InMemoryPINStore()
        let me = UUID()
        store.setParentalPIN("1111", iterations: 10)
        var locks = ProfileLocks()
        XCTAssertEqual(locks.attempt("1111", opening: me, store: store), .unlocked(me))
        XCTAssertTrue(locks.isUnlocked(me, store: store), "the profile opened with its PIN")

        var visit = PINVisit()
        visit.refresh(hasPIN: true, generation: locks.generation)
        XCTAssertFalse(visit.isOpen(hasPIN: true, generation: locks.generation),
                       "a session unlock doesn't open the settings")
        visit.open(generation: locks.generation)
        XCTAssertTrue(visit.isOpen(hasPIN: true, generation: locks.generation))

        // The next visit is a new screen: it asks again.
        XCTAssertFalse(PINVisit().isOpen(hasPIN: true, generation: locks.generation))

        // Going to the background closes the open screen too.
        locks.lockAll()
        XCTAssertFalse(visit.isOpen(hasPIN: true, generation: locks.generation))
    }

    func testSettingAPINDuringAVisitKeepsItOpen() {
        var locks = ProfileLocks()
        var visit = PINVisit()
        XCTAssertTrue(visit.isOpen(hasPIN: false, generation: locks.generation), "no PIN, nothing to ask")
        visit.refresh(hasPIN: false, generation: locks.generation)
        // PIN set on this screen: it stays open for the person who set it.
        XCTAssertTrue(visit.isOpen(hasPIN: true, generation: locks.generation))

        // Removed (which locks the profile), then set again on the same screen.
        locks.lock(UUID())
        visit.refresh(hasPIN: false, generation: locks.generation)
        XCTAssertTrue(visit.isOpen(hasPIN: true, generation: locks.generation))

        // A visit that started with a PIN doesn't open just because one exists.
        var other = PINVisit()
        other.refresh(hasPIN: true, generation: locks.generation)
        XCTAssertFalse(other.isOpen(hasPIN: true, generation: locks.generation))
    }

    func testAPINThatCannotBeReadStillLocks() {
        let store = UnreadablePINStore()
        let me = UUID()
        store.pins.setParentalPIN("1111", iterations: 10)
        store.unreadable = [ParentalPIN.id]
        var locks = ProfileLocks()
        XCTAssertTrue(store.hasParentalPIN)
        XCTAssertFalse(locks.isUnlocked(me, store: store))
        XCTAssertNotEqual(locks.attempt("1111", opening: me, store: store), .unlocked(me))
        store.unreadable = []
        XCTAssertEqual(locks.attempt("1111", opening: me, store: store), .unlocked(me))

        store.pins.setParentalPIN(nil)
        XCTAssertTrue(ProfileLocks().isUnlocked(me, store: store), "no PIN, nothing to unlock")
    }

    func testAnOldPINNeverReplacesOneThatCannotBeRead() {
        let store = UnreadablePINStore()
        let me = UUID()
        store.pins.setParentalPIN("5555", iterations: 10)
        store.pins.setPIN("1111", profile: me, iterations: 10)
        store.unreadable = [ParentalPIN.id]
        XCTAssertNil(ParentalPIN.adoptLegacyPINs(profiles: [me], store: store))
        XCTAssertTrue(store.hasPIN(profile: me), "kept: it wasn't carried over")
        store.unreadable = []
        XCTAssertTrue(store.verifyParental("5555"))
    }

    #if canImport(Security)
    func testOnlyAMissingItemOrNoKeychainMeansNoPIN() {
        XCTAssertTrue(KeychainPINStore.meansNoPIN(errSecItemNotFound))
        XCTAssertTrue(KeychainPINStore.meansNoPIN(errSecMissingEntitlement))
        XCTAssertTrue(KeychainPINStore.meansNoPIN(errSecNotAvailable))
        XCTAssertFalse(KeychainPINStore.meansNoPIN(errSecInteractionNotAllowed))
        XCTAssertFalse(KeychainPINStore.meansNoPIN(errSecAuthFailed))
        XCTAssertFalse(KeychainPINStore.meansNoPIN(errSecSuccess))
    }
    #endif
}

/// A Keychain that can't return some saved PINs right now.
private final class UnreadablePINStore: PINStore, @unchecked Sendable {
    let pins = InMemoryPINStore()
    var unreadable: Set<UUID> = []

    func hasPIN(profile: UUID) -> Bool { unreadable.contains(profile) || pins.hasPIN(profile: profile) }
    func record(profile: UUID) -> PINRecord? { unreadable.contains(profile) ? nil : pins.record(profile: profile) }
    func setRecord(_ record: PINRecord?, profile: UUID) -> Bool { pins.setRecord(record, profile: profile) }
    func attemptLimiter() -> PINAttemptLimiter? { pins.attemptLimiter() }
    func setAttemptLimiter(_ limiter: PINAttemptLimiter?) -> Bool { pins.setAttemptLimiter(limiter) }
}
