import Foundation
import CArchive

/// Comic archives other than plain ZIP: CBR/RAR (RAR 4 and RAR 5) and CB7/7z,
/// read with the vendored libarchive (`Sources/CArchive`). CBZ keeps using
/// `ZipArchive`; this is the fallback for anything that isn't a ZIP inside.
///
/// 7z's LZMA and LZMA2 (what most CB7 files use) come from the `CLZMA`
/// target, a decoder-only liblzma. Archives with a password, and the rare
/// 7z compressed with BZip2, can't be read; they get an error that says so.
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
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            try forEachFile(open: { a in archive_read_open_memory(a, raw.baseAddress, raw.count) }, visit)
        }
    }

    /// The same, reading through `file` (a book on a share, fetched only
    /// where libarchive looks). Blocks: call it inside `ShareReader.blocking`.
    static func forEachFile(in file: ShareReader, _ visit: (Entry, () throws -> Data) throws -> Bool) throws {
        let reader = ArchiveFileReader(file)
        try withExtendedLifetime(reader) {
            try forEachFile(open: { a in reader.open(a) }, visit)
        }
    }

    private static func forEachFile(open: (OpaquePointer) -> Int32,
                                    _ visit: (Entry, () throws -> Data) throws -> Bool) throws {
        guard let a = archive_read_new() else { throw ZipArchive.ZipError.corrupt("libarchive") }
        defer { archive_read_free(a) }
        archive_read_support_format_rar(a)
        archive_read_support_format_rar5(a)
        archive_read_support_format_zip(a)
        archive_read_support_format_7zip(a)
        guard open(a) == ARCHIVE_OK else { throw error(a, "archive") }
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

    static func readData(_ a: OpaquePointer, expected: Int) throws -> Data {
        var out = Data()
        // The size comes from the archive: never reserve past the limit.
        if expected > 0 { out.reserveCapacity(min(expected, ZipArchive.maxEntryBytes)) }
        var buffer = [UInt8](repeating: 0, count: 256 * 1024)
        while true {
            let n = buffer.withUnsafeMutableBytes { archive_read_data(a, $0.baseAddress, $0.count) }
            if n == 0 { break }
            guard n > 0 else { throw error(a, "data") }
            out.append(contentsOf: buffer[0..<n])
            guard out.count <= ZipArchive.maxEntryBytes else {
                throw ZipArchive.ZipError.unsupported("a file over 256 MB")
            }
        }
        return out
    }

    static func error(_ a: OpaquePointer, _ what: String) -> Error {
        let text = archive_error_string(a).map { String(cString: $0) } ?? what
        if text.localizedCaseInsensitiveContains("passphrase") || text.localizedCaseInsensitiveContains("encrypt") {
            return ZipArchive.ZipError.unsupported("a password")
        }
        if text.localizedCaseInsensitiveContains("BZ2") || text.localizedCaseInsensitiveContains("bzip2") {
            return ZipArchive.ZipError.unsupported("BZip2 compression")
        }
        if text.localizedCaseInsensitiveContains("Unrecognized archive format") {
            return ZipArchive.ZipError.notAZip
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
    /// start. Either can be nil, e.g. when `data` ends before them. Without
    /// `cover` the pages aren't unpacked, so a damaged one doesn't matter,
    /// nor does a damaged ComicInfo.xml without `comicInfo`.
    static func coverAndComicInfo(_ data: Data, isWhole: Bool, cover wantsCover: Bool = true, comicInfo wantsInfo: Bool = true)
        -> (cover: Data?, comicInfo: Data?, error: Error?) {
        coverAndComicInfo(isWhole: isWhole, wantsCover: wantsCover, wantsInfo: wantsInfo) { visit in
            try forEachFile(in: data, visit)
        }
    }

    /// The same for an archive on a share, read through `file` in archive
    /// order: libarchive fetches a 7z's header from the end of the file and
    /// unpacks from the start, so a 300 MB CB7's cover costs its header and
    /// first page. RAR has no header to jump to, so it's read from the
    /// start. Finds one or the other: the first page, or with `comicInfo`
    /// ComicInfo.xml, skipping the pages before it (a solid archive's have
    /// to be unpacked). Blocks: call it inside `ShareReader.blocking`.
    static func coverAndComicInfo(_ file: ShareReader, comicInfo wantsInfo: Bool)
        -> (cover: Data?, comicInfo: Data?, error: Error?) {
        var found = coverAndComicInfo(isWhole: false, wantsCover: !wantsInfo, wantsInfo: wantsInfo) { visit in
            try forEachFile(in: file, visit)
        }
        // To libarchive a read that stopped is the end of a cut-off file.
        if file.failed { found.error = file.readError ?? ZipArchive.ZipError.tooLong }
        return found
    }

    private static func coverAndComicInfo(isWhole: Bool, wantsCover: Bool, wantsInfo: Bool,
                                          _ each: ((Entry, () throws -> Data) throws -> Bool) throws -> Void)
        -> (cover: Data?, comicInfo: Data?, error: Error?) {
        // Only the page that sorts first is kept, never every page at once.
        var cover: (name: String, data: Data)?
        var info: Data?
        var failure: Error?
        do {
            try each { entry, read in
                if FolderPath.name(entry.path).caseInsensitiveCompare("ComicInfo.xml") == .orderedSame {
                    if wantsInfo { info = try read() }
                } else if wantsCover, isImage(entry.path) {
                    if cover.map({ entry.path.localizedStandardCompare($0.name) == .orderedAscending }) ?? true {
                        cover = (entry.path, try read())
                    }
                }
                // Stop once everything wanted is found; the first page of a
                // whole archive is only known at its end.
                return (wantsInfo && info == nil) || (wantsCover && (isWhole || cover == nil))
            }
        } catch {
            // A cut-off file ends in an error; keep what was read before it.
            failure = error
        }
        return (cover?.data, info, failure)
    }
}

/// libarchive's read, skip and seek callbacks over a `ShareReader`.
private final class ArchiveFileReader {
    let file: ShareReader
    var position = 0
    let chunk: Int
    let buffer: UnsafeMutableRawPointer

    init(_ file: ShareReader) {
        self.file = file
        chunk = file.minimumRead
        buffer = UnsafeMutableRawPointer.allocate(byteCount: chunk, alignment: 16)
    }
    deinit { buffer.deallocate() }

    func open(_ a: OpaquePointer) -> Int32 {
        let me = Unmanaged.passUnretained(self).toOpaque()
        archive_read_set_callback_data(a, me)
        archive_read_set_read_callback(a) { _, data, out in
            let reader = Unmanaged<ArchiveFileReader>.fromOpaque(data!).takeUnretainedValue()
            // Hand libarchive one read's worth at a time, so a skip that
            // follows can jump over the rest instead of fetching it. It
            // ends where a block does, so no second block is fetched.
            let n = reader.file.copy(into: reader.buffer, position: reader.position,
                                     count: reader.chunk - reader.position % ShareReader.blockSize)
            reader.position += n
            out?.pointee = UnsafeRawPointer(reader.buffer)
            return n
        }
        archive_read_set_skip_callback(a) { _, data, request in
            let reader = Unmanaged<ArchiveFileReader>.fromOpaque(data!).takeUnretainedValue()
            let skipped = max(0, min(Int(request), reader.file.size - reader.position))
            reader.position += skipped
            return la_int64_t(skipped)
        }
        archive_read_set_seek_callback(a) { _, data, offset, whence in
            let reader = Unmanaged<ArchiveFileReader>.fromOpaque(data!).takeUnretainedValue()
            let base: Int
            switch whence {
            case SEEK_CUR: base = reader.position
            case SEEK_END: base = reader.file.size
            default: base = 0
            }
            let target = base + Int(offset)
            guard target >= 0, target <= reader.file.size else { return la_int64_t(ARCHIVE_FATAL) }
            reader.position = target
            return la_int64_t(target)
        }
        return archive_read_open1(a)
    }
}
