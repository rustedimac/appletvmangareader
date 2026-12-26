import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#if canImport(CoreText)
import CoreText
#endif

/// The words on a PDF's pages, for search in a PDF chapter. CoreGraphics
/// has no text API on Apple TV (and PDFKit isn't there at all), so this
/// reads each page's content stream itself with `CGPDFScanner`: the text
/// operators (`Tj`, `TJ`, `'`, `"`), the font each run is set in, and where
/// it lands, then turns character codes into characters through the font's
/// ToUnicode map or its encoding. Works the same on every platform, and on a
/// PDF that's still downloading (`LocalPDFRenderer`).
///
/// What comes out is for finding words, not for showing: one string per
/// page, runs joined in drawing order, a space where the gap between two
/// runs is wider than a letter's kerning or a new line starts (nothing
/// between two Japanese or Chinese characters, which don't use spaces), and
/// a word broken with a hyphen at a line's end joined again. Scanned pages
/// (pictures only) and fonts with no way back to characters give "".
public enum PDFText {
    /// The text of every page, in order.
    public static func pages(ofPDFAt url: URL) -> [String] {
        guard let doc = CGPDFDocument(url as CFURL) else { return [] }
        return pages(of: doc)
    }

    public static func pages(of doc: CGPDFDocument) -> [String] {
        guard !doc.isEncrypted || doc.unlockWithPassword("") else { return [] }
        let reader = PDFTextReader(doc)
        return (0..<doc.numberOfPages).map { reader.text(ofPage: $0) }
    }
}

/// Reads page text from one document, keeping the fonts it has worked out
/// between pages. Not safe across threads: use it from one queue.
public final class PDFTextReader {
    let document: CGPDFDocument
    private var fonts: [CGPDFDictionaryRef: PDFFontMap] = [:]

    public init(_ document: CGPDFDocument) {
        self.document = document
    }

    public var pageCount: Int { document.numberOfPages }

    /// The text of the zero-based page `index`, "" when it has none.
    public func text(ofPage index: Int) -> String {
        guard index >= 0, index < document.numberOfPages, let page = document.page(at: index + 1) else { return "" }
        let scanner = PDFTextScanner(fonts: fonts)
        let text = scanner.read(page)
        fonts = scanner.fonts
        return text
    }
}

// MARK: - Scanning

/// One page's scan. Keeps the graphics and text state the PDF operators
/// set and builds the page's text as runs are shown.
final class PDFTextScanner {
    struct State {
        var ctm = CGAffineTransform.identity
        var font: PDFFontMap?
        var fontSize: CGFloat = 0
        var charSpacing: CGFloat = 0
        var wordSpacing: CGFloat = 0
        var horizontalScale: CGFloat = 1
        var leading: CGFloat = 0
    }

    /// Past this, a page is something else (a font sampler, a data dump):
    /// stop reading it rather than hold the queue.
    static let maxCharacters = 400_000
    static let maxFormDepth = 8

    var fonts: [CGPDFDictionaryRef: PDFFontMap]
    private var state = State()
    private var saved: [State] = []
    private var textMatrix = CGAffineTransform.identity
    private var lineMatrix = CGAffineTransform.identity
    private var out = ""
    private var count = 0
    private var lastEnd: CGPoint?
    private var lastSize: CGFloat = 0
    private var table: CGPDFOperatorTableRef?
    private var openForms = Set<CGPDFStreamRef>()

    init(fonts: [CGPDFDictionaryRef: PDFFontMap] = [:]) {
        self.fonts = fonts
    }

    func read(_ page: CGPDFPage) -> String {
        guard let table = Self.makeTable() else { return "" }
        self.table = table
        defer {
            CGPDFOperatorTableRelease(table)
            self.table = nil
        }
        let stream = CGPDFContentStreamCreateWithPage(page)
        scan(stream)
        CGPDFContentStreamRelease(stream)
        return Self.tidy(out)
    }

    private func scan(_ stream: CGPDFContentStreamRef) {
        guard let table else { return }
        let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
        _ = CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
    }

    private static func me(_ info: UnsafeMutableRawPointer?) -> PDFTextScanner? {
        info.map { Unmanaged<PDFTextScanner>.fromOpaque($0).takeUnretainedValue() }
    }

    private static func makeTable() -> CGPDFOperatorTableRef? {
        guard let t = CGPDFOperatorTableCreate() else { return nil }
        CGPDFOperatorTableSetCallback(t, "q") { _, info in PDFTextScanner.me(info)?.saveState() }
        CGPDFOperatorTableSetCallback(t, "Q") { _, info in PDFTextScanner.me(info)?.restoreState() }
        CGPDFOperatorTableSetCallback(t, "cm") { s, info in PDFTextScanner.me(info)?.concat(s) }
        CGPDFOperatorTableSetCallback(t, "BT") { _, info in PDFTextScanner.me(info)?.beginText() }
        CGPDFOperatorTableSetCallback(t, "ET") { _, _ in }
        CGPDFOperatorTableSetCallback(t, "Tf") { s, info in PDFTextScanner.me(info)?.setFont(s) }
        CGPDFOperatorTableSetCallback(t, "Tc") { s, info in PDFTextScanner.me(info)?.setNumber(s, \.charSpacing) }
        CGPDFOperatorTableSetCallback(t, "Tw") { s, info in PDFTextScanner.me(info)?.setNumber(s, \.wordSpacing) }
        CGPDFOperatorTableSetCallback(t, "TL") { s, info in PDFTextScanner.me(info)?.setNumber(s, \.leading) }
        CGPDFOperatorTableSetCallback(t, "Tz") { s, info in PDFTextScanner.me(info)?.setScale(s) }
        CGPDFOperatorTableSetCallback(t, "Td") { s, info in PDFTextScanner.me(info)?.moveLine(s, setLeading: false) }
        CGPDFOperatorTableSetCallback(t, "TD") { s, info in PDFTextScanner.me(info)?.moveLine(s, setLeading: true) }
        CGPDFOperatorTableSetCallback(t, "Tm") { s, info in PDFTextScanner.me(info)?.setTextMatrix(s) }
        CGPDFOperatorTableSetCallback(t, "T*") { _, info in PDFTextScanner.me(info)?.nextLine() }
        CGPDFOperatorTableSetCallback(t, "Tj") { s, info in PDFTextScanner.me(info)?.showString(s) }
        CGPDFOperatorTableSetCallback(t, "TJ") { s, info in PDFTextScanner.me(info)?.showArray(s) }
        CGPDFOperatorTableSetCallback(t, "'") { s, info in
            PDFTextScanner.me(info)?.nextLine()
            PDFTextScanner.me(info)?.showString(s)
        }
        CGPDFOperatorTableSetCallback(t, "\"") { s, info in PDFTextScanner.me(info)?.showSpaced(s) }
        CGPDFOperatorTableSetCallback(t, "Do") { s, info in PDFTextScanner.me(info)?.drawObject(s) }
        return t
    }

    // MARK: Operators

    private func saveState() { saved.append(state) }

    private func restoreState() {
        if let last = saved.popLast() { state = last }
    }

    private func concat(_ s: CGPDFScannerRef) {
        guard let m = Self.popMatrix(s) else { return }
        state.ctm = m.concatenating(state.ctm)
    }

    private func beginText() {
        textMatrix = .identity
        lineMatrix = .identity
    }

    private func setFont(_ s: CGPDFScannerRef) {
        var size: CGPDFReal = 0
        var name: UnsafePointer<CChar>?
        guard CGPDFScannerPopNumber(s, &size), CGPDFScannerPopName(s, &name), let name else { return }
        state.fontSize = size
        let stream = CGPDFScannerGetContentStream(s)
        var dict: CGPDFDictionaryRef?
        guard let object = CGPDFContentStreamGetResource(stream, "Font", name),
              CGPDFObjectGetValue(object, .dictionary, &dict), let dict else {
            state.font = nil
            return
        }
        if let known = fonts[dict] {
            state.font = known
        } else {
            let font = PDFFontMap(dict)
            fonts[dict] = font
            state.font = font
        }
    }

    private func setNumber(_ s: CGPDFScannerRef, _ key: WritableKeyPath<State, CGFloat>) {
        var value: CGPDFReal = 0
        if CGPDFScannerPopNumber(s, &value) { state[keyPath: key] = value }
    }

    private func setScale(_ s: CGPDFScannerRef) {
        var value: CGPDFReal = 0
        if CGPDFScannerPopNumber(s, &value) { state.horizontalScale = value / 100 }
    }

    private func moveLine(_ s: CGPDFScannerRef, setLeading: Bool) {
        var tx: CGPDFReal = 0, ty: CGPDFReal = 0
        guard CGPDFScannerPopNumber(s, &ty), CGPDFScannerPopNumber(s, &tx) else { return }
        if setLeading { state.leading = -ty }
        lineMatrix = CGAffineTransform(translationX: tx, y: ty).concatenating(lineMatrix)
        textMatrix = lineMatrix
    }

    private func nextLine() {
        lineMatrix = CGAffineTransform(translationX: 0, y: -state.leading).concatenating(lineMatrix)
        textMatrix = lineMatrix
    }

    private func setTextMatrix(_ s: CGPDFScannerRef) {
        guard let m = Self.popMatrix(s) else { return }
        textMatrix = m
        lineMatrix = m
    }

    private func showString(_ s: CGPDFScannerRef) {
        var string: CGPDFStringRef?
        guard CGPDFScannerPopString(s, &string), let string else { return }
        show(string)
    }

    /// `aw ac string "`: word and character spacing, next line, show.
    private func showSpaced(_ s: CGPDFScannerRef) {
        var string: CGPDFStringRef?
        var ac: CGPDFReal = 0, aw: CGPDFReal = 0
        guard CGPDFScannerPopString(s, &string), let string,
              CGPDFScannerPopNumber(s, &ac), CGPDFScannerPopNumber(s, &aw) else { return }
        state.wordSpacing = aw
        state.charSpacing = ac
        nextLine()
        show(string)
    }

    /// `[(Hel) -20 (lo) -300 (world)] TJ`: strings, and numbers that move
    /// back (in thousandths of the text size) between them.
    private func showArray(_ s: CGPDFScannerRef) {
        var array: CGPDFArrayRef?
        guard CGPDFScannerPopArray(s, &array), let array else { return }
        for i in 0..<CGPDFArrayGetCount(array) {
            var string: CGPDFStringRef?
            var number: CGPDFReal = 0
            if CGPDFArrayGetString(array, i, &string), let string {
                show(string)
            } else if CGPDFArrayGetNumber(array, i, &number) {
                let shift = -number / 1000 * state.fontSize
                if state.font?.vertical == true {
                    textMatrix = CGAffineTransform(translationX: 0, y: shift).concatenating(textMatrix)
                } else {
                    textMatrix = CGAffineTransform(translationX: shift * state.horizontalScale, y: 0)
                        .concatenating(textMatrix)
                }
            }
        }
    }

    /// A form XObject is a content stream of its own (headers, footers,
    /// whole pages placed as a form): its text counts too.
    private func drawObject(_ s: CGPDFScannerRef) {
        var name: UnsafePointer<CChar>?
        guard CGPDFScannerPopName(s, &name), let name, openForms.count < Self.maxFormDepth else { return }
        let parent = CGPDFScannerGetContentStream(s)
        var stream: CGPDFStreamRef?
        var subtype: UnsafePointer<CChar>?
        guard let object = CGPDFContentStreamGetResource(parent, "XObject", name),
              CGPDFObjectGetValue(object, .stream, &stream), let stream,
              let dict = CGPDFStreamGetDictionary(stream),
              CGPDFDictionaryGetName(dict, "Subtype", &subtype), let subtype, String(cString: subtype) == "Form",
              !openForms.contains(stream) else { return }
        let outer = state
        let outerText = (textMatrix, lineMatrix)
        if let m = Self.matrix(dict, "Matrix") { state.ctm = m.concatenating(state.ctm) }
        var resources: CGPDFDictionaryRef?
        _ = CGPDFDictionaryGetDictionary(dict, "Resources", &resources)
        let content = CGPDFContentStreamCreateWithStream(stream, resources ?? dict, parent)
        openForms.insert(stream)
        scan(content)
        openForms.remove(stream)
        CGPDFContentStreamRelease(content)
        state = outer
        (textMatrix, lineMatrix) = outerText
    }

    // MARK: Text

    private func show(_ string: CGPDFStringRef) {
        guard count < Self.maxCharacters, let font = state.font, let bytes = CGPDFStringGetBytePtr(string) else { return }
        let glyphs = font.glyphs(UnsafeBufferPointer(start: bytes, count: CGPDFStringGetLength(string)))
        guard !glyphs.isEmpty else { return }
        let m = textMatrix.concatenating(state.ctm)
        let start = CGPoint(x: m.tx, y: m.ty)
        let size = abs(state.fontSize) * max(hypot(m.c, m.d), 0.0001)
        let along = font.vertical ? CGVector(dx: -m.c, dy: -m.d) : CGVector(dx: m.a, dy: m.b)
        let length = max(hypot(along.dx, along.dy), 0.0001)
        let direction = CGVector(dx: along.dx / length, dy: along.dy / length)
        if let first = glyphs.first(where: { !$0.text.isEmpty })?.text {
            separate(from: start, size: size, direction: direction, next: first)
        }
        for glyph in glyphs {
            append(glyph.text)
            advance(by: glyph.width, isWordSpace: glyph.isWordSpace, vertical: font.vertical)
        }
        let end = textMatrix.concatenating(state.ctm)
        lastEnd = CGPoint(x: end.tx, y: end.ty)
        lastSize = size
    }

    /// Moves the text matrix past one glyph (PDF 32000-1, 9.4.4).
    private func advance(by width: CGFloat, isWordSpace: Bool, vertical: Bool) {
        let spacing = state.charSpacing + (isWordSpace ? state.wordSpacing : 0)
        if vertical {
            // Vertical fonts move down a full em by default (DW2).
            let ty = -state.fontSize + spacing
            textMatrix = CGAffineTransform(translationX: 0, y: ty).concatenating(textMatrix)
        } else {
            let tx = (width / 1000 * state.fontSize + spacing) * state.horizontalScale
            textMatrix = CGAffineTransform(translationX: tx, y: 0).concatenating(textMatrix)
        }
    }

    /// What goes between the last run and the next: nothing when the next
    /// one carries straight on, a space for a gap wider than kerning, and a
    /// line break (a space, or nothing between Japanese or Chinese) when it
    /// starts somewhere else.
    private func separate(from start: CGPoint, size: CGFloat, direction: CGVector, next: String) {
        guard let last = lastEnd, !out.isEmpty else { return }
        let dx = start.x - last.x, dy = start.y - last.y
        let forward = dx * direction.dx + dy * direction.dy
        let across = abs(dx * direction.dy - dy * direction.dx)
        let unit = max(size, lastSize, 0.01)
        if across > 0.5 * unit {
            breakLine(next: next)
        } else if forward > 0.18 * unit || forward < -1.5 * unit {
            addSpace()
        }
    }

    private func breakLine(next: String) {
        guard let last = out.last, let first = next.first else { return }
        // "exam-" + "ple": a word broken at the line's end. Before a
        // capital the hyphen is the word's own ("Jean-" + "Luc").
        if last == "-" || last == "\u{AD}" {
            let before = out.dropLast().last
            if before?.isLetter == true, first.isLetter {
                if first.isLowercase || last == "\u{AD}" { out.removeLast() }
                return
            }
        }
        if Self.runsTogether(last), Self.runsTogether(first) { return }
        addSpace()
    }

    private func addSpace() {
        if let last = out.last, !last.isWhitespace { out.append(" ") }
    }

    private func append(_ text: String) {
        for scalar in text.unicodeScalars {
            guard count < Self.maxCharacters else { return }
            switch scalar.value {
            case 0x09, 0x0A, 0x0D, 0x20, 0xA0, 0x3000:
                addSpace()
            case 0..<0x20, 0x7F, 0xFFFD:
                continue
            case 0xFB00...0xFB06:
                // ﬁ, ﬂ and the other Latin ligatures, as their letters.
                out += String(Character(scalar)).precomposedStringWithCompatibilityMapping
            default:
                out.unicodeScalars.append(scalar)
            }
            count += 1
        }
    }

    /// Japanese and Chinese characters, which run on from one line to the
    /// next with no space. Korean puts spaces between words, so it doesn't.
    static func runsTogether(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        if (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) || (0xAC00...0xD7AF).contains(v) { return false }
        return (0x2E80...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFFEF).contains(v)
            || (0x20000...0x3FFFF).contains(v)
    }

    static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{AD}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Numbers

    private static func popMatrix(_ s: CGPDFScannerRef) -> CGAffineTransform? {
        var v = [CGPDFReal](repeating: 0, count: 6)
        for i in (0..<6).reversed() {
            guard CGPDFScannerPopNumber(s, &v[i]) else { return nil }
        }
        return CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
    }

    static func matrix(_ dict: CGPDFDictionaryRef, _ key: String) -> CGAffineTransform? {
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dict, key, &array), let array, CGPDFArrayGetCount(array) == 6 else { return nil }
        var v = [CGPDFReal](repeating: 0, count: 6)
        for i in 0..<6 {
            guard CGPDFArrayGetNumber(array, i, &v[i]) else { return nil }
        }
        return CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
    }
}

// MARK: - Fonts

/// How one PDF font turns the bytes of a string into characters and
/// widths: its ToUnicode map first, then its encoding (simple fonts), or
/// the code itself for fonts whose codes are Unicode.
final class PDFFontMap {
    struct Glyph {
        var text: String
        /// Advance, in thousandths of the text size.
        var width: CGFloat
        /// The single-byte code 32, which word spacing (`Tw`) widens.
        var isWordSpace: Bool
    }

    struct Codespace {
        var length: Int
        var low: UInt32
        var high: UInt32
    }

    /// Type0: codes of one to four bytes, widths by CID.
    let composite: Bool
    private(set) var vertical = false
    private var codespaces: [Codespace] = []
    private var toUnicode: [UInt64: String] = [:]
    /// Simple fonts: the character of each byte from the encoding.
    private var byteMap: [String?] = PDFEncoding.winAnsi
    private var firstChar = 0
    private var simpleWidths: [CGFloat] = []
    private var cidWidths: [UInt32: CGFloat] = [:]
    private var defaultWidth: CGFloat = 500
    /// Type3 glyph widths are in its own glyph space (`FontMatrix`).
    private var widthScale: CGFloat = 1
    /// Predefined CMaps whose codes are UTF-16 (Uni…-UCS2-…, Uni…-UTF16-…).
    private var unicodeCodes = false
    /// Predefined Shift-JIS CMaps (…-RKSJ-…).
    private var shiftJIS = false
    /// Identity-H and Identity-V: every code is two bytes and is the CID.
    private var identity = false
    /// A composite font with no ToUnicode map: CID → characters from the
    /// embedded font program's own `cmap` table (`SFNTCmap`).
    private var embedded: [UInt32: String] = [:]

    init(_ font: CGPDFDictionaryRef) {
        var subtype: UnsafePointer<CChar>?
        let kind = CGPDFDictionaryGetName(font, "Subtype", &subtype) ? subtype.map { String(cString: $0) } : nil
        composite = kind == "Type0"
        var cidFont: CGPDFDictionaryRef?
        if composite {
            cidFont = readComposite(font)
        } else {
            readSimple(font, type3: kind == "Type3")
        }
        var stream: CGPDFStreamRef?
        if CGPDFDictionaryGetStream(font, "ToUnicode", &stream), let stream {
            var format = CGPDFDataFormat.raw
            if let data = CGPDFStreamCopyData(stream, &format) as Data?, format == .raw {
                let cmap = PDFCMap.parse(data)
                toUnicode = cmap.map
                if !cmap.codespaces.isEmpty { codespaces = cmap.codespaces }
            }
        }
        // Some writers leave ToUnicode out of a composite font and count on
        // the font program's own cmap: read that instead. Apple's PDF writer
        // saves a stand-in font (Japanese drawn in a Latin font) as a bare
        // CFF with neither, its CIDs being those of the font it names (an
        // Adobe-Korea1 number for each character of AppleSDGothicNeo):
        // read those through that font as installed here.
        if composite, identity, toUnicode.isEmpty, let cidFont {
            embedded = Self.embeddedCharacters(cidFont)
            if embedded.isEmpty, Self.isBareCFF(cidFont), let name = Self.fontName(font, cidFont) {
                embedded = InstalledFontGlyphs.characters(postScriptName: name, collection: Self.collection(cidFont))
            }
        }
    }

    /// A CFF CIDFont (TrueType subsets may renumber their glyphs) with no
    /// CIDToGIDMap stream: its CIDs are the ones of the font it was cut
    /// from, so that font can say what they stand for.
    static func isBareCFF(_ cidFont: CGPDFDictionaryRef) -> Bool {
        var subtype: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(cidFont, "Subtype", &subtype), let subtype,
              String(cString: subtype) == "CIDFontType0" else { return false }
        var map: CGPDFStreamRef?
        return !CGPDFDictionaryGetStream(cidFont, "CIDToGIDMap", &map)
    }

    /// Whose numbering a CIDFont's CIDs follow: the embedded CFF program's
    /// own (it decides), else the CIDSystemInfo; nil when neither says.
    static func collection(_ cidFont: CGPDFDictionaryRef) -> CIDCollection? {
        var descriptor: CGPDFDictionaryRef?
        var file: CGPDFStreamRef?
        var format = CGPDFDataFormat.raw
        if CGPDFDictionaryGetDictionary(cidFont, "FontDescriptor", &descriptor), let descriptor,
           CGPDFDictionaryGetStream(descriptor, "FontFile3", &file), let file,
           let data = CGPDFStreamCopyData(file, &format) as Data?, format == .raw,
           let own = CFFCharset.collection(of: [UInt8](data)) {
            return own
        }
        var info: CGPDFDictionaryRef?
        var registry: CGPDFStringRef?
        var ordering: CGPDFStringRef?
        guard CGPDFDictionaryGetDictionary(cidFont, "CIDSystemInfo", &info), let info,
              CGPDFDictionaryGetString(info, "Registry", &registry), let registry,
              CGPDFDictionaryGetString(info, "Ordering", &ordering), let ordering,
              let r = CGPDFStringCopyTextString(registry) as String?,
              let o = CGPDFStringCopyTextString(ordering) as String? else { return nil }
        return CIDCollection(registry: r, ordering: o)
    }

    /// The PostScript name a composite font was made from: the CIDFont's
    /// BaseFont (else the Type0 font's), without a subset tag (`AAAAAC+`)
    /// or an encoding suffix (`-Identity-H`).
    static func fontName(_ font: CGPDFDictionaryRef, _ cidFont: CGPDFDictionaryRef) -> String? {
        var raw: UnsafePointer<CChar>?
        if !CGPDFDictionaryGetName(cidFont, "BaseFont", &raw) {
            _ = CGPDFDictionaryGetName(font, "BaseFont", &raw)
        }
        guard let raw else { return nil }
        var name = String(cString: raw)
        if let plus = name.firstIndex(of: "+"), name.distance(from: name.startIndex, to: plus) == 6 {
            name = String(name[name.index(after: plus)...])
        }
        for suffix in ["-Identity-H", "-Identity-V"] where name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        return name.isEmpty ? nil : name
    }

    /// Reads a Type0 font's encoding and widths; returns its CIDFont.
    private func readComposite(_ font: CGPDFDictionaryRef) -> CGPDFDictionaryRef? {
        var encoding: UnsafePointer<CChar>?
        if CGPDFDictionaryGetName(font, "Encoding", &encoding), let encoding {
            let name = String(cString: encoding)
            vertical = name.hasSuffix("-V")
            identity = name.hasPrefix("Identity")
            unicodeCodes = name.contains("UCS2") || name.contains("UTF16")
            shiftJIS = name.contains("RKSJ")
        } else {
            // An embedded CMap stream: its WMode says vertical.
            var stream: CGPDFStreamRef?
            var mode: CGPDFInteger = 0
            if CGPDFDictionaryGetStream(font, "Encoding", &stream), let stream,
               let dict = CGPDFStreamGetDictionary(stream), CGPDFDictionaryGetInteger(dict, "WMode", &mode) {
                vertical = mode == 1
            }
        }
        defaultWidth = 1000
        var descendants: CGPDFArrayRef?
        var cidFont: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetArray(font, "DescendantFonts", &descendants), let descendants,
              CGPDFArrayGetDictionary(descendants, 0, &cidFont), let cidFont else { return nil }
        var dw: CGPDFReal = 0
        if CGPDFDictionaryGetNumber(cidFont, "DW", &dw) { defaultWidth = dw }
        var w: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(cidFont, "W", &w), let w { cidWidths = Self.cidWidths(w) }
        return cidFont
    }

    /// CID → characters from the CIDFont's embedded TrueType or OpenType
    /// program (`FontFile2`, or `FontFile3` of subtype OpenType; a bare CFF
    /// has no cmap), through its `CIDToGIDMap` (Identity when absent).
    static func embeddedCharacters(_ cidFont: CGPDFDictionaryRef) -> [UInt32: String] {
        var descriptor: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(cidFont, "FontDescriptor", &descriptor), let descriptor else { return [:] }
        var file: CGPDFStreamRef?
        if !CGPDFDictionaryGetStream(descriptor, "FontFile2", &file) {
            var stream: CGPDFStreamRef?
            var subtype: UnsafePointer<CChar>?
            if CGPDFDictionaryGetStream(descriptor, "FontFile3", &stream), let stream,
               let dict = CGPDFStreamGetDictionary(stream),
               CGPDFDictionaryGetName(dict, "Subtype", &subtype), let subtype,
               String(cString: subtype) == "OpenType" {
                file = stream
            }
        }
        var format = CGPDFDataFormat.raw
        guard let file, let data = CGPDFStreamCopyData(file, &format) as Data?, format == .raw else { return [:] }
        let glyphs = SFNTCmap.characters(byGlyph: [UInt8](data))
        guard !glyphs.isEmpty else { return [:] }
        var out: [UInt32: String] = [:]
        var map: CGPDFStreamRef?
        var mapFormat = CGPDFDataFormat.raw
        if CGPDFDictionaryGetStream(cidFont, "CIDToGIDMap", &map), let map,
           let mapData = CGPDFStreamCopyData(map, &mapFormat) as Data?, mapFormat == .raw {
            // Two bytes of glyph id for each CID, from CID 0.
            let b = [UInt8](mapData)
            for cid in 0..<(b.count / 2) {
                let gid = UInt16(b[cid * 2]) << 8 | UInt16(b[cid * 2 + 1])
                if gid != 0, let text = glyphs[gid] { out[UInt32(cid)] = text }
            }
        } else {
            for (gid, text) in glyphs { out[UInt32(gid)] = text }
        }
        return out
    }

    /// `W`: `c [w1 w2 …]` (widths from CID c on) or `c1 c2 w` (one width
    /// for c1 through c2).
    static func cidWidths(_ w: CGPDFArrayRef) -> [UInt32: CGFloat] {
        var out: [UInt32: CGFloat] = [:]
        let n = CGPDFArrayGetCount(w)
        var i = 0
        while i < n, out.count < 0x20000 {
            var first: CGPDFInteger = 0
            // A CID has 16 bits.
            guard CGPDFArrayGetInteger(w, i, &first), (0...0xFFFF).contains(first) else { break }
            var list: CGPDFArrayRef?
            if i + 1 < n, CGPDFArrayGetArray(w, i + 1, &list), let list {
                for j in 0..<CGPDFArrayGetCount(list) {
                    var v: CGPDFReal = 0
                    if CGPDFArrayGetNumber(list, j, &v) { out[UInt32(first + j)] = v }
                }
                i += 2
            } else {
                var last: CGPDFInteger = 0
                var v: CGPDFReal = 0
                guard i + 2 < n, CGPDFArrayGetInteger(w, i + 1, &last), CGPDFArrayGetNumber(w, i + 2, &v) else { break }
                if last >= first, last - first < 0x10000 {
                    for c in first...last { out[UInt32(c)] = v }
                }
                i += 3
            }
        }
        return out
    }

    private func readSimple(_ font: CGPDFDictionaryRef, type3: Bool) {
        var name: UnsafePointer<CChar>?
        var encoding: CGPDFDictionaryRef?
        if CGPDFDictionaryGetName(font, "Encoding", &name), let name {
            byteMap = PDFEncoding.table(named: String(cString: name))
        } else if CGPDFDictionaryGetDictionary(font, "Encoding", &encoding), let encoding {
            var base: UnsafePointer<CChar>?
            if CGPDFDictionaryGetName(encoding, "BaseEncoding", &base), let base {
                byteMap = PDFEncoding.table(named: String(cString: base))
            }
            var differences: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(encoding, "Differences", &differences), let differences {
                PDFEncoding.apply(differences, to: &byteMap)
            }
        }
        var first: CGPDFInteger = 0
        if CGPDFDictionaryGetInteger(font, "FirstChar", &first), (0..<256).contains(first) { firstChar = first }
        var widths: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(font, "Widths", &widths), let widths {
            simpleWidths = (0..<CGPDFArrayGetCount(widths)).map { (i: Int) -> CGFloat in
                var v: CGPDFReal = 0
                return CGPDFArrayGetNumber(widths, i, &v) ? v : 0
            }
            var descriptor: CGPDFDictionaryRef?
            var missing: CGPDFReal = 0
            if CGPDFDictionaryGetDictionary(font, "FontDescriptor", &descriptor), let descriptor,
               CGPDFDictionaryGetNumber(descriptor, "MissingWidth", &missing) {
                defaultWidth = missing
            } else {
                defaultWidth = 0
            }
        }
        if type3, let matrix = PDFTextScanner.matrix(font, "FontMatrix") {
            widthScale = matrix.a * 1000
        }
    }

    func glyphs(_ bytes: UnsafeBufferPointer<UInt8>) -> [Glyph] {
        if !composite {
            return bytes.map { (byte: UInt8) -> Glyph in
                let code = Int(byte)
                // Some ToUnicode maps of one-byte fonts use two-byte codes.
                let text = toUnicode[Self.key(UInt32(byte), length: 1)]
                    ?? toUnicode[Self.key(UInt32(byte), length: 2)] ?? byteMap[code] ?? ""
                let index = code - firstChar
                let width = simpleWidths.indices.contains(index) ? simpleWidths[index] : defaultWidth
                return Glyph(text: text, width: width * widthScale, isWordSpace: byte == 32)
            }
        }
        if shiftJIS, toUnicode.isEmpty {
            let text = String(data: Data(bytes), encoding: .shiftJIS) ?? ""
            return text.map { Glyph(text: String($0), width: defaultWidth, isWordSpace: false) }
        }
        var out: [Glyph] = []
        var i = 0
        while i < bytes.count {
            let length = codeLength(bytes, at: i)
            var code: UInt32 = 0
            for j in i..<min(i + length, bytes.count) { code = code << 8 | UInt32(bytes[j]) }
            let text: String
            if let mapped = toUnicode[Self.key(code, length: length)] ?? otherLength(code, length) {
                text = mapped
            } else if let mapped = embedded[code] {
                text = mapped
            } else if unicodeCodes, let scalar = Unicode.Scalar(code) {
                text = String(Character(scalar))
            } else {
                text = ""
            }
            out.append(Glyph(text: text, width: cidWidths[code] ?? defaultWidth,
                             isWordSpace: length == 1 && code == 32))
            i += length
        }
        return out
    }

    /// A ToUnicode map written with codes of another length than the
    /// font's own (`<01>` for the two-byte code 0001): the same number.
    private func otherLength(_ code: UInt32, _ length: Int) -> String? {
        guard !toUnicode.isEmpty else { return nil }
        for other in 1...4 where other != length && (other == 4 || code < UInt32(1) << UInt32(other * 8)) {
            if let text = toUnicode[Self.key(code, length: other)] { return text }
        }
        return nil
    }

    /// How many bytes the code at `i` takes: the codespace it falls in,
    /// two bytes when the font has none (Identity-H and most CJK fonts).
    private func codeLength(_ bytes: UnsafeBufferPointer<UInt8>, at i: Int) -> Int {
        guard !identity, !codespaces.isEmpty else { return 2 }
        for length in 1...4 where i + length <= bytes.count {
            var code: UInt32 = 0
            for j in i..<(i + length) { code = code << 8 | UInt32(bytes[j]) }
            if codespaces.contains(where: { $0.length == length && $0.low <= code && code <= $0.high }) { return length }
        }
        return codespaces.map(\.length).min() ?? 1
    }

    static func key(_ code: UInt32, length: Int) -> UInt64 {
        UInt64(length) << 32 | UInt64(code)
    }
}

// MARK: - Installed fonts

/// CID → character for a composite font cut from a font installed on this
/// device, found by its PostScript name, when the PDF has no way back to
/// characters. A CID-keyed font (its CFF has a character collection, such
/// as Adobe-Korea1) keeps its own CIDs in the PDF: those lead to the
/// installed font's glyphs through its CFF charset. Any other font's CIDs
/// are its glyph ids. Nothing when the device doesn't have that exact
/// font, or the PDF names another collection (no stand-in guesses). Kept
/// for the app's life: a font's tables don't change while it runs.
enum InstalledFontGlyphs {
    private final class Store {
        let lock = NSLock()
        var fonts: [String: [UInt32: String]] = [:]
    }

    private static let store = Store()

    static func characters(postScriptName name: String, collection: CIDCollection? = nil) -> [UInt32: String] {
        #if canImport(CoreText)
        let key = name + "\u{0}" + (collection.map { $0.registry + "-" + $0.ordering } ?? "")
        store.lock.lock()
        let known = store.fonts[key]
        store.lock.unlock()
        if let known { return known }
        let map = read(name, collection: collection)
        store.lock.lock()
        store.fonts[key] = map
        store.lock.unlock()
        return map
        #else
        return [:]
        #endif
    }

    #if canImport(CoreText)
    /// The installed font's CFF charset, when it is CID-keyed.
    static func charset(postScriptName name: String) -> CFFCharset? {
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        guard CTFontCopyPostScriptName(font) as String == name else { return nil }
        return charset(font)
    }

    private static func charset(_ font: CTFont) -> CFFCharset? {
        let cff: CTFontTableTag = 0x4346_4620 // 'CFF '
        guard let table = CTFontCopyTable(font, cff, []) as Data? else { return nil }
        return CFFCharset.read([UInt8](table), glyphCount: CTFontGetGlyphCount(font))
    }

    private static func read(_ name: String, collection: CIDCollection?) -> [UInt32: String] {
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        guard CTFontCopyPostScriptName(font) as String == name else { return [:] }
        let byGlyph = characters(font)
        guard !byGlyph.isEmpty else { return [:] }
        if let charset = charset(font) {
            // CID-keyed: the PDF's CIDs are this font's own, unless it says
            // they follow some other collection.
            if let collection, !collection.isIdentity, collection != charset.collection { return [:] }
            var out: [UInt32: String] = [:]
            for (glyph, text) in byGlyph where Int(glyph) < charset.cids.count {
                out[charset.cids[Int(glyph)]] = text
            }
            return out
        }
        if let collection, !collection.isIdentity { return [:] }
        return byGlyph
    }

    /// The Basic Multilingual Plane's characters the font has, each with
    /// its glyph. Where several share a glyph, the lowest wins, but never
    /// over a main character by one of its second spellings.
    private static func characters(_ font: CTFont) -> [UInt32: String] {
        let set = CTFontCopyCharacterSet(font)
        var units: [UniChar] = []
        for v in UInt32(0x20)...UInt32(0xFFFF) where !(0xD800...0xDFFF).contains(v) {
            if CFCharacterSetIsCharacterMember(set, UniChar(v)) { units.append(UniChar(v)) }
        }
        guard !units.isEmpty else { return [:] }
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        _ = CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count)
        var chosen: [UInt32: UInt32] = [:]
        for (unit, glyph) in zip(units, glyphs) where glyph != 0 {
            let value = UInt32(unit)
            if let kept = chosen[UInt32(glyph)], !(isAlias(kept) && !isAlias(value)) { continue }
            chosen[UInt32(glyph)] = value
        }
        var out: [UInt32: String] = [:]
        for (glyph, value) in chosen {
            if let scalar = Unicode.Scalar(value) { out[glyph] = String(Character(scalar)) }
        }
        return out
    }
    #endif

    /// Kangxi and supplement radicals, squared words and compatibility
    /// ideographs, which fonts often draw with the glyph of the character
    /// they stand for (⼀ and 一).
    static func isAlias(_ value: UInt32) -> Bool {
        (0x2E80...0x2FDF).contains(value) || (0x3300...0x33FF).contains(value) || (0xF900...0xFAFF).contains(value)
    }
}

// MARK: - CFF character collections

/// A CIDFont's character collection: whose numbering its CIDs follow
/// (Adobe-Korea1, Adobe-Japan1, …, or Identity for plain glyph ids).
struct CIDCollection: Hashable {
    var registry: String
    var ordering: String
    var isIdentity: Bool { ordering == "Identity" }
}

/// A CID-keyed CFF font's collection (its Top DICT's ROS) and each glyph's
/// CID (its charset), from the bare `CFF ` table or an embedded
/// CIDFontType0C program. Nil for a name-keyed font, which has no ROS.
struct CFFCharset: Equatable {
    var collection: CIDCollection
    /// Glyph id → CID; glyph 0 is .notdef, CID 0.
    var cids: [UInt32]

    /// Only the collection, for a PDF's embedded program.
    static func collection(of b: [UInt8]) -> CIDCollection? {
        top(b)?.collection
    }

    static func read(_ b: [UInt8], glyphCount: Int) -> CFFCharset? {
        guard let head = top(b), let collection = head.collection,
              (1...0x10000).contains(glyphCount),
              let offset = head.dict[15]?.first, offset >= 3, offset < b.count else { return nil }
        var cids = [UInt32](repeating: 0, count: glyphCount)
        let format = b[offset]
        var at = offset + 1
        var glyph = 1
        while glyph < glyphCount {
            switch format {
            case 0:
                guard let cid = u16(b, at) else { return nil }
                cids[glyph] = UInt32(cid)
                glyph += 1
                at += 2
            case 1, 2:
                guard let first = u16(b, at) else { return nil }
                let left: Int
                if format == 1 {
                    guard at + 2 < b.count else { return nil }
                    left = Int(b[at + 2])
                    at += 3
                } else {
                    guard let count = u16(b, at + 2) else { return nil }
                    left = Int(count)
                    at += 4
                }
                for k in 0...left where glyph < glyphCount {
                    cids[glyph] = UInt32(first) + UInt32(k)
                    glyph += 1
                }
            default:
                return nil
            }
        }
        return CFFCharset(collection: collection, cids: cids)
    }

    /// The first font's Top DICT and its ROS strings.
    private static func top(_ b: [UInt8]) -> (dict: [Int: [Int]], collection: CIDCollection?)? {
        guard b.count > 4, b[0] == 1 else { return nil }
        guard let names = index(b, at: Int(b[2])),
              let tops = index(b, at: names.end), let first = tops.items.first,
              let strings = index(b, at: tops.end) else { return nil }
        let dict = self.dict(b, first)
        func string(_ sid: Int) -> String? {
            // Below 391 are CFF's standard strings, never a registry name.
            let i = sid - 391
            guard i >= 0, i < strings.items.count else { return nil }
            return String(decoding: b[strings.items[i]], as: UTF8.self)
        }
        guard let ros = dict[1230], ros.count >= 2,
              let registry = string(ros[0]), let ordering = string(ros[1]) else { return (dict, nil) }
        return (dict, CIDCollection(registry: registry, ordering: ordering))
    }

    /// An INDEX: its items' byte ranges and where it ends.
    private static func index(_ b: [UInt8], at start: Int) -> (items: [Range<Int>], end: Int)? {
        guard let count = u16(b, start) else { return nil }
        if count == 0 { return ([], start + 2) }
        guard start + 2 < b.count else { return nil }
        let size = Int(b[start + 2])
        guard (1...4).contains(size) else { return nil }
        let offsets = start + 3
        let base = offsets + (Int(count) + 1) * size - 1
        func offset(_ i: Int) -> Int? {
            let at = offsets + i * size
            guard at + size <= b.count else { return nil }
            var v = 0
            for k in 0..<size { v = v << 8 | Int(b[at + k]) }
            return base + v
        }
        var items: [Range<Int>] = []
        guard var previous = offset(0) else { return nil }
        for i in 1...Int(count) {
            guard let next = offset(i), next >= previous, next <= b.count else { return nil }
            items.append(previous..<next)
            previous = next
        }
        return (items, previous)
    }

    /// A DICT's operators (two-byte ones as 1200 + the second byte), each
    /// with its operands; real numbers count as 0 (none needed here).
    private static func dict(_ b: [UInt8], _ range: Range<Int>) -> [Int: [Int]] {
        var out: [Int: [Int]] = [:]
        var operands: [Int] = []
        var i = range.lowerBound
        let end = min(range.upperBound, b.count)
        while i < end {
            let b0 = Int(b[i])
            switch b0 {
            case 0...21:
                var op = b0
                if b0 == 12 {
                    guard i + 1 < end else { return out }
                    op = 1200 + Int(b[i + 1])
                    i += 1
                }
                out[op] = operands
                operands = []
                i += 1
            case 28:
                guard i + 2 < end else { return out }
                operands.append(Int(Int16(bitPattern: UInt16(b[i + 1]) << 8 | UInt16(b[i + 2]))))
                i += 3
            case 29:
                guard i + 4 < end else { return out }
                let v = UInt32(b[i + 1]) << 24 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 8 | UInt32(b[i + 4])
                operands.append(Int(Int32(bitPattern: v)))
                i += 5
            case 30:
                i += 1
                while i < end {
                    let v = b[i]
                    i += 1
                    if v >> 4 == 0x0F || v & 0x0F == 0x0F { break }
                }
                operands.append(0)
            case 32...246:
                operands.append(b0 - 139)
                i += 1
            case 247...250:
                guard i + 1 < end else { return out }
                operands.append((b0 - 247) * 256 + Int(b[i + 1]) + 108)
                i += 2
            case 251...254:
                guard i + 1 < end else { return out }
                operands.append(-(b0 - 251) * 256 - Int(b[i + 1]) - 108)
                i += 2
            default:
                i += 1
            }
        }
        return out
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16? {
        guard i >= 0, i + 2 <= b.count else { return nil }
        return UInt16(b[i]) << 8 | UInt16(b[i + 1])
    }
}

// MARK: - Embedded font cmaps

/// Glyph → characters from a TrueType or OpenType font's own `cmap` table
/// (format 12, else format 4, from a Unicode subtable), for composite fonts
/// a PDF embeds without a ToUnicode map. Where several characters share a
/// glyph, the first (lowest) wins.
enum SFNTCmap {
    static func characters(byGlyph font: [UInt8]) -> [UInt16: String] {
        var base = 0
        if tag(font, 0) == "ttcf" {
            guard let first = u32(font, 12) else { return [:] }
            base = Int(first)
        }
        guard let tableCount = u16(font, base + 4) else { return [:] }
        var cmapStart: Int?
        for i in 0..<Int(tableCount) {
            let record = base + 12 + i * 16
            if tag(font, record) == "cmap", let offset = u32(font, record + 8) { cmapStart = Int(offset) }
        }
        guard let cmap = cmapStart, let subtables = u16(font, cmap + 2) else { return [:] }
        var best: (rank: Int, offset: Int)?
        for i in 0..<Int(subtables) {
            let record = cmap + 4 + i * 8
            guard let platform = u16(font, record), let encoding = u16(font, record + 2),
                  let offset = u32(font, record + 4) else { break }
            let start = cmap + Int(offset)
            guard let format = u16(font, start) else { continue }
            let unicode = platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10))
            guard unicode, format == 4 || format == 12 else { continue }
            let rank = format == 12 ? 2 : 1
            if rank > (best?.rank ?? 0) { best = (rank: rank, offset: start) }
        }
        guard let best else { return [:] }
        var out: [UInt16: String] = [:]
        func add(_ value: UInt32, _ glyph: UInt32) {
            guard glyph != 0, glyph <= 0xFFFF, out[UInt16(glyph)] == nil,
                  let scalar = Unicode.Scalar(value) else { return }
            out[UInt16(glyph)] = String(Character(scalar))
        }
        let t = best.offset
        if best.rank == 2 {
            guard let groups = u32(font, t + 12) else { return [:] }
            for g in 0..<min(Int(groups), 0x10000) {
                let at = t + 16 + g * 12
                guard let first = u32(font, at), let last = u32(font, at + 4), let glyph = u32(font, at + 8),
                      last >= first, last - first < 0x10000 else { break }
                for c in first...last { add(c, glyph &+ (c - first)) }
            }
        } else {
            guard let segCountX2 = u16(font, t + 6) else { return [:] }
            let segments = Int(segCountX2) / 2
            let ends = t + 14
            let starts = ends + segments * 2 + 2
            let deltas = starts + segments * 2
            let rangeOffsets = deltas + segments * 2
            for s in 0..<segments {
                guard let end = u16(font, ends + s * 2), let start = u16(font, starts + s * 2),
                      let delta = u16(font, deltas + s * 2), let rangeOffset = u16(font, rangeOffsets + s * 2),
                      start <= end, start != 0xFFFF else { continue }
                for c in UInt32(start)...UInt32(end) {
                    if rangeOffset == 0 {
                        add(c, (c + UInt32(delta)) & 0xFFFF)
                    } else {
                        let at = rangeOffsets + s * 2 + Int(rangeOffset) + Int(c - UInt32(start)) * 2
                        guard let g = u16(font, at), g != 0 else { continue }
                        add(c, (UInt32(g) + UInt32(delta)) & 0xFFFF)
                    }
                }
            }
        }
        return out
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16? {
        guard i >= 0, i + 2 <= b.count else { return nil }
        return UInt16(b[i]) << 8 | UInt16(b[i + 1])
    }

    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32? {
        guard i >= 0, i + 4 <= b.count else { return nil }
        let high = UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16
        let low = UInt32(b[i + 2]) << 8 | UInt32(b[i + 3])
        return high | low
    }

    private static func tag(_ b: [UInt8], _ i: Int) -> String? {
        guard i >= 0, i + 4 <= b.count else { return nil }
        return String(decoding: b[i..<(i + 4)], as: UTF8.self)
    }
}

// MARK: - ToUnicode CMaps

/// The parts of a CMap that matter for text: code space ranges and the
/// code → characters entries (`bfchar`, `bfrange`).
struct PDFCMap {
    var codespaces: [PDFFontMap.Codespace] = []
    var map: [UInt64: String] = [:]

    private enum Token: Equatable {
        case hex([UInt8])
        case word(String)
        case name(String)
        case open
        case close
    }

    static func parse(_ data: Data) -> PDFCMap {
        var cmap = PDFCMap()
        let tokens = tokenize([UInt8](data))
        var i = 0
        func hex(_ t: Token) -> [UInt8]? {
            if case .hex(let b) = t { return b }
            return nil
        }
        while i < tokens.count {
            guard case .word(let word) = tokens[i] else { i += 1; continue }
            i += 1
            switch word {
            case "begincodespacerange":
                while i + 1 < tokens.count, let low = hex(tokens[i]), let high = hex(tokens[i + 1]) {
                    if !low.isEmpty, low.count <= 4 {
                        cmap.codespaces.append(.init(length: low.count, low: number(low), high: number(high)))
                    }
                    i += 2
                }
            case "beginbfchar":
                while i + 1 < tokens.count, let source = hex(tokens[i]) {
                    if !source.isEmpty, source.count <= 4, let text = characters(tokens[i + 1]) {
                        cmap.map[PDFFontMap.key(number(source), length: source.count)] = text
                    }
                    i += 2
                }
            case "beginbfrange":
                while i + 2 < tokens.count, let low = hex(tokens[i]), let high = hex(tokens[i + 1]) {
                    let start = number(low), end = number(high)
                    guard !low.isEmpty, low.count <= 4, end >= start, end - start < 0x10000 else {
                        i += 3
                        continue
                    }
                    if tokens[i + 2] == .open {
                        // <lo> <hi> [<d1> <d2> …]: one destination per code.
                        // Counted from `start` (never past `end`), so a range ending at
                        // FFFFFFFF can't overflow.
                        var j = i + 3
                        while j < tokens.count, tokens[j] != .close {
                            let n = UInt32(j - i - 3)
                            if n <= end - start, let text = characters(tokens[j]) {
                                cmap.map[PDFFontMap.key(start + n, length: low.count)] = text
                            }
                            j += 1
                        }
                        i = j + 1
                    } else if let destination = hex(tokens[i + 2]) {
                        // <lo> <hi> <dst>: dst, dst+1, … (the last code unit counts up).
                        var units = utf16(destination)
                        if !units.isEmpty {
                            for code in start...end {
                                cmap.map[PDFFontMap.key(code, length: low.count)] = String(decoding: units, as: UTF16.self)
                                units[units.count - 1] &+= 1
                            }
                        }
                        i += 3
                    } else {
                        i += 3
                    }
                }
            default:
                break
            }
        }
        return cmap
    }

    private static func number(_ bytes: [UInt8]) -> UInt32 {
        bytes.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func utf16(_ bytes: [UInt8]) -> [UInt16] {
        stride(from: 0, to: bytes.count - 1, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
    }

    private static func characters(_ token: Token) -> String? {
        switch token {
        case .hex(let bytes): return bytes.count >= 2 ? String(decoding: utf16(bytes), as: UTF16.self) : nil
        case .name(let name): return PDFEncoding.character(forGlyph: name)
        default: return nil
        }
    }

    private static func tokenize(_ b: [UInt8]) -> [Token] {
        var tokens: [Token] = []
        var i = 0
        func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0 }
        func isDelimiter(_ c: UInt8) -> Bool { isSpace(c) || "()<>[]{}/%".utf8.contains(c) }
        while i < b.count {
            let c = b[i]
            if isSpace(c) {
                i += 1
            } else if c == UInt8(ascii: "%") {
                while i < b.count, b[i] != 0x0A, b[i] != 0x0D { i += 1 }
            } else if c == UInt8(ascii: "<") {
                if i + 1 < b.count, b[i + 1] == UInt8(ascii: "<") {
                    i += 2
                    continue
                }
                i += 1
                var digits: [UInt8] = []
                while i < b.count, b[i] != UInt8(ascii: ">") {
                    if let v = hexValue(b[i]) { digits.append(v) }
                    i += 1
                }
                i += 1
                if digits.count % 2 == 1 { digits.append(0) }
                tokens.append(.hex(stride(from: 0, to: digits.count, by: 2).map { digits[$0] << 4 | digits[$0 + 1] }))
            } else if c == UInt8(ascii: ">") {
                i += 1
            } else if c == UInt8(ascii: "[") {
                tokens.append(.open)
                i += 1
            } else if c == UInt8(ascii: "]") {
                tokens.append(.close)
                i += 1
            } else if c == UInt8(ascii: "(") {
                // A literal string (CMap names and the like): skipped.
                var depth = 0
                while i < b.count {
                    if b[i] == UInt8(ascii: "\\") {
                        i += 2
                        continue
                    }
                    if b[i] == UInt8(ascii: "(") { depth += 1 }
                    if b[i] == UInt8(ascii: ")") {
                        depth -= 1
                        if depth == 0 { i += 1; break }
                    }
                    i += 1
                }
                tokens.append(.word(""))
            } else if c == UInt8(ascii: "/") {
                i += 1
                let start = i
                while i < b.count, !isDelimiter(b[i]) { i += 1 }
                tokens.append(.name(String(decoding: b[start..<i], as: UTF8.self)))
            } else {
                let start = i
                while i < b.count, !isDelimiter(b[i]) { i += 1 }
                if i == start { i += 1 } else { tokens.append(.word(String(decoding: b[start..<i], as: UTF8.self))) }
            }
        }
        return tokens
    }

    private static func hexValue(_ c: UInt8) -> UInt8? {
        switch c {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return c - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return c - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return c - UInt8(ascii: "A") + 10
        default: return nil
        }
    }
}

// MARK: - Simple font encodings

enum PDFEncoding {
    static let winAnsi: [String?] = table(.windowsCP1252)
    static let macRoman: [String?] = table(.macOSRoman)
    /// Adobe StandardEncoding: ASCII but for its curly quotes. Its upper
    /// half rarely carries words; Windows' is close enough there.
    static let standard: [String?] = {
        var t = winAnsi
        t[0x27] = "\u{2019}"
        t[0x60] = "\u{2018}"
        return t
    }()

    private static func table(_ encoding: String.Encoding) -> [String?] {
        (0..<256).map { (b: Int) -> String? in
            guard b >= 0x20, b != 0x7F else { return nil }
            return String(data: Data([UInt8(b)]), encoding: encoding)
        }
    }

    static func table(named name: String) -> [String?] {
        switch name {
        case "MacRomanEncoding": return macRoman
        case "StandardEncoding": return standard
        default: return winAnsi
        }
    }

    /// `Differences`: a code, then the glyph names from that code on.
    static func apply(_ differences: CGPDFArrayRef, to map: inout [String?]) {
        var code = 0
        for i in 0..<CGPDFArrayGetCount(differences) {
            var number: CGPDFInteger = 0
            var name: UnsafePointer<CChar>?
            if CGPDFArrayGetInteger(differences, i, &number) {
                code = min(number, 256) // nothing past 255 is a code
            } else if CGPDFArrayGetName(differences, i, &name), let name {
                if (0..<256).contains(code) { map[code] = character(forGlyph: String(cString: name)) }
                code += 1
            }
        }
    }

    /// The character a glyph name stands for: `uniXXXX`, `uXXXX`, single
    /// letters, and the Latin names the PDF standard lists (ISO 32000-1,
    /// Annex D), written out here. Nil for names that say nothing (`g123`,
    /// `cid42`).
    static func character(forGlyph raw: String) -> String? {
        // "a.sc", "f_i": variants and ligatures of named glyphs.
        let name = raw.split(separator: ".").first.map(String.init) ?? raw
        if name.contains("_") {
            let parts = name.split(separator: "_").map { character(forGlyph: String($0)) }
            return parts.contains(where: { $0 == nil }) ? nil : parts.compactMap { $0 }.joined()
        }
        if name.count == 1, let c = name.first, c.isASCII, c.isLetter { return name }
        if name.hasPrefix("uni"), name.count >= 7, (name.count - 3) % 4 == 0 {
            let hex = Array(name.dropFirst(3))
            var units: [UInt16] = []
            for i in stride(from: 0, to: hex.count, by: 4) {
                guard let v = UInt16(String(hex[i..<(i + 4)]), radix: 16) else { return nil }
                units.append(v)
            }
            return String(decoding: units, as: UTF16.self)
        }
        if name.hasPrefix("u"), (5...7).contains(name.count), let v = UInt32(name.dropFirst(), radix: 16),
           let scalar = Unicode.Scalar(v) {
            return String(Character(scalar))
        }
        if let known = names[name] { return known }
        // Accented letters: "eacute", "Udieresis", "ccedilla".
        for (suffix, mark) in accents where name.hasSuffix(suffix) && name.count == suffix.count + 1 {
            return (String(name.prefix(1)) + mark).precomposedStringWithCanonicalMapping
        }
        return nil
    }

    private static let accents: [(String, String)] = [
        ("acute", "\u{301}"), ("grave", "\u{300}"), ("circumflex", "\u{302}"), ("dieresis", "\u{308}"),
        ("tilde", "\u{303}"), ("ring", "\u{30A}"), ("cedilla", "\u{327}"), ("caron", "\u{30C}"),
        ("macron", "\u{304}"), ("breve", "\u{306}"), ("ogonek", "\u{328}"), ("dotaccent", "\u{307}"),
        ("hungarumlaut", "\u{30B}"),
    ]

    private static let names: [String: String] = [
        "space": " ", "nbspace": " ", "exclam": "!", "quotedbl": "\"", "numbersign": "#", "dollar": "$",
        "percent": "%", "ampersand": "&", "quotesingle": "'", "quoteright": "\u{2019}", "quoteleft": "\u{2018}",
        "parenleft": "(", "parenright": ")", "asterisk": "*", "plus": "+", "comma": ",", "hyphen": "-",
        "sfthyphen": "-", "minus": "\u{2212}", "period": ".", "slash": "/", "zero": "0", "one": "1", "two": "2",
        "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "colon": ":",
        "semicolon": ";", "less": "<", "equal": "=", "greater": ">", "question": "?", "at": "@",
        "bracketleft": "[", "backslash": "\\", "bracketright": "]", "asciicircum": "^", "underscore": "_",
        "grave": "`", "braceleft": "{", "bar": "|", "braceright": "}", "asciitilde": "~",
        "endash": "\u{2013}", "emdash": "\u{2014}", "bullet": "\u{2022}", "ellipsis": "\u{2026}",
        "quotedblleft": "\u{201C}", "quotedblright": "\u{201D}", "quotesinglbase": "\u{201A}",
        "quotedblbase": "\u{201E}", "guillemotleft": "\u{AB}", "guillemotright": "\u{BB}",
        "guilsinglleft": "\u{2039}", "guilsinglright": "\u{203A}", "dagger": "\u{2020}", "daggerdbl": "\u{2021}",
        "periodcentered": "\u{B7}", "copyright": "\u{A9}", "registered": "\u{AE}", "trademark": "\u{2122}",
        "degree": "\u{B0}", "section": "\u{A7}", "paragraph": "\u{B6}", "Euro": "\u{20AC}", "sterling": "\u{A3}",
        "yen": "\u{A5}", "cent": "\u{A2}", "florin": "\u{192}", "perthousand": "\u{2030}",
        "exclamdown": "\u{A1}", "questiondown": "\u{BF}", "multiply": "\u{D7}", "divide": "\u{F7}",
        "fi": "fi", "fl": "fl", "ff": "ff", "ffi": "ffi", "ffl": "ffl", "AE": "\u{C6}", "ae": "\u{E6}",
        "OE": "\u{152}", "oe": "\u{153}", "Oslash": "\u{D8}", "oslash": "\u{F8}", "germandbls": "\u{DF}",
        "Eth": "\u{D0}", "eth": "\u{F0}", "Thorn": "\u{DE}", "thorn": "\u{FE}", "dotlessi": "\u{131}",
        "Lslash": "\u{141}", "lslash": "\u{142}",
    ]
}
#endif
