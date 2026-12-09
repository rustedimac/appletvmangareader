import XCTest
@testable import MangaCore

/// The blind button PIN (`PINKind.buttons`): validation, hashing, the entry
/// model's debounce, lockout, and records saved before there was a kind.
final class ButtonPINTests: XCTestCase {
    func testValidation() {
        XCTAssertTrue(ProfilePIN.isValid("UDLRSU", kind: .buttons))
        XCTAssertTrue(ProfilePIN.isValid("UUUUUUUUUU", kind: .buttons))
        XCTAssertFalse(ProfilePIN.isValid("UDLRS", kind: .buttons), "five presses are too few")
        XCTAssertFalse(ProfilePIN.isValid("UUUUUUUUUUU", kind: .buttons), "eleven are too many")
        XCTAssertFalse(ProfilePIN.isValid("UDLRSX", kind: .buttons))
        XCTAssertFalse(ProfilePIN.isValid("udlrsu", kind: .buttons))
        XCTAssertFalse(ProfilePIN.isValid("123456", kind: .buttons))
        XCTAssertFalse(ProfilePIN.isValid("UDLRSU"), "a button sequence isn't a number PIN")
        XCTAssertFalse(ProfilePIN.isValid("1234", kind: .buttons))
        XCTAssertNil(ProfilePIN.makeRecord("UDLR", kind: .buttons))
    }

    func testCombinations() {
        XCTAssertEqual(ProfilePIN.buttonCombinations(length: 6), 15_625)
        XCTAssertEqual(ProfilePIN.buttonCombinations(length: 10), 9_765_625)
        XCTAssertGreaterThan(ProfilePIN.buttonCombinations(length: ProfilePIN.buttonLengths.lowerBound), 10_000,
                             "the shortest button PIN is stronger than four digits")
    }

    func testHashVerifiesAndNeverStoresTheSequence() throws {
        let record = try XCTUnwrap(ProfilePIN.makeRecord("ULDRSS", kind: .buttons, iterations: 1000))
        XCTAssertEqual(record.kind, .buttons)
        XCTAssertEqual(record.length, 6)
        XCTAssertEqual(record.hash.count, 32)
        XCTAssertEqual(record.salt.count, 16)
        XCTAssertTrue(ProfilePIN.verify("ULDRSS", against: record))
        XCTAssertFalse(ProfilePIN.verify("ULDRSU", against: record))
        XCTAssertFalse(ProfilePIN.verify("ULDRSSS", against: record), "a longer sequence with the same start")
        XCTAssertFalse(ProfilePIN.verify("1111", against: record), "digits never open a button PIN")
        let json = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
        XCTAssertFalse(json.contains("ULDRSS"))
        XCTAssertTrue(json.contains("buttons"))
    }

    func testSaltsDifferAndOrderMatters() throws {
        let a = try XCTUnwrap(ProfilePIN.makeRecord("UUDDLR", kind: .buttons, iterations: 1000))
        let b = try XCTUnwrap(ProfilePIN.makeRecord("UUDDLR", kind: .buttons, iterations: 1000))
        XCTAssertNotEqual(a.salt, b.salt)
        XCTAssertNotEqual(a.hash, b.hash)
        XCTAssertFalse(ProfilePIN.verify("RLDDUU", against: a))
    }

    /// The button hash has its own prefix, and digits hash exactly as they
    /// did before there were kinds.
    func testHashInputs() throws {
        XCTAssertEqual(ProfilePIN.hashInput("4821", kind: .digits), "4821")
        XCTAssertEqual(ProfilePIN.hashInput("ULDRSS", kind: .buttons), "buttons:ULDRSS")
        let salt = Data(repeating: 7, count: 16)
        let record = try XCTUnwrap(ProfilePIN.makeRecord("4821", iterations: 1000, salt: salt))
        XCTAssertEqual(record.hash, ProfilePIN.derive("4821", salt: salt, iterations: 1000))
    }

    // MARK: Saved records

    /// A record written before button PINs has no `kind`: it's a number PIN
    /// and still verifies.
    func testOldRecordDecodesAsNumberPIN() throws {
        let made = try XCTUnwrap(ProfilePIN.makeRecord("4821", iterations: 1000))
        let old = """
        {"salt":"\(made.salt.base64EncodedString())","hash":"\(made.hash.base64EncodedString())","iterations":1000}
        """
        let record = try JSONDecoder().decode(PINRecord.self, from: Data(old.utf8))
        XCTAssertEqual(record.kind, .digits)
        XCTAssertNil(record.length)
        XCTAssertTrue(ProfilePIN.verify("4821", against: record))
    }

    /// A number PIN is still written in the shape older builds read.
    func testNumberRecordKeepsTheOldShape() throws {
        let record = try XCTUnwrap(ProfilePIN.makeRecord("4821", iterations: 1000))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["salt", "hash", "iterations"])
    }

    func testButtonRecordRoundTrips() throws {
        let record = try XCTUnwrap(ProfilePIN.makeRecord("SSLRUDDU", kind: .buttons, iterations: 1000))
        let back = try JSONDecoder().decode(PINRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(back, record)
        XCTAssertEqual(back.length, 8)
        XCTAssertTrue(ProfilePIN.verify("SSLRUDDU", against: back))
    }

    /// A kind this build doesn't know (or a broken value) reads as a number
    /// PIN instead of failing to decode, which would look like "no PIN".
    func testUnknownKindDecodesAsNumberPIN() throws {
        for kind in ["\"gesture\"", "7", "null"] {
            let json = """
            {"salt":"AAAA","hash":"AAAA","iterations":10,"kind":\(kind),"length":6}
            """
            let record = try JSONDecoder().decode(PINRecord.self, from: Data(json.utf8))
            XCTAssertEqual(record.kind, .digits, kind)
            XCTAssertNil(record.length, kind)
        }
    }

    // MARK: Store

    func testStoreKindAndLength() {
        let store = InMemoryPINStore()
        XCTAssertEqual(store.parentalPINKind, .digits, "no PIN reads as the default kind")
        XCTAssertEqual(store.parentalPINLength, 4)

        XCTAssertFalse(store.setParentalPIN("UDLR", kind: .buttons, iterations: 10), "too short")
        XCTAssertFalse(store.hasParentalPIN)
        XCTAssertTrue(store.setParentalPIN("UDLRSUD", kind: .buttons, iterations: 10))
        XCTAssertEqual(store.parentalPINKind, .buttons)
        XCTAssertEqual(store.parentalPINLength, 7)
        XCTAssertTrue(store.verifyParental("UDLRSUD"))
        XCTAssertFalse(store.verifyParental("UDLRSUU"))

        // Changing back to a number PIN replaces it.
        XCTAssertTrue(store.setParentalPIN("1234", iterations: 10))
        XCTAssertEqual(store.parentalPINKind, .digits)
        XCTAssertEqual(store.parentalPINLength, 4)
        XCTAssertFalse(store.verifyParental("UDLRSUD"))
        XCTAssertTrue(store.verifyParental("1234"))

        store.setParentalPIN(nil)
        XCTAssertFalse(store.hasParentalPIN)
    }

    /// The wrong-PIN limit and lockout are the same for a button PIN: five
    /// tries, 30 seconds, doubling, and the right sequence is refused while
    /// locked out.
    func testLockoutWithButtonPIN() {
        let store = InMemoryPINStore()
        store.setParentalPIN("ULDRSS", kind: .buttons, iterations: 10)
        var locks = ProfileLocks()
        let me = UUID()
        let t0 = Date(timeIntervalSince1970: 0)

        XCTAssertFalse(locks.isUnlocked(me, store: store))
        XCTAssertEqual(locks.attempt("UUUUUU", opening: me, store: store, now: t0), .wrong(triesLeft: 4))
        XCTAssertEqual(locks.attempt("1111", opening: me, store: store, now: t0), .wrong(triesLeft: 3),
                       "digits count as a wrong try")
        XCTAssertEqual(locks.attempt("UUUUUU", store: store, now: t0), .wrong(triesLeft: 2))
        XCTAssertEqual(locks.attempt("UUUUUU", store: store, now: t0), .wrong(triesLeft: 1))
        XCTAssertEqual(locks.attempt("UUUUUU", store: store, now: t0), .lockedOut(seconds: 30))
        XCTAssertEqual(locks.attempt("ULDRSS", opening: me, store: store, now: t0.addingTimeInterval(10)),
                       .lockedOut(seconds: 20), "the right sequence waits out the lockout too")
        XCTAssertFalse(locks.isUnlocked(me, store: store))
        XCTAssertEqual(locks.attempt("UUUUUU", store: store, now: t0.addingTimeInterval(31)), .lockedOut(seconds: 60))
        XCTAssertEqual(locks.attempt("ULDRSS", opening: me, store: store, now: t0.addingTimeInterval(92)), .unlocked(me))
        XCTAssertTrue(locks.isUnlocked(me, store: store))
        XCTAssertEqual(locks.attempt("UUUUUU", store: store, now: t0.addingTimeInterval(93)), .wrong(triesLeft: 4),
                       "a right entry clears the count")
    }

    /// An old per-profile number PIN that becomes the parental PIN on
    /// upgrade stays a number PIN.
    func testAdoptedLegacyPINStaysANumberPIN() {
        let store = InMemoryPINStore()
        let me = UUID()
        store.setPIN("4821", profile: me, iterations: 10)
        XCTAssertEqual(ParentalPIN.adoptLegacyPINs(profiles: [me], store: store), me)
        XCTAssertEqual(store.parentalPINKind, .digits)
        XCTAssertTrue(store.verifyParental("4821"))
    }

    // MARK: Entry

    func testEntryFillsAndCompletes() {
        var e = ButtonPINEntry(slots: 6)
        var t: TimeInterval = 100
        for b in [PINButton.up, .left, .down, .right, .select] {
            XCTAssertTrue(e.append(b, at: t))
            t += 0.4
        }
        XCTAssertEqual(e.count, 5)
        XCTAssertFalse(e.isComplete)
        XCTAssertTrue(e.append(.select, at: t))
        XCTAssertTrue(e.isComplete)
        XCTAssertEqual(e.sequence, "ULDRSS")
        XCTAssertFalse(e.append(.up, at: t + 1), "nothing is added past the last slot")
        XCTAssertEqual(e.sequence, "ULDRSS")
        e.clear()
        XCTAssertEqual(e.count, 0)
        XCTAssertTrue(e.append(.up, at: t + 1.01), "starting over doesn't carry the debounce")
    }

    /// One click is one press: a second report inside the debounce window is
    /// dropped, the same button pressed again after it counts.
    func testEntryDebounce() {
        var e = ButtonPINEntry(slots: 6)
        XCTAssertTrue(e.append(.up, at: 10))
        XCTAssertFalse(e.append(.up, at: 10.01), "bounce")
        XCTAssertFalse(e.append(.left, at: 10.05), "a second button inside the window is the same click")
        XCTAssertEqual(e.sequence, "U")
        XCTAssertTrue(e.append(.up, at: 10 + ButtonPINEntry.debounce + 0.01), "pressing the same button twice is allowed")
        XCTAssertEqual(e.sequence, "UU")
        XCTAssertTrue(e.append(.down, at: 5), "a clock that went backwards doesn't block entry")
    }

    /// Back takes back the last press; with nothing in, it changes nothing.
    func testEntryDeleteLast() {
        var e = ButtonPINEntry(slots: 6)
        e.deleteLast()
        XCTAssertEqual(e.count, 0)
        XCTAssertTrue(e.append(.up, at: 10))
        XCTAssertTrue(e.append(.left, at: 10.5))
        e.deleteLast()
        XCTAssertEqual(e.sequence, "U")
        XCTAssertTrue(e.append(.down, at: 10.52), "the press after Back isn't a bounce")
        XCTAssertEqual(e.sequence, "UD")
    }

    func testDigitEntryDeleteLast() {
        var e = PINEntry()
        e.deleteLast()
        e.append(4); e.append(8)
        e.deleteLast()
        XCTAssertEqual(e.digits, "4")
    }

    func testEntrySlotsAreBounded() {
        XCTAssertEqual(ButtonPINEntry(slots: 0).slots, 1)
        XCTAssertEqual(ButtonPINEntry(slots: 99).slots, 10)
        XCTAssertEqual(ButtonPINEntry(slots: 8).slots, 8)
    }
}
