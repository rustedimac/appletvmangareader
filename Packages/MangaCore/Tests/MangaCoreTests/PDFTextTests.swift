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

    private func cjkFont(_ pdf: inout PDFBuilder, vertical: Bool = false) -> Int {
        let map = pdf.stream(cjkMap)
        let cid = pdf.add("""
        << /Type /Font /Subtype /CIDFontType2 /BaseFont /Test /DW 1000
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
        XCTAssertTrue(pages.last?.contains("こんにちは世界") == true, "Japanese page read as \(pages.last ?? "nil")")
        XCTAssertEqual(BookSearch.hits(section: 0, text: pages[0], query: "LIGHTHOUSE").count, 1)
    }
    #endif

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
