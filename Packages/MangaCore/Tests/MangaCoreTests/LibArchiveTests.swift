import XCTest
@testable import MangaCore

/// CBR/RAR and CB7 through the vendored libarchive (`LibArchive`,
/// `Sources/CArchive`). The RAR fixtures come from libarchive's own test
/// suite (Fixtures/libarchive/README.md); pages are code-written ZIPs.
final class LibArchiveTests: XCTestCase {
    func fixture(_ name: String) -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "rar", subdirectory: "Fixtures/libarchive"),
              let data = try? Data(contentsOf: url) else { fatalError("Missing fixture \(name).rar") }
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

    func testNotAnArchive() {
        XCTAssertThrowsError(try LibArchive.forEachFile(in: Data("plain text, not an archive".utf8)) { _, _ in true })
        XCTAssertFalse(LibArchive.looksLikeRARor7z(Data("PK\u{3}\u{4}".utf8)))
    }

    /// A stored ZIP with real CRC-32s (libarchive checks them, unlike
    /// `ZipArchive`).
    static func checkedZip(_ files: [(String, String)]) -> Data {
        func crc32(_ data: Data) -> UInt32 {
            var crc: UInt32 = 0xFFFF_FFFF
            for byte in data {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
            }
            return ~crc
        }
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
