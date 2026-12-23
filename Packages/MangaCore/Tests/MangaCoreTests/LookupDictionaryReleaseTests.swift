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

    // MARK: The index of packs

    /// The index published on 2026-12-15's packs, signed by the real key:
    /// Python and OpenSSL agree with CryptoKit on what's signed. Anything
    /// changed is refused, since a checksum comes from the same release as
    /// its file.
    func testTheIndexListsEveryPackAndRefusesAnythingUnsigned() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/lookup-pack-index", withExtension: "json"))
        let published = try Data(contentsOf: url)
        let index = try LookupPackIndex.verified(published)
        XCTAssertEqual(index.packs.count, 28)
        XCTAssertTrue(index.packs.allSatisfy { !$0.name.isEmpty && !$0.licence.isEmpty && !$0.credit.isEmpty && !$0.languages.isEmpty })
        // Every meaning language the app knows has a pack; the Korean dictionary's files aren't among them.
        // Chinese (zho) was first published after this index.
        XCTAssertEqual(Set(index.packs.compactMap(\.glossCode)), Set(LookupLanguage.jmdictCodes.values).subtracting(["eng", "zho"]))

        let files = LookupDictionaryFiles(directory: directory)
        let manifest = try index.manifest(for: files)
        XCTAssertEqual(LookupDictionaryRelease.fileURL(for: manifest)?.absoluteString,
                       "https://github.com/rustedimac/ato-reader-downloads/releases/download/learner-dict-latest/learner-dict.sqlite.gz")
        XCTAssertThrowsError(try index.manifest(for: LookupDictionaryFiles(directory: directory, kind: .glosses("ita")))) {
            XCTAssertEqual($0 as? LookupDictionaryInstallError, .notPublished)
        }
        var newer = index
        newer.packs[0].manifest.schema = "99"
        XCTAssertThrowsError(try newer.manifest(for: files)) { XCTAssertEqual($0 as? LookupDictionaryInstallError, .needsNewerApp) }

        /// The file names left after `change`, read as a downloaded index.
        func kept(key: Curve25519.Signing.PublicKey = LookupDictionaryRelease.signingKey,
                  _ change: (inout LookupPackIndex) -> Void) throws -> [String] {
            var changed = index
            change(&changed)
            return try LookupPackIndex.verified(JSONEncoder().encode(changed), key: key).packs.map(\.id)
        }
        // A bad pack is left out; the rest stay.
        let withoutThird = index.packs.map(\.id).filter { $0 != index.packs[3].id }
        XCTAssertEqual(try kept { $0.packs[3].manifest.signature = nil }, withoutThird)
        XCTAssertEqual(try kept { $0.packs[3].manifest.signature = "not base64" }, withoutThird)
        XCTAssertEqual(try kept { $0.packs[3].manifest.sha256 = String(repeating: "b", count: 64) }, withoutThird)
        XCTAssertEqual(try kept { $0.packs[3].manifest.bytes += 1 }, withoutThird)
        XCTAssertEqual(try kept { $0.packs[3].manifest.version = "20991231" }, withoutThird)
        XCTAssertEqual(try kept(key: Curve25519.Signing.PrivateKey().publicKey) { _ in }, [])
        XCTAssertThrowsError(try kept { $0.schema = "i99" }) { XCTAssertEqual($0 as? LookupDictionaryInstallError, .needsNewerApp) }
        XCTAssertThrowsError(try LookupPackIndex.verified(Data("<html>404</html>".utf8))) {
            XCTAssertEqual($0 as? LookupDictionaryInstallError, .badManifest)
        }

        // Even signed, a manifest can't send the download to another place.
        let key = Curve25519.Signing.PrivateKey()
        for bad in ["../evil.gz", "https://example.test/x.gz", "a/b.gz", ".hidden", ""] {
            var mine = index.packs[0]
            mine.manifest.file = bad
            mine.manifest.signature = try key.signature(for: Data(mine.manifest.signedText.utf8)).base64EncodedString()
            XCTAssertEqual(try kept(key: key.publicKey) { $0.packs = [mine] }, [], bad)
        }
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
