import XCTest
@testable import MangaCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(CoreText)
import CoreText
#endif

#if canImport(CoreGraphics)
/// Search in PDF chapters reads each page's words itself (`PDFText`), since
/// Apple TV has no PDFKit. These PDFs are written by hand, one feature
/// each, plus one CoreGraphics draws with CoreText as an app would.
final class PDFTextTests: XCTestCase {
    // MARK: Fonts the pages use

    /// A standard font with no file or widths (WinAnsi).
    private let helvetica = "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"

    /// Codes 0001 日, 0002 本, 0003-0004 a b, 0005 語 (an array range).
    private let cjkMap = """
    /CIDInit /ProcSet findresource begin
    12 dict begin
    begincmap
    /CMapName /Test-UCS def
    1 begincodespacerange
    <0000> <FFFF>
    endcodespacerange
    2 beginbfchar
    <0001> <65E5>
    <0002> <672C>
    endbfchar
    2 beginbfrange
    <0003> <0004> <0061>
    <0005> <0005> [<8A9E>]
    endbfrange
    endcmap
    CMapName currentdict /CMap defineresource pop
    end
    end
    """

    private func cjkFont(_ pdf: inout PDFBuilder, vertical: Bool = false, widths: String = "") -> Int {
        let map = pdf.stream(cjkMap)
        let cid = pdf.add("""
        << /Type /Font /Subtype /CIDFontType2 /BaseFont /Test /DW 1000 /W [\(widths)]
           /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> >>
        """)
        return pdf.add("""
        << /Type /Font /Subtype /Type0 /BaseFont /Test /Encoding /Identity-\(vertical ? "V" : "H")
           /DescendantFonts [\(cid) 0 R] /ToUnicode \(map) 0 R >>
        """)
    }

    private func text(_ pdf: PDFBuilder) -> [String] {
        let doc = CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!)!
        return PDFText.pages(of: doc)
    }

    // MARK: Tests

    func testSimpleFontLinesAndSpaces() {
        var pdf = PDFBuilder()
        let font = pdf.add(helvetica)
        pdf.page(#"BT /F1 12 Tf 72 700 Td (Hello) Tj ( world) Tj 0 -16 Td (caf\351 ) Tj ET"#,
                 resources: "/Font << /F1 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["Hello world café"])
    }

    /// TJ: a small move back is kerning (no space), a wide gap is a space.
    func testKerningAndGapsInAnArray() {
        var pdf = PDFBuilder()
        let font = pdf.add(helvetica)
        pdf.page("BT /F1 12 Tf 72 700 Td [(W) 120 (orld) -400 (again)] TJ ET",
                 resources: "/Font << /F1 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["World again"])
    }

    /// A word broken with a hyphen at a line's end is one word again; a
    /// hyphen before a capital stays, joined ("Jean-Luc").
    func testHyphenatedWordsJoin() {
        var pdf = PDFBuilder()
        let font = pdf.add(helvetica)
        pdf.page("BT /F1 12 Tf 72 700 Td (an exam-) Tj 0 -14 Td (ple of Jean-) Tj 0 -14 Td (Luc) Tj ET",
                 resources: "/Font << /F1 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["an example of Jean-Luc"])
    }

    func testDifferencesUseGlyphNames() {
        var pdf = PDFBuilder()
        let font = pdf.add("""
        << /Type /Font /Subtype /Type1 /BaseFont /Times-Roman
           /Encoding << /Type /Encoding /Differences [65 /uni00E9 /fi /quoteright /Aacute] >> >>
        """)
        pdf.page("BT /F1 12 Tf 72 700 Td (ABCD) Tj ET", resources: "/Font << /F1 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["éfi’Á"])
    }

    /// Two-byte codes through a ToUnicode map; Japanese lines join with no
    /// space, a Latin word after them gets one.
    func testCompositeFontWithToUnicode() {
        var pdf = PDFBuilder()
        let font = cjkFont(&pdf)
        pdf.page("BT /F2 20 Tf 72 700 Td <00010002> Tj 0 -24 Td <0005> Tj 0 -24 Td <00030004> Tj ET",
                 resources: "/Font << /F2 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["日本語 ab"])
    }

    /// Identity-H codes are two bytes even when the ToUnicode map was
    /// written with one-byte codes.
    func testToUnicodeWithShortCodes() {
        var pdf = PDFBuilder()
        let map = pdf.stream("""
        begincmap
        1 begincodespacerange
        <00> <FF>
        endcodespacerange
        2 beginbfchar
        <01> <65E5>
        <02> <672C>
        endbfchar
        endcmap
        """)
        let cid = pdf.add("""
        << /Type /Font /Subtype /CIDFontType2 /BaseFont /Test /DW 1000
           /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> >>
        """)
        let font = pdf.add("""
        << /Type /Font /Subtype /Type0 /BaseFont /Test /Encoding /Identity-H
           /DescendantFonts [\(cid) 0 R] /ToUnicode \(map) 0 R >>
        """)
        pdf.page("BT /F2 20 Tf 72 700 Td <00010002> Tj ET", resources: "/Font << /F2 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["日本"])
    }

    func testAFirstCodePastItsLimitStillReads() {
        var pdf = PDFBuilder()
        let font = pdf.add("""
        << /Type /Font /Subtype /Type1 /BaseFont /Times-Roman /FirstChar -9223372036854775807 /Widths [500]
           /Encoding /WinAnsiEncoding >>
        """)
        pdf.page("BT /F1 12 Tf 72 700 Td (caf\\351) Tj ET", resources: "/Font << /F1 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["café"])
    }

    func testDifferencesPastTheLastCodeAreLeftOut() {
        var pdf = PDFBuilder()
        let font = pdf.add("""
        << /Type /Font /Subtype /Type1 /BaseFont /Times-Roman
           /Encoding << /Type /Encoding /Differences [65 /uni00E9 9223372036854775807 /A /B 66 /fi] >> >>
        """)
        pdf.page("BT /F1 12 Tf 72 700 Td (AB) Tj ET", resources: "/Font << /F1 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["éfi"])
    }

    func testWidthsPastTheLastCIDAreLeftOut() {
        for widths in ["9223372036854775807 [500 500]", "4294967296 4294967297 500"] {
            var pdf = PDFBuilder()
            let font = cjkFont(&pdf, widths: widths)
            pdf.page("BT /F2 20 Tf 72 700 Td <00010002> Tj ET", resources: "/Font << /F2 \(font) 0 R >>")
            XCTAssertEqual(text(pdf), ["日本"], widths)
        }
    }

    /// Vertical writing: columns right to left, read down.
    func testVerticalColumns() {
        var pdf = PDFBuilder()
        let font = cjkFont(&pdf, vertical: true)
        pdf.page("BT /F2 20 Tf 1 0 0 1 300 700 Tm <00010002> Tj 1 0 0 1 270 700 Tm <0005> Tj ET",
                 resources: "/Font << /F2 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["日本語"])
    }

    /// Text inside a form XObject (headers, placed pages) counts.
    func testTextInsideAForm() {
        var pdf = PDFBuilder()
        let font = pdf.add(helvetica)
        let form = pdf.stream("BT /F1 12 Tf 72 500 Td (Inside form) Tj ET",
                              dict: "/Type /XObject /Subtype /Form /BBox [0 0 612 792] /Resources << /Font << /F1 \(font) 0 R >> >>")
        pdf.page("BT /F1 12 Tf 72 700 Td (Before) Tj ET q 1 0 0 1 0 0 cm /X1 Do Q",
                 resources: "/Font << /F1 \(font) 0 R >> /XObject << /X1 \(form) 0 R >>")
        XCTAssertEqual(text(pdf), ["Before Inside form"])
    }

    /// A page with no text (a scan) reads as "", and pages stay in order.
    func testPagesWithoutText() {
        var pdf = PDFBuilder()
        let font = pdf.add(helvetica)
        pdf.page("0 0 m 100 100 l S", resources: "")
        pdf.page("BT /F1 12 Tf 72 700 Td (Second) Tj ET", resources: "/Font << /F1 \(font) 0 R >>")
        XCTAssertEqual(text(pdf), ["", "Second"])
    }

    func testToUnicodeMapParsing() {
        let map = PDFCMap.parse(Data(cjkMap.utf8))
        XCTAssertEqual(map.codespaces.map(\.length), [2])
        XCTAssertEqual(map.map[PDFFontMap.key(1, length: 2)], "日")
        XCTAssertEqual(map.map[PDFFontMap.key(4, length: 2)], "b")
        XCTAssertEqual(map.map[PDFFontMap.key(5, length: 2)], "語")
        XCTAssertNil(map.map[PDFFontMap.key(6, length: 2)])
    }

    /// An array range ending at the last code reads its one item and
    /// doesn't overflow on the extra ones.
    func testArrayRangeAtTheLastCode() {
        let map = PDFCMap.parse(Data("1 beginbfrange <FFFFFFFF> <FFFFFFFF> [<0041> <0042>] endbfrange".utf8))
        XCTAssertEqual(map.map[PDFFontMap.key(0xFFFF_FFFF, length: 4)], "A")
    }

    /// A font program's own cmap (format 4), read for composite fonts that
    /// come without a ToUnicode map.
    func testEmbeddedFontCmap() {
        func u16(_ v: Int) -> [UInt8] { [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
        func u32(_ v: Int) -> [UInt8] { u16(v >> 16) + u16(v & 0xFFFF) }
        // こ (U+3053) and ご (U+3054) on glyphs 5 and 6, then the closing segment.
        let starts = [0x3053, 0xFFFF]
        let ends = [0x3054, 0xFFFF]
        let deltas = [(5 - 0x3053) & 0xFFFF, 1]
        var subtable: [UInt8] = []
        subtable += u16(4)
        subtable += u16(14 + starts.count * 8 + 2)
        subtable += u16(0)
        subtable += u16(starts.count * 2)
        subtable += u16(0) + u16(0) + u16(0)
        for v in ends { subtable += u16(v) }
        subtable += u16(0)
        for v in starts { subtable += u16(v) }
        for v in deltas { subtable += u16(v) }
        for _ in starts { subtable += u16(0) }
        var cmap: [UInt8] = []
        cmap += u16(0) + u16(1)
        cmap += u16(3) + u16(1) + u32(12)
        cmap += subtable
        var font: [UInt8] = []
        font += u32(0x0001_0000) + u16(1) + u16(0) + u16(0) + u16(0)
        font += Array("cmap".utf8) + u32(0) + u32(28) + u32(cmap.count)
        font += cmap
        let expected: [UInt16: String] = [5: "こ", 6: "ご"]
        XCTAssertEqual(SFNTCmap.characters(byGlyph: font), expected)
        XCTAssertEqual(SFNTCmap.characters(byGlyph: Array(font.prefix(20))), [:])
    }

    /// A CID-keyed CFF's collection and charset, which lead from the CIDs
    /// a PDF keeps (Adobe-Korea1 numbers) to the installed font's glyphs.
    func testCFFCharset() {
        /// Header, Name INDEX, Top DICT (ROS, charset offset), String
        /// INDEX, empty Global Subr INDEX, then the charset.
        func cff(_ charset: [UInt8], longOffset: Bool = false, ros: Bool = true) -> [UInt8] {
            let registry = Array("Adobe".utf8), ordering = Array("Korea1".utf8)
            let rosBytes: [UInt8] = ros ? [248, 27, 248, 28, 139, 12, 30] : []
            let dictLength = rosBytes.count + (longOffset ? 5 : 3) + 1
            let start = 4 + 9 + (5 + dictLength) + (6 + registry.count + ordering.count) + 2
            let offset: [UInt8] = longOffset
                ? [29, 0, 0, UInt8(start >> 8), UInt8(start & 0xFF)]
                : [28, UInt8(start >> 8), UInt8(start & 0xFF)]
            var b: [UInt8] = [1, 0, 4, 1]
            b += [0, 1, 1, 1, 5] + Array("Test".utf8)
            b += [0, 1, 1, 1, UInt8(1 + dictLength)] + rosBytes + offset + [15]
            b += [0, 2, 1, 1, UInt8(1 + registry.count), UInt8(1 + registry.count + ordering.count)] + registry + ordering
            b += [0, 0]
            XCTAssertEqual(b.count, start)
            return b + charset
        }
        let korea1 = CIDCollection(registry: "Adobe", ordering: "Korea1")
        XCTAssertEqual(CFFCharset.collection(of: cff([2, 0x03, 0x65, 0, 2])), korea1)
        XCTAssertEqual(CFFCharset.read(cff([2, 0x03, 0x65, 0, 2]), glyphCount: 4),
                       CFFCharset(collection: korea1, cids: [0, 869, 870, 871]))
        XCTAssertEqual(CFFCharset.read(cff([0, 0x00, 0x05, 0x15, 0x74]), glyphCount: 3)?.cids, [0, 5, 5492])
        XCTAssertEqual(CFFCharset.read(cff([1, 0x0E, 0x85, 1], longOffset: true), glyphCount: 3)?.cids, [0, 3717, 3718])
        // Name-keyed (no ROS), a charset cut short, a broken header.
        XCTAssertNil(CFFCharset.collection(of: cff([2, 0, 1, 0, 2], ros: false)))
        XCTAssertNil(CFFCharset.read(cff([0, 0x00, 0x05]), glyphCount: 3))
        XCTAssertNil(CFFCharset.read([1, 0, 4], glyphCount: 2))
        XCTAssertFalse(korea1.isIdentity)
    }

    #if canImport(CoreText)
    /// A composite font with no way back to characters in the file, whose
    /// CIDs are the glyph ids of a font this machine has (how Apple's PDF
    /// writer saves a stand-in font): read through the installed font.
    func testInstalledFontGlyphs() {
        let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        let units = Array("Hi".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        XCTAssertTrue(CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count))
        XCTAssertEqual(InstalledFontGlyphs.characters(postScriptName: "Helvetica")[UInt32(glyphs[0])], "H")
        XCTAssertEqual(InstalledFontGlyphs.characters(postScriptName: "No-Such-Font-Here"), [:])
        XCTAssertTrue(InstalledFontGlyphs.isAlias(0x2F00))
        XCTAssertFalse(InstalledFontGlyphs.isAlias(0x4E00))

        var pdf = PDFBuilder()
        let cid = pdf.add("""
        << /Type /Font /Subtype /CIDFontType0 /BaseFont /AAAAAB+Helvetica /DW 600
           /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> >>
        """)
        let type0 = pdf.add("""
        << /Type /Font /Subtype /Type0 /BaseFont /AAAAAB+Helvetica /Encoding /Identity-H
           /DescendantFonts [\(cid) 0 R] >>
        """)
        let hex = glyphs.map { String(format: "%04X", $0) }.joined()
        pdf.page("BT /C1 20 Tf 72 700 Td <\(hex)> Tj ET", resources: "/Font << /C1 \(type0) 0 R >>")
        XCTAssertEqual(text(pdf), ["Hi"])
    }
    #endif

    func testGlyphNames() {
        XCTAssertEqual(PDFEncoding.character(forGlyph: "uni00E9"), "é")
        XCTAssertEqual(PDFEncoding.character(forGlyph: "u1F600"), "😀")
        XCTAssertEqual(PDFEncoding.character(forGlyph: "Udieresis"), "Ü")
        XCTAssertEqual(PDFEncoding.character(forGlyph: "f_i"), "fi")
        XCTAssertEqual(PDFEncoding.character(forGlyph: "a.sc"), "a")
        XCTAssertNil(PDFEncoding.character(forGlyph: "g123"))
    }

    #if canImport(CoreText)
    /// A PDF CoreGraphics wrote with CoreText, as the app's own drawn PDFs
    /// and most apps' exports are.
    func testReadsTextCoreTextDrew() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var box = CGRect(x: 0, y: 0, width: 400, height: 600)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        func draw(_ string: String, y: CGFloat) {
            let text = NSAttributedString(string: string, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            ctx.textPosition = CGPoint(x: 24, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(text), ctx)
        }
        ctx.beginPDFPage(nil)
        draw("A lighthouse shows", y: 540)
        draw("through the rain.", y: 516)
        ctx.endPDFPage()
        ctx.beginPDFPage(nil)
        draw("こんにちは世界", y: 540)
        ctx.endPDFPage()
        ctx.closePDF()
        let pages = PDFText.pages(ofPDFAt: url)
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(pages.first, "A lighthouse shows through the rain.")
        let doc = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertTrue(pages.last?.contains("こんにちは世界") == true,
                      "Japanese page read as \(pages.last ?? "nil"); \(doc.page(at: 2).map { self.describe(page: $0) } ?? "no page 2")")
        XCTAssertEqual(BookSearch.hits(section: 0, text: pages[0], query: "LIGHTHOUSE").count, 1)
    }
    #endif

    // MARK: Failure details

    /// A page's fonts and content stream, for a failure message: what the
    /// PDF writer did that the reader didn't follow.
    private func describe(page: CGPDFPage) -> String {
        guard let dict = page.dictionary else { return "no page dictionary" }
        var lines: [String] = []
        var resources: CGPDFDictionaryRef?
        var fonts: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(dict, "Resources", &resources), let resources,
           CGPDFDictionaryGetDictionary(resources, "Font", &fonts), let fonts {
            let names = PDFTextTestNames()
            CGPDFDictionaryApplyFunction(fonts, { key, _, info in
                guard let info else { return }
                Unmanaged<PDFTextTestNames>.fromOpaque(info).takeUnretainedValue().names.append(String(cString: key))
            }, Unmanaged.passUnretained(names).toOpaque())
            for name in names.names {
                var font: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(fonts, name, &font), let font {
                    lines.append("font \(name): " + describe(font: font))
                }
            }
        } else {
            lines.append("no fonts")
        }
        var contents: CGPDFStreamRef?
        if CGPDFDictionaryGetStream(dict, "Contents", &contents), let contents {
            lines.append("content: " + streamText(contents, limit: 1200))
        }
        return lines.joined(separator: " || ")
    }

    private func describe(font: CGPDFDictionaryRef) -> String {
        var parts: [String] = []
        for key in ["Subtype", "BaseFont", "Encoding"] {
            var value: UnsafePointer<CChar>?
            if CGPDFDictionaryGetName(font, key, &value), let value {
                parts.append("\(key)=\(String(cString: value))")
            }
        }
        var encoding: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(font, "Encoding", &encoding), encoding != nil {
            parts.append("Encoding=dictionary")
        }
        var toUnicode: CGPDFStreamRef?
        if CGPDFDictionaryGetStream(font, "ToUnicode", &toUnicode), let toUnicode {
            parts.append("ToUnicode=" + streamText(toUnicode, limit: 500))
        } else {
            parts.append("no ToUnicode")
        }
        var owner = font
        var descendants: CGPDFArrayRef?
        var cidFont: CGPDFDictionaryRef?
        if CGPDFDictionaryGetArray(font, "DescendantFonts", &descendants), let descendants,
           CGPDFArrayGetDictionary(descendants, 0, &cidFont), let cidFont {
            var subtype: UnsafePointer<CChar>?
            if CGPDFDictionaryGetName(cidFont, "Subtype", &subtype), let subtype {
                parts.append("CIDFont=\(String(cString: subtype))")
            }
            var mapName: UnsafePointer<CChar>?
            var mapStream: CGPDFStreamRef?
            if CGPDFDictionaryGetName(cidFont, "CIDToGIDMap", &mapName), let mapName {
                parts.append("CIDToGIDMap=\(String(cString: mapName))")
            } else if CGPDFDictionaryGetStream(cidFont, "CIDToGIDMap", &mapStream), mapStream != nil {
                parts.append("CIDToGIDMap=stream")
            }
            parts.append("embedded cmap entries=\(PDFFontMap.embeddedCharacters(cidFont).count)")
            var info: CGPDFDictionaryRef?
            var ordering: CGPDFStringRef?
            if CGPDFDictionaryGetDictionary(cidFont, "CIDSystemInfo", &info), let info,
               CGPDFDictionaryGetString(info, "Ordering", &ordering), let ordering {
                parts.append("CIDSystemInfo Ordering=\((CGPDFStringCopyTextString(ordering) as String?) ?? "?")")
            }
            let collection = PDFFontMap.collection(cidFont)
            let collectionName = collection.map { $0.registry + "-" + $0.ordering } ?? "none"
            parts.append("collection=" + collectionName)
            parts.append("bare CFF=\(PDFFontMap.isBareCFF(cidFont))")
            if let name = PDFFontMap.fontName(font, cidFont) {
                parts.append("font name=" + name)
                #if canImport(CoreText)
                var installedCFF = "none"
                if let charset = InstalledFontGlyphs.charset(postScriptName: name) {
                    installedCFF = charset.collection.registry + "-" + charset.collection.ordering + ", \(charset.cids.count) glyphs"
                }
                parts.append("installed CFF=" + installedCFF)
                let installed = InstalledFontGlyphs.characters(postScriptName: name, collection: collection)
                parts.append("installed entries=\(installed.count), CID 869=" + (installed[869] ?? "none"))
                #endif
            }
            owner = cidFont
        }
        var descriptor: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(owner, "FontDescriptor", &descriptor), let descriptor {
            for key in ["FontFile", "FontFile2", "FontFile3"] {
                var file: CGPDFStreamRef?
                if CGPDFDictionaryGetStream(descriptor, key, &file), let file {
                    var kind = ""
                    var subtype: UnsafePointer<CChar>?
                    if let fileDict = CGPDFStreamGetDictionary(file),
                       CGPDFDictionaryGetName(fileDict, "Subtype", &subtype), let subtype {
                        kind = "/" + String(cString: subtype)
                    }
                    var format = CGPDFDataFormat.raw
                    let data = (CGPDFStreamCopyData(file, &format) as Data?) ?? Data()
                    let head = data.prefix(4).map { String(format: "%02X", $0) }.joined()
                    parts.append("\(key)\(kind) \(data.count) bytes starting \(head)")
                }
            }
        }
        return parts.joined(separator: ", ")
    }

    private func streamText(_ stream: CGPDFStreamRef, limit: Int) -> String {
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &format) as Data? else { return "(unreadable)" }
        let text = String(decoding: data.prefix(limit), as: UTF8.self)
        return (format == .raw ? "" : "[encoded] ") + text.replacingOccurrences(of: "\n", with: " / ")
    }

    // MARK: Loader

    func testTextRoundTripsThroughCache() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let loader = PDFTextLoader(directory: dir)
        let key = PDFTextLoader.key(server: UUID(), chapter: "7")
        let empty = await loader.saved(key)
        XCTAssertNil(empty)
        await loader.save(["one", "", "three"], key: key)
        let saved = await loader.saved(key)
        XCTAssertEqual(saved, ["one", "", "three"])
        XCTAssertTrue(key.hasSuffix("-v\(PDFTextLoader.version)"), "Saved text is kept per reader version")
    }

    /// A PDF drawn on the device (`book.pdf` beside its pages) is read in
    /// place, and counts as whole (so its text is kept).
    func testOpensAPDFDrawnOnTheDevice() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = folder.appendingPathComponent("p0000.jpg")
        let none = await PDFTextLoader.openOnDevice(pageAt: page)
        XCTAssertNil(none, "No book.pdf beside the page")
        var pdf = PDFBuilder()
        let font = pdf.add(helvetica)
        pdf.page("BT /F1 12 Tf 72 700 Td (On the device) Tj ET", resources: "/Font << /F1 \(font) 0 R >>")
        try pdf.data.write(to: folder.appendingPathComponent(LocalPDFRenderer.fileName))
        #if canImport(ImageIO)
        let found = await PDFTextLoader.openOnDevice(pageAt: page)
        let opened = try XCTUnwrap(found)
        XCTAssertTrue(opened.whole)
        XCTAssertEqual(opened.job.pageCount, 1)
        XCTAssertEqual(opened.job.text(ofPage: 0), "On the device")
        #endif
    }
}

/// Collects a dictionary's keys for `describe(page:)`.
private final class PDFTextTestNames {
    var names: [String] = []
}

/// Writes a small PDF with a correct cross-reference table: objects are
/// added in order (1 is the catalog, 2 the page tree), then pages.
struct PDFBuilder {
    private var bodies: [String] = ["", ""]
    private var pages: [Int] = []

    /// Adds an object; returns its number.
    mutating func add(_ body: String) -> Int {
        bodies.append(body)
        return bodies.count
    }

    mutating func stream(_ content: String, dict: String = "") -> Int {
        let bytes = Data(content.utf8)
        return add("<< \(dict) /Length \(bytes.count) >>\nstream\n\(content)\nendstream")
    }

    mutating func page(_ content: String, resources: String) {
        let contents = stream(content)
        pages.append(add("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << \(resources) >> /Contents \(contents) 0 R >>"))
    }

    var data: Data {
        var objects = bodies
        objects[0] = "<< /Type /Catalog /Pages 2 0 R >>"
        objects[1] = "<< /Type /Pages /Kids [\(pages.map { "\($0) 0 R" }.joined(separator: " "))] /Count \(pages.count) >>"
        var out = Data("%PDF-1.7\n".utf8)
        var offsets: [Int] = []
        for (i, body) in objects.enumerated() {
            offsets.append(out.count)
            out.append(Data("\(i + 1) 0 obj\n\(body)\nendobj\n".utf8))
        }
        let xref = out.count
        var table = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { table += String(format: "%010d 00000 n \n", offset) }
        table += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        out.append(Data(table.utf8))
        return out
    }
}
#endif
