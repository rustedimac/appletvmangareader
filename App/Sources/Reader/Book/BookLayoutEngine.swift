import UIKit
import CoreText
import MangaCore

/// Where text goes on screen: one or two columns of `columnSize`, starting
/// at `origins`. Computed from the screen size and settings.
struct BookPageGeometry: Equatable {
    var columnSize: CGSize
    var origins: [CGPoint]

    /// Body text is drawn at `fontSize × textScale`. The sizes in
    /// `BookSettings.fontSizes` are TV sizes (read from across a room); a
    /// phone or iPad held at reading distance needs half (34 → 17 pt, the
    /// iOS body size), so one saved setting reads the same on both.
    #if os(tvOS)
    static let textScale: CGFloat = 1
    #else
    static let textScale: CGFloat = 0.5
    #endif

    /// TV-safe margins: text never sits in the overscan band, and the
    /// bottom leaves room for the position line.
    ///
    /// `line`: the widest a line reads well (`readableLine`); the rest of a wide
    /// window goes to the margins.
    static func make(viewport: CGSize, columns: Int, margins: BookMargins = .normal, line: CGFloat = .infinity) -> BookPageGeometry {
        #if os(tvOS)
        return tv(viewport: viewport, columns: columns, margins: margins)
        #else
        return touch(viewport: viewport, columns: columns, margins: margins, line: line)
        #endif
    }

    /// `make`'s `line`: `BookLineLength.letters` in the book's own font and
    /// size. The Mac only, and not for vertical text.
    @MainActor static func readableLine(_ settings: BookSettings, script: BookScript, vertical: Bool) -> CGFloat {
        guard Platform.isMac, !vertical else { return .infinity }
        // Asked for at every move of the pointer.
        if let last = lastLine, last.settings == settings, last.script == script { return last.line }
        let line = measuredLine(settings, script: script)
        lastLine = (settings, script, line)
        return line
    }

    @MainActor private static var lastLine: (settings: BookSettings, script: BookScript, line: CGFloat)?

    @MainActor private static func measuredLine(_ settings: BookSettings, script: BookScript) -> CGFloat {
        let size = CGFloat(settings.fontSize) * textScale
        guard !script.isCJK else { return size * BookLineLength.fullWidthLetters }
        let sample = BookLineLength.sample as NSString
        let font = BookFontLibrary.shared.font(for: script, settings: settings, size: size)
        return sample.size(withAttributes: [.font: font]).width / CGFloat(sample.length) * BookLineLength.letters
    }

    /// iPhone and iPad: the side margin, growing with the screen. A phone
    /// held sideways keeps the text clear of the Dynamic Island.
    static func sideMargin(viewport: CGSize, margins: BookMargins) -> CGFloat {
        let (least, share): (CGFloat, CGFloat) = switch margins {
        case .narrow: (20, 0.05)
        case .normal: (28, 0.09)
        case .wide: (44, 0.13)
        }
        let isPhoneLandscape = !Platform.isMac && viewport.width > viewport.height && viewport.height < 600
        return max(isPhoneLandscape ? 64 : least, (viewport.width * share).rounded())
    }

    /// iPhone and iPad: two columns only when each is a comfortable line
    /// long, otherwise one column of at most 600 pt (Narrow 720, Wide 480).
    private static func touch(viewport: CGSize, columns: Int, margins: BookMargins, line: CGFloat) -> BookPageGeometry {
        let horizontal = sideMargin(viewport: viewport, margins: margins)
        #if targetEnvironment(macCatalyst)
        // The bars have rows of their own, so these are only the page's margins.
        let isSmall = MacReadingWindowModel.isSmall(viewport)
        let top: CGFloat = isSmall ? 24 : 48
        let bottom: CGFloat = isSmall ? 24 : 48
        let least: CGFloat = 100
        #else
        // Clear of the reader's top bar when it shows: on a phone held
        // upright it sits under the status bar and Dynamic Island.
        let isPhonePortrait = viewport.height > viewport.width && viewport.width < 600
        let top: CGFloat = isPhonePortrait ? 124 : 96
        let bottom: CGFloat = 100
        let least: CGFloat = 200
        #endif
        // An open folding iPhone held wide is a book: a column on each half.
        // The Mac: as narrow as a line still reads well.
        let minColumn = min(FoldLine.current?.isVertical == true ? 360 : 400, BookLineLength.shortest(line: line))
        let height = max(least, viewport.height - top - bottom)
        let usable = max(least, viewport.width - horizontal * 2)
        // Two columns: the gap between them is the two side margins, so
        // column plus gap is exactly half the screen and the web page's
        // column strip tiles screen by screen (no next column peeking in).
        let gap = horizontal
        let width2 = (viewport.width - gap * 2) / 2
        // Never on a phone: a column would start under the Dynamic Island.
        if columns >= 2, width2 >= minColumn, viewport.height >= 600 {
            let width = min(width2, line * BookLineLength.share(margins)), gap = viewport.width / 2 - width
            return BookPageGeometry(columnSize: CGSize(width: width, height: height),
                                    origins: [CGPoint(x: gap / 2, y: top),
                                              CGPoint(x: gap / 2 + width + gap, y: top)])
        }
        // Normal is about 75 characters a line at the default size.
        let width = min(usable, margins == .narrow ? 720 : margins == .wide ? 480 : 600, line * BookLineLength.share(margins))
        return BookPageGeometry(columnSize: CGSize(width: width, height: height),
                                origins: [CGPoint(x: floor((viewport.width - width) / 2), y: top)])
    }

    private static func tv(viewport: CGSize, columns: Int, margins: BookMargins) -> BookPageGeometry {
        let horizontal: CGFloat = margins == .narrow ? 90 : margins == .wide ? 220 : 130
        let top: CGFloat = 90
        let bottom: CGFloat = 120
        let gap: CGFloat = 120
        let height = max(200, viewport.height - top - bottom)
        let usable = max(400, viewport.width - horizontal * 2)
        if columns >= 2 {
            let width = floor((usable - gap) / 2)
            return BookPageGeometry(columnSize: CGSize(width: width, height: height),
                                    origins: [CGPoint(x: horizontal, y: top),
                                              CGPoint(x: horizontal + width + gap, y: top)])
        }
        // A single column is capped at a comfortable line length and centered.
        let width = min(usable, margins == .narrow ? 1500 : margins == .wide ? 1000 : 1250)
        return BookPageGeometry(columnSize: CGSize(width: width, height: height),
                                origins: [CGPoint(x: floor((viewport.width - width) / 2), y: top)])
    }
}

/// One section laid out into screen pages with TextKit. A screen page
/// shows `columns` of the text's columns side by side. Drawing goes through
/// the engine that cut the text (`BookColumnText`), so what is on screen is
/// exactly what was paginated.
@MainActor
final class BookSectionLayout: BookPages {
    let section: Int
    private let storage: NSTextStorage
    private let columnText: any BookColumnText
    private let geometry: BookPageGeometry
    /// Character offset where each of the section's blocks starts.
    private let blockOffsets: [Int]

    init(section: Int, storage: NSTextStorage, columnText: any BookColumnText, geometry: BookPageGeometry,
         blockOffsets: [Int]) {
        self.section = section
        self.storage = storage
        self.columnText = columnText
        self.geometry = geometry
        self.blockOffsets = blockOffsets
    }

    private var columns: Int { geometry.origins.count }
    /// Text columns in the section.
    private var columnCount: Int { columnText.breaks.count - 1 }

    /// Screen pages. Zero for a section with no text (a blank spine item),
    /// which the reader skips.
    var pageCount: Int {
        guard storage.length > 0 else { return 0 }
        return max(1, (columnCount + columns - 1) / columns)
    }

    /// The text columns a screen page shows.
    private func columnIndices(forPage page: Int) -> Range<Int> {
        let start = min(columnCount, max(0, page) * columns)
        return start..<min(columnCount, start + columns)
    }

    /// The characters on a screen page.
    private func characters(onPage page: Int) -> NSRange {
        let indices = columnIndices(forPage: page)
        let start = columnText.breaks[indices.lowerBound]
        return NSRange(location: start, length: columnText.breaks[indices.upperBound] - start)
    }

    /// The screen page that shows a character.
    func page(forCharacter offset: Int) -> Int {
        (columnText.breaks.dropLast().lastIndex { $0 <= offset } ?? 0) / columns
    }

    func page(forBlock block: Int) -> Int {
        guard blockOffsets.indices.contains(block) else { return 0 }
        return page(forCharacter: blockOffsets[block])
    }

    /// Searches the section's text as one string (a match may cross a
    /// page break) and returns the page its first letter is on.
    func page(ofMatch query: String, ordinal: Int) async -> Int? {
        var whole = ""
        var starts: [String.Index] = []
        for page in 0..<pageCount {
            starts.append(whole.endIndex)
            whole += text(onPage: page)
        }
        let matches = BookSearch.ranges(of: query, in: whole)
        guard ordinal < matches.count else { return nil }
        let at = matches[ordinal].lowerBound
        return starts.lastIndex { $0 <= at }
    }

    /// The text on a screen page, for VoiceOver.
    func text(onPage page: Int) -> String { words(in: characters(onPage: page)) }

    private func words(in characters: NSRange) -> String {
        (storage.string as NSString).substring(with: characters)
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The text on a screen page without furigana readings, for Stats.
    func textToRead(onPage page: Int) -> String {
        var text = ""
        storage.enumerateAttribute(Self.readingKey, in: characters(onPage: page)) { value, range, _ in
            if value == nil { text += (storage.string as NSString).substring(with: range) }
        }
        return text
    }

    // MARK: Places in the text (book bookmarks)

    /// Marks furigana readings, which a place in the text doesn't count.
    static let readingKey = NSAttributedString.Key("atoBookReading")

    /// The section's characters counted as `Bookmark.bookOffset` counts.
    private lazy var textIndex: BookTextIndex = {
        var readings: [Range<Int>] = []
        storage.enumerateAttribute(Self.readingKey, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if value != nil { readings.append(range.location..<NSMaxRange(range)) }
        }
        return BookTextIndex(utf16: storage.string.utf16, skipped: readings)
    }()

    /// Marks what the page draws but the book's text doesn't hold: list
    /// markers, a rule's stars, a missing picture's words, media labels.
    static let addedKey = NSAttributedString.Key("atoBookAdded")

    /// The section's text as Word by Word reads it (`ReadAloudText.compact`:
    /// no spaces, readings or added marks), and which character each of its
    /// letters is.
    private lazy var spoken: (text: String, index: BookTextIndex) = {
        var text = ""
        var skipped: [Range<Int>] = []
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { values, range, _ in
            if values[Self.readingKey] != nil || values[Self.addedKey] != nil {
                skipped.append(range.location..<NSMaxRange(range))
            } else {
                text += ReadAloudText.compact((storage.string as NSString).substring(with: range)
                    .replacingOccurrences(of: "\u{FFFC}", with: ""))
            }
        }
        return (text, BookTextIndex(utf16: storage.string.utf16, skipped: skipped))
    }()

    /// The first words on a screen page, and which time they appear in the
    /// section; nil on a page without any.
    func firstWords(onPage page: Int) -> (words: String, ordinal: Int)? {
        let chars = characters(onPage: page), text = spoken.text as NSString
        let start = spoken.index.offset(atCharacter: chars.location)
        let end = min(start + 16, spoken.index.offset(atCharacter: NSMaxRange(chars)))
        guard start < end, end <= text.length else { return nil }
        let words = text.substring(with: NSRange(location: start, length: end - start))
        return (words, ReadAloudText.ordinal(of: ReadAloudSentence(text: words, start: start), in: spoken.text))
    }

    /// The places (`textRange` counts) of the `ordinal`-th `words` (spaces
    /// left out), and of a run in them.
    func places(ofWords words: String, ordinal: Int, word: Range<Int>?) -> (words: Range<Int>, word: Range<Int>?)? {
        guard !words.isEmpty, let start = ReadAloudText.offset(of: words, ordinal: ordinal, in: spoken.text) else { return nil }
        func places(_ from: Int, _ to: Int) -> Range<Int> {
            let first = spoken.index.character(atOffset: start + from), last = spoken.index.character(atOffset: start + to - 1)
            return textIndex.offset(atCharacter: first)..<textIndex.offset(atCharacter: last + 1)
        }
        return (places(0, words.utf16.count), word.map { places($0.lowerBound, $0.upperBound) })
    }

    /// The places (`Bookmark.bookOffset`) on a screen page: from its first
    /// character to the next page's first.
    func textRange(page: Int) -> Range<Int>? {
        guard !columnIndices(forPage: page).isEmpty else { return nil }
        let chars = characters(onPage: page)
        return textIndex.offset(atCharacter: chars.location)..<textIndex.offset(atCharacter: NSMaxRange(chars))
    }

    /// The screen page with place `offset` (as `textRange` counts).
    func page(forTextOffset offset: Int) -> Int {
        page(forCharacter: textIndex.character(atOffset: offset))
    }

    /// The places of the first run of `text` in the section, if it's there.
    func textRange(of text: String) -> Range<Int>? {
        let found = (storage.string as NSString).range(of: text)
        guard !text.isEmpty, found.location != NSNotFound else { return nil }
        return textIndex.offset(atCharacter: found.location)..<textIndex.offset(atCharacter: NSMaxRange(found))
    }

    /// The highlights `draw` puts under their text.
    private var painted: [(characters: NSRange, color: UIColor)] = []

    /// Marks highlights under their text (Apple TV, and books without a
    /// web page), in the same see-through colours as the web page.
    func paint(_ highlights: [BookHighlight], dark: Bool) {
        painted = highlights.filter(\.isPlaced).map {
            (characters(of: $0.start..<$0.end), $0.color.uiColor(alpha: dark ? 0.38 : 0.42))
        }
    }

    /// The sentences on a screen page as places (`textRange` counts), cut
    /// at the page's edges, with blank runs and pictures left out: what
    /// Apple TV steps through to pick a highlight.
    func sentences(onPage page: Int) -> [Range<Int>] {
        let chars = characters(onPage: page)
        let text = storage.string as NSString
        let blank = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FFFC}"))
        func isBlank(_ i: Int) -> Bool { UnicodeScalar(text.character(at: i)).map(blank.contains) ?? false }
        var found: [Range<Int>] = []
        text.enumerateSubstrings(in: chars, options: [.bySentences, .substringNotRequired]) { _, range, _, _ in
            var a = range.location, b = NSMaxRange(range)
            while a < b, isBlank(a) { a += 1 }
            while b > a, isBlank(b - 1) { b -= 1 }
            let from = self.textIndex.offset(atCharacter: a), to = self.textIndex.offset(atCharacter: b)
            if to > from { found.append(from..<to) }
        }
        return found
    }

    /// The characters of a run of places (`textRange` counts).
    private func characters(of range: Range<Int>) -> NSRange {
        let start = textIndex.character(atOffset: range.lowerBound)
        let end = textIndex.character(atOffset: range.upperBound - 1) + 1
        return NSRange(location: start, length: max(0, end - start))
    }

    /// The words of a run of places, as they read.
    func text(of range: Range<Int>) -> String { words(in: characters(of: range)) }

    /// Where a run of places is drawn on a screen page: one rectangle a
    /// line, in the page's points.
    func rects(of range: Range<Int>, onPage page: Int) -> [CGRect] { rects(of: characters(of: range), onPage: page) }

    private func rects(of characters: NSRange, onPage page: Int) -> [CGRect] {
        zip(columnIndices(forPage: page), geometry.origins).flatMap { column, origin in
            columnText.rects(of: characters, inColumn: column).map { $0.offsetBy(dx: origin.x, dy: origin.y) }
        }
    }

    /// The file a picture attachment came from.
    static let pictureURLKey = NSAttributedString.Key("atoBookPictureURL")

    /// A picture on a screen page: the image drawn and its file.
    struct Picture {
        let image: UIImage
        let url: URL?
    }

    /// The pictures on a screen page in reading order, ornaments left out
    /// (MangaCore `BookPictureZoom.isZoomable` on their drawn size): what
    /// Apple TV's picture zoom steps through.
    func pictures(onPage page: Int) -> [Picture] {
        var found: [Picture] = []
        storage.enumerateAttribute(.attachment, in: characters(onPage: page)) { value, range, _ in
            guard let attachment = value as? NSTextAttachment, let image = attachment.image else { return }
            let size = attachment.bounds.size
            guard BookPictureZoom.isZoomable(width: Double(size.width), height: Double(size.height)) else { return }
            found.append(Picture(image: image,
                                 url: storage.attribute(Self.pictureURLKey, at: range.location, effectiveRange: nil) as? URL))
        }
        return found
    }

    /// Draws a screen page into the current graphics context.
    func draw(page: Int) {
        for (characters, color) in painted {
            color.setFill()
            for line in rects(of: characters, onPage: page) { UIRectFillUsingBlendMode(line, .normal) }
        }
        for (column, origin) in zip(columnIndices(forPage: page), geometry.origins) {
            columnText.draw(column: column, at: origin)
        }
    }
}

extension BookTheme {
    var backgroundColor: UIColor { UIColor(rgb: backgroundRGB) }
}

extension BookHighlightColor {
    func uiColor(alpha: CGFloat) -> UIColor {
        let (r, g, b) = rgb
        return UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, // color-ok: highlight colours
                       alpha: alpha)
    }
}

extension BookSettings {
    /// The page's text color: the one picked for the theme, or its own.
    var pageTextColor: UIColor { UIColor(rgb: resolvedTextRGB) }
    /// Captions, scene breaks and the position line.
    var pageSecondaryColor: UIColor { pageTextColor.withAlphaComponent(0.6) }
}

extension UIColor {
    convenience init(rgb: (Double, Double, Double)) {
        self.init(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
    }
}

/// Builds attributed text from parsed blocks and paginates it.
@MainActor
enum BookLayoutEngine {
    /// Apple TV lays books out with TextKit 2; `-bookTextKit1 YES` goes
    /// back to TextKit 1 until TextKit 2 has run on a real Apple TV.
    nonisolated static var usesTextKit2: Bool { Platform.isTV && !UserDefaults.standard.bool(forKey: "bookTextKit1") }

    static func layout(_ section: BookSection, settings: BookSettings, script: BookScript = .latin, viewport: CGSize,
                       images: [URL: UIImage], textKit2: Bool = usesTextKit2) -> BookSectionLayout {
        let geometry = BookPageGeometry.make(viewport: viewport, columns: settings.columns(width: viewport.width, height: viewport.height),
                                             margins: settings.margins,
                                             line: BookPageGeometry.readableLine(settings, script: script, vertical: false))
        let (text, offsets) = attributedText(section, settings: settings, script: script, columnSize: geometry.columnSize,
                                             images: images)
        let storage = NSTextStorage(attributedString: text)
        let columns: any BookColumnText = textKit2 ? BookTextKit2Columns(storage, columnSize: geometry.columnSize)
            : BookTextKit1Columns(storage, columnSize: geometry.columnSize)
        return BookSectionLayout(section: section.index, storage: storage, columnText: columns, geometry: geometry,
                                 blockOffsets: offsets)
    }

    // MARK: Attributed text

    /// The body font: the typeface picked for the book's script
    /// (`BookFontLibrary`), so Japanese, Korean and Chinese books get a real
    /// Mincho / Myeongjo / Song instead of a Latin serif's fallback.
    static func baseFont(_ settings: BookSettings, script: BookScript, size: CGFloat, bold: Bool = false,
                         italic: Bool = false, quote: Bool = false) -> UIFont {
        BookFontLibrary.shared.font(for: script, settings: settings, size: size, bold: bold, italic: italic, quote: quote)
    }

    /// The text's language attribute: characters Chinese, Japanese and
    /// Korean share are drawn in the book's regional form.
    private static let languageKey = NSAttributedString.Key(kCTLanguageAttributeName as String)

    static func attributedText(_ section: BookSection, settings: BookSettings, script: BookScript = .latin,
                               columnSize: CGSize, images: [URL: UIImage]) -> (NSAttributedString, [Int]) {
        let out = NSMutableAttributedString()
        var offsets: [Int] = []
        let size = CGFloat(settings.fontSize) * BookPageGeometry.textScale
        let textColor = settings.pageTextColor
        let secondaryColor = settings.pageSecondaryColor
        let letterEm = CGFloat(settings.characterSpacing.letterEm)
        func baseFont(_ settings: BookSettings, size: CGFloat, bold: Bool = false, italic: Bool = false,
                      quote: Bool = false) -> UIFont {
            BookLayoutEngine.baseFont(settings, script: script, size: size, bold: bold, italic: italic, quote: quote)
        }

        func paragraphStyle(alignment: NSTextAlignment? = nil, spacingBefore: CGFloat = 0,
                            spacingAfter: CGFloat? = nil, indent: CGFloat = 0, firstIndent: CGFloat? = nil,
                            tail: CGFloat = 0, lineMultiple: Double? = nil) -> NSParagraphStyle {
            let p = NSMutableParagraphStyle()
            p.lineHeightMultiple = CGFloat(lineMultiple ?? settings.lineSpacing.multiple)
            p.paragraphSpacing = spacingAfter ?? size * 0.6
            p.paragraphSpacingBefore = spacingBefore
            p.alignment = alignment ?? (settings.justified ? .justified : .natural)
            p.hyphenationFactor = !settings.hyphenation ? 0 : settings.justified ? 0.9 : 0.3
            p.headIndent = indent
            p.firstLineHeadIndent = firstIndent ?? indent
            p.tailIndent = -tail
            p.lineBreakMode = .byWordWrapping
            // Chinese, Japanese and Korean: the system's line-breaking rules
            // (no closing punctuation or small kana at a line's start where
            // it can be pushed back). TextKit 1's default is none.
            if script.isCJK { p.lineBreakStrategy = .standard }
            return p
        }

        func added(_ text: NSAttributedString) -> NSAttributedString {
            let text = NSMutableAttributedString(attributedString: text)
            text.addAttribute(BookSectionLayout.addedKey, value: true, range: NSRange(location: 0, length: text.length))
            return text
        }

        func runs(_ runs: [TextRun], fontSize: CGFloat, bold: Bool = false, italic: Bool = false,
                  paragraph: NSParagraphStyle, color: UIColor? = nil, quote: Bool = false) -> NSAttributedString {
            let color = color ?? textColor
            let result = NSMutableAttributedString()
            for run in runs {
                let s = run.style
                var runSize = fontSize
                var baseline: CGFloat = 0
                if s.contains(.raised) { runSize *= 0.7; baseline = fontSize * 0.33 }
                if s.contains(.lowered) { runSize *= 0.7; baseline = -fontSize * 0.15 }
                let font: UIFont
                if s.contains(.monospace) {
                    font = UIFont.monospacedSystemFont(ofSize: runSize * 0.9, weight: s.contains(.bold) || bold || settings.boldText ? .semibold : .regular)
                } else {
                    font = baseFont(settings, size: runSize, bold: bold || s.contains(.bold), italic: italic != s.contains(.italic),
                                    quote: quote)
                }
                var attributes: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: color, .paragraphStyle: paragraph,
                ]
                // Bold Text in a typeface with no bold: thickened outlines.
                if settings.boldText, !font.fontDescriptor.symbolicTraits.contains(.traitBold) {
                    attributes[.strokeWidth] = -3
                }
                if baseline != 0 { attributes[.baselineOffset] = baseline }
                // Character Spacing: points after every letter.
                if letterEm > 0 { attributes[.kern] = runSize * letterEm }
                if s.contains(.underline) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                if s.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                let text = s.contains(.smallCaps) ? run.text.uppercased() : run.text
                result.append(NSAttributedString(string: text, attributes: attributes))
                if let reading = run.ruby, !reading.isEmpty {
                    // Furigana: small and raised right after its word
                    // (docs/EPUB3.md).
                    attributes[.font] = baseFont(settings, size: fontSize * 0.5)
                    if letterEm > 0 { attributes[.kern] = fontSize * 0.5 * letterEm }
                    attributes[.foregroundColor] = color.withAlphaComponent(0.75)
                    attributes[.baselineOffset] = fontSize * 0.42
                    attributes[.underlineStyle] = nil
                    attributes[.strikethroughStyle] = nil
                    attributes[BookSectionLayout.readingKey] = true
                    result.append(NSAttributedString(string: reading, attributes: attributes))
                }
            }
            return result
        }

        for (index, block) in section.blocks.enumerated() {
            let isFirst = out.length == 0
            let piece: NSAttributedString
            // The book's own spacing, indents and sizes, kept within
            // limits so a stylesheet can't make a page unreadable.
            // Publisher Styles off leaves them all out.
            let book = settings.publisherStyles ? section.blockStyles[index] : nil
            func ems(_ value: Double?, _ range: ClosedRange<Double>, of base: CGFloat) -> CGFloat? {
                value.map { CGFloat(min(max($0, range.lowerBound), range.upperBound)) * base }
            }
            let sideCap = columnSize.width * 0.25
            let left = min(ems(book?.marginLeft, 0...8, of: size) ?? 0, sideCap)
            let right = min(ems(book?.marginRight, 0...8, of: size) ?? 0, sideCap)
            let textSize = size * CGFloat(min(max(book?.fontScale ?? 1, 0.75), 2.5))
            let before = isFirst ? 0 : ems(book?.marginTop, 0...4, of: size) ?? 0
            let after = ems(book?.marginBottom, 0...4, of: size)
            let firstLine = max(0, left + (ems(book?.textIndent, -3...4, of: textSize) ?? 0))
            switch block {
            case .heading(let level, let r, _):
                let scale: [CGFloat] = [1.6, 1.4, 1.25, 1.15, 1.05, 1.0]
                let hSize = size * scale[min(max(level, 1), 6) - 1]
                let p = paragraphStyle(alignment: .natural, spacingBefore: isFirst ? 0 : size * 1.2,
                                       spacingAfter: size * 0.8, indent: left, tail: right, lineMultiple: 1.15)
                piece = runs(r, fontSize: hSize, bold: true, paragraph: p)
            case .paragraph(let r, let alignment, _):
                let a: NSTextAlignment? = !settings.publisherStyles ? nil
                    : alignment == .center ? .center : alignment == .right ? .right : nil
                // First-line Indent; a centered line has none to set.
                let firstLine: CGFloat = switch settings.firstLineIndent {
                case .automatic: firstLine
                case .off: left
                case .on: a != nil || BookIndent.isIndented(r.first?.text ?? "") ? left
                    : left + textSize * CGFloat(BookIndent.em(for: script))
                }
                piece = runs(r, fontSize: textSize, paragraph: paragraphStyle(
                    alignment: a, spacingBefore: before, spacingAfter: after, indent: left, firstIndent: firstLine, tail: right))
            case .quote(let r, _):
                // The book's margins replace the reader's quote inset.
                let inset = book?.marginLeft == nil ? size * 1.5 : left
                let tail = book?.marginRight == nil ? size * 1.5 : right
                piece = runs(r, fontSize: textSize, paragraph: paragraphStyle(
                    spacingBefore: before, spacingAfter: after, indent: inset,
                    firstIndent: settings.firstLineIndent == .off ? inset
                        : max(0, inset + (ems(book?.textIndent, -3...4, of: textSize) ?? 0)), tail: tail), quote: true)
            case .listItem(let marker, let depth, let r):
                let indent = CGFloat(max(1, depth)) * size * 1.6 + left
                let p = NSMutableParagraphStyle()
                p.setParagraphStyle(paragraphStyle(alignment: .natural, spacingBefore: before, spacingAfter: after ?? size * 0.3,
                                                   indent: indent, firstIndent: marker.isEmpty ? indent : indent - size * 1.2,
                                                   tail: right))
                p.tabStops = [NSTextTab(textAlignment: .natural, location: indent, options: [:])]
                let line = NSMutableAttributedString()
                if !marker.isEmpty {
                    line.append(NSAttributedString(string: marker + "\t", attributes: [
                        .font: baseFont(settings, size: size), .foregroundColor: textColor, .paragraphStyle: p,
                        BookSectionLayout.addedKey: true,
                    ]))
                }
                line.append(runs(r, fontSize: textSize, paragraph: p))
                piece = line
            case .preformatted(let text):
                let p = paragraphStyle(alignment: .natural, spacingBefore: before, spacingAfter: after,
                                       indent: left, tail: right, lineMultiple: 1.1)
                piece = NSAttributedString(string: text, attributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: size * 0.8, weight: .regular),
                    .foregroundColor: textColor, .paragraphStyle: p,
                ])
            case .rule:
                piece = NSAttributedString(string: "*   *   *", attributes: [
                    .font: baseFont(settings, size: size), .foregroundColor: secondaryColor,
                    .paragraphStyle: paragraphStyle(alignment: .center, spacingBefore: size * 0.6, spacingAfter: size * 1.2),
                    BookSectionLayout.addedKey: true,
                ])
            case .image(let url, let alt):
                if let image = images[url], image.size.width > 0, image.size.height > 0 {
                    let attachment = NSTextAttachment()
                    attachment.image = image.dimmed(to: settings.pictureBrightness)
                    // Fit inside the column. Illustrations may be enlarged
                    // up to 2x; small ornaments stay their own size.
                    let w = image.size.width, h = image.size.height
                    let s = min(columnSize.width / w, columnSize.height * 0.92 / h, w < 200 ? 1 : 2)
                    attachment.bounds = CGRect(x: 0, y: 0, width: floor(w * s), height: floor(h * s))
                    let text = NSMutableAttributedString(attributedString: NSAttributedString(attachment: attachment))
                    // Where the picture came from, for picture zoom.
                    text.addAttribute(BookSectionLayout.pictureURLKey, value: url,
                                      range: NSRange(location: 0, length: text.length))
                    text.addAttribute(.paragraphStyle,
                                      value: paragraphStyle(alignment: .center, spacingAfter: size * 0.6, lineMultiple: 1.0),
                                      range: NSRange(location: 0, length: text.length))
                    piece = text
                } else if let alt, !alt.isEmpty {
                    piece = added(runs([TextRun(alt, style: .italic)], fontSize: size * 0.85,
                                       paragraph: paragraphStyle(alignment: .center), color: secondaryColor))
                } else {
                    piece = NSAttributedString(string: "")
                }
            case .table(let table):
                // A line per row, cells set apart by a dot
                // (docs/EPUB3.md).
                let rowStyle = paragraphStyle(alignment: .natural, spacingAfter: size * 0.3)
                let text = NSMutableAttributedString()
                if !table.caption.isEmpty {
                    text.append(runs(table.caption, fontSize: size * 0.9, italic: true,
                                     paragraph: paragraphStyle(alignment: .center, spacingAfter: size * 0.3)))
                }
                for row in table.rows where row.contains(where: { !$0.runs.isEmpty }) {
                    if text.length > 0 {
                        text.append(NSAttributedString(string: "\n", attributes: text.attributes(at: text.length - 1, effectiveRange: nil)))
                    }
                    for (column, cell) in row.enumerated() {
                        if column > 0 {
                            text.append(added(runs([TextRun("  ·  ")], fontSize: size, paragraph: rowStyle, color: secondaryColor)))
                        }
                        let line = cell.runs.map { run -> TextRun in
                            var run = run
                            run.text = run.text.replacingOccurrences(of: "\n", with: " ")
                            return run
                        }
                        text.append(runs(line, fontSize: size, bold: cell.isHeader, paragraph: rowStyle))
                    }
                }
                piece = text
            case .media(let media):
                // A label in the media's place (docs/EPUB3.md).
                let kind = media.kind == .audio ? "Audio" : "Video"
                let label = media.title.map { "\(kind): \($0)" } ?? kind
                piece = added(runs([TextRun(label, style: .italic)], fontSize: size * 0.85,
                                   paragraph: paragraphStyle(alignment: .center), color: secondaryColor))
            }
            guard piece.length > 0 else {
                offsets.append(out.length)
                continue
            }
            if out.length > 0 {
                // The paragraph break takes the attributes of the text it
                // ends, so it doesn't change that line's height.
                var attributes = out.attributes(at: out.length - 1, effectiveRange: nil)
                attributes.removeValue(forKey: .attachment)
                attributes.removeValue(forKey: BookSectionLayout.pictureURLKey)
                out.append(NSAttributedString(string: "\n", attributes: attributes))
            }
            offsets.append(out.length)
            out.append(piece)
        }
        if out.length > 0 {
            out.addAttribute(languageKey, value: script.languageTag, range: NSRange(location: 0, length: out.length))
        }
        addWordSpacing(to: out, em: CGFloat(settings.wordSpacing.wordEm), fallbackSize: size)
        return (out, offsets)
    }
}

extension BookLayoutEngine {
    /// Word Spacing: TextKit has no word spacing of its own, so every space
    /// gets `em` of its font's size as kerning, on top of any Character
    /// Spacing already there. Justified lines still stretch their spaces.
    static func addWordSpacing(to text: NSMutableAttributedString, em: CGFloat, fallbackSize: CGFloat) {
        guard em > 0, text.length > 0 else { return }
        let string = text.string as NSString
        var search = NSRange(location: 0, length: string.length)
        while search.length > 0 {
            let space = string.range(of: " ", options: .literal, range: search)
            guard space.location != NSNotFound else { break }
            let font = text.attribute(.font, at: space.location, effectiveRange: nil) as? UIFont
            let kern = text.attribute(.kern, at: space.location, effectiveRange: nil) as? CGFloat ?? 0
            text.addAttribute(.kern, value: kern + (font?.pointSize ?? fallbackSize) * em, range: space)
            let next = NSMaxRange(space)
            search = NSRange(location: next, length: string.length - next)
        }
    }
}

/// What the reader needs from a laid-out section, whichever engine drew
/// it: `BookSectionLayout` (TextKit, Apple TV) or `BookWebSection`
/// (WebKit, iPhone and iPad).
@MainActor
protocol BookPages: AnyObject {
    var section: Int { get }
    /// Screen pages; zero for a section with nothing to show.
    var pageCount: Int { get }
    /// The page with the `ordinal`-th match of `query` (`BookSearch`).
    func page(ofMatch query: String, ordinal: Int) async -> Int?
}

extension UIImage {
    /// Darker by `1 - brightness` (Dim Pictures on the Dark theme);
    /// transparent parts stay transparent.
    func dimmed(to brightness: Double) -> UIImage {
        guard brightness < 1 else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            draw(at: .zero)
            UIColor.black.withAlphaComponent(1 - brightness).setFill()
            context.fill(CGRect(origin: .zero, size: size), blendMode: .sourceAtop)
        }
    }
}
