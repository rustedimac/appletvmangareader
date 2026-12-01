import Foundation
import CArchive

/// Comic archives other than plain ZIP: CBR/RAR (RAR 4 and RAR 5) and CB7/7z,
/// read with the vendored libarchive (`Sources/CArchive`). CBZ keeps using
/// `ZipArchive`; this is the fallback for anything that isn't a ZIP inside.
///
/// 7z archives compressed with LZMA (most of them) can't be read: the
/// build has no lzma library. RAR files with a password can't either.
public enum LibArchive {
    /// One file inside an archive, in archive order.
    struct Entry: Equatable, Sendable {
        var path: String
        var size: Int
    }

    /// The first bytes of a RAR ("Rar!\u{1A}\u{07}") or 7z file.
    public static func looksLikeRARor7z(_ data: Data) -> Bool {
        let rar: [UInt8] = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07]
        let sevenZip: [UInt8] = [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]
        return data.starts(with: rar) || data.starts(with: sevenZip)
    }

    /// Calls `visit` with every regular file and a function that reads its
    /// bytes (call it at most once, before returning). Stops early when
    /// `visit` returns false.
    static func forEachFile(in data: Data, _ visit: (Entry, () throws -> Data) throws -> Bool) throws {
        guard let a = archive_read_new() else { throw ZipArchive.ZipError.corrupt("libarchive") }
        defer { archive_read_free(a) }
        archive_read_support_format_rar(a)
        archive_read_support_format_rar5(a)
        archive_read_support_format_zip(a)
        archive_read_support_format_7zip(a)
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard archive_read_open_memory(a, raw.baseAddress, raw.count) == ARCHIVE_OK else {
                throw ZipArchive.ZipError.notAZip
            }
            var entry: OpaquePointer?
            while true {
                let status = archive_read_next_header(a, &entry)
                if status == ARCHIVE_EOF { break }
                guard status == ARCHIVE_OK || status == ARCHIVE_WARN, let entry else {
                    throw error(a, "entry header")
                }
                // Regular files only (AE_IFREG); folders and links are skipped.
                guard UInt32(archive_entry_filetype(entry)) & 0o170000 == 0o100000 else { continue }
                let name = archive_entry_pathname_utf8(entry).map { String(cString: $0) }
                    ?? archive_entry_pathname(entry).map { String(cString: $0) } ?? ""
                let size = archive_entry_size_is_set(entry) != 0 ? Int(archive_entry_size(entry)) : -1
                let info = Entry(path: name, size: size)
                let keepGoing = try visit(info) { try readData(a, expected: size) }
                if !keepGoing { break }
            }
        }
    }

    static func readData(_ a: OpaquePointer, expected: Int) throws -> Data {
        var out = Data()
        if expected > 0 { out.reserveCapacity(expected) }
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        while true {
            let n = buffer.withUnsafeMutableBytes { archive_read_data(a, $0.baseAddress, $0.count) }
            if n == 0 { break }
            guard n > 0 else { throw error(a, "data") }
            out.append(contentsOf: buffer[0..<n])
            guard out.count <= LocalArchiveCache.maxArchiveBytes else {
                throw MangaError.decoding("A page in this archive is too big to open.")
            }
        }
        return out
    }

    static func error(_ a: OpaquePointer, _ what: String) -> Error {
        let text = archive_error_string(a).map { String(cString: $0) } ?? what
        if text.localizedCaseInsensitiveContains("passphrase") || text.localizedCaseInsensitiveContains("encrypt") {
            return ZipArchive.ZipError.unsupported("a password")
        }
        if text.localizedCaseInsensitiveContains("lzma") {
            return ZipArchive.ZipError.unsupported("LZMA compression (most 7z files)")
        }
        return ZipArchive.ZipError.corrupt(text)
    }

    static func isImage(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard !parts.contains(where: { $0.hasPrefix(".") || $0 == "__MACOSX" }) else { return false }
        return FolderLayout.imageExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    /// Writes every page of the archive to `folder` as 0000.ext, 0001.ext…
    /// in natural name order. Returns how many there were.
    static func unpackImages(_ data: Data, into folder: URL) throws -> Int {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var written: [(name: String, file: URL)] = []
        try forEachFile(in: data) { entry, read in
            guard isImage(entry.path) else { return true }
            let ext = (entry.path as NSString).pathExtension.lowercased()
            let file = folder.appendingPathComponent(String(format: "e%05d.%@", written.count, ext))
            try read().write(to: file)
            written.append((entry.path, file))
            return true
        }
        guard !written.isEmpty else { throw MangaError.decoding("The archive has no pages.") }
        let ordered = written.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for (index, item) in ordered.enumerated() {
            let ext = item.file.pathExtension
            try fm.moveItem(at: item.file, to: folder.appendingPathComponent(String(format: "%04d.%@", index, ext)))
        }
        return ordered.count
    }

    /// The first page (natural order when the whole archive is here, else
    /// archive order) and ComicInfo.xml, from the whole file or just its
    /// start. Either can be nil, e.g. when `data` ends before them.
    static func coverAndComicInfo(_ data: Data, isWhole: Bool) -> (cover: Data?, comicInfo: Data?) {
        var pages: [(String, Data)] = []
        var info: Data?
        do {
            try forEachFile(in: data) { entry, read in
                if FolderPath.name(entry.path).caseInsensitiveCompare("ComicInfo.xml") == .orderedSame {
                    info = try read()
                } else if isImage(entry.path) {
                    guard isWhole || pages.isEmpty else { return info == nil }
                    pages.append((entry.path, try read()))
                }
                // From a partial file, stop once both are found.
                return isWhole || info == nil || pages.isEmpty
            }
        } catch {
            // A cut-off file ends in an error; keep what was read before it.
        }
        let first = pages.min { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
        return (first?.1, info)
    }
}
