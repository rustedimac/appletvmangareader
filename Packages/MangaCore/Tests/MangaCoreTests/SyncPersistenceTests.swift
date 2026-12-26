import XCTest
@testable import MangaCore

/// The sync ledger moved out of Caches (iPhone and iPad): an existing one
/// is picked up from the old place, then the old file goes.
final class SyncPersistenceTests: XCTestCase {
    func testLedgerMovesFromTheOldPlace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = dir.appendingPathComponent("old.json"), new = dir.appendingPathComponent("support/new.json")
        var ledger = SyncLedger()
        ledger.zonePrepared = true
        try JSONEncoder().encode(ledger).write(to: old)

        let p = DefaultSyncPersistence(keyValue: InMemoryKeyValueStore(), ledgerURL: new, oldLedgerURL: old)
        XCTAssertTrue(p.loadLedger().zonePrepared, "an existing ledger isn't lost on upgrade")
        p.saveLedger(p.loadLedger())
        XCTAssertTrue(FileManager.default.fileExists(atPath: new.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(p.loadLedger().zonePrepared)

        // One saved without the newer fields still loads.
        try Data(#"{"zonePrepared":true,"synced":{}}"#.utf8).write(to: new)
        XCTAssertTrue(p.loadLedger().zonePrepared)

        // Same place for both (tvOS): saving never removes the ledger itself.
        let same = DefaultSyncPersistence(keyValue: InMemoryKeyValueStore(), ledgerURL: new, oldLedgerURL: new)
        same.saveLedger(ledger)
        XCTAssertTrue(same.loadLedger().zonePrepared)
    }
}
