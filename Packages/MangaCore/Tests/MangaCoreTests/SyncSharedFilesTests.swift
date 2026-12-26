import XCTest
@testable import MangaCore

/// `Fixtures/AtoSync`: what several devices saved and what merging it must
/// give, shared with the other platforms (its README has the rules).
final class SyncSharedFilesTests: XCTestCase {
    static let folder = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("AtoSync")

    static func json(_ name: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(name)))
    }

    static func cases() throws -> [(name: String, content: [String: Any])] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            .filter { $0.hasSuffix(".json") && !$0.hasSuffix("stamps.json") }
            .map { ($0, try XCTUnwrap(json($0) as? [String: Any])) }
    }

    /// Every order of a list.
    static func orders<T>(_ list: [T]) -> [[T]] {
        guard let first = list.first else { return [[]] }
        return orders(Array(list.dropFirst())).flatMap { rest in
            (0...rest.count).map { Array(rest[..<$0]) + [first] + Array(rest[$0...]) }
        }
    }

    static func merged(_ files: [Data]) throws -> [SyncRecord] {
        Dictionary(grouping: try files.flatMap(SyncDeviceFile.records), by: \.key)
            .compactMap { SyncMerge.merge($0.value) }.sorted { $0.key < $1.key }
    }

    static func comparable(_ record: SyncRecord) throws -> NSDictionary {
        ["key": record.key, "kind": record.kind.rawValue, "ms": record.modifiedAt.milliseconds, "device": record.deviceID,
         "value": try record.payload.map { try JSONSerialization.jsonObject(with: $0, options: .fragmentsAllowed) } ?? "deleted"]
    }

    func testEveryOrderGivesTheExpectedRecords() throws {
        let cases = try Self.cases()
        XCTAssertEqual(cases.count, 17)
        for (name, content) in cases {
            let files = try XCTUnwrap(content["files"] as? [[String: Any]]).map { try JSONSerialization.data(withJSONObject: $0) }
            for order in Self.orders(files) {
                if content["error"] != nil {
                    XCTAssertThrowsError(try Self.merged(order), name) {
                        XCTAssertEqual($0 as? SyncDeviceFile.ReadError, .newerVersion(2), name)
                    }
                    continue
                }
                let result = try Self.merged(order)
                let expected = try SyncDeviceFile.records(in: JSONSerialization.data(
                    withJSONObject: ["format": "ato-sync", "version": 1, "records": XCTUnwrap(content["expected"])]))
                XCTAssertEqual(try result.map(Self.comparable), try expected.map(Self.comparable), name)
                for record in result where SyncMapper.knownKinds.contains(record.kind) {
                    XCTAssertTrue(SyncMapper.canRead(record), "\(name): \(record.key)")
                }
            }
        }
    }

    /// iCloud keeps one version of each record: every device in turn merges its
    /// own with what is there and saves it, as after a conflict.
    func testEveryOrderOnICloud() async throws {
        for (name, content) in try Self.cases() where content["error"] == nil {
            let files = try XCTUnwrap(content["files"] as? [[String: Any]]).map { try SyncDeviceFile.records(in: JSONSerialization.data(withJSONObject: $0)) }
            let expected = try SyncDeviceFile.records(in: JSONSerialization.data(
                withJSONObject: ["format": "ato-sync", "version": 1, "records": XCTUnwrap(content["expected"])]))
            for order in Self.orders(files) {
                let cloud = InMemoryCloudStore()
                for records in order {
                    let device = cloud.client()
                    let results = try await device.save(records)
                    let merged = records.compactMap { mine -> SyncRecord? in
                        if case .conflict(let theirs)? = results[mine.key] { return SyncMerge.merge(mine, theirs) }
                        return nil
                    }
                    for case .conflict in try await device.save(merged).values { XCTFail(name) }
                }
                XCTAssertEqual(try cloud.all.map(Self.comparable), try expected.map(Self.comparable), name)
            }
        }
    }

    func testStamps() throws {
        let rows = try XCTUnwrap(Self.json("stamps.json") as? [[String: Any]])
        XCTAssertEqual(rows.count, 8)
        for row in rows {
            func date(_ field: String) -> Date? { (row[field] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } }
            let device = try XCTUnwrap(date("deviceMs"))
            let stamp = SyncMerge.stamp(device + SyncMerge.clockCorrection(device: device, server: date("serverMs")),
                                        after: date("previousMs"))
            XCTAssertEqual(stamp.milliseconds, row["stampMs"] as? Double, row["about"] as? String ?? "")
        }
    }

    /// A chapter whose mark changes from unread to read, or is new.
    func testMarkStamps() throws {
        let rows = try XCTUnwrap(Self.json("mark-stamps.json") as? [[String: Any]])
        XCTAssertEqual(rows.count, 10)
        for row in rows {
            func date(_ field: String) -> Date? { (row[field] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } }
            let device = try XCTUnwrap(date("deviceMs")), old = Date(timeIntervalSince1970: 0)
            let correction = SyncMerge.clockCorrection(device: device, server: date("serverMs"))
            let now = device + correction, made = date("madeMs").map { min($0 + correction, now) }
            let read = row["previousRead"] as? Bool ?? false
            let previous = SyncedProgress(chapterID: "c1", page: 0, positionAt: old,
                                          marks: date("previousMs").map { ["c5": ReadMark(read: read, at: $0)] } ?? [:],
                                          clearedAt: date("clearedMs"))
            let local = SyncedProgress(chapterID: "c1", page: 0, positionAt: old, marks: ["c5": ReadMark(read: true, at: now)])
            let mark = SyncMerge.stampProgress(local, previous: previous, made: made.map { ["c5": $0] } ?? [:], now: now).marks["c5"]
            XCTAssertEqual(mark?.at.milliseconds, row["atMs"] as? Double, row["about"] as? String ?? "")
        }
    }

    /// Chapter 5, at another page than before.
    func testPlaceStamps() throws {
        let rows = try XCTUnwrap(Self.json("place-stamps.json") as? [[String: Any]])
        XCTAssertEqual(rows.count, 5)
        for row in rows {
            func date(_ field: String) -> Date? { (row[field] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } }
            let previous = SyncedProgress(chapterID: "c5", page: 0, positionAt: try XCTUnwrap(date("previousMs")),
                                          marks: date("unreadMs").map { ["c5": ReadMark(read: false, at: $0)] } ?? [:],
                                          clearedAt: date("clearedMs"))
            let local = SyncedProgress(chapterID: "c5", page: 8, positionAt: try XCTUnwrap(date("madeMs")))
            let place = SyncMerge.stampProgress(local, previous: previous, now: try XCTUnwrap(date("deviceMs")))
            XCTAssertEqual(place.positionAt.milliseconds, row["atMs"] as? Double, row["about"] as? String ?? "")
        }
    }

    /// Random versions of one record, all orders: ties included, since the
    /// times and devices come from few values.
    func testAnyVersionsMergeTheSameInEveryOrder() {
        var random = SystemRandomNumberGenerator()
        func pick<T>(_ list: [T]) -> T { list.randomElement(using: &random)! }
        for _ in 0..<300 {
            let versions = (0..<4).map { _ -> SyncRecord in
                let time = Date(timeIntervalSince1970: 1_800_000_000 + pick([0, 0.001, 60]))
                let place = SyncedProgress(chapterID: pick(["c1", "c2", "c10"]), page: pick([1, 2]),
                                           positionAt: time - pick([0, 60]),
                                           marks: [pick(["c1", "c2"]): ReadMark(read: pick([true, false]), at: time - pick([0, 30]))],
                                           ignoresServerProgress: pick([nil, true]),
                                           clearedAt: pick([nil, nil, time - 60, time - 30, time]))
                return SyncRecord(key: "progress/x", kind: .progress, payload: pick([nil, SyncMapper.encode(place), SyncMapper.encode(place)]),
                                  modifiedAt: time, deviceID: pick(["A", "B"]))
            }
            let results = Self.orders(versions).map { SyncMerge.merge($0) }
            XCTAssertTrue(results.allSatisfy { $0 == results[0] }, "\(versions)")
            // Merging the result with what it came from changes nothing.
            XCTAssertEqual(SyncMerge.merge(versions + [results[0]!]), results[0], "\(versions)")
        }
    }
}
