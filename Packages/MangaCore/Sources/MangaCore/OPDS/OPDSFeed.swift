import Foundation

/// One OPDS catalog page, from either OPDS 1.2 (Atom XML) or OPDS 2.0
/// (JSON). Every URL is already resolved against the page's own URL.
public struct OPDSFeed: Hashable, Sendable {
    public var title: String
    public var entries: [OPDSEntry]
    /// Feed-level links: next, search, start, self…
    public var links: [OPDSLink]
    /// OPDS 2 groups ("Keep Reading", "Libraries"…). Their entries are also
    /// in `entries`; `topLevel` holds only the feed's own.
    public var groups: [OPDSGroup]
    public var topLevel: [OPDSEntry]

    public init(title: String, entries: [OPDSEntry], links: [OPDSLink], groups: [OPDSGroup] = [],
                topLevel: [OPDSEntry]? = nil) {
        self.title = title
        self.entries = entries
        self.links = links
        self.groups = groups
        self.topLevel = topLevel ?? entries
    }

    public var nextURL: URL? { links.first { $0.rel == "next" }?.href }

    /// OPDS 1 OpenSearch description, or an OPDS 2 templated search link.
    public var searchLink: OPDSLink? { links.first { $0.rel == "search" } }

    public var publications: [OPDSEntry] { entries.filter(\.isPublication) }
    /// Folders to browse, without the catalog's own controls (see
    /// `OPDSEntry.isCatalogUtility`).
    public var navigationEntries: [OPDSEntry] {
        entries.filter { !$0.isPublication && !$0.isCatalogUtility && $0.navigationURL != nil }
    }
}

public struct OPDSGroup: Hashable, Sendable {
    public var title: String
    /// The group's own feed (its `self` link), when it has one.
    public var url: URL?
    public var entries: [OPDSEntry]

    public init(title: String, url: URL?, entries: [OPDSEntry]) {
        self.title = title
        self.url = url
        self.entries = entries
    }
}

public struct OPDSLink: Hashable, Sendable {
    public var href: URL
    public var rel: String?
    public var type: String?
    public var title: String?
    /// OPDS-PSE page count (`pse:count`).
    public var pseCount: Int?
    /// OPDS-PSE last read page (`pse:lastRead`), as the server sent it.
    public var pseLastRead: Int?
    /// OPDS 2 `templated: true` (an RFC 6570 URI template).
    public var templated: Bool
    /// The absolute href with any `{…}` template braces left as typed
    /// (`URL` would percent-encode them). Nil when there are none.
    public var template: String?

    public init(href: URL, rel: String? = nil, type: String? = nil, title: String? = nil, pseCount: Int? = nil,
                pseLastRead: Int? = nil, templated: Bool = false, template: String? = nil) {
        self.template = template
        self.href = href
        self.rel = rel
        self.type = type
        self.title = title
        self.pseCount = pseCount
        self.pseLastRead = pseLastRead
        self.templated = templated
    }

    /// The media type without parameters, lower-cased.
    public var baseType: String {
        (type ?? "").split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
    }

    var isFeedType: Bool {
        let t = baseType
        return t == "application/atom+xml" || t == "application/opds+json" || t.isEmpty
    }
}

public struct OPDSEntry: Hashable, Sendable {
    public var id: String
    public var title: String
    public var summary: String?
    public var authors: [String]
    public var categories: [String]
    public var updated: Date?
    public var links: [OPDSLink]
    /// OPDS 2 publication images (OPDS 1 images are links).
    public var images: [URL]
    /// OPDS 2: number of pages, when the server says.
    public var numberOfPages: Int?

    public init(id: String, title: String, summary: String? = nil, authors: [String] = [], categories: [String] = [],
                updated: Date? = nil, links: [OPDSLink] = [], images: [URL] = [], numberOfPages: Int? = nil) {
        self.id = id
        self.title = title
        self.summary = summary
        self.authors = authors
        self.categories = categories
        self.updated = updated
        self.links = links
        self.images = images
        self.numberOfPages = numberOfPages
    }

    public static let pseRel = "http://vaemendis.net/opds-pse/stream"
    static let acquisitionPrefix = "http://opds-spec.org/acquisition"

    /// Page streaming (OPDS-PSE): a URL template with `{pageNumber}`.
    public var pseLink: OPDSLink? { links.first { $0.rel == Self.pseRel } }

    /// OPDS 2 DiViNa manifest: a JSON list of page images with sizes.
    public var divinaManifest: URL? {
        links.first { $0.baseType == "application/divina+json" }?.href
    }

    /// Downloadable files, open access first.
    public var acquisitions: [OPDSLink] {
        let all = links.filter { ($0.rel ?? "").hasPrefix(Self.acquisitionPrefix) }
        let open = all.filter { $0.rel == Self.acquisitionPrefix + "/open-access" }
        return open + all.filter { $0.rel != Self.acquisitionPrefix + "/open-access" }
    }

    /// The best file to download for reading, by format preference.
    public var preferredAcquisition: OPDSLink? {
        let ranked = acquisitions.map { ($0, ContentKind(mediaType: $0.baseType, url: $0.href)) }
        // Comics as pages first; an EPUB reflows, so it beats a PDF of the
        // same book on a TV.
        for kind in [ContentKind.comicArchive, .epub, .pdf, .text] {
            if let match = ranked.first(where: { $0.1 == kind }) { return match.0 }
        }
        return acquisitions.first
    }

    public var isPublication: Bool { pseLink != nil || divinaManifest != nil || !acquisitions.isEmpty }

    /// Where a navigation entry leads (`subsection`, a catalog link, or any
    /// feed-typed link).
    public var navigationURL: URL? {
        let candidates = links.filter { !($0.rel ?? "").hasPrefix(Self.acquisitionPrefix) && $0.rel != Self.pseRel }
        let preferred = candidates.first { link in
            let rel = link.rel ?? ""
            return link.isFeedType && (rel == "subsection" || rel.isEmpty || rel == "alternate" || rel.hasPrefix("http://opds-spec.org/sort")
                || rel == "http://opds-spec.org/crawlable" || rel == "collection" || rel == "related")
        }
        return (preferred ?? candidates.first { $0.isFeedType && !$0.baseType.isEmpty })?.href
    }

    /// Link relations that move around the catalog instead of opening a
    /// folder of books.
    static let utilityRels: Set<String> = ["start", "up", "first", "last", "next", "previous", "prev", "search",
                                           "http://opds-spec.org/facet", "http://opds-spec.org/shelf"]

    /// A navigation entry that's really a catalog control: "⌂ Start of
    /// catalog", "↑ Up", "➠ Order By Date" (servers like Codex list these as
    /// entries for readers without facet support). Never a series or a
    /// section, so the app hides them everywhere.
    public var isCatalogUtility: Bool {
        guard !isPublication else { return false }
        let navigation = links.filter { $0.isFeedType && !($0.rel ?? "").hasPrefix(Self.acquisitionPrefix) }
        if !navigation.isEmpty, navigation.allSatisfy({ Self.utilityRels.contains($0.rel ?? "") }) { return true }
        if links.contains(where: { $0.rel == "http://opds-spec.org/facet" }) { return true }
        guard let first = title.trimmingCharacters(in: .whitespaces).unicodeScalars.first else { return false }
        return Self.isControlGlyph(first)
    }

    /// Arrows, the house sign and similar symbols that start control titles.
    static func isControlGlyph(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2190...0x21FF, // Arrows
             0x2302, // ⌂
             0x2794...0x27BF, // Dingbat arrows (➠)
             0x27F0...0x27FF, 0x2900...0x297F, // Supplemental arrows
             0x2B00...0x2BFF, // Miscellaneous symbols and arrows
             0x25B2...0x25C5, // ▲ ► ▼ ◄ and friends
             0x00AB, 0x00BB: // « »
            return true
        default:
            return false
        }
    }

    /// Thumbnail first, then full image.
    public var coverURL: URL? {
        let thumb = links.first { $0.rel == "http://opds-spec.org/image/thumbnail" || $0.rel == "http://opds-spec.org/thumbnail" }
        let image = links.first { $0.rel == "http://opds-spec.org/image" || $0.rel == "http://opds-spec.org/cover" }
        return thumb?.href ?? images.first ?? image?.href
    }
}

/// What kind of file an acquisition link points at.
public enum ContentKind: Equatable, Sendable {
    case comicArchive
    case pdf
    case epub
    case text
    case other

    public init(mediaType: String, url: URL?) {
        let ext = url?.pathExtension.lowercased() ?? ""
        switch mediaType {
        case "application/zip", "application/x-zip-compressed", "application/vnd.comicbook+zip", "application/x-cbz",
             "application/vnd.comicbook-zip", "application/x-cbr", "application/vnd.comicbook-rar", "application/x-rar",
             "application/vnd.rar", "application/x-rar-compressed", "application/x-cb7", "application/x-7z-compressed":
            self = .comicArchive
        case "application/pdf": self = .pdf
        case "application/epub+zip": self = .epub
        case "text/plain": self = .text
        default:
            switch ext {
            case "cbz", "zip", "cbr", "rar", "cb7", "7z": self = .comicArchive
            case "pdf": self = .pdf
            case "epub": self = .epub
            case "txt": self = .text
            default: self = .other
            }
        }
    }
}

extension ContentKind {
    /// How the app reads a downloaded file of this kind. Nil for comic
    /// archives (page images, the default) and unsupported files.
    var contentFormat: ContentFormat? {
        switch self {
        case .comicArchive, .other: return nil
        case .pdf: return .pdf
        case .epub: return .epub
        case .text: return .text
        }
    }

    /// EPUB or plain text: read in the book reader from the downloaded file.
    var isBook: Bool { self == .epub || self == .text }
}
