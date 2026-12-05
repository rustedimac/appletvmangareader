import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif

/// Covers for PDF and EPUB books in a Folder library, made on device
/// because neither format has a picture file to point at.
///
/// - EPUB: the picture the package names as its cover (EPUB 3's
///   `cover-image` property, EPUB 2's `<meta name="cover">`, else an
///   image item called "cover"), else the first picture on the first
///   page, else the first picture in the book. EPUBs are ZIPs, so only
///   the central directory, the package document and that one picture
///   are read (`RangedZip`).
/// - PDF: page 1, drawn with CoreGraphics (tvOS has no PDFKit). The
///   document reads the file through `ShareReader`, which fetches only
///   the blocks CoreGraphics asks for (the cross-reference table at the
///   end and page 1's objects), so a 300 MB PDF on a NAS costs a few
///   hundred KB, not the whole file.
///
/// Both are made the first time a poster asks and kept in
/// `BookCoverStore` (Caches, size-capped), on top of the image pipeline's
/// own cache, so scrolling back never draws a page twice.
enum BookCovers {
    typealias Reader = ShareReader.Reader

    // MARK: EPUB

    /// The cover picture's bytes, or nil when the book has no pictures.
    static func epubCover(_ zip: RangedZip) async throws -> Data? {
        guard let path = try await epubCoverPath(zip), let entry = zip.entries.first(where: { $0.path == path }) else {
            return nil
        }
        return try await zip.extract(entry)
    }

    /// The path inside the EPUB of its cover picture.
    static func epubCoverPath(_ zip: RangedZip) async throws -> String? {
        let byPath = Dictionary(zip.entries.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let images = ZipArchive.imageEntries(zip.entries)
        guard !images.isEmpty else { return nil }

        guard let containerEntry = byPath["META-INF/container.xml"] ?? zip.entry(named: "container.xml"),
              let rootPath = XMLScan.firstAttribute("full-path", ofElement: "rootfile", in: try await zip.extract(containerEntry)),
              let opfEntry = byPath[normalized(rootPath)] else {
            return images.first?.path
        }
        let opf = OPFDocument(try await zip.extract(opfEntry))
        let base = folder(of: opfEntry.path)
        func path(_ item: OPFDocument.ManifestItem) -> String { resolve(item.href, base: base) }
        let pictures = opf.manifest.filter { isPicture($0.mediaType) && byPath[path($0)] != nil }

        if let item = pictures.first(where: { $0.properties.split(separator: " ").contains("cover-image") })
            ?? opf.coverID.flatMap({ id in pictures.first { $0.id == id } })
            ?? pictures.first(where: { $0.id.lowercased().contains("cover") })
            ?? pictures.first(where: { FolderPath.name($0.href).lowercased().contains("cover") }) {
            return path(item)
        }
        // The first page: a picture itself (comics made into EPUBs), or
        // the first picture it shows.
        let byID = Dictionary(opf.manifest.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if let first = opf.spine.first.flatMap({ byID[$0] }) {
            let firstPath = path(first)
            if isPicture(first.mediaType), byPath[firstPath] != nil { return firstPath }
            if let entry = byPath[firstPath], entry.uncompressedSize < 512 * 1024,
               let src = firstPictureReference(in: try await zip.extract(entry)) {
                let picture = resolve(src, base: folder(of: firstPath))
                if byPath[picture] != nil, isPictureName(picture) { return picture }
            }
        }
        return (pictures.first.map(path)) ?? images.first?.path
    }

    static func isPicture(_ mediaType: String) -> Bool {
        let type = mediaType.lowercased()
        return type.hasPrefix("image/") && !type.contains("svg")
    }

    static func isPictureName(_ path: String) -> Bool {
        ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "avif", "bmp", "jxl"]
            .contains((path as NSString).pathExtension.lowercased())
    }

    /// The `src` of the first `<img>`, or the `href` of the first SVG
    /// `<image>` (how many EPUBs wrap a full-page cover), in a page.
    static func firstPictureReference(in page: Data) -> String? {
        let html = String(decoding: page, as: UTF8.self)
        let pattern = #"<(?:[a-zA-Z]+:)?(?:img|image)\b[^>]*?\s(?:src|xlink:href|href)\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        return String(html[range])
    }

    /// The folder part of a path inside the ZIP ("OEBPS/content.opf" → "OEBPS").
    static func folder(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    /// A manifest or page href made into a ZIP entry path: relative to
    /// `base`, `..` and `.` applied, percent escapes and any `#fragment`
    /// removed.
    static func resolve(_ href: String, base: String) -> String {
        var target = href.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = target.firstIndex(of: "#") { target = String(target[..<hash]) }
        target = target.removingPercentEncoding ?? target
        if target.hasPrefix("/") { return normalized(target) }
        return normalized(base.isEmpty ? target : base + "/" + target)
    }

    static func normalized(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch part {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(part)
            }
        }
        return parts.joined(separator: "/")
    }

    // MARK: PDF

    /// Longer side of a drawn PDF cover, in pixels: sharp on the largest
    /// poster (Apple TV, iPad 13") without drawing a full page.
    static let pdfCoverLongSide: Double = 1000

    /// Most bytes read from a PDF for its cover. A damaged PDF whose
    /// cross-reference table is missing makes CoreGraphics scan the whole
    /// file; past this the cover gives up and the poster keeps its
    /// placeholder.
    static let pdfReadLimit = 48 * 1024 * 1024

    /// Page 1 of the PDF as a JPEG, or nil when it can't be drawn
    /// (damaged, password protected, or not a PDF).
    static func pdfCover(size: Int, read: @escaping Reader) async -> Data? {
        #if canImport(CoreGraphics) && canImport(ImageIO)
        guard size > 0 else { return nil }
        // CoreGraphics reads synchronously, and each read waits on an
        // async one from the share.
        return await ShareReader.blocking {
            drawFirstPage(ShareReader(size: size, limit: pdfReadLimit, read: read))
        }
        #else
        return nil
        #endif
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    static func drawFirstPage(_ data: ShareReader) -> Data? {
        guard let provider = data.makeProvider(), let doc = CGPDFDocument(provider),
              !doc.isEncrypted || doc.unlockWithPassword(""),
              let page = doc.page(at: 1),
              let image = LocalPDFRenderer.image(of: page, longSide: pdfCoverLongSide) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out as CFMutableData, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return out as Data
    }
    #endif
}

/// Covers made from PDFs and EPUBs, in Caches, trimmed oldest first past
/// `limit`. Keyed by server, book path and the book's size and date, so
/// a changed file gets a new cover.
public final class BookCoverStore: @unchecked Sendable {
    public static let shared = BookCoverStore(directory: BookCoverStore.defaultDirectory(), limit: 64 * 1024 * 1024)

    let cache: DiskImageCache

    public init(directory: URL, limit: Int) {
        cache = DiskImageCache(directory: directory, limit: limit)
    }

    static func defaultDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("FolderBookCovers", isDirectory: true)
    }

    static func key(server: String, path: String, version: String?) -> String {
        "\(server)\n\(path)\n\(version ?? "")"
    }

    func cover(for key: String) -> Data? { cache.data(for: key) }
    func store(_ data: Data, for key: String) { cache.store(data, for: key) }
}
