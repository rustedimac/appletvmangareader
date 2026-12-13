import Foundation

/// Reads single entries of a ZIP/CBZ without fetching the whole file: the
/// end of the file for the central directory, then just the bytes of the
/// entry wanted. Used for covers (the first page) and ComicInfo.xml from
/// archives on a share, where a whole archive can be hundreds of MB.
struct RangedZip: Sendable {
    typealias Reader = @Sendable (Range<Int>) async throws -> Data

    let size: Int
    let entries: [ZipArchive.Entry]
    let read: Reader

    /// Bytes read from the end of the file in one go. Covers the end
    /// record and, for most comic archives, the whole central directory.
    static let tailLength = 128 * 1024

    static func open(size: Int, tailLength: Int = RangedZip.tailLength, read: @escaping Reader) async throws -> RangedZip {
        guard size >= 22 else { throw ZipArchive.ZipError.notAZip }
        let tailStart = max(0, size - max(22, tailLength))
        let tail = try await read(tailStart..<size)
        let end = try ZipArchive.endOfDirectory(tail)
        let entries: [ZipArchive.Entry]
        if end.offset >= tailStart {
            entries = try ZipArchive.parseDirectory(tail, at: end.offset - tailStart, count: end.count)
        } else {
            guard end.size > 0, end.offset + end.size <= size else { throw ZipArchive.ZipError.corrupt("central directory") }
            let directory = try await read(end.offset..<(end.offset + end.size))
            entries = try ZipArchive.parseDirectory(directory, at: 0, count: end.count)
        }
        return RangedZip(size: size, entries: entries, read: read)
    }

    var imageEntries: [ZipArchive.Entry] { ZipArchive.imageEntries(entries) }

    /// The entry named `name` (any folder, any case), e.g. ComicInfo.xml.
    func entry(named name: String) -> ZipArchive.Entry? {
        entries.first { !$0.isDirectory && FolderPath.name($0.path).caseInsensitiveCompare(name) == .orderedSame }
    }

    func extract(_ entry: ZipArchive.Entry) async throws -> Data {
        let o = entry.localHeaderOffset
        // An offset past the end would make a backwards range (a crash).
        guard o >= 0, o + 30 <= size else { throw ZipArchive.ZipError.corrupt("local header") }
        // The local header's name and extra field lengths can differ from
        // the central directory's, so read the header first.
        let header = try await read(o..<(o + 30))
        guard header.count == 30, ZipArchive.u32(header, 0) == 0x04034b50 else {
            throw ZipArchive.ZipError.corrupt("local header")
        }
        let start = o + 30 + Int(ZipArchive.u16(header, 26)) + Int(ZipArchive.u16(header, 28))
        guard start + entry.compressedSize <= size else { throw ZipArchive.ZipError.corrupt("entry data") }
        let compressed = try await read(start..<(start + entry.compressedSize))
        guard compressed.count == entry.compressedSize else { throw ZipArchive.ZipError.corrupt("entry data") }
        switch entry.method {
        case 0: return compressed
        case 8: return try ZipArchive.inflate(compressed, size: entry.uncompressedSize)
        default: throw ZipArchive.ZipError.unsupported("compression method \(entry.method)")
        }
    }
}
