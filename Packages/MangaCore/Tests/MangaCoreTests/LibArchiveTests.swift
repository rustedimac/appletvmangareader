import XCTest
@testable import MangaCore

/// CBR/RAR and CB7 through the vendored libarchive (`LibArchive`,
/// `Sources/CArchive`). The RAR fixtures come from libarchive's own test
/// suite; the CB7s were made for these tests from solid-colour pictures
/// drawn by a script (Fixtures/libarchive/README.md). Other pages are
/// code-written ZIPs.
final class LibArchiveTests: XCTestCase {
    func fixture(_ name: String, _ ext: String = "rar") -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures/libarchive"),
              let data = try? Data(contentsOf: url) else { fatalError("Missing fixture \(name).\(ext)") }
        return data
    }

    func files(_ data: Data) throws -> [String: Int] {
        var found: [String: Int] = [:]
        try LibArchive.forEachFile(in: data) { entry, read in
            found[entry.path] = try read().count
            return true
        }
        return found
    }

    func testReadsRAR4() throws {
        let data = fixture("rar4")
        XCTAssertTrue(LibArchive.looksLikeRARor7z(data))
        XCTAssertEqual(try files(data), ["test.txt": 20, "testdir/test.txt": 20], "folders and links skipped")
    }

    func testReadsCompressedRAR5() throws {
        XCTAssertEqual(try files(fixture("rar5")), ["test.bin": 1200])
    }

    /// libarchive's own reproducer for CVE-2025-5915 (a filter block
    /// bigger than the window, fixed in 3.8.0): reading it fails instead
    /// of writing past the buffer.
    func testRAROverflowArchiveFails() {
        XCTAssertThrowsError(try files(fixture("rar-overflow")))
    }

    func testRARWithoutPicturesHasNoPages() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertThrowsError(try LibArchive.unpackImages(fixture("rar4"), into: folder))
        XCTAssertThrowsError(try LocalArchiveCache.unpack(fixture("rar4"), into: folder), "goes to libarchive, finds no pages")
        let start = LibArchive.coverAndComicInfo(fixture("rar4"), isWhole: true)
        XCTAssertNil(start.cover)
        XCTAssertNil(start.comicInfo)
    }

    func testUnpacksPagesInNaturalOrder() throws {
        // libarchive also reads ZIPs; a code-written one stands in for a CBR
        // full of pages.
        let zip = Self.checkedZip([
            ("p10.jpg", "ten"), ("p2.jpg", "two"), ("__MACOSX/._p1.jpg", "fork"), ("ComicInfo.xml", "<ComicInfo/>"),
            ("p1.png", "one"),
        ])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pages-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(try LibArchive.unpackImages(zip, into: folder), 3)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(names, ["0000.png", "0001.jpg", "0002.jpg"])
        XCTAssertEqual(FileManager.default.contents(atPath: folder.appendingPathComponent("0002.jpg").path), Data("ten".utf8))

        let start = LibArchive.coverAndComicInfo(zip, isWhole: true)
        XCTAssertEqual(start.cover, Data("one".utf8))
        XCTAssertEqual(start.comicInfo, Data("<ComicInfo/>".utf8))
    }

    /// ComicInfo.xml comes first here and can't be unpacked: the cover is
    /// still found when only that is wanted.
    func testADamagedComicInfoDoesNotTakeTheCover() throws {
        let info = "<ComicInfo/>"
        var zip = Self.checkedZip([("ComicInfo.xml", info), ("1.jpg", "one")])
        let body = try XCTUnwrap(zip.range(of: Data(info.utf8)))
        zip.replaceSubrange(body, with: Data(repeating: 0x20, count: body.count))
        XCTAssertNil(LibArchive.coverAndComicInfo(zip, isWhole: true).cover, "asked for both, the damage ends it")
        XCTAssertEqual(LibArchive.coverAndComicInfo(zip, isWhole: true, comicInfo: false).cover, Data("one".utf8))
    }

    // MARK: CB7 (7z)

    /// The three pages and ComicInfo.xml in every CB7 fixture.
    static let cb7Files = ["001.png": 112, "002.png": 112, "003.png": 112, "ComicInfo.xml": 64]

    func testReadsLZMA2AndLZMACB7() throws {
        for name in ["cb7-lzma2", "cb7-lzma"] {
            let data = fixture(name, "cb7")
            XCTAssertTrue(LibArchive.looksLikeRARor7z(data), name)
            XCTAssertEqual(try files(data), Self.cb7Files, name)
        }
    }

    func testUnpacksCB7Pages() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cb7-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let pages = try LocalArchiveCache.unpack(fixture("cb7-lzma2", "cb7"), into: folder)
        XCTAssertEqual(pages.map(\.lastPathComponent), ["0000.png", "0001.png", "0002.png"])
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
        XCTAssertEqual(try Data(contentsOf: pages[0]).prefix(4), Data(png))
        let start = LibArchive.coverAndComicInfo(fixture("cb7-lzma2", "cb7"), isWhole: true)
        XCTAssertEqual(start.cover?.count, 112)
        XCTAssertEqual(start.comicInfo.flatMap { ComicInfo.parse($0) }?.genres, ["Drama"])
    }

    func testPasswordProtectedCB7SaysSo() {
        for name in ["cb7-password", "cb7-password-names"] {
            XCTAssertThrowsError(try files(fixture(name, "cb7")), name) { error in
                XCTAssertEqual(error.localizedDescription, "This archive uses a password, which isn't supported.", name)
            }
        }
    }

    func testBZip2CB7SaysSo() {
        XCTAssertThrowsError(try files(fixture("cb7-bzip2", "cb7"))) { error in
            XCTAssertEqual(error.localizedDescription, "This archive uses BZip2 compression, which isn't supported.")
        }
    }

    /// A reader over in-memory bytes that counts what's fetched.
    final class Share: @unchecked Sendable {
        let data: Data
        private let lock = NSLock()
        private var fetched = 0
        init(_ data: Data) { self.data = data }
        var bytesFetched: Int { lock.lock(); defer { lock.unlock() }; return fetched }
        func file(minimumRead: Int = ShareReader.blockSize, limit: Int = 64 << 20) -> ShareReader {
            ShareReader(size: data.count, limit: limit, minimumRead: minimumRead) { [self] range in
                lock.lock(); fetched += range.count; lock.unlock()
                return data.subdata(in: range)
            }
        }
    }

    func testCB7CoverOnAShareReadsHeaderAndFirstPageOnly() async throws {
        // 001.png, then 1 MB stored, then ComicInfo.xml.
        let share = Share(fixture("cb7-large-stored", "cb7"))
        let file = share.file()
        let cover = await ShareReader.blocking { LibArchive.coverAndComicInfo(file, comicInfo: false) }
        XCTAssertEqual(cover.cover?.count, 112)
        XCTAssertLessThan(share.bytesFetched, share.data.count / 2, "the header and the first page, not the megabyte after it")

        // ComicInfo.xml after the megabyte: not solid, so the pages before
        // it aren't fetched either.
        let other = Share(fixture("cb7-large-stored", "cb7"))
        let withInfo = await ShareReader.blocking { LibArchive.coverAndComicInfo(other.file(), comicInfo: true) }
        XCTAssertEqual(withInfo.comicInfo?.count, 64)
        XCTAssertLessThan(other.bytesFetched, other.data.count / 2)
    }

    func testCB7OnAShareMatchesWholeRead() async throws {
        for name in ["cb7-lzma2", "cb7-lzma", "rar4", "rar5"] {
            let data = fixture(name, name.hasPrefix("rar") ? "rar" : "cb7")
            let cover = await ShareReader.blocking { LibArchive.coverAndComicInfo(Share(data).file(), comicInfo: false) }
            let info = await ShareReader.blocking { LibArchive.coverAndComicInfo(Share(data).file(), comicInfo: true) }
            let whole = LibArchive.coverAndComicInfo(data, isWhole: true)
            XCTAssertEqual(cover.cover, whole.cover, name)
            XCTAssertEqual(info.comicInfo, whole.comicInfo, name)
            XCTAssertNil(cover.error, name)
            XCTAssertNil(info.error, name)
            XCTAssertNil(whole.error, name)
        }
    }

    func testShareReaderStopsAtItsLimit() async {
        let share = Share(fixture("cb7-large-stored", "cb7"))
        let file = share.file(limit: 64 * 1024)
        let found = await ShareReader.blocking { LibArchive.coverAndComicInfo(file, comicInfo: false) }
        XCTAssertNil(found.cover, "the header at the end is past the limit")
        XCTAssertLessThanOrEqual(share.bytesFetched, 64 * 1024)
    }

    /// Not getting as far as ComicInfo.xml isn't the same as having none.
    func testSaysWhenTheReadLimitCameBeforeComicInfo() async throws {
        let rar = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).cbr")
        defer { try? FileManager.default.removeItem(at: rar) }
        try Self.writeBigRAR(to: rar, pages: 6, pageSize: 300_000, comicInfo: "<ComicInfo/>")
        let file = Share(try Data(contentsOf: rar)).file(limit: 512 * 1024)
        let found = await ShareReader.blocking { LibArchive.coverAndComicInfo(file, comicInfo: true) }
        XCTAssertNil(found.comicInfo)
        XCTAssertEqual(found.error as? ZipArchive.ZipError, .tooLong)
    }

    /// A failed read and a damaged file are told apart, and a healthy
    /// archive without ComicInfo.xml gives no error.
    func testSaysWhyNothingWasFound() async {
        let healthy = LibArchive.coverAndComicInfo(fixture("rar4"), isWhole: true)
        XCTAssertNil(healthy.comicInfo)
        XCTAssertNil(healthy.error)

        let failing = ShareReader(size: 5 << 20, limit: 64 << 20) { _ in throw URLError(.networkConnectionLost) }
        let lost = await ShareReader.blocking { LibArchive.coverAndComicInfo(failing, comicInfo: true) }
        XCTAssertEqual((lost.error as? URLError)?.code, .networkConnectionLost)

        let junk = Share(Data(count: 300_000)).file()
        let damaged = await ShareReader.blocking { LibArchive.coverAndComicInfo(junk, comicInfo: true) }
        XCTAssertTrue(damaged.error is ZipArchive.ZipError)
    }

    func testNotAnArchive() {
        XCTAssertThrowsError(try LibArchive.forEachFile(in: Data("plain text, not an archive".utf8)) { _, _ in true })
        XCTAssertFalse(LibArchive.looksLikeRARor7z(Data("PK\u{3}\u{4}".utf8)))
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }

    /// Writes a stored RAR: a small first page, `pages` blank ones of
    /// `pageSize` bytes (gaps in the file, so it takes no room), then
    /// ComicInfo.xml when there is one. With `damagedFirstPage` the first
    /// page says it's compressed, and what's there can't be unpacked.
    static func writeBigRAR(to url: URL, pages: Int, pageSize: Int, comicInfo: String?, damagedFirstPage: Bool = false) throws {
        func bytes(_ v: Int, _ count: Int) -> [UInt8] { (0..<count).map { UInt8((v >> ($0 * 8)) & 0xff) } }
        func block(_ type: UInt8, flags: Int, _ fields: [UInt8]) -> Data {
            let header = Data([type] + bytes(flags, 2) + bytes(fields.count + 7, 2) + fields)
            return Data(bytes(Int(crc32(header) & 0xffff), 2)) + header
        }
        func file(_ name: String, size: Int, crc: UInt32, method: UInt8 = 0x30) -> Data {
            block(0x74, flags: 0x8000, bytes(size, 4) + bytes(size, 4) + [3] + bytes(Int(crc), 4) + bytes(0, 4)
                + [20, method] + bytes(name.utf8.count, 2) + bytes(0o100644, 4) + Array(name.utf8))
        }
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let out = try FileHandle(forWritingTo: url)
        defer { try? out.close() }
        func add(_ name: String, _ data: Data) throws {
            try out.write(contentsOf: file(name, size: data.count, crc: crc32(data)) + data)
        }
        try out.write(contentsOf: Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00]) + block(0x73, flags: 0, bytes(0, 6)))
        if damagedFirstPage {
            try out.write(contentsOf: file("0000.jpg", size: 5, crc: 0, method: 0x33) + Data("burnt".utf8))
        } else {
            try add("0000.jpg", Data("first".utf8))
        }
        for n in 1...pages {
            try out.write(contentsOf: file(String(format: "%04d.jpg", n), size: pageSize, crc: 0))
            try out.seek(toOffset: out.offset() + UInt64(pageSize))
        }
        if let comicInfo { try add("ComicInfo.xml", Data(comicInfo.utf8)) }
        try out.write(contentsOf: block(0x7B, flags: 0x4000, []))
    }

    /// A stored ZIP with real CRC-32s (libarchive checks them, unlike
    /// `ZipArchive`).
    static func checkedZip(_ files: [(String, String)]) -> Data {
        var out = Data(), central = Data()
        func u16(_ d: inout Data, _ v: Int) { d.append(contentsOf: [UInt8(v & 0xff), UInt8((v >> 8) & 0xff)]) }
        func u32(_ d: inout Data, _ v: UInt32) { u16(&d, Int(v & 0xffff)); u16(&d, Int(v >> 16)) }
        for (name, text) in files {
            let n = Data(name.utf8), body = Data(text.utf8), crc = crc32(body), offset = UInt32(out.count)
            u32(&out, 0x04034b50); u16(&out, 20); u16(&out, 0); u16(&out, 0); u16(&out, 0); u16(&out, 0)
            u32(&out, crc); u32(&out, UInt32(body.count)); u32(&out, UInt32(body.count)); u16(&out, n.count); u16(&out, 0)
            out.append(n); out.append(body)
            u32(&central, 0x02014b50); u16(&central, 20); u16(&central, 20); u16(&central, 0); u16(&central, 0)
            u16(&central, 0); u16(&central, 0); u32(&central, crc); u32(&central, UInt32(body.count))
            u32(&central, UInt32(body.count)); u16(&central, n.count); u16(&central, 0); u16(&central, 0)
            u16(&central, 0); u16(&central, 0); u32(&central, 0); u32(&central, offset)
            central.append(n)
        }
        let start = UInt32(out.count)
        out.append(central)
        u32(&out, 0x06054b50); u16(&out, 0); u16(&out, 0); u16(&out, files.count); u16(&out, files.count)
        u32(&out, UInt32(central.count)); u32(&out, start); u16(&out, 0)
        return out
    }
}
