import XCTest
@testable import MangaCore

/// Audit A-02: the wrong-PIN count and lockout are saved beside the parental
/// PIN, so force-quitting the app (a fresh `ProfileLocks`) doesn't hand out
/// five new tries. The tests that set a PIN need CommonCrypto, so they fail
/// on Linux like the other PIN-hash tests.
final class PINLockoutPersistenceTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testWrongPINsSurviveARelaunch() {
        let store = InMemoryPINStore()
        store.setParentalPIN("1111", iterations: 10)
        var locks = ProfileLocks()
        for _ in 0..<3 { _ = locks.attempt("0000", store: store, now: t0) }
        XCTAssertEqual(store.attemptLimiter()?.failures, 3, "saved on every wrong PIN")

        var relaunched = ProfileLocks()
        XCTAssertEqual(relaunched.attempt("0000", store: store, now: t0), .wrong(triesLeft: 1),
                       "a force-quit doesn't give the tries back")
        XCTAssertEqual(relaunched.attempt("0000", store: store, now: t0), .lockedOut(seconds: 30))
    }

    func testLockoutSurvivesARelaunch() {
        let store = InMemoryPINStore()
        store.setParentalPIN("1111", iterations: 10)
        var locks = ProfileLocks()
        for _ in 0..<5 { _ = locks.attempt("0000", store: store, now: t0) }

        var relaunched = ProfileLocks()
        XCTAssertEqual(relaunched.attempt("1111", store: store, now: t0.addingTimeInterval(10)),
                       .lockedOut(seconds: 20), "even the right PIN waits out a saved lockout")
        XCTAssertEqual(relaunched.attempt("0000", store: store, now: t0.addingTimeInterval(31)),
                       .lockedOut(seconds: 60), "the back-off keeps doubling after a relaunch")
    }

    func testRightPINClearsTheSavedCount() {
        let store = InMemoryPINStore()
        store.setParentalPIN("1111", iterations: 10)
        var locks = ProfileLocks()
        for _ in 0..<4 { _ = locks.attempt("0000", store: store, now: t0) }
        XCTAssertEqual(locks.attempt("1111", store: store, now: t0), .unlocked(ParentalPIN.id))
        XCTAssertNil(store.attemptLimiter())

        var relaunched = ProfileLocks()
        XCTAssertEqual(relaunched.attempt("0000", store: store, now: t0), .wrong(triesLeft: 4))
    }

    /// Setting a new PIN (past the gate, or after the forgotten-PIN server
    /// login) starts the count again, even in the running session.
    func testNewPINClearsTheCount() {
        let store = InMemoryPINStore()
        store.setParentalPIN("1111", iterations: 10)
        var locks = ProfileLocks()
        for _ in 0..<5 { _ = locks.attempt("0000", store: store, now: t0) }
        store.setParentalPIN("2222", iterations: 10)
        XCTAssertNil(store.attemptLimiter())
        XCTAssertEqual(locks.attempt("2222", store: store, now: t0), .unlocked(ParentalPIN.id))
    }

    /// A Keychain that can't be written still throttles for this session.
    func testUnwritableStoreKeepsCountingInMemory() {
        let store = UnwritableLimiterStore()
        store.setParentalPIN("1111", iterations: 10)
        var locks = ProfileLocks()
        for _ in 0..<4 { _ = locks.attempt("0000", store: store, now: t0) }
        XCTAssertEqual(locks.attempt("0000", store: store, now: t0), .lockedOut(seconds: 30))
    }

    func testCodableRoundTripAndTolerantDecode() throws {
        var limiter = PINAttemptLimiter()
        for _ in 0..<6 { limiter.recordFailure(now: t0) }
        let data = try JSONEncoder().encode(limiter)
        XCTAssertEqual(try JSONDecoder().decode(PINAttemptLimiter.self, from: data), limiter)

        let odd = Data(#"{"failures":"x","lockedUntil":true,"extra":1}"#.utf8)
        let decoded = try JSONDecoder().decode(PINAttemptLimiter.self, from: odd)
        XCTAssertEqual(decoded.failures, 0)
        XCTAssertNil(decoded.lockedUntil)
        let negative = try JSONDecoder().decode(PINAttemptLimiter.self, from: Data(#"{"failures":-3}"#.utf8))
        XCTAssertEqual(negative.failures, 0)
    }

    func testMergeTakesTheStricterAndCapsAClockSetBack() {
        var a = PINAttemptLimiter()
        for _ in 0..<5 { a.recordFailure(now: t0) }               // locked until t0 + 30
        var b = PINAttemptLimiter()
        for _ in 0..<2 { b.recordFailure(now: t0) }
        let merged = b.merged(with: a, now: t0)
        XCTAssertEqual(merged.failures, 5)
        XCTAssertEqual(merged.lockoutRemaining(now: t0), 30)
        XCTAssertEqual(PINAttemptLimiter().merged(with: nil, now: t0), PINAttemptLimiter())

        // Saved while the clock was a day ahead: never more than the longest lockout.
        let earlier = t0.addingTimeInterval(-86_400)
        let cut = a.merged(with: nil, now: earlier)
        XCTAssertEqual(cut.lockoutRemaining(now: earlier), PINAttemptLimiter.maxLockout)
        XCTAssertEqual(cut.failures, 5)
    }

    func testInMemoryStoreDropsAClearLimiter() {
        let store = InMemoryPINStore()
        store.setAttemptLimiter(PINAttemptLimiter())
        XCTAssertNil(store.attemptLimiter())
        var one = PINAttemptLimiter()
        one.recordFailure(now: t0)
        store.setAttemptLimiter(one)
        XCTAssertEqual(store.attemptLimiter(), one)
        store.setAttemptLimiter(nil)
        XCTAssertNil(store.attemptLimiter())
    }
}

/// Keeps PINs but can never save the throttle, like a Keychain write that fails.
private final class UnwritableLimiterStore: PINStore, @unchecked Sendable {
    private let pins = InMemoryPINStore()
    func record(profile: UUID) -> PINRecord? { pins.record(profile: profile) }
    func setRecord(_ record: PINRecord?, profile: UUID) -> Bool { pins.setRecord(record, profile: profile) }
    func attemptLimiter() -> PINAttemptLimiter? { nil }
    func setAttemptLimiter(_ limiter: PINAttemptLimiter?) -> Bool { false }
}

/// Keeps what it has but can't save a new PIN, like a Keychain write that fails.
private final class UnwritablePINStore: PINStore, @unchecked Sendable {
    let pins = InMemoryPINStore()
    func record(profile: UUID) -> PINRecord? { pins.record(profile: profile) }
    func setRecord(_ record: PINRecord?, profile: UUID) -> Bool { false }
    func attemptLimiter() -> PINAttemptLimiter? { nil }
    func setAttemptLimiter(_ limiter: PINAttemptLimiter?) -> Bool { true }
}

final class PINSaveFailureTests: XCTestCase {
    /// A PIN change that can't be saved says so and keeps the old PIN.
    func testAFailedPINChangeKeepsTheOldPIN() {
        let store = UnwritablePINStore()
        store.pins.setParentalPIN("1111", iterations: 1)
        XCTAssertFalse(store.setParentalPIN("2222", iterations: 1))
        XCTAssertTrue(store.verifyParental("1111"))
        XCTAssertFalse(store.setParentalPIN(nil, iterations: 1))
        XCTAssertTrue(store.hasParentalPIN)
    }

    /// An old per-profile PIN isn't removed when carrying it over failed.
    func testLegacyPINStaysWhenItCantBeCarriedOver() {
        let store = UnwritablePINStore()
        let kid = UUID()
        store.pins.setPIN("1234", profile: kid, iterations: 1)
        XCTAssertNil(ParentalPIN.adoptLegacyPINs(profiles: [kid], store: store))
        XCTAssertTrue(store.verify("1234", profile: kid))
    }
}
