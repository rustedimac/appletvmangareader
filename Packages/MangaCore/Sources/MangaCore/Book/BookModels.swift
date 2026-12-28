import Foundation

/// One entry in a book's table of contents.
public struct BookTOCEntry: Hashable, Sendable, Identifiable {
    public var title: String
    /// Section (spine item) the entry opens, zero-based.
    public var section: Int
    /// Anchor id inside the section, when the entry points mid-section.
    public var anchor: String?
    public var children: [BookTOCEntry]

    public var id: String { "\(section)|\(anchor ?? "")|\(title)" }

    public init(title: String, section: Int, anchor: String? = nil, children: [BookTOCEntry] = []) {
        self.title = title
        self.section = section
        self.anchor = anchor
        self.children = children
    }

    /// Depth-first list with each entry's nesting level, for a flat menu.
    public static func flatten(_ entries: [BookTOCEntry], level: Int = 0) -> [(entry: BookTOCEntry, level: Int)] {
        entries.flatMap { e in [(e, level)] + flatten(e.children, level: level + 1) }
    }
}

/// What the book reader needs up front.
public struct BookManifest: Hashable, Sendable {
    public var title: String
    /// Number of sections (EPUB spine items). Kavita calls these pages.
    public var sectionCount: Int
    public var toc: [BookTOCEntry]
    /// Every section is a single picture (a comic or manga packed as an
    /// EPUB). The app opens these in the image readers instead, through
    /// the server's `pages(for:)`.
    public var isImageOnly: Bool
    /// The language the book declares (EPUB `dc:language`), if any. The
    /// reader picks fonts by it (`BookScript`), else by the text itself.
    public var language: String?
    /// The way the book says its pages turn (EPUB
    /// `page-progression-direction`), nil when it doesn't say.
    public var pageProgression: ReadingDirection?
    /// Each section's file inside the unpacked book ("OEBPS/ch1.xhtml"),
    /// for an EPUB read from its files; empty otherwise. A link tapped on
    /// a web page names its file this way (`BookLink.tapped`).
    public var sectionPaths: [String] = []
    /// Each section's fixed-layout page, nil for a reflowable section;
    /// empty when the book has no fixed pages (`BookFixedLayout`).
    public var fixedPages: [BookFixedLayout.Page?] = []
    /// What the package file says, for its landmarks and print pages;
    /// empty for plain text and on Kavita, which sends no package file.
    public var details = EPUBDetails()

    public init(title: String, sectionCount: Int, toc: [BookTOCEntry] = [], isImageOnly: Bool = false,
                language: String? = nil, pageProgression: ReadingDirection? = nil) {
        self.title = title
        self.sectionCount = sectionCount
        self.toc = toc
        self.isImageOnly = isImageOnly
        self.language = language
        self.pageProgression = pageProgression
    }

    /// Cover and Start of Text, for the top of the Contents list, from the
    /// book's landmarks. No Cover when Contents already lists its page.
    public var landmarkEntries: [BookTOCEntry] {
        let cover = details.landmarks.first { $0.type.split(separator: " ").contains("cover") }
        var entries: [BookTOCEntry] = []
        if let cover, !BookTOCEntry.flatten(toc).contains(where: { $0.entry.section == cover.section }) {
            entries.append(BookTOCEntry(title: "Cover", section: cover.section, anchor: cover.anchor))
        }
        if let start = details.startOfText {
            entries.append(BookTOCEntry(title: "Start of Text", section: start.section, anchor: start.anchor))
        }
        return entries
    }
}

/// A run of text with inline styling.
public struct TextRun: Hashable, Sendable {
    public struct Style: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1 << 0)
        public static let italic = Style(rawValue: 1 << 1)
        public static let monospace = Style(rawValue: 1 << 2)
        public static let raised = Style(rawValue: 1 << 3)
        public static let lowered = Style(rawValue: 1 << 4)
        public static let underline = Style(rawValue: 1 << 5)
        public static let strikethrough = Style(rawValue: 1 << 6)
        public static let smallCaps = Style(rawValue: 1 << 7)
    }

    public var text: String
    public var style: Style
    /// Furigana: the reading printed small beside `text` (`<ruby>` / `<rt>`).
    public var ruby: String?
    /// Where tapping this text goes, when it is a link.
    public var link: BookLink?
    /// The language this text is marked as (`lang` / `xml:lang`), when the
    /// book says: picks the Read Aloud voice and Look Up dictionary.
    public var language: String?

    public init(_ text: String, style: Style = [], ruby: String? = nil, link: BookLink? = nil, language: String? = nil) {
        self.text = text
        self.style = style
        self.ruby = ruby
        self.link = link
        self.language = language
    }
}

/// A link in a book's text.
public struct BookLink: Hashable, Sendable {
    public enum Target: Hashable, Sendable {
        /// A place in this book. `section` nil means the section the link
        /// is in; `anchor` nil means the section's start.
        case place(section: Int?, anchor: String?)
        /// A web page (or mail) address outside the book.
        case web(URL)
    }

    public var target: Target
    /// A footnote or endnote reference (`epub:type="noteref"`): opens as a
    /// pop-up instead of jumping.
    public var isNote: Bool

    public init(_ target: Target, isNote: Bool = false) {
        self.target = target
        self.isNote = isNote
    }
}

/// A table, kept as rows and cells so it can be laid out as a grid.
public struct BookTable: Hashable, Sendable {
    public struct Cell: Hashable, Sendable {
        public var runs: [TextRun]
        public var isHeader: Bool
        public var columnSpan: Int
        public var rowSpan: Int

        public init(runs: [TextRun], isHeader: Bool = false, columnSpan: Int = 1, rowSpan: Int = 1) {
            self.runs = runs
            self.isHeader = isHeader
            self.columnSpan = columnSpan
            self.rowSpan = rowSpan
        }

        public var plainText: String { runs.map(\.text).joined() }
    }

    public var caption: [TextRun]
    public var rows: [[Cell]]

    public init(caption: [TextRun] = [], rows: [[Cell]]) {
        self.caption = caption
        self.rows = rows
    }

    /// The widest row, counting spans.
    public var columnCount: Int {
        rows.map { $0.reduce(0) { $0 + max(1, $1.columnSpan) } }.max() ?? 0
    }

    /// Caption, then one line per row with tabs between cells.
    public var plainText: String {
        var lines = rows.map { $0.map(\.plainText).joined(separator: "\t") }
        let title = caption.map(\.text).joined()
        if !title.isEmpty { lines.insert(title, at: 0) }
        return lines.joined(separator: "\n")
    }
}

/// Sound or video placed in the text (`<audio>`, `<video>`).
public struct BookMedia: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case audio
        case video
    }

    public struct Source: Hashable, Sendable {
        public var url: URL
        /// The MIME type the book gives, e.g. `audio/mpeg`.
        public var type: String?

        public init(url: URL, type: String? = nil) {
            self.url = url
            self.type = type
        }
    }

    /// Captions, subtitles or descriptions (`<track>`, WebVTT).
    public struct Track: Hashable, Sendable {
        public var url: URL
        /// `subtitles`, `captions`, `descriptions`, `chapters` or `metadata`.
        public var kind: String
        public var language: String?
        public var label: String?
        public var isDefault: Bool

        public init(url: URL, kind: String = "subtitles", language: String? = nil, label: String? = nil, isDefault: Bool = false) {
            self.url = url
            self.kind = kind
            self.language = language
            self.label = label
            self.isDefault = isDefault
        }
    }

    public var kind: Kind
    /// Files to try, in the book's order of preference.
    public var sources: [Source]
    /// The still picture shown before a video plays.
    public var poster: URL?
    public var tracks: [Track]
    /// What it is, for the play button's label and VoiceOver (`title` or
    /// `aria-label`), when the book says.
    public var title: String?

    public init(kind: Kind, sources: [Source], poster: URL? = nil, tracks: [Track] = [], title: String? = nil) {
        self.kind = kind
        self.sources = sources
        self.poster = poster
        self.tracks = tracks
        self.title = title
    }
}

/// Where an element with an `id` sits in a parsed section: the target of a
/// link, a contents entry, a print page number or a narration clip.
public struct BookAnchor: Hashable, Sendable {
    /// The block the element starts in.
    public var block: Int
    /// UTF-16 offset into that block's `plainText` where the element starts.
    public var offset: Int
    /// UTF-16 length of the element's text when it starts and ends inside
    /// one block (a word or sentence `<span>`). Nil when it is the whole
    /// block or runs across blocks.
    public var length: Int?
    /// The last block the element reaches.
    public var lastBlock: Int

    public init(block: Int, offset: Int = 0, length: Int? = nil, lastBlock: Int? = nil) {
        self.block = block
        self.offset = offset
        self.length = length
        self.lastBlock = lastBlock ?? block
    }
}

public enum BlockAlignment: String, Hashable, Sendable {
    case natural
    case center
    case right
}

/// What the book's stylesheets say about one block's box. Lengths are in
/// ems of the reader's text size; nil means the book doesn't say, and the
/// reader uses its own default.
public struct BookBlockStyle: Hashable, Sendable {
    /// First-line indent (`text-indent`); negative hangs the first line.
    public var textIndent: Double?
    public var marginTop: Double?
    public var marginBottom: Double?
    /// Left and right margins of the block and the boxes around it, added up.
    public var marginLeft: Double?
    public var marginRight: Double?
    /// Text size relative to the reader's (1 = same).
    public var fontScale: Double?
    /// The block starts a new page (`page-break-before`, or
    /// `page-break-after` on what came before).
    public var pageBreakBefore = false

    public init(textIndent: Double? = nil, marginTop: Double? = nil, marginBottom: Double? = nil,
                marginLeft: Double? = nil, marginRight: Double? = nil, fontScale: Double? = nil,
                pageBreakBefore: Bool = false) {
        self.textIndent = textIndent
        self.marginTop = marginTop
        self.marginBottom = marginBottom
        self.marginLeft = marginLeft
        self.marginRight = marginRight
        self.fontScale = fontScale
        self.pageBreakBefore = pageBreakBefore
    }

    public var isEmpty: Bool { self == BookBlockStyle() }
}

/// One block of reflowable content.
public enum BookBlock: Hashable, Sendable {
    /// `level` 1...6.
    case heading(level: Int, runs: [TextRun], anchor: String?)
    case paragraph(runs: [TextRun], alignment: BlockAlignment, anchor: String?)
    /// Indented quotation or poetry stanza.
    case quote(runs: [TextRun], anchor: String?)
    /// List item. `marker` is "•" or "3." etc. `depth` starts at 1.
    case listItem(marker: String, depth: Int, runs: [TextRun])
    /// Preformatted text: whitespace kept, monospace.
    case preformatted(String)
    case image(url: URL, alt: String?)
    /// Horizontal rule / scene break.
    case rule
    /// A table with two or more columns.
    case table(BookTable)
    /// Audio or video to play.
    case media(BookMedia)

    /// The text, without styling (tests, search, accessibility).
    public var plainText: String {
        switch self {
        case .heading(_, let runs, _), .paragraph(let runs, _, _), .quote(let runs, _), .listItem(_, _, let runs):
            return runs.map(\.text).joined()
        case .preformatted(let s): return s
        case .image(_, let alt): return alt ?? ""
        case .rule: return ""
        case .table(let table): return table.plainText
        case .media(let media): return media.title ?? ""
        }
    }

    public var anchor: String? {
        switch self {
        case .heading(_, _, let a), .paragraph(_, _, let a), .quote(_, let a): return a
        default: return nil
        }
    }
}

/// One section of a book, parsed.
public struct BookSection: Hashable, Sendable {
    public var index: Int
    public var blocks: [BookBlock]
    /// Every element `id` in the section and where it sits.
    public var anchors: [String: BookAnchor] = [:]
    /// Footnotes and endnotes by `id` (`epub:type="footnote"` and the
    /// like), for showing a note where its reference is tapped. With
    /// `HTMLBookParser.popUpNotes`, notes written as `<aside>` are left
    /// out of `blocks`.
    public var notes: [String: [BookBlock]] = [:]
    /// The section's language (`lang` on its `html` or `body`), if given.
    public var language: String?
    /// The section's text runs right to left (`dir="rtl"`: Arabic, Hebrew).
    public var isRightToLeft = false
    /// The writing mode the book's styles give the page (`writing-mode` on
    /// its `html` or `body`), if any.
    public var writingMode: EPUBDetails.WritingMode?
    /// Spacing, indents and sizes the book's styles give each block, by
    /// block index. Blocks without an entry use the reader's defaults.
    public var blockStyles: [Int: BookBlockStyle] = [:]
    /// The book's recorded narration for this section (EPUB 3 media
    /// overlay), when it has one; Read Aloud plays it instead of speaking.
    public var narration: MediaOverlay?

    public init(index: Int, blocks: [BookBlock]) {
        self.index = index
        self.blocks = blocks
    }

    public var imageURLs: [URL] {
        blocks.compactMap { if case .image(let url, _) = $0 { return url } else { return nil } }
    }

    /// The section's text, for telling which script a book is set in.
    public func sampleText(limit: Int = 20_000) -> String {
        var out = ""
        for block in blocks {
            out += block.plainText
            out += "\n"
            if out.count >= limit { break }
        }
        return out
    }

    /// Index of the first block carrying `anchor` (or containing it), if any.
    public func blockIndex(forAnchor anchor: String) -> Int? {
        anchors[anchor]?.block ?? blocks.firstIndex { $0.anchor == anchor }
    }
}

/// A backend that can serve reflowable books (EPUB, plain text) section by
/// section. `KavitaClient` implements it with Kavita's book API. Image-only
/// backends (Suwayomi) don't conform, and their chapters never have a text
/// format.
public protocol BookProviding: MangaServer {
    func bookManifest(for chapter: Chapter) async throws -> BookManifest
    /// Section `index` (zero-based) of a text chapter. Image URLs inside
    /// are absolute and load through `imageRequest(_:)`.
    func bookSection(_ index: Int, of chapter: Chapter) async throws -> BookSection
    /// Section `index` as its own page for a web engine (iPhone and iPad),
    /// or nil when this server only gives parsed sections.
    func bookDocument(_ index: Int, of chapter: Chapter) async throws -> BookDocument?
    /// Where the server's own reader left off inside a section, if it
    /// keeps that (Kavita's `bookScrollId`).
    func bookScrollMark(for chapter: Chapter) async -> BookScrollMark?
}

extension BookProviding {
    public func bookDocument(_ index: Int, of chapter: Chapter) async throws -> BookDocument? { nil }
    public func bookScrollMark(for chapter: Chapter) async -> BookScrollMark? { nil }
}
