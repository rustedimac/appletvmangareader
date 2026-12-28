import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// What an EPUB 3 package says about how it wants to be read, beyond the
/// title, spine and contents `EPUBPackage` already holds: page direction,
/// fixed layout, spine items kept out of the reading order, landmarks and
/// print page numbers, recorded narration (media overlays), the fonts it
/// ships and its accessibility notes.
///
/// `spine` runs parallel to `EPUBPackage.sections`, so `spine[3]` describes
/// section 3.
public struct EPUBDetails: Hashable, Sendable {
    /// The direction pages turn (`page-progression-direction` on the spine).
    public enum PageProgression: String, Hashable, Sendable {
        /// The book doesn't say; the reader decides.
        case unspecified
        case leftToRight
        case rightToLeft

        /// nil when the book doesn't say.
        public var readingDirection: ReadingDirection? {
            switch self {
            case .unspecified: return nil
            case .leftToRight: return .leftToRight
            case .rightToLeft: return .rightToLeft
            }
        }
    }

    /// `rendition:layout`.
    public enum Layout: String, Hashable, Sendable {
        case reflowable
        /// Fixed layout (`pre-paginated`): every spine item is one page of a
        /// set size.
        case fixed
    }

    /// `rendition:spread`: when two pages may sit side by side.
    public enum Spread: String, Hashable, Sendable {
        case auto
        case none
        case landscape
        /// `both`, and the deprecated `portrait` which means the same.
        case both
    }

    /// `rendition:orientation`.
    public enum Orientation: String, Hashable, Sendable {
        case auto
        case landscape
        case portrait
    }

    /// Where a fixed page sits in a two-page spread.
    public enum PageSide: String, Hashable, Sendable {
        case left
        case right
        /// Shown alone in the middle, never paired.
        case center
    }

    /// The block direction the text is set in. Japanese novels are usually
    /// `verticalRightToLeft`.
    public enum WritingMode: String, Hashable, Sendable {
        case horizontal
        case verticalRightToLeft
        case verticalLeftToRight
    }

    /// One spine item's own settings.
    public struct SpineItem: Hashable, Sendable {
        /// False for `linear="no"`: pop-up notes, answer keys and other
        /// pages reached only through a link, not by turning pages.
        public var isLinear: Bool
        /// This item's layout: its own override, else the book's.
        public var layout: Layout
        public var spread: Spread
        public var side: PageSide?
        /// The narration file (SMIL) for this item, if it has one.
        public var mediaOverlay: URL?
        /// Length of this item's narration in seconds, when declared.
        public var narrationDuration: TimeInterval?
        /// The page holds JavaScript. Scripts never run in the app.
        public var isScripted: Bool
        public var hasMathML: Bool
        public var hasSVG: Bool

        public init(isLinear: Bool = true, layout: Layout = .reflowable, spread: Spread = .auto, side: PageSide? = nil,
                    mediaOverlay: URL? = nil, narrationDuration: TimeInterval? = nil, isScripted: Bool = false,
                    hasMathML: Bool = false, hasSVG: Bool = false) {
            self.isLinear = isLinear
            self.layout = layout
            self.spread = spread
            self.side = side
            self.mediaOverlay = mediaOverlay
            self.narrationDuration = narrationDuration
            self.isScripted = isScripted
            self.hasMathML = hasMathML
            self.hasSVG = hasSVG
        }
    }

    /// A named place in the book (`<nav epub:type="landmarks">`, or the
    /// EPUB 2 `<guide>`): the cover, where the text starts, the contents.
    public struct Landmark: Hashable, Sendable {
        /// The `epub:type`, e.g. `bodymatter`, `cover`, `toc`.
        public var type: String
        public var title: String
        public var section: Int
        public var anchor: String?

        public init(type: String, title: String, section: Int, anchor: String? = nil) {
            self.type = type
            self.title = title
            self.section = section
            self.anchor = anchor
        }
    }

    /// One print page number (`<nav epub:type="page-list">`).
    public struct PageNumber: Hashable, Sendable {
        /// As printed: "132", "xiv".
        public var label: String
        public var section: Int
        public var anchor: String?

        public init(label: String, section: Int, anchor: String? = nil) {
            self.label = label
            self.section = section
            self.anchor = anchor
        }
    }

    /// What the publisher says about access (`schema:*` metadata).
    public struct Accessibility: Hashable, Sendable {
        public var accessModes: [String] = []
        public var accessModesSufficient: [String] = []
        public var features: [String] = []
        public var hazards: [String] = []
        public var summary: String?
        /// `dcterms:conformsTo`, e.g. an EPUB Accessibility / WCAG level.
        public var conformsTo: [String] = []

        public var isEmpty: Bool {
            accessModes.isEmpty && accessModesSufficient.isEmpty && features.isEmpty && hazards.isEmpty
                && summary == nil && conformsTo.isEmpty
        }
    }

    /// The package version: "3.0", "2.0".
    public var version: String?
    /// The book's unique identifier (also the key for obfuscated fonts).
    public var identifier: String?
    public var pageProgression: PageProgression = .unspecified
    public var layout: Layout = .reflowable
    public var spread: Spread = .auto
    public var orientation: Orientation = .auto
    /// Only set when the package itself says so (`primary-writing-mode`,
    /// used by Japanese and Kindle-made books). Otherwise it comes from the
    /// book's stylesheets.
    public var writingMode: WritingMode?
    public var spine: [SpineItem] = []
    public var landmarks: [Landmark] = []
    public var pageList: [PageNumber] = []
    /// The cover picture (`properties="cover-image"`, or EPUB 2's
    /// `<meta name="cover">`).
    public var coverImage: URL?
    /// Font files in the book.
    public var fonts: [URL] = []
    /// Files the book marks as obfuscated or encrypted
    /// (`META-INF/encryption.xml`), by algorithm URI.
    public var encrypted: [URL: String] = [:]
    /// Whole-book narration length in seconds, when declared.
    public var narrationDuration: TimeInterval?
    /// CSS class the book wants on the text being narrated
    /// (`media:active-class`).
    public var narrationActiveClass: String?
    /// CSS class for the whole document while narration plays
    /// (`media:playback-active-class`).
    public var narrationPlaybackClass: String?
    public var accessibility = Accessibility()

    public init() {}

    /// The IDPF font obfuscation algorithm, which the app can undo.
    public static let fontObfuscation = "http://www.idpf.org/2008/embedding"
    /// Font obfuscation (IDPF's, and Adobe's older one) only hides fonts;
    /// the book itself is readable. Anything else is copy protection.
    static let fontObfuscations: Set<String> = [fontObfuscation, "http://ns.adobe.com/pdf/enc#RC"]

    /// Any spine item is a fixed page.
    public var hasFixedPages: Bool { spine.contains { $0.layout == .fixed } }
    /// Every spine item is a fixed page.
    public var isFixedLayout: Bool { !spine.isEmpty && spine.allSatisfy { $0.layout == .fixed } }
    /// Any spine item carries recorded narration.
    public var hasNarration: Bool { spine.contains { $0.mediaOverlay != nil } }
    /// The book is protected by something other than font obfuscation
    /// (DRM): the app can't read it.
    public var hasDRM: Bool { encrypted.values.contains { !Self.fontObfuscations.contains($0) } }

    /// Sections reached by turning pages, in order.
    public var readingOrder: [Int] { spine.indices.filter { spine[$0].isLinear } }

    /// Where the text starts (the `bodymatter` landmark, or EPUB 2's
    /// `text` guide entry), for opening a new book past its front matter.
    public var startOfText: Landmark? {
        landmarks.first { $0.type.split(separator: " ").contains("bodymatter") }
            ?? landmarks.first { $0.type == "text" }
    }

    /// The print page typed into Go to Page: "132", "XIV".
    public func pageNumber(_ typed: String) -> PageNumber? {
        let label = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return pageList.first { $0.label.caseInsensitiveCompare(label) == .orderedSame }
    }

    /// The print page a place in the book falls on: the last page number
    /// at or before `section` (and, inside that section, before the block
    /// carrying one of `anchorsSoFar`).
    public func printPage(section: Int, anchorsSoFar: Set<String>? = nil) -> String? {
        var best: PageNumber?
        for page in pageList {
            if page.section < section {
                best = page
            } else if page.section == section {
                guard let seen = anchorsSoFar else { best = page; continue }
                if page.anchor == nil || seen.contains(page.anchor!) { best = page }
            } else {
                break
            }
        }
        return best?.label
    }
}

// MARK: - Reading the package

extension EPUBDetails {
    /// Reads the details from an unpacked EPUB. `sections` is the reading
    /// list `EPUBPackage` built, so indexes match.
    init(opf: OPFDetails, opfURL: URL, folder: URL, sections: [EPUBPackage.Item]) {
        version = opf.version
        identifier = opf.identifiers[opf.uniqueIdentifierID ?? ""] ?? opf.identifiers.values.first
        switch opf.pageProgression?.lowercased() {
        case "rtl": pageProgression = .rightToLeft
        case "ltr": pageProgression = .leftToRight
        default: pageProgression = .unspecified
        }

        // Book-wide rendition settings: EPUB 3 properties first, then the
        // older hints (Apple's display options, Kindle's metadata).
        let global = opf.properties
        layout = Self.layout(global["rendition:layout"]?.first) ?? .reflowable
        spread = Self.spread(global["rendition:spread"]?.first) ?? .auto
        orientation = Orientation(rawValue: global["rendition:orientation"]?.first ?? "") ?? .auto
        if global["rendition:layout"] == nil {
            let named = opf.named
            if named["fixed-layout"]?.lowercased() == "true" || named["book-type"]?.lowercased() == "comic"
                || Self.appleDisplayOption("fixed-layout", in: folder) == "true" {
                layout = .fixed
            }
        }
        switch opf.named["primary-writing-mode"]?.lowercased() {
        case "vertical-rl": writingMode = .verticalRightToLeft
        case "vertical-lr": writingMode = .verticalLeftToRight
        case "horizontal-lr", "horizontal-rl": writingMode = .horizontal
        default: writingMode = nil
        }
        if pageProgression == .unspecified, let mode = opf.named["primary-writing-mode"]?.lowercased(), mode.hasSuffix("-rl") {
            pageProgression = .rightToLeft
        }

        narrationDuration = global["media:duration"]?.first.flatMap(SMILClock.seconds)
        narrationActiveClass = global["media:active-class"]?.first
        narrationPlaybackClass = global["media:playback-active-class"]?.first

        accessibility.accessModes = global["schema:accessMode"] ?? []
        accessibility.accessModesSufficient = global["schema:accessModeSufficient"] ?? []
        accessibility.features = global["schema:accessibilityFeature"] ?? []
        accessibility.hazards = global["schema:accessibilityHazard"] ?? []
        accessibility.summary = global["schema:accessibilitySummary"]?.first
        accessibility.conformsTo = (global["dcterms:conformsTo"] ?? []) + opf.conformsToLinks

        // Manifest.
        var byID: [String: (item: OPFDetails.Item, url: URL)] = [:]
        for item in opf.manifest {
            guard let url = EPUBPackage.resolve(item.href, relativeTo: opfURL), EPUBPackage.isInside(url, folder) else { continue }
            byID[item.id] = (item, url)
            let type = item.mediaType.lowercased()
            if type.hasPrefix("font/") || type.contains("opentype") || type.contains("font-") || type.contains("truetype")
                || ["otf", "ttf", "woff", "woff2"].contains(url.pathExtension.lowercased()) {
                fonts.append(url)
            }
            if coverImage == nil, item.properties.contains("cover-image") { coverImage = url }
        }
        if coverImage == nil, let id = opf.named["cover"], let cover = byID[id], cover.item.mediaType.hasPrefix("image/") {
            coverImage = cover.url
        }

        // Spine, kept in step with `sections` (same filter, same order).
        var remaining = sections[...]
        for ref in opf.spine {
            guard let entry = opf.readableID(ref.idref).flatMap({ byID[$0] }), let next = remaining.first,
                  next.url == entry.url else { continue }
            remaining = remaining.dropFirst()
            var item = SpineItem(layout: layout, spread: spread)
            item.isLinear = ref.linear?.lowercased() != "no"
            for property in ref.properties {
                switch property {
                case "rendition:layout-pre-paginated": item.layout = .fixed
                case "rendition:layout-reflowable": item.layout = .reflowable
                case "rendition:spread-none": item.spread = Spread.none
                case "rendition:spread-landscape": item.spread = .landscape
                case "rendition:spread-both", "rendition:spread-portrait": item.spread = .both
                case "rendition:spread-auto": item.spread = .auto
                case "page-spread-left", "rendition:page-spread-left": item.side = .left
                case "page-spread-right", "rendition:page-spread-right": item.side = .right
                case "rendition:page-spread-center", "page-spread-center": item.side = .center
                default: break
                }
            }
            item.isScripted = entry.item.properties.contains("scripted")
            item.hasMathML = entry.item.properties.contains("mathml")
            item.hasSVG = entry.item.properties.contains("svg") || entry.item.mediaType == "image/svg+xml"
            if let overlayID = entry.item.mediaOverlay, let overlay = byID[overlayID] {
                item.mediaOverlay = overlay.url
                item.narrationDuration = opf.refined[overlayID]?["media:duration"].flatMap(SMILClock.seconds)
            }
            spine.append(item)
        }
        // A spine that didn't line up (shouldn't happen) still gets one
        // entry per section.
        while spine.count < sections.count { spine.append(SpineItem(layout: layout, spread: spread)) }

        // Landmarks and page numbers from the navigation document, then the
        // EPUB 2 guide.
        let indexByPath = Dictionary(sections.enumerated().map { (EPUBPackage.key($1.url), $0) }, uniquingKeysWith: { a, _ in a })
        if let nav = byID.values.first(where: { $0.item.properties.contains("nav") }),
           let data = FileManager.default.contents(atPath: nav.url.path) {
            let html = String(decoding: data, as: UTF8.self)
            landmarks = NavLinks.links(html, type: "landmarks").compactMap { link in
                guard let section = Self.section(link.href, base: nav.url, in: indexByPath) else { return nil }
                return Landmark(type: link.type, title: link.title, section: section, anchor: EPUBPackage.fragment(link.href))
            }
            pageList = NavLinks.links(html, type: "page-list").compactMap { link in
                guard let section = Self.section(link.href, base: nav.url, in: indexByPath), !link.title.isEmpty else { return nil }
                return PageNumber(label: link.title, section: section, anchor: EPUBPackage.fragment(link.href))
            }
        }
        if landmarks.isEmpty {
            landmarks = opf.guide.compactMap { ref in
                guard let section = Self.section(ref.href, base: opfURL, in: indexByPath) else { return nil }
                return Landmark(type: ref.type, title: ref.title, section: section, anchor: EPUBPackage.fragment(ref.href))
            }
        }

        // Obfuscated fonts and DRM.
        let encryption = folder.appendingPathComponent("META-INF/encryption.xml")
        if let data = FileManager.default.contents(atPath: encryption.path) {
            for (uri, algorithm) in EncryptionDocument(data).resources {
                if let url = EPUBPackage.resolve(uri, relativeTo: folder.appendingPathComponent("x")), EPUBPackage.isInside(url, folder) {
                    encrypted[url] = algorithm
                }
            }
        }
    }

    private static func section(_ href: String, base: URL, in sections: [String: Int]) -> Int? {
        EPUBPackage.resolve(href, relativeTo: base).flatMap { sections[EPUBPackage.key($0)] }
    }

    static func layout(_ value: String?) -> Layout? {
        switch value?.lowercased() {
        case "pre-paginated": return .fixed
        case "reflowable": return .reflowable
        default: return nil
        }
    }

    static func spread(_ value: String?) -> Spread? {
        switch value?.lowercased() {
        case "none": return Spread.none
        case "landscape": return .landscape
        case "both", "portrait": return .both
        case "auto": return .auto
        default: return nil
        }
    }

    /// Apple's pre-EPUB 3 switch for fixed layout:
    /// `META-INF/com.apple.ibooks.display-options.xml`.
    static func appleDisplayOption(_ name: String, in folder: URL) -> String? {
        let url = folder.appendingPathComponent("META-INF/com.apple.ibooks.display-options.xml")
        guard let data = FileManager.default.contents(atPath: url.path) else { return nil }
        var inOption = false
        for token in HTMLTokenizer(String(decoding: data, as: UTF8.self)) {
            switch token {
            case .start("option", let attributes, _): inOption = attributes["name"] == name
            case .text(let text) where inOption:
                return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            case .end("option"): inOption = false
            default: break
            }
        }
        return nil
    }
}

extension EPUBPackage {
    /// The size a fixed-layout page was designed at, from its
    /// `<meta name="viewport" content="width=…, height=…">` (or an SVG
    /// page's `viewBox`). Nil when the page doesn't say.
    public func pageSize(ofSection index: Int) -> (width: Double, height: Double)? {
        guard sections.indices.contains(index),
              let data = FileManager.default.contents(atPath: sections[index].url.path) else { return nil }
        return Self.pageSize(in: String(decoding: data, as: UTF8.self))
    }

    static func pageSize(in document: String) -> (width: Double, height: Double)? {
        for token in HTMLTokenizer(document) {
            switch token {
            case .start("meta", let attributes, _) where attributes["name"]?.lowercased() == "viewport":
                var values: [String: Double] = [:]
                for part in (attributes["content"] ?? "").split(whereSeparator: { $0 == "," || $0 == ";" }) {
                    let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                    guard pair.count == 2 else { continue }
                    let digits = pair[1].prefix { $0.isNumber || $0 == "." }
                    if let number = Double(digits) { values[pair[0].lowercased()] = number }
                }
                if let w = values["width"], let h = values["height"], w > 0, h > 0 { return (w, h) }
            case .start("svg", let attributes, _):
                let box = (attributes["viewbox"] ?? "").split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
                if box.count == 4, box[2] > 0, box[3] > 0 { return (box[2], box[3]) }
                return nil
            case .start("body", _, _):
                return nil
            default:
                break
            }
        }
        return nil
    }
}

// MARK: - Package document, second pass

/// The parts of the OPF that `OPFDocument` doesn't keep.
struct OPFDetails {
    struct Item {
        var id: String
        var href: String
        var mediaType: String
        var properties: Set<String>
        var mediaOverlay: String?
        var fallback: String?
    }
    struct ItemRef { var idref: String; var linear: String?; var properties: Set<String> }
    struct GuideRef { var type: String; var title: String; var href: String }

    var version: String?
    var uniqueIdentifierID: String?
    /// `dc:identifier` values by their `id`.
    var identifiers: [String: String] = [:]
    var pageProgression: String?
    /// `<meta property="…">value</meta>` without `refines`.
    var properties: [String: [String]] = [:]
    /// `<meta refines="#id" property="…">value</meta>`, by id.
    var refined: [String: [String: String]] = [:]
    /// `<meta name="…" content="…"/>` (EPUB 2 style).
    var named: [String: String] = [:]
    var conformsToLinks: [String] = []
    var manifest: [Item] = []
    var spine: [ItemRef] = []
    var guide: [GuideRef] = []

    init(_ data: Data) {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        parser.parse()
        self = delegate.out
    }

    init() {}

    /// A type the book reader can show as a section: a page or a picture.
    static func isReadable(_ mediaType: String) -> Bool {
        mediaType.contains("html") || mediaType.contains("xml") || mediaType.hasPrefix("image/")
    }

    /// The manifest item to show for a spine `idref`: the item itself, or
    /// the first readable one down its `fallback` chain. Nil when nothing
    /// in the chain can be shown.
    func readableID(_ idref: String) -> String? {
        var id = idref
        var seen = Set<String>()
        while seen.insert(id).inserted, let item = manifest.first(where: { $0.id == id }) {
            if Self.isReadable(item.mediaType) { return id }
            guard let next = item.fallback else { return nil }
            id = next
        }
        return nil
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var out = OPFDetails()
        private var text = ""
        private var meta: (property: String, refines: String?)?
        private var identifierID: String?
        private var capturingIdentifier = false

        static func words(_ value: String?) -> Set<String> {
            Set((value ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            switch XMLScan.local(elementName) {
            case "package":
                out.version = attributes["version"]
                out.uniqueIdentifierID = attributes["unique-identifier"]
            case "identifier":
                capturingIdentifier = true
                identifierID = attributes["id"] ?? "#\(out.identifiers.count)"
                text = ""
            case "meta":
                if let property = attributes["property"] {
                    meta = (property, attributes["refines"])
                    text = ""
                } else if let name = attributes["name"], let content = attributes["content"], out.named[name] == nil {
                    out.named[name] = content
                }
            case "link":
                if Self.words(attributes["rel"]).contains("dcterms:conformsTo"), let href = attributes["href"] {
                    out.conformsToLinks.append(href)
                }
            case "item":
                if let id = attributes["id"], let href = attributes["href"] {
                    out.manifest.append(Item(id: id, href: href, mediaType: attributes["media-type"] ?? "",
                                             properties: Self.words(attributes["properties"]),
                                             mediaOverlay: attributes["media-overlay"], fallback: attributes["fallback"]))
                }
            case "spine":
                out.pageProgression = attributes["page-progression-direction"]
            case "itemref":
                if let idref = attributes["idref"] {
                    out.spine.append(ItemRef(idref: idref, linear: attributes["linear"], properties: Self.words(attributes["properties"])))
                }
            case "reference":
                if let type = attributes["type"], let href = attributes["href"] {
                    out.guide.append(GuideRef(type: type, title: attributes["title"] ?? "", href: href))
                }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if meta != nil || capturingIdentifier { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch XMLScan.local(elementName) {
            case "identifier":
                if capturingIdentifier, let id = identifierID, !value.isEmpty { out.identifiers[id] = value }
                capturingIdentifier = false
            case "meta":
                guard let m = meta else { return }
                meta = nil
                guard !value.isEmpty else { return }
                if let refines = m.refines {
                    let id = refines.hasPrefix("#") ? String(refines.dropFirst()) : refines
                    out.refined[id, default: [:]][m.property] = value
                } else {
                    out.properties[m.property, default: []].append(value)
                }
            default:
                break
            }
        }
    }
}

// MARK: - Navigation lists

/// The flat link lists in a navigation document: landmarks and page-list.
enum NavLinks {
    struct Link: Equatable { var type: String; var title: String; var href: String }

    /// Links inside `<nav epub:type="…type…">`, in order.
    static func links(_ html: String, type wanted: String) -> [Link] {
        var inNav = false
        var depth = 0
        var current: Link?
        var result: [Link] = []
        for token in HTMLTokenizer(html) {
            switch token {
            case .start(let name, let attributes, let selfClosing):
                if name == "nav" {
                    if inNav { depth += 1; continue }
                    let type = attributes["epub:type"] ?? attributes["type"] ?? attributes["role"] ?? ""
                    if type.split(whereSeparator: \.isWhitespace).contains(where: { $0 == wanted || $0 == "doc-" + wanted.replacingOccurrences(of: "-", with: "") }) {
                        inNav = true
                        depth = 1
                    }
                    continue
                }
                guard inNav else { continue }
                if name == "a", !selfClosing, let href = attributes["href"] {
                    current = Link(type: attributes["epub:type"] ?? "", title: "", href: href)
                } else if name == "img", current != nil, let alt = attributes["alt"] {
                    current?.title += alt
                }
            case .text(let text):
                if inNav, current != nil { current?.title += text }
            case .end(let name):
                guard inNav else { continue }
                if name == "a", var link = current {
                    link.title = link.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    result.append(link)
                    current = nil
                } else if name == "nav" {
                    depth -= 1
                    if depth <= 0 { return result }
                }
            }
        }
        return result
    }
}

// MARK: - encryption.xml

/// `META-INF/encryption.xml`: which files are obfuscated or encrypted, and
/// how.
struct EncryptionDocument {
    /// Path from the container root, and the algorithm URI.
    var resources: [(uri: String, algorithm: String)] = []

    init(_ data: Data) {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        resources = delegate.resources
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var resources: [(uri: String, algorithm: String)] = []
        private var algorithm = ""

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            switch XMLScan.local(elementName) {
            case "EncryptedData": algorithm = ""
            case "EncryptionMethod": algorithm = attributes["Algorithm"] ?? ""
            case "CipherReference":
                if let uri = attributes["URI"] { resources.append((uri.removingPercentEncoding ?? uri, algorithm)) }
            default: break
            }
        }
    }
}
