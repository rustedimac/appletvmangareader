import Foundation

/// Turns an EPUB section's HTML into `BookBlock`s the book reader can lay
/// out. tvOS has no WebKit, so this is a small, forgiving tokenizer rather
/// than a browser: it understands the structure books use (headings,
/// paragraphs, quotes, lists, preformatted text, rules, images, line
/// breaks) and the inline styles that matter for reading (bold, italic,
/// monospace, raised/lowered, underline, strikethrough). It also keeps
/// furigana (`ruby`), links and footnotes, tables, audio and video, the
/// language text is marked with, and where every `id` sits. Everything else
/// (scripts, styles, forms, unknown tags) is dropped or read as plain text.
///
/// Kavita's `book-page` HTML isn't always well-formed XML (unclosed `<p>`,
/// bare `&`), so nothing here depends on it being so.
public struct HTMLBookParser {
    /// Turns an `src`/`href` from the HTML into an absolute URL. Return nil
    /// to drop the image.
    public var resolveURL: (String) -> URL?
    /// Turns a link's `href` to another file of the book into a place
    /// (section and anchor). Links inside the section (`#id`) and web
    /// addresses are handled by the parser. Return nil to leave the text
    /// unlinked.
    public var resolveLink: (String) -> BookLink.Target?
    /// Leave `<aside>` footnotes out of the page, for a reader that shows
    /// them as pop-ups (`BookSection.notes`). Off by default, so every note
    /// stays on the page.
    public var popUpNotes = false
    /// The book's stylesheets for this page. When set, they decide bold,
    /// italic, alignment, indents, margins, sizes and hidden parts; the
    /// class-name guesses used for Kavita pages are turned off.
    public var stylesheet: BookStylesheet?
    /// The elements around `<body>` (usually just `<html>` with its
    /// attributes), so selectors like `html.vertical p` and `:root` match.
    public var rootPath: [BookStylesheet.Element] = []

    public init(resolveURL: @escaping (String) -> URL? = { URL(string: $0) },
                resolveLink: @escaping (String) -> BookLink.Target? = { _ in nil }) {
        self.resolveURL = resolveURL
        self.resolveLink = resolveLink
    }

    public func parse(_ html: String, section: Int = 0) -> BookSection {
        var builder = BlockBuilder(resolveURL: resolveURL, resolveLink: resolveLink, popUpNotes: popUpNotes,
                                   stylesheet: stylesheet.flatMap { $0.isEmpty ? nil : $0 }, rootPath: rootPath)
        for token in HTMLTokenizer(html) {
            builder.handle(token)
        }
        builder.finish()
        var result = BookSection(index: section, blocks: builder.blocks)
        result.anchors = builder.anchors
        result.notes = builder.notes
        result.language = builder.sectionLanguage
        result.isRightToLeft = builder.sectionIsRightToLeft
        result.writingMode = builder.sectionWritingMode
        result.blockStyles = builder.blockStyles
        return result
    }
}

/// Plain text: blank lines separate paragraphs, single newlines are kept
/// as line breaks only when the text looks like verse (short lines), and
/// otherwise joined, so hard-wrapped Project Gutenberg text reflows.
public enum PlainTextBookParser {
    public static func parse(_ text: String, section: Int = 0) -> BookSection {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var blocks: [BookBlock] = []
        var current: [String] = []

        func flush() {
            defer { current = [] }
            let lines = current.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !lines.isEmpty else { return }
            let isVerse = lines.count > 1 && lines.allSatisfy { $0.count < 50 }
            let joined = lines.joined(separator: isVerse ? "\n" : " ")
            if lines.count == 1, isRule(lines[0]) {
                blocks.append(.rule)
            } else {
                blocks.append(.paragraph(runs: [TextRun(joined)], alignment: .natural, anchor: nil))
            }
        }

        for line in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { flush() } else { current.append(String(line)) }
        }
        flush()
        return BookSection(index: section, blocks: blocks)
    }

    static func isRule(_ line: String) -> Bool {
        let chars = Set(line.replacingOccurrences(of: " ", with: ""))
        return line.count >= 3 && chars.count == 1 && "*-_~=#".contains(chars.first!)
    }
}

// MARK: - Tokenizer

enum HTMLToken: Equatable {
    case text(String)
    case start(name: String, attributes: [String: String], selfClosing: Bool)
    case end(name: String)
}

/// Splits HTML into text, start tags and end tags. Skips comments,
/// doctypes and processing instructions, and swallows the contents of
/// `script` and `style` whole. Tag and attribute names come out lowercase
/// with any namespace prefix removed from tag names (`svg:image` → `image`).
struct HTMLTokenizer: Sequence, IteratorProtocol {
    private let s: [Unicode.Scalar]
    private var i = 0
    private var pendingRawTextEnd: String?

    init(_ html: String) {
        s = Array(html.unicodeScalars)
    }

    mutating func next() -> HTMLToken? {
        if let raw = pendingRawTextEnd {
            pendingRawTextEnd = nil
            skipRawText(until: raw)
        }
        while i < s.count {
            if s[i] == "<" {
                if let token = readMarkup() { return token }
                continue
            }
            return .text(readText())
        }
        return nil
    }

    private mutating func readText() -> String {
        var out = String.UnicodeScalarView()
        while i < s.count, s[i] != "<" {
            out.append(s[i])
            i += 1
        }
        return HTMLEntities.decode(String(out))
    }

    /// At a "<". Returns a tag token, or nil after skipping a comment or
    /// declaration. A "<" that doesn't start markup is returned as text.
    private mutating func readMarkup() -> HTMLToken? {
        let start = i
        if starts(with: "<!--") {
            i += 4
            skip(past: "-->")
            return nil
        }
        if starts(with: "<![CDATA[") {
            i += 9
            var out = String.UnicodeScalarView()
            while i < s.count, !starts(with: "]]>") { out.append(s[i]); i += 1 }
            i = Swift.min(s.count, i + 3)
            return .text(String(out))
        }
        if starts(with: "<!") || starts(with: "<?") {
            skip(past: ">")
            return nil
        }
        i += 1
        var closing = false
        if i < s.count, s[i] == "/" { closing = true; i += 1 }
        guard i < s.count, s[i].properties.isAlphabetic else {
            // Not a tag, e.g. "a < b".
            i = start + 1
            return .text("<")
        }
        let rawName = readName()
        let name = Self.localName(rawName)
        if closing {
            skip(past: ">")
            return .end(name: name)
        }
        var attributes: [String: String] = [:]
        var selfClosing = false
        while i < s.count {
            skipWhitespace()
            guard i < s.count else { break }
            if s[i] == ">" { i += 1; break }
            if s[i] == "/" {
                i += 1
                skipWhitespace()
                if i < s.count, s[i] == ">" { selfClosing = true; i += 1; break }
                continue
            }
            let attrName = readName().lowercased()
            if attrName.isEmpty { i += 1; continue }
            skipWhitespace()
            var value = ""
            if i < s.count, s[i] == "=" {
                i += 1
                skipWhitespace()
                value = readAttributeValue()
            }
            if attributes[attrName] == nil { attributes[attrName] = HTMLEntities.decode(value) }
        }
        if !selfClosing, name == "script" || name == "style" || name == "title" {
            pendingRawTextEnd = name
        }
        return .start(name: name, attributes: attributes, selfClosing: selfClosing)
    }

    private mutating func readName() -> String {
        var out = String.UnicodeScalarView()
        while i < s.count {
            let c = s[i]
            if c == ">" || c == "/" || c == "=" || c.properties.isWhitespace { break }
            out.append(c)
            i += 1
        }
        return String(out)
    }

    private mutating func readAttributeValue() -> String {
        guard i < s.count else { return "" }
        var out = String.UnicodeScalarView()
        let quote = s[i]
        if quote == "\"" || quote == "'" {
            i += 1
            while i < s.count, s[i] != quote { out.append(s[i]); i += 1 }
            i = Swift.min(s.count, i + 1)
        } else {
            while i < s.count, s[i] != ">", !s[i].properties.isWhitespace { out.append(s[i]); i += 1 }
        }
        return String(out)
    }

    private mutating func skipRawText(until name: String) {
        let closing = Array("</\(name)".unicodeScalars)
        while i < s.count {
            if s[i] == "<", matches(closing, caseInsensitive: true) {
                skip(past: ">")
                return
            }
            i += 1
        }
    }

    private mutating func skipWhitespace() {
        while i < s.count, s[i].properties.isWhitespace { i += 1 }
    }

    private mutating func skip(past marker: String) {
        let m = Array(marker.unicodeScalars)
        while i < s.count {
            if matches(m, caseInsensitive: false) { i += m.count; return }
            i += 1
        }
    }

    private func starts(with marker: String) -> Bool {
        matches(Array(marker.unicodeScalars), caseInsensitive: true)
    }

    private func matches(_ m: [Unicode.Scalar], caseInsensitive: Bool) -> Bool {
        guard i + m.count <= s.count else { return false }
        for k in 0..<m.count {
            let a = s[i + k], b = m[k]
            if a == b { continue }
            if caseInsensitive, String(a).lowercased() == String(b).lowercased() { continue }
            return false
        }
        return true
    }

    static func localName(_ raw: String) -> String {
        let lower = raw.lowercased()
        if let colon = lower.lastIndex(of: ":") { return String(lower[lower.index(after: colon)...]) }
        return lower
    }
}

// MARK: - Entities

enum HTMLEntities {
    static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "shy": "\u{00AD}", "ensp": "\u{2002}", "emsp": "\u{2003}", "thinsp": "\u{2009}",
        "zwj": "\u{200D}", "zwnj": "\u{200C}",
        "mdash": "—", "ndash": "–", "hellip": "…", "lsquo": "‘", "rsquo": "’", "sbquo": "‚",
        "ldquo": "“", "rdquo": "”", "bdquo": "„", "laquo": "«", "raquo": "»", "lsaquo": "‹", "rsaquo": "›",
        "copy": "©", "reg": "®", "trade": "™", "sect": "§", "para": "¶", "middot": "·", "bull": "•",
        "deg": "°", "times": "×", "divide": "÷", "plusmn": "±", "frac12": "½", "frac14": "¼", "frac34": "¾",
        "pound": "£", "euro": "€", "yen": "¥", "cent": "¢", "dagger": "†", "Dagger": "‡", "prime": "′",
        "iexcl": "¡", "iquest": "¿",
        "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "yacute": "ý",
        "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú",
        "agrave": "à", "egrave": "è", "igrave": "ì", "ograve": "ò", "ugrave": "ù",
        "Agrave": "À", "Egrave": "È",
        "acirc": "â", "ecirc": "ê", "icirc": "î", "ocirc": "ô", "ucirc": "û",
        "auml": "ä", "euml": "ë", "iuml": "ï", "ouml": "ö", "uuml": "ü", "yuml": "ÿ",
        "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß",
        "atilde": "ã", "ntilde": "ñ", "otilde": "õ", "Ntilde": "Ñ",
        "ccedil": "ç", "Ccedil": "Ç", "aring": "å", "Aring": "Å", "aelig": "æ", "AElig": "Æ",
        "oslash": "ø", "Oslash": "Ø", "oelig": "œ", "OElig": "Œ",
    ]

    static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        out.reserveCapacity(text.count)
        var index = text.startIndex
        while index < text.endIndex {
            let c = text[index]
            guard c == "&" else {
                out.append(c)
                index = text.index(after: index)
                continue
            }
            // Find ";" within a short window.
            var end = text.index(after: index)
            var length = 0
            while end < text.endIndex, text[end] != ";", text[end] != "&", length < 12 {
                end = text.index(after: end)
                length += 1
            }
            if end < text.endIndex, text[end] == ";" {
                let name = String(text[text.index(after: index)..<end])
                if let decoded = decodeEntity(name) {
                    out += decoded
                    index = text.index(after: end)
                    continue
                }
            }
            out.append("&")
            index = text.index(after: index)
        }
        return out
    }

    static func decodeEntity(_ name: String) -> String? {
        if name.hasPrefix("#") {
            let digits = name.dropFirst()
            let value: UInt32?
            if digits.first == "x" || digits.first == "X" {
                value = UInt32(digits.dropFirst(), radix: 16)
            } else {
                value = UInt32(digits, radix: 10)
            }
            guard let value, let scalar = Unicode.Scalar(value) else { return nil }
            return String(Character(scalar))
        }
        return named[name]
    }
}

// MARK: - Block builder

private struct BlockBuilder {
    let resolveURL: (String) -> URL?
    let resolveLink: (String) -> BookLink.Target?
    let popUpNotes: Bool
    private(set) var blocks: [BookBlock] = []
    private(set) var anchors: [String: BookAnchor] = [:]
    private(set) var notes: [String: [BookBlock]] = [:]
    private(set) var sectionLanguage: String?
    private(set) var sectionIsRightToLeft = false
    private(set) var sectionWritingMode: EPUBDetails.WritingMode?
    private(set) var blockStyles: [Int: BookBlockStyle] = [:]

    // The book's styles.
    let stylesheet: BookStylesheet?
    /// Open elements, root first, for matching selectors.
    private var path: [BookStylesheet.Element] = []
    /// The computed style of the element being started, while `start` runs.
    private var current: BookTextStyle?
    /// A styled box: the element's depth in `path`, its style, and the
    /// first block made inside it.
    private struct Box { var depth: Int; var style: BookTextStyle; var isBlock: Bool; var isPage = false; var startBlock: Int }
    private var boxes: [Box] = []
    /// Path depth of a hidden element (`display: none`) being skipped.
    private var hiddenDepth: Int?
    /// Blocks that start a new page because of `page-break-after` on the
    /// box before them.
    private var breaksBefore = Set<Int>()

    private var runs: [TextRun] = []
    private var lastWasSpace = true
    private var pendingAnchor: String?

    /// An element's effect on the text style. Tags add (`<b>`); the book's
    /// styles can also take away (`font-style: normal`). Entries from
    /// styles carry their `path` depth and close with it.
    private struct InlineEntry {
        var name: String
        var style: TextRun.Style
        var link: BookLink?
        var removes: TextRun.Style = []
        var depth: Int?
    }
    private var inline: [InlineEntry] = []
    private var style: TextRun.Style { inline.reduce([]) { $0.union($1.style).subtracting($1.removes) } }
    private var link: BookLink? { inline.last(where: { $0.link != nil })?.link }

    private struct LanguageEntry { var name: String; var language: String }
    private var languages: [LanguageEntry] = []
    private var language: String? { languages.last?.language }

    /// Nil alignment inherits; `.natural` set by a style undoes a centred
    /// parent.
    private struct AlignEntry { var name: String; var alignment: BlockAlignment? }
    private var alignStack: [AlignEntry] = []
    private var alignment: BlockAlignment {
        alignStack.last(where: { $0.alignment != nil })?.alignment ?? .natural
    }

    private var heading: Int?
    private var quoteDepth = 0
    private var preDepth = 0
    private var preText = ""
    private struct ListEntry { var ordered: Bool; var counter: Int; var hidesMarker = false }
    private var lists: [ListEntry] = []
    private var pendingMarker: String?
    private var svgDepth = 0
    private var skipDepth = 0
    private var mathSkipDepth = 0

    // Furigana.
    private var rubyDepth = 0
    private var rubyBase = ""
    private var rubyReading = ""
    private var inReading = false
    private var rubySkipDepth = 0

    // Elements with an id that are still open.
    private struct OpenAnchor { var name: String; var id: String; var block: Int; var offset: Int }
    private var openAnchors: [OpenAnchor] = []

    // Tables.
    private struct OpenCell { var isHeader: Bool; var columnSpan: Int; var rowSpan: Int; var runs: [TextRun] }
    private var tableDepth = 0
    private var tableRows: [[BookTable.Cell]] = []
    private var tableRow: [BookTable.Cell]?
    private var tableCell: OpenCell?
    private var tableCaption: [TextRun] = []
    private var inCaption = false

    // Audio and video.
    private var media: BookMedia?
    private var mediaID: String?

    // A footnote or endnote being read.
    private struct NoteCapture { var id: String; var name: String; var nested: Int; var start: Int; var hide: Bool }
    private var note: NoteCapture?

    init(resolveURL: @escaping (String) -> URL?, resolveLink: @escaping (String) -> BookLink.Target?, popUpNotes: Bool,
         stylesheet: BookStylesheet? = nil, rootPath: [BookStylesheet.Element] = []) {
        self.resolveURL = resolveURL
        self.resolveLink = resolveLink
        self.popUpNotes = popUpNotes
        self.stylesheet = stylesheet
        rootCount = rootPath.count
        // The root elements' styles: direction and writing mode, and text
        // styles everything inherits.
        for element in rootPath {
            path.append(element)
            guard let sheet = stylesheet else { continue }
            let computed = BookTextStyle(sheet.declarations(for: path))
            applySectionStyle(computed)
            pushTextStyle(computed)
        }
    }

    static let blockTags: Set<String> = [
        "p", "div", "section", "article", "header", "footer", "main", "aside", "nav", "figure",
        "figcaption", "center", "body", "html", "table", "thead", "tbody", "tfoot", "tr", "caption",
        "dl", "dt", "dd", "address", "details", "summary", "hgroup", "fieldset",
    ]
    static let skipTags: Set<String> = [
        "head", "script", "style", "title", "noscript", "button", "select", "textarea", "template",
        "annotation", "annotation-xml",
    ]
    static let voidTags: Set<String> = ["br", "img", "hr", "meta", "link", "input", "wbr", "col", "area", "base", "source", "image", "track"]
    /// `epub:type` and ARIA role values that mark a note's text.
    static let noteTypes: Set<String> = ["footnote", "endnote", "rearnote", "note", "doc-footnote", "doc-endnote"]
    static let noteRefTypes: Set<String> = ["noteref", "doc-noteref"]

    static func types(_ attributes: [String: String]) -> [Substring] {
        ((attributes["epub:type"] ?? "") + " " + (attributes["role"] ?? "")).lowercased().split(whereSeparator: \.isWhitespace)
    }

    static func inlineStyle(for name: String, attributes: [String: String], classHints: Bool = true) -> TextRun.Style? {
        var style: TextRun.Style
        switch name {
        case "b", "strong": style = .bold
        case "i", "em", "cite", "dfn", "var": style = .italic
        case "code", "tt", "kbd", "samp": style = .monospace
        case "sup": style = .raised
        case "sub": style = .lowered
        case "u", "ins": style = .underline
        case "s", "strike", "del": style = .strikethrough
        case "span", "a", "small", "big", "font", "abbr", "acronym", "q", "mark", "time", "bdi", "bdo", "label":
            style = []
        default: return nil
        }
        // The `style` attribute is applied separately (`pushTextStyle`).
        guard classHints else { return style }
        let cls = (attributes["class"] ?? "").lowercased()
        if cls.split(separator: " ").contains(where: { $0 == "italic" || $0 == "ital" || $0 == "em" }) { style.insert(.italic) }
        if cls.split(separator: " ").contains(where: { $0 == "bold" || $0 == "strong" }) { style.insert(.bold) }
        if cls.contains("smallcap") || cls.contains("small-cap") { style.insert(.smallCaps) }
        return style
    }

    /// Alignment guessed from `align` and class names, for pages without
    /// stylesheets (Kavita). Nil when there's no sign of one.
    static func alignment(_ attributes: [String: String]) -> BlockAlignment? {
        let align = (attributes["align"] ?? "").lowercased()
        let css = (attributes["style"] ?? "").lowercased().replacingOccurrences(of: " ", with: "")
        let classes = (attributes["class"] ?? "").lowercased().split(separator: " ")
        let centeredClass = classes.contains { $0.contains("center") || $0.contains("centre") }
        let rightClass = classes.contains { ["right", "align-right", "right-align", "text-right", "rtext"].contains(String($0)) }
        if align == "center" || css.contains("text-align:center") || centeredClass { return .center }
        if align == "right" || css.contains("text-align:right") || rightClass { return .right }
        return nil
    }

    /// Where an `<a>` goes: Kavita's rewritten links, a place in this
    /// section, a web address, or another file of the book.
    func linkTarget(_ attributes: [String: String]) -> BookLink.Target? {
        if let page = attributes["kavita-page"].flatMap({ Int($0) }) {
            let part = attributes["kavita-part"].flatMap { $0.isEmpty ? nil : $0 }
            return .place(section: page, anchor: part)
        }
        guard let href = attributes["href"]?.trimmingCharacters(in: .whitespacesAndNewlines), !href.isEmpty else { return nil }
        if href.hasPrefix("#") {
            let id = String(href.dropFirst())
            return id.isEmpty ? nil : .place(section: nil, anchor: id.removingPercentEncoding ?? id)
        }
        let lower = href.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") {
            return URL(string: href).map(BookLink.Target.web)
        }
        if lower.hasPrefix("javascript:") || lower.hasPrefix("data:") { return nil }
        return resolveLink(href)
    }

    mutating func handle(_ token: HTMLToken) {
        switch token {
        case .text(let text):
            guard hiddenDepth == nil, skipDepth == 0, svgDepth == 0, mathSkipDepth == 0, media == nil else { return }
            appendText(text)
        case .start(let name, let attributes, let selfClosing):
            // Tags without an end in the token stream don't join the path.
            let opens = !selfClosing && !Self.voidTags.contains(name) && name != "script" && name != "style" && name != "title"
            if hiddenDepth != nil {
                if opens { path.append(BookStylesheet.Element(name: name, attributes: attributes)) }
                return
            }
            // A new paragraph or list item ends an unclosed one.
            if opens, name == "p" || name == "li", path.last?.name == name, path.count > rootCount {
                end(name)
                closePath(to: path.count - 1)
            }
            let element = BookStylesheet.Element(name: name, attributes: attributes)
            let computed = computedStyle(element, attributes)
            if computed?.hidden == true, name != "body", name != "html" {
                if opens {
                    path.append(element)
                    hiddenDepth = path.count
                }
                return
            }
            if opens { path.append(element) }
            current = computed
            start(name, attributes, selfClosing: selfClosing)
            current = nil
            if opens, let computed {
                if name == "body" { applySectionStyle(computed) }
                pushTextStyle(computed)
                boxes.append(Box(depth: path.count, style: computed, isBlock: Self.isBlockBox(name, computed),
                                 isPage: name == "body" || name == "html", startBlock: blocks.count))
            }
            if opens, name == "ul" || name == "ol" || name == "li", stylesheet != nil {
                // Markers hidden by a list's style, or by the item's own.
                if name != "li", computed?.hidesListMarker == true, !lists.isEmpty { lists[lists.count - 1].hidesMarker = true }
                if name == "li", let hides = computed?.hidesListMarker {
                    pendingMarker = hides ? "" : pendingMarker
                }
            }
        case .end(let name):
            if let hidden = hiddenDepth {
                guard let i = path.lastIndex(where: { $0.name == name }), i >= rootCount else { return }
                path.removeSubrange(i...)
                if path.count < hidden { hiddenDepth = nil }
                return
            }
            end(name)
            if let i = path.lastIndex(where: { $0.name == name }), i >= rootCount { closePath(to: i) }
        }
    }

    // MARK: Book styles

    /// The elements before `<body>` that the page was given (`rootPath`).
    private var rootCount = 0

    /// The style of `element` from the book's stylesheets, with its own
    /// `style` attribute on top. Nil when neither says anything.
    private func computedStyle(_ element: BookStylesheet.Element, _ attributes: [String: String]) -> BookTextStyle? {
        var declarations = stylesheet?.declarations(for: path + [element]) ?? [:]
        if let inline = attributes["style"], !inline.isEmpty {
            for d in BookStylesheet.declarations(inline) {
                for longhand in BookStylesheet.longhands[d.name] ?? [] { declarations[longhand] = nil }
                declarations[d.name] = d.value
            }
        }
        return declarations.isEmpty ? nil : BookTextStyle(declarations)
    }

    static let blockBoxTags: Set<String> = blockTags.union(["h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "ul", "ol", "li", "pre"])

    static func isBlockBox(_ name: String, _ style: BookTextStyle) -> Bool {
        style.isBlock ?? blockBoxTags.contains(name)
    }

    /// Direction and writing mode given to the whole page.
    private mutating func applySectionStyle(_ style: BookTextStyle) {
        if let mode = style.writingMode { sectionWritingMode = mode }
        if let rtl = style.rightToLeft { sectionIsRightToLeft = rtl }
    }

    /// Adds what a style turns on or off in the text (bold, italic, …) for
    /// the element at the top of `path`.
    private mutating func pushTextStyle(_ s: BookTextStyle) {
        var adds: TextRun.Style = []
        var removes: TextRun.Style = []
        func set(_ value: Bool?, _ bit: TextRun.Style) {
            guard let value else { return }
            if value { adds.insert(bit) } else { removes.insert(bit) }
        }
        set(s.bold, .bold)
        set(s.italic, .italic)
        set(s.smallCaps, .smallCaps)
        set(s.underline, .underline)
        set(s.strikethrough, .strikethrough)
        set(s.monospace, .monospace)
        if let baseline = s.baseline {
            if baseline > 0 {
                adds.insert(.raised); removes.insert(.lowered)
            } else if baseline < 0 {
                adds.insert(.lowered); removes.insert(.raised)
            } else {
                removes.formUnion([.raised, .lowered])
            }
        }
        guard !adds.isEmpty || !removes.isEmpty else { return }
        inline.append(InlineEntry(name: path.last?.name ?? "", style: adds, removes: removes, depth: path.count))
    }

    /// Closes the elements of `path` from index `i` on: their text styles
    /// end, and their boxes give their first and last blocks their top and
    /// bottom margins.
    private mutating func closePath(to i: Int) {
        guard i < path.count else { return }
        path.removeSubrange(i...)
        inline.removeAll { ($0.depth ?? 0) > path.count }
        while let box = boxes.last, box.depth > path.count {
            boxes.removeLast()
            // The page's own html and body margins are the reader's to set.
            let isPage = box.isPage
            guard box.isBlock, !isPage, box.startBlock < blocks.count else {
                if box.style.pageBreakAfter == true { breaksBefore.insert(blocks.count) }
                continue
            }
            let s = box.style
            if let top = s.marginTop {
                blockStyles[box.startBlock, default: BookBlockStyle()].marginTop =
                    max(blockStyles[box.startBlock]?.marginTop ?? top, top)
            }
            if s.pageBreakBefore == true { blockStyles[box.startBlock, default: BookBlockStyle()].pageBreakBefore = true }
            let last = blocks.count - 1
            if let bottom = s.marginBottom {
                blockStyles[last, default: BookBlockStyle()].marginBottom = max(blockStyles[last]?.marginBottom ?? bottom, bottom)
            }
            if s.pageBreakAfter == true { breaksBefore.insert(blocks.count) }
        }
    }

    /// The indents, side margins and size the open boxes give a block made
    /// now. The page's own `html` and `body` margins are the reader's to
    /// set, so they don't count.
    private func blockStyleNow() -> BookBlockStyle {
        var out = BookBlockStyle()
        for box in boxes where box.isBlock {
            let s = box.style
            if let indent = s.textIndent { out.textIndent = indent }
            if let scale = s.fontScale { out.fontScale = (out.fontScale ?? 1) * scale }
            guard !box.isPage else { continue }
            if let left = s.marginLeft, left > 0 { out.marginLeft = (out.marginLeft ?? 0) + left }
            if let right = s.marginRight, right > 0 { out.marginRight = (out.marginRight ?? 0) + right }
        }
        if out.fontScale == 1 { out.fontScale = nil }
        return out
    }

    /// Records the open boxes' style for the block just added.
    private mutating func styleLastBlock() {
        guard !boxes.isEmpty, !blocks.isEmpty else { return }
        let style = blockStyleNow()
        guard !style.isEmpty else { return }
        let index = blocks.count - 1
        var merged = blockStyles[index] ?? BookBlockStyle()
        merged.textIndent = style.textIndent
        merged.fontScale = style.fontScale
        merged.marginLeft = style.marginLeft
        merged.marginRight = style.marginRight
        blockStyles[index] = merged
    }

    private mutating func start(_ name: String, _ attributes: [String: String], selfClosing: Bool) {
        if Self.skipTags.contains(name) {
            // The tokenizer already swallowed script/style/title bodies.
            if !selfClosing, name != "script", name != "style", name != "title" { skipDepth += 1 }
            return
        }
        guard skipDepth == 0 else { return }
        if mathSkipDepth > 0 {
            if name == "math", !selfClosing { mathSkipDepth += 1 }
            return
        }
        if media != nil {
            mediaChild(name, attributes)
            return
        }
        // Set after the switch, which may first end the previous block.
        var anchored = false
        defer {
            if let id = attributes["id"], !id.isEmpty {
                if pendingAnchor == nil { pendingAnchor = id }
                if !anchored { openAnchor(id, name: name, selfClosing: selfClosing) }
            }
        }

        if name == "svg" {
            if !selfClosing { svgDepth += 1 }
            return
        }
        if name == "img" || name == "image" {
            let src = attributes["src"] ?? attributes["xlink:href"] ?? attributes["href"] ?? ""
            if !src.isEmpty, !src.hasPrefix("data:"), let url = resolveURL(src) {
                flush()
                let alt = attributes["alt"].flatMap { $0.isEmpty ? nil : $0 }
                blocks.append(.image(url: url, alt: alt))
                if let id = attributes["id"], !id.isEmpty, anchors[id] == nil {
                    anchors[id] = BookAnchor(block: blocks.count - 1)
                    anchored = true
                }
            }
            return
        }
        guard svgDepth == 0 else { return }

        if preDepth > 0, name != "pre" {
            if name == "br" { preText += "\n" }
            return
        }

        // Language and direction. On the page's own element they describe
        // the whole section; anywhere else, the text inside.
        let lang = (attributes["xml:lang"] ?? attributes["lang"])?.trimmingCharacters(in: .whitespaces)
        if name == "body" || name == "html" {
            if let lang, !lang.isEmpty, sectionLanguage == nil { sectionLanguage = lang }
            if attributes["dir"]?.lowercased() == "rtl" { sectionIsRightToLeft = true }
        } else if let lang, !lang.isEmpty, !selfClosing, !Self.voidTags.contains(name) {
            languages.append(LanguageEntry(name: name, language: lang))
        }

        // A footnote or endnote's own text.
        if note == nil, !selfClosing, !Self.voidTags.contains(name), let id = attributes["id"], !id.isEmpty,
           Self.types(attributes).contains(where: { Self.noteTypes.contains(String($0)) }) {
            flush()
            note = NoteCapture(id: id, name: name, nested: 0, start: blocks.count, hide: popUpNotes && name == "aside")
        } else if let open = note, open.name == name, !selfClosing {
            note?.nested += 1
        }

        switch name {
        case "br":
            if rubyDepth == 0 { appendBreak() }
        case "hr":
            flush()
            blocks.append(.rule)
        case "h1", "h2", "h3", "h4", "h5", "h6":
            flush()
            heading = Int(name.dropFirst()) ?? 1
            pushAlign(name, attributes)
        case "blockquote":
            flush()
            quoteDepth += 1
            pushAlign(name, attributes)
        case "pre":
            flush()
            preDepth += 1
        case "ul", "ol":
            flush()
            let start = Int(Int32(attributes["start"] ?? "") ?? 1)
            lists.append(ListEntry(ordered: name == "ol", counter: start))
        case "li":
            flush()
            if lists.isEmpty { lists.append(ListEntry(ordered: false, counter: 1)) }
            let top = lists[lists.count - 1]
            pendingMarker = top.hidesMarker ? "" : top.ordered ? "\(top.counter)." : "•"
            lists[lists.count - 1].counter += 1
        case "table":
            flush()
            if !selfClosing {
                tableDepth += 1
                if tableDepth == 1 {
                    tableRows = []
                    tableRow = nil
                    tableCell = nil
                    tableCaption = []
                    inCaption = false
                }
            }
        case "tr" where tableDepth == 1:
            endRow()
            tableRow = []
        case "caption" where tableDepth == 1:
            endCell()
            inCaption = true
        case "td", "th":
            if tableDepth == 1 {
                endCell()
                if tableRow == nil { tableRow = [] }
                tableCell = OpenCell(isHeader: name == "th", columnSpan: min(1000, max(1, Int(attributes["colspan"] ?? "") ?? 1)),
                                     rowSpan: max(1, Int(attributes["rowspan"] ?? "") ?? 1), runs: [])
            } else if !runs.isEmpty {
                appendText(" ")
            }
            if let s = Self.inlineStyle(for: name == "th" && tableDepth != 1 ? "b" : "span", attributes: attributes,
                                           classHints: stylesheet == nil), !selfClosing {
                inline.append(InlineEntry(name: name, style: s))
            }
        case "ruby":
            if !selfClosing {
                if rubyDepth == 0 { rubyBase = ""; rubyReading = ""; inReading = false }
                rubyDepth += 1
            }
        case "rt" where rubyDepth > 0:
            inReading = true
        case "rb" where rubyDepth > 0:
            commitRuby()
            inReading = false
        case "rp" where rubyDepth > 0, "rtc" where rubyDepth > 0:
            if !selfClosing { rubySkipDepth += 1 }
        case "audio", "video":
            flush()
            var item = BookMedia(kind: name == "audio" ? .audio : .video, sources: [])
            if let src = attributes["src"], !src.isEmpty, let url = resolveURL(src) {
                item.sources.append(BookMedia.Source(url: url, type: attributes["type"]))
            }
            if let poster = attributes["poster"], !poster.isEmpty { item.poster = resolveURL(poster) }
            item.title = (attributes["aria-label"] ?? attributes["title"]).flatMap { $0.isEmpty ? nil : $0 }
            if selfClosing { emit(item, id: attributes["id"]) } else { media = item; mediaID = attributes["id"] }
            anchored = true
        case "math":
            // A formula's spoken text when the book gives one; otherwise
            // its contents are read as plain text.
            if let alt = attributes["alttext"], !alt.isEmpty {
                appendText(alt)
                if !selfClosing { mathSkipDepth = 1 }
            }
        default:
            if Self.blockTags.contains(name) {
                flush()
                if !selfClosing { pushAlign(name, attributes) }
            } else if let s = Self.inlineStyle(for: name, attributes: attributes, classHints: stylesheet == nil), !selfClosing {
                var target: BookLink?
                if name == "a", let t = linkTarget(attributes) {
                    let isNote = Self.types(attributes).contains { Self.noteRefTypes.contains(String($0)) }
                    target = BookLink(t, isNote: isNote)
                }
                inline.append(InlineEntry(name: name, style: s, link: target))
            }
        }
    }

    private mutating func mediaChild(_ name: String, _ attributes: [String: String]) {
        switch name {
        case "source":
            if let src = attributes["src"], !src.isEmpty, let url = resolveURL(src) {
                media?.sources.append(BookMedia.Source(url: url, type: attributes["type"]))
            }
        case "track":
            if let src = attributes["src"], !src.isEmpty, let url = resolveURL(src) {
                media?.tracks.append(BookMedia.Track(
                    url: url, kind: (attributes["kind"] ?? "subtitles").lowercased(),
                    language: attributes["srclang"].flatMap { $0.isEmpty ? nil : $0 },
                    label: attributes["label"].flatMap { $0.isEmpty ? nil : $0 },
                    isDefault: attributes["default"] != nil))
            }
        default:
            break
        }
    }

    private mutating func emit(_ item: BookMedia, id: String?) {
        guard !item.sources.isEmpty else { return }
        blocks.append(.media(item))
        if let id, !id.isEmpty, anchors[id] == nil { anchors[id] = BookAnchor(block: blocks.count - 1) }
    }

    private mutating func end(_ name: String) {
        if Self.skipTags.contains(name) {
            if name != "script", name != "style", name != "title" { skipDepth = max(0, skipDepth - 1) }
            return
        }
        guard skipDepth == 0 else { return }
        if mathSkipDepth > 0 {
            if name == "math" { mathSkipDepth -= 1 }
            return
        }
        if let item = media {
            if name == "audio" || name == "video" {
                media = nil
                emit(item, id: mediaID)
                mediaID = nil
            }
            return
        }
        if name == "svg" { svgDepth = max(0, svgDepth - 1); return }
        guard svgDepth == 0 else { return }

        if rubyDepth > 0 {
            switch name {
            case "rt": inReading = false; commitRuby()
            case "rp", "rtc": rubySkipDepth = max(0, rubySkipDepth - 1)
            case "ruby":
                commitRuby()
                rubyDepth -= 1
                if rubyDepth == 0 { rubySkipDepth = 0; inReading = false }
            default: break
            }
        }
        closeAnchor(name)
        if let i = languages.lastIndex(where: { $0.name == name }) { languages.remove(at: i) }

        switch name {
        case "pre":
            if preDepth > 0 {
                preDepth -= 1
                if preDepth == 0 {
                    var text = preText
                    if text.hasPrefix("\n") { text.removeFirst() }
                    while text.hasSuffix("\n") { text.removeLast() }
                    if !text.isEmpty { blocks.append(.preformatted(text)); styleLastBlock() }
                    preText = ""
                }
            }
        case "h1", "h2", "h3", "h4", "h5", "h6":
            flush()
            heading = nil
            popAlign(name)
        case "blockquote":
            flush()
            quoteDepth = max(0, quoteDepth - 1)
            popAlign(name)
        case "ul", "ol":
            flush()
            if !lists.isEmpty { lists.removeLast() }
        case "li":
            flush()
            pendingMarker = nil
        case "td", "th":
            if tableDepth == 1 { endCell() }
            popInline(name)
        case "tr" where tableDepth == 1:
            endRow()
        case "caption" where tableDepth == 1:
            flush()
            inCaption = false
        case "table":
            if tableDepth == 1 {
                endTable()
            } else if tableDepth > 1 {
                // A table inside a cell: its text stays in that cell.
                flush()
                tableDepth -= 1
            }
        default:
            if Self.blockTags.contains(name) {
                flush()
                popAlign(name)
            } else {
                popInline(name)
            }
        }

        if let open = note, open.name == name {
            if open.nested > 0 {
                note?.nested -= 1
            } else {
                flush()
                note = nil
                let start = min(open.start, blocks.count)
                notes[open.id] = Array(blocks[start...])
                if open.hide {
                    blocks.removeSubrange(start...)
                    blockStyles = blockStyles.filter { $0.key < start }
                    anchors = anchors.filter { $0.value.block < start }
                    openAnchors.removeAll { $0.block >= start && $0.name != name }
                }
            }
        }
    }

    // MARK: Anchors

    /// UTF-16 length of the block being built.
    private var offset: Int {
        tableDepth > 0 ? 0 : runs.reduce(0) { $0 + $1.text.utf16.count }
    }

    private mutating func openAnchor(_ id: String, name: String, selfClosing: Bool) {
        guard anchors[id] == nil else { return }
        if rubyDepth > 0 { commitRuby() }
        let place = OpenAnchor(name: name, id: id, block: blocks.count, offset: offset)
        anchors[id] = BookAnchor(block: place.block, offset: place.offset)
        if !selfClosing, !Self.voidTags.contains(name) { openAnchors.append(place) }
    }

    private mutating func closeAnchor(_ name: String) {
        guard let i = openAnchors.lastIndex(where: { $0.name == name }) else { return }
        let open = openAnchors.remove(at: i)
        guard var anchor = anchors[open.id] else { return }
        if blocks.count == open.block {
            // Still in the block it started in.
            let length = offset - open.offset
            if length > 0, tableDepth == 0 { anchor.length = length }
        } else {
            anchor.lastBlock = max(open.block, blocks.count - (runs.isEmpty ? 1 : 0))
        }
        anchors[open.id] = anchor
    }

    // MARK: Furigana

    /// Ends the base-and-reading pair being read and adds it to the line.
    private mutating func commitRuby() {
        let base = rubyBase.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let reading = rubyReading.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        rubyBase = ""
        rubyReading = ""
        guard !base.isEmpty else { return }
        if reading.isEmpty {
            append(base)
        } else {
            runs.append(TextRun(base, style: style, ruby: reading, link: link, language: language))
        }
        lastWasSpace = false
    }

    // MARK: Tables

    private mutating func endCell() {
        guard tableDepth == 1 else { return }
        flush()
        guard let cell = tableCell else { return }
        tableCell = nil
        if tableRow == nil { tableRow = [] }
        tableRow?.append(BookTable.Cell(runs: cell.runs, isHeader: cell.isHeader, columnSpan: cell.columnSpan, rowSpan: cell.rowSpan))
    }

    private mutating func endRow() {
        endCell()
        if let row = tableRow, !row.isEmpty { tableRows.append(row) }
        tableRow = nil
    }

    /// Ends the outermost table and adds it to the section.
    private mutating func endTable() {
        endRow()
        tableDepth = 0
        let table = BookTable(caption: tableCaption, rows: tableRows)
        tableRows = []
        tableCaption = []
        inCaption = false
        guard table.rows.contains(where: { $0.contains { !$0.runs.isEmpty } }) || !table.caption.isEmpty else { return }
        if table.columnCount >= 2 {
            blocks.append(.table(table))
            return
        }
        // One column is a table used for layout: read it as paragraphs.
        if !table.caption.isEmpty { blocks.append(.paragraph(runs: table.caption, alignment: .center, anchor: nil)) }
        for row in table.rows {
            for cell in row where !cell.runs.isEmpty {
                blocks.append(.paragraph(runs: cell.runs, alignment: alignment, anchor: nil))
            }
        }
    }

    // MARK: Text

    private mutating func pushAlign(_ name: String, _ attributes: [String: String]) {
        let a: BlockAlignment?
        if let current, current.setsAlignment {
            a = current.alignment
        } else if stylesheet != nil {
            a = attributes["align"].flatMap { Self.alignment(["align": $0]) }
        } else {
            a = Self.alignment(attributes)
        }
        alignStack.append(AlignEntry(name: name, alignment: a))
    }

    private mutating func popAlign(_ name: String) {
        if let i = alignStack.lastIndex(where: { $0.name == name }) { alignStack.removeSubrange(i...) }
    }

    private mutating func popInline(_ name: String) {
        if let i = inline.lastIndex(where: { $0.name == name && $0.depth == nil }) { inline.remove(at: i) }
    }

    private mutating func appendText(_ text: String) {
        if preDepth > 0 {
            preText += text
            return
        }
        if rubyDepth > 0 {
            guard rubySkipDepth == 0 else { return }
            if inReading {
                rubyReading += text
            } else {
                // Base text after a finished reading starts the next pair.
                if !rubyReading.isEmpty { commitRuby() }
                rubyBase += text
            }
            return
        }
        var out = ""
        for ch in text {
            if ch.isWhitespace, ch != "\u{00A0}" {
                if !lastWasSpace { out.append(" ") }
                lastWasSpace = true
            } else if ch == "\u{00AD}" {
                // Soft hyphen: let the layout hyphenate instead.
                continue
            } else {
                out.append(ch)
                lastWasSpace = false
            }
        }
        append(out)
    }

    private mutating func appendBreak() {
        // Drop a trailing space before the break.
        if var last = runs.last, last.ruby == nil, last.text.hasSuffix(" ") {
            last.text.removeLast()
            runs[runs.count - 1] = last
        }
        guard !runs.isEmpty else { return }
        append("\n")
        lastWasSpace = true
    }

    private mutating func append(_ text: String) {
        guard !text.isEmpty else { return }
        let run = TextRun(text, style: style, link: link, language: language)
        if var last = runs.last, last.ruby == nil, last.style == run.style, last.link == run.link, last.language == run.language {
            last.text += text
            runs[runs.count - 1] = last
        } else {
            runs.append(run)
        }
    }

    /// The text gathered so far, trimmed, leaving the line empty.
    private mutating func takeRuns() -> [TextRun] {
        if rubyDepth > 0 { commitRuby() }
        defer {
            runs = []
            lastWasSpace = true
        }
        // Trim trailing whitespace and line breaks.
        while var last = runs.last {
            guard last.ruby == nil else { break }
            while let c = last.text.last, c == " " || c == "\n" { last.text.removeLast() }
            if last.text.isEmpty { runs.removeLast() } else { runs[runs.count - 1] = last; break }
        }
        // Trim leading line breaks.
        while var first = runs.first {
            guard first.ruby == nil else { break }
            while let c = first.text.first, c == " " || c == "\n" { first.text.removeFirst() }
            if first.text.isEmpty { runs.removeFirst() } else { runs[0] = first; break }
        }
        return runs
    }

    /// Ends the block being built, if it has any text.
    private mutating func flush() {
        let runs = takeRuns()
        guard !runs.isEmpty else { return }
        if tableDepth > 0 {
            // Inside a table the text belongs to the open cell or caption.
            if inCaption {
                tableCaption += tableCaption.isEmpty ? runs : [TextRun(" ")] + runs
            } else {
                if tableCell == nil { tableCell = OpenCell(isHeader: false, columnSpan: 1, rowSpan: 1, runs: []) }
                tableCell!.runs += tableCell!.runs.isEmpty ? runs : [TextRun("\n")] + runs
            }
            return
        }
        let anchor = pendingAnchor
        pendingAnchor = nil
        if let level = heading {
            blocks.append(.heading(level: level, runs: runs, anchor: anchor))
        } else if !lists.isEmpty, let marker = pendingMarker {
            blocks.append(.listItem(marker: marker, depth: lists.count, runs: runs))
            pendingMarker = ""
        } else if quoteDepth > 0 {
            blocks.append(.quote(runs: runs, anchor: anchor))
        } else {
            blocks.append(.paragraph(runs: runs, alignment: alignment, anchor: anchor))
        }
        styleLastBlock()
    }

    mutating func finish() {
        if preDepth > 0, !preText.isEmpty { blocks.append(.preformatted(preText)); preText = "" }
        if let item = media { media = nil; emit(item, id: mediaID) }
        flush()
        if tableDepth > 0 { tableDepth = 1; endTable() }
        if let open = note {
            note = nil
            notes[open.id] = Array(blocks[min(open.start, blocks.count)...])
        }
        closePath(to: rootCount)
        for index in breaksBefore where index > 0 && index < blocks.count {
            blockStyles[index, default: BookBlockStyle()].pageBreakBefore = true
        }
        // An id at the very end points at the last block.
        let last = max(0, blocks.count - 1)
        for (id, anchor) in anchors where anchor.block > last || anchor.lastBlock > last {
            var fixed = anchor
            fixed.block = min(anchor.block, last)
            fixed.lastBlock = min(max(anchor.lastBlock, fixed.block), last)
            anchors[id] = fixed
        }
    }
}
