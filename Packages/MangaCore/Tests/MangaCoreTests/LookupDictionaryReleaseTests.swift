import XCTest
import CryptoKit
import Compression
@testable import MangaCore

/// Downloading and installing the Look Up dictionary: manifest rules, gzip,
/// checksum and the swap into place (docs/LOOKUP.md).
final class LookupDictionaryReleaseTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("lookup-release-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A gzip file as the builder writes it: header, raw deflate, CRC and size.
    private func gzip(_ data: Data, name: String? = nil) -> Data {
        var out = Data([0x1f, 0x8b, 8, name == nil ? 0 : 0x08, 0, 0, 0, 0, 0, 0xff])
        if let name { out.append(contentsOf: Array(name.utf8) + [0]) }
        let capacity = data.count + 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        let n = data.withUnsafeBytes {
            compression_encode_buffer(buffer, capacity, $0.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
        }
        out.append(buffer, count: n)
        out.append(contentsOf: [0, 0, 0, 0])                       // CRC (not checked: SHA-256 is)
        withUnsafeBytes(of: UInt32(truncatingIfNeeded: data.count).littleEndian) { out.append(contentsOf: $0) }
        return out
    }

    private func manifest(for database: URL, compressed: Data, version: String = "20261129", schema: String = LookupDictionarySchema.version) throws -> LookupDictionaryManifest {
        LookupDictionaryManifest(schema: schema, version: version, file: "learner-dict.sqlite.gz", compressedBytes: compressed.count,
                                 bytes: try Data(contentsOf: database).count, sha256: try FileChecksum.sha256(of: database), entries: 587)
    }

    // MARK: Gzip and checksum

    func testInflateRoundTrip() throws {
        var payload = Data()
        for i in 0..<200_000 { payload.append(UInt8(truncatingIfNeeded: i &* 31 % 251)) }
        for name in [nil, "learner-dict.sqlite"] as [String?] {
            let source = directory.appendingPathComponent("a.gz"), destination = directory.appendingPathComponent("a.out")
            try gzip(payload, name: name).write(to: source)
            var fractions: [Double] = []
            XCTAssertEqual(try Gzip.inflate(source, to: destination) { fractions.append($0) }, payload.count)
            XCTAssertEqual(try Data(contentsOf: destination), payload)
            XCTAssertEqual(fractions.last, 1)
        }
    }

    func testInflateRefusesWhatIsNotGzip() throws {
        let source = directory.appendingPathComponent("b.gz"), destination = directory.appendingPathComponent("b.out")
        try Data("<html>Not Found</html>".utf8).write(to: source)
        XCTAssertThrowsError(try Gzip.inflate(source, to: destination))
        // Cut short: the stream never ends.
        let whole = gzip(Data(repeating: 7, count: 50_000) + Data((0..<50_000).map { UInt8(truncatingIfNeeded: $0 &* 13) }))
        try whole.prefix(whole.count / 2).write(to: source)
        XCTAssertThrowsError(try Gzip.inflate(source, to: destination))
        XCTAssertThrowsError(try Gzip.inflate(directory.appendingPathComponent("missing.gz"), to: destination))
    }

    func testSHA256() throws {
        let file = directory.appendingPathComponent("c.txt")
        try Data("abc".utf8).write(to: file)
        XCTAssertEqual(try FileChecksum.sha256(of: file), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    // MARK: Manifest

    func testManifestRules() throws {
        let good = #"{"schema":"\#(LookupDictionarySchema.version)","version":"20261129","file":"learner-dict.sqlite.gz","compressedBytes":19000000,"bytes":60500000,"sha256":"\#(String(repeating: "a", count: 64))","entries":219205,"extra":"ignored"}"#
        let manifest = try LookupDictionaryFiles.decodeManifest(Data(good.utf8))
        XCTAssertEqual(manifest.entries, 219_205)
        XCTAssertEqual(LookupDictionaryRelease.fileURL(for: manifest)?.absoluteString,
                       "https://github.com/rustedimac/ato-reader-downloads/releases/download/learner-dict-latest/learner-dict.sqlite.gz")
        XCTAssertEqual(LookupDictionaryRelease.manifestURL.lastPathComponent, "learner-dict.json")

        func decode(_ change: (inout [String: Any]) -> Void) throws -> LookupDictionaryManifest {
            var object = try JSONSerialization.jsonObject(with: Data(good.utf8)) as! [String: Any]
            change(&object)
            return try LookupDictionaryFiles.decodeManifest(JSONSerialization.data(withJSONObject: object))
        }
        XCTAssertThrowsError(try decode { $0["schema"] = "99" }) { XCTAssertEqual($0 as? LookupDictionaryInstallError, .needsNewerApp) }
        // The manifest can't send the download to another place.
        for bad in ["../evil.gz", "https://example.test/x.gz", "a/b.gz", ".hidden", ""] {
            XCTAssertThrowsError(try decode { $0["file"] = bad }) { XCTAssertEqual($0 as? LookupDictionaryInstallError, .badManifest) }
        }
        XCTAssertThrowsError(try decode { $0["sha256"] = "abc" })
        XCTAssertThrowsError(try decode { $0["bytes"] = 0 })
        XCTAssertThrowsError(try LookupDictionaryFiles.decodeManifest(Data("<html>404</html>".utf8))) {
            XCTAssertEqual($0 as? LookupDictionaryInstallError, .badManifest)
        }
    }

    /// A downloaded manifest must be signed by the release key: its
    /// checksum comes from the same release as the file.
    func testDownloadedManifestsMustBeSigned() throws {
        // Signed by tools/learner-dict/sign_manifests.py with the real key:
        // Python and OpenSSL agree with CryptoKit on what's signed.
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/lookup-signed-manifest", withExtension: "json"))
        let published = try Data(contentsOf: url)
        let manifest = try LookupDictionaryFiles.verifiedManifest(published, schema: "3")
        XCTAssertEqual(manifest.bytes, 42)

        // Anything else is refused: unsigned, another key, any signed field changed.
        func refused(_ change: (inout [String: Any]) -> Void, key: Curve25519.Signing.PublicKey = LookupDictionaryRelease.signingKey,
                     line: UInt = #line) throws {
            var object = try JSONSerialization.jsonObject(with: published) as! [String: Any]
            change(&object)
            XCTAssertThrowsError(try LookupDictionaryFiles.verifiedManifest(JSONSerialization.data(withJSONObject: object),
                                                                            schema: "3", key: key), line: line) {
                XCTAssertEqual($0 as? LookupDictionaryInstallError, .badManifest)
            }
        }
        try refused { $0["signature"] = nil }
        try refused { $0["signature"] = "not base64" }
        try refused({ _ in }, key: Curve25519.Signing.PrivateKey().publicKey)
        try refused { $0["sha256"] = String(repeating: "b", count: 64) }
        try refused { $0["bytes"] = 43 }
        try refused { $0["file"] = "learner-gloss-deu.sqlite.gz" }
        try refused { $0["version"] = "20991231" }

        // A manifest signed with another key verifies only with that key.
        let other = Curve25519.Signing.PrivateKey()
        var mine = manifest
        mine.signature = try other.signature(for: Data(mine.signedText.utf8)).base64EncodedString()
        XCTAssertTrue(mine.isSigned(by: other.publicKey))
        XCTAssertFalse(mine.isSigned())
    }

    func testNewerVersionsAndTheMonthlyCheck() {
        let old = LookupDictionaryManifest(schema: "1", version: "20261101", file: "f.gz", compressedBytes: 1, bytes: 1, sha256: "")
        var new = old; new.version = "20261201"
        XCTAssertTrue(new.isNewer(than: old))
        XCTAssertFalse(old.isNewer(than: new))
        XCTAssertFalse(old.isNewer(than: old))
        XCTAssertTrue(old.isNewer(than: nil))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(LookupDictionaryRelease.isCheckDue(lastCheck: nil, now: now))
        XCTAssertFalse(LookupDictionaryRelease.isCheckDue(lastCheck: now.addingTimeInterval(-29 * 86_400), now: now))
        XCTAssertTrue(LookupDictionaryRelease.isCheckDue(lastCheck: now.addingTimeInterval(-31 * 86_400), now: now))
        XCTAssertTrue(LookupDictionaryRelease.isCheckDue(lastCheck: now.addingTimeInterval(86_400), now: now), "a clock set back doesn't stop checks")
    }

    // MARK: Install

    func testInstallChecksAndSwapsIn() throws {
        let source = URL(fileURLWithPath: LookupTestDictionary.path)
        let compressed = gzip(try Data(contentsOf: source))
        let download = directory.appendingPathComponent("download.gz")
        try compressed.write(to: download)
        let files = LookupDictionaryFiles(directory: directory.appendingPathComponent("LookUp"))
        XCTAssertNil(files.installed)
        let manifest = try manifest(for: source, compressed: compressed)
        try files.install(compressed: download, manifest: manifest)
        XCTAssertEqual(files.installed, manifest)
        let dictionary = try LookupDictionary(path: files.database.path)
        XCTAssertFalse(dictionary.hits("猫").isEmpty)
        XCTAssertEqual(try files.directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.directory.appendingPathComponent("dictionary.sqlite.new").path))
        // An update over an installed dictionary swaps it in place.
        try files.install(compressed: download, manifest: manifest)
        XCTAssertFalse(try LookupDictionary(path: files.database.path).hits("猫").isEmpty)
        XCTAssertFalse(dictionary.hits("猫").isEmpty, "an open copy keeps working through the swap")
        files.remove()
        XCTAssertNil(files.installed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.database.path))
    }

    func testABadDownloadLeavesTheInstalledDictionaryAlone() throws {
        let source = URL(fileURLWithPath: LookupTestDictionary.path)
        let compressed = gzip(try Data(contentsOf: source))
        let download = directory.appendingPathComponent("download.gz")
        try compressed.write(to: download)
        let files = LookupDictionaryFiles(directory: directory.appendingPathComponent("LookUp"))
        let good = try manifest(for: source, compressed: compressed)
        try files.install(compressed: download, manifest: good)

        // Wrong checksum.
        var wrong = good; wrong.version = "20270101"; wrong.sha256 = String(repeating: "0", count: 64)
        XCTAssertThrowsError(try files.install(compressed: download, manifest: wrong)) {
            XCTAssertEqual($0 as? LookupDictionaryInstallError, .checksumMismatch)
        }
        // An error page instead of the file.
        let page = directory.appendingPathComponent("page.gz")
        try Data("<html>Not Found</html>".utf8).write(to: page)
        XCTAssertThrowsError(try files.install(compressed: page, manifest: wrong)) {
            XCTAssertEqual($0 as? LookupDictionaryInstallError, .badDownload)
        }
        // A file with the right checksum that isn't a dictionary.
        let junk = Data(repeating: 65, count: 5000)
        let junkFile = directory.appendingPathComponent("junk"), junkGz = directory.appendingPathComponent("junk.gz")
        try junk.write(to: junkFile); try gzip(junk).write(to: junkGz)
        XCTAssertThrowsError(try files.install(compressed: junkGz, manifest: try manifest(for: junkFile, compressed: junk))) {
            XCTAssertEqual($0 as? LookupDictionaryInstallError, .notADictionary)
        }
        XCTAssertEqual(files.installed, good, "the working dictionary is still there")
        XCTAssertFalse(try LookupDictionary(path: files.database.path).hits("猫").isEmpty)
    }

    func testADictionaryFromANewerSchemaAsksForANewerApp() throws {
        let path = directory.appendingPathComponent("future.sqlite")
        let writer = try LookupDictionaryWriter(path: path.path)
        try writer.setMeta("schema", "99")
        try writer.finish()
        let compressed = gzip(try Data(contentsOf: path))
        let download = directory.appendingPathComponent("future.gz")
        try compressed.write(to: download)
        let files = LookupDictionaryFiles(directory: directory.appendingPathComponent("LookUp"))
        XCTAssertThrowsError(try files.install(compressed: download, manifest: try manifest(for: path, compressed: compressed))) {
            XCTAssertEqual($0 as? LookupDictionaryInstallError, .needsNewerApp)
        }
        XCTAssertNil(files.installed)
    }

    // MARK: Wording

    func testStateMessagesAndLabels() {
        XCTAssertEqual(LookupDictionaryState.message(for: .notPublished), "Dictionary isn't available yet. Try again later.")
        XCTAssertEqual(LookupDictionaryState.message(for: .needsNewerApp), "The dictionary needs a newer version of the app.")
        XCTAssertEqual(LookupDictionaryState.message(for: .checksumMismatch), "The download didn't finish correctly. Try again.")
        XCTAssertTrue(LookupDictionaryState.downloading(0.4).isBusy)
        XCTAssertTrue(LookupDictionaryState.installing.isBusy)
        XCTAssertFalse(LookupDictionaryState.notInstalled.isBusy)
        XCTAssertFalse(LookupDictionaryState.failed(.notPublished).isInstalled)
        XCTAssertEqual(LookupDictionaryFiles.sizeLabel(bytes: 19_400_000), "19 MB")
        XCTAssertEqual(LookupDictionaryFiles.sizeLabel(bytes: 3_940_000), "3.9 MB")
        XCTAssertEqual(LookupDictionaryFiles.dateLabel(version: "20261129", locale: Locale(identifier: "en_US")), "November 29, 2026")
        XCTAssertEqual(LookupDictionaryFiles.dateLabel(version: "fixture"), "fixture")
    }

    /// Unpacking stops past `limit` (the manifest's size), so a wrong file
    /// can't fill the disk before its checksum is checked.
    func testInflateStopsPastTheLimit() throws {
        let source = directory.appendingPathComponent("c.gz"), destination = directory.appendingPathComponent("c.out")
        try gzip(Data(repeating: 0, count: 1_000_000), name: nil).write(to: source)
        XCTAssertThrowsError(try Gzip.inflate(source, to: destination, limit: 100_000))
        XCTAssertEqual(try Gzip.inflate(source, to: destination, limit: 1_000_000), 1_000_000)
    }
}
