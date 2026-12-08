import XCTest
@testable import MangaCore

/// The small CSS reader for book stylesheets (`BookStylesheet`,
/// `BookTextStyle`): which rules it understands and what they mean to the
/// reader (docs/EPUB3.md).
final class BookStylesheetTests: XCTestCase {
    typealias E = BookStylesheet.Element

    func style(_ css: String, _ path: [E]) -> BookTextStyle {
        BookTextStyle(BookStylesheet(css).declarations(for: path))
    }

    let body = E(name: "body")

    // MARK: Selectors

    func testElementClassIdAndCompoundSelectors() {
        let css = """
        p { text-indent: 1em }
        .note { font-style: italic }
        #first { font-weight: bold }
        p.center, div.center { text-align: center }
        * { color: #333 }
        """
        let p = style(css, [body, E(name: "p")])
        XCTAssertEqual(p.textIndent, 1)
        XCTAssertNil(p.italic)
        XCTAssertEqual(p.color, "#333333")
        let note = style(css, [body, E(name: "p", id: "first", classes: ["note", "center"])])
        XCTAssertEqual(note.italic, true)
        XCTAssertEqual(note.bold, true)
        XCTAssertEqual(note.alignment, .center)
        XCTAssertNil(style(css, [body, E(name: "span", classes: ["center"])]).alignment, "span.center isn't p.center")
    }

    func testDescendantAndChildSelectors() {
        let css = """
        blockquote p { font-style: italic }
        section > p { font-weight: bold }
        div.poem>p{text-indent:0}
        i i, em i { font-style: normal }
        """
        XCTAssertEqual(style(css, [body, E(name: "blockquote"), E(name: "div"), E(name: "p")]).italic, true)
        XCTAssertNil(style(css, [body, E(name: "p")]).italic)
        XCTAssertEqual(style(css, [body, E(name: "section"), E(name: "p")]).bold, true)
        XCTAssertNil(style(css, [body, E(name: "section"), E(name: "div"), E(name: "p")]).bold, "> needs the direct parent")
        XCTAssertEqual(style(css, [body, E(name: "div", classes: ["poem"]), E(name: "p")]).textIndent, 0)
        XCTAssertEqual(style(css, [body, E(name: "p"), E(name: "i"), E(name: "b"), E(name: "i")]).italic, false)
    }

    func testSpecificityThenOrderAndImportant() {
        let css = """
        p.a { text-align: right }
        p { text-align: center; font-weight: bold !important }
        .a { font-weight: normal; text-indent: 2em }
        .a { text-indent: 3em }
        """
        let s = style(css, [body, E(name: "p", classes: ["a"])])
        XCTAssertEqual(s.alignment, .right, "the more specific rule wins over a later one")
        XCTAssertEqual(s.bold, true, "!important beats a more specific rule")
        XCTAssertEqual(s.textIndent, 3, "same specificity: the later rule wins")
    }

    func testRootAndUnsupportedSelectorsAreSkipped() {
        let css = """
        :root { writing-mode: vertical-rl }
        a:hover { font-weight: bold }
        p::first-letter { font-size: 3em }
        p:first-child { text-indent: 0 }
        a[href] { text-decoration: none }
        h1 + p { text-indent: 0 }
        h1 ~ p { font-style: italic }
        epub|a { color: red }
        p { text-indent: 1.5em }
        """
        XCTAssertEqual(style(css, [E(name: "html")]).writingMode, .verticalRightToLeft)
        XCTAssertNil(style(css, [E(name: "html"), body]).writingMode, ":root is only the first element")
        let p = style(css, [E(name: "html"), body, E(name: "h1"), E(name: "p")])
        XCTAssertEqual(p.textIndent, 1.5)
        XCTAssertNil(p.italic)
        XCTAssertNil(p.fontScale)
        let a = style(css, [body, E(name: "a")])
        XCTAssertNil(a.bold)
        XCTAssertNil(a.underline)
        XCTAssertNil(a.color)
    }

    // MARK: Reading the file

    func testCommentsMediaFontFaceAndImports() {
        let sheet = BookStylesheet("""
        @charset "utf-8";
        @import url("base.css");
        @import 'more.css';
        @namespace epub "http://www.idpf.org/2007/ops";
        /* p { font-weight: bold } */
        @font-face { font-family: "Crimson Text"; src: url(../fonts/Crimson-Bold.otf) format("opentype"), url('x.woff'); font-weight: 700; font-style: italic }
        @font-face { font-family: Broken }
        @media print { p { font-style: italic } }
        @media (prefers-color-scheme: dark) { p { color: white } }
        @media screen and (min-width: 300px) { p { text-indent: 2em } div { margin: 1em } }
        @page { margin: 1in }
        p { margin: 0; content: "};{" }
        h2 { text-align: center }
        """)
        XCTAssertEqual(sheet.imports, ["base.css", "more.css"])
        XCTAssertEqual(sheet.fontFaces, [BookStylesheet.FontFace(family: "Crimson Text", sources: ["../fonts/Crimson-Bold.otf", "x.woff"],
                                                                  isBold: true, isItalic: true)])
        let p = BookTextStyle(sheet.declarations(for: [body, E(name: "p")]))
        XCTAssertNil(p.bold, "commented out")
        XCTAssertNil(p.italic, "print only")
        XCTAssertNil(p.color, "dark scheme only")
        XCTAssertEqual(p.textIndent, 2, "screen rules are read")
        XCTAssertEqual(p.marginTop, 0)
        XCTAssertEqual(BookTextStyle(sheet.declarations(for: [body, E(name: "h2")])).alignment, .center, "rules after a tricky block still read")
    }

    func testBrokenCSSDoesNotStopLaterRules() {
        let sheet = BookStylesheet("p { color: red  \n } } h1 {{ }} \n .ok { font-weight: bold } .open { font-style: italic")
        XCTAssertEqual(BookTextStyle(sheet.declarations(for: [E(name: "p", classes: ["ok"])])).bold, true)
        XCTAssertEqual(BookTextStyle(sheet.declarations(for: [E(name: "p", classes: ["open"])])).italic, true)
        XCTAssertTrue(BookStylesheet("").isEmpty)
        XCTAssertTrue(BookStylesheet("}}}{{{").declarations(for: [body]).isEmpty)
    }

    func testAddKeepsOrderAcrossSheets() {
        var sheet = BookStylesheet("p { text-align: center }")
        sheet.add("p { text-align: left }")
        let s = BookTextStyle(sheet.declarations(for: [E(name: "p")]))
        XCTAssertEqual(s.alignment, .natural)
        XCTAssertTrue(s.setsAlignment, "left is said out loud, so it can undo a centred parent")
    }

    // MARK: What declarations mean

    func testTextStyles() {
        let s = BookTextStyle(inline: "font-weight: 600; font-style: oblique; font-variant: small-caps; text-decoration: underline line-through; vertical-align: super; text-transform: uppercase; font-family: 'Courier New', monospace")
        XCTAssertEqual(s.bold, true)
        XCTAssertEqual(s.italic, true)
        XCTAssertEqual(s.smallCaps, true)
        XCTAssertEqual(s.underline, true)
        XCTAssertEqual(s.strikethrough, true)
        XCTAssertEqual(s.baseline, 1)
        XCTAssertEqual(s.uppercase, true)
        XCTAssertEqual(s.fontFamily, "Courier New")
        XCTAssertEqual(s.monospace, true)

        let undo = BookTextStyle(inline: "font-weight: normal; font-style: normal; text-decoration: none; vertical-align: baseline; font-variant: normal")
        XCTAssertEqual(undo.bold, false)
        XCTAssertEqual(undo.italic, false)
        XCTAssertEqual(undo.underline, false)
        XCTAssertEqual(undo.strikethrough, false)
        XCTAssertEqual(undo.baseline, 0)
        XCTAssertEqual(undo.smallCaps, false)

        let shorthand = BookTextStyle(inline: "font: italic bold 1em/1.2 serif")
        XCTAssertEqual(shorthand.italic, true)
        XCTAssertEqual(shorthand.bold, true)
        XCTAssertEqual(BookTextStyle(inline: "font-weight: 400").bold, false)
        XCTAssertNil(BookTextStyle(inline: "font-weight: inherit").bold)
    }

    func testSizesLengthsAndColours() {
        XCTAssertEqual(BookTextStyle(inline: "font-size: 150%").fontScale, 1.5)
        XCTAssertEqual(BookTextStyle(inline: "font-size: 0.8em").fontScale, 0.8)
        XCTAssertEqual(BookTextStyle(inline: "font-size: small").fontScale, 0.89)
        XCTAssertEqual(BookTextStyle(inline: "font-size: 12pt").fontScale, 1)
        XCTAssertNil(BookTextStyle(inline: "font-size: inherit").fontScale)

        let box = BookTextStyle(inline: "margin: 1em 2em; text-indent: -1.5em; line-height: 1.4")
        XCTAssertEqual(box.marginTop, 1)
        XCTAssertEqual(box.marginBottom, 1)
        XCTAssertEqual(box.marginLeft, 2)
        XCTAssertEqual(box.marginRight, 2)
        XCTAssertEqual(box.textIndent, -1.5)
        XCTAssertEqual(box.lineHeight, 1.4)
        let four = BookTextStyle(inline: "margin: 0 auto 32px 10%")
        XCTAssertEqual(four.marginTop, 0)
        XCTAssertNil(four.marginRight)
        XCTAssertEqual(four.marginBottom, 2)
        XCTAssertNil(four.marginLeft, "a share of the page width is not an em length")
        XCTAssertEqual(BookTextStyle(inline: "margin-top: 3em; line-height: 150%").lineHeight, 1.5)

        XCTAssertEqual(BookTextStyle(inline: "color: #abc").color, "#AABBCC")
        XCTAssertEqual(BookTextStyle(inline: "color: #12345678").color, "#123456")
        XCTAssertEqual(BookTextStyle(inline: "color: rgb(255, 0, 16)").color, "#FF0010")
        XCTAssertEqual(BookTextStyle(inline: "color: rgba(0 128 255 / 50%)").color, "#0080FF")
        XCTAssertEqual(BookTextStyle(inline: "color: DarkRed").color, "#8B0000")
        XCTAssertNil(BookTextStyle(inline: "color: currentColor").color)
        XCTAssertNil(BookTextStyle(inline: "color: #12").color)
    }

    func testHiddenBlocksBreaksAndLists() {
        XCTAssertEqual(BookTextStyle(inline: "display: none").hidden, true)
        XCTAssertEqual(BookTextStyle(inline: "visibility: hidden").hidden, true)
        XCTAssertEqual(BookTextStyle(inline: "display: block").isBlock, true)
        XCTAssertEqual(BookTextStyle(inline: "display: inline-block").isBlock, false)
        XCTAssertNil(BookTextStyle(inline: "display: block").hidden)
        XCTAssertEqual(BookTextStyle(inline: "page-break-before: always").pageBreakBefore, true)
        XCTAssertEqual(BookTextStyle(inline: "break-before: page; break-after: avoid").pageBreakBefore, true)
        XCTAssertEqual(BookTextStyle(inline: "break-after: avoid").pageBreakAfter, false)
        XCTAssertEqual(BookTextStyle(inline: "list-style: none").hidesListMarker, true)
        XCTAssertEqual(BookTextStyle(inline: "list-style-type: decimal").hidesListMarker, false)
    }

    func testJapaneseTypesetting() {
        XCTAssertEqual(BookTextStyle(inline: "-epub-writing-mode: vertical-rl").writingMode, .verticalRightToLeft)
        XCTAssertEqual(BookTextStyle(inline: "-webkit-writing-mode: vertical-lr").writingMode, .verticalLeftToRight)
        XCTAssertEqual(BookTextStyle(inline: "writing-mode: horizontal-tb").writingMode, .horizontal)
        XCTAssertNil(BookTextStyle(inline: "writing-mode: sideways-rl").writingMode)
        XCTAssertEqual(BookTextStyle(inline: "-epub-text-emphasis-style: sesame").emphasisMarks, true)
        XCTAssertEqual(BookTextStyle(inline: "text-emphasis: filled dot").emphasisMarks, true)
        XCTAssertEqual(BookTextStyle(inline: "text-emphasis: none").emphasisMarks, false)
        XCTAssertEqual(BookTextStyle(inline: "text-combine-upright: all").combineUpright, true)
        XCTAssertEqual(BookTextStyle(inline: "-webkit-text-combine: horizontal").combineUpright, true)
        XCTAssertEqual(BookTextStyle(inline: "direction: rtl").rightToLeft, true)
    }

    // MARK: Styles applied to pages

    func parse(_ css: String, _ body: String, root: [String: String] = [:]) -> BookSection {
        var parser = HTMLBookParser()
        parser.stylesheet = BookStylesheet(css)
        parser.rootPath = [E(name: "html", attributes: root)]
        return parser.parse("<body>\(body)</body>")
    }

    func runStyles(_ block: BookBlock) -> [TextRun.Style] {
        if case .paragraph(let runs, _, _) = block { return runs.map(\.style) }
        return []
    }

    func testStylesheetTurnsTextStylesOnAndOff() {
        let section = parse(".x i { font-style: normal } .it { font-style: italic; font-weight: bold } .sc { font-variant: small-caps }",
                            #"<p class="x">a <i>b</i></p><p><span class="it">c</span> <span class="bold">d</span></p><p class="sc">e</p>"#)
        XCTAssertEqual(section.blocks.count, 3)
        if case .paragraph(let runs, _, _) = section.blocks[0] {
            XCTAssertEqual(runs.map(\.text).joined(), "a b")
            XCTAssertTrue(runs.allSatisfy { !$0.style.contains(.italic) }, "the book un-italicises <i> here")
        } else { XCTFail("paragraph") }
        XCTAssertEqual(runStyles(section.blocks[1]).first, [.italic, .bold])
        // With a stylesheet, class names alone ("bold") mean nothing.
        XCTAssertEqual(runStyles(section.blocks[1]).last, [])
        XCTAssertEqual(runStyles(section.blocks[2]), [.smallCaps])
    }

    func testInlineStyleAttributeAddsAndRemoves() {
        let section = HTMLBookParser().parse(#"<p><b>a <span style="font-weight: normal">b</span></b> <span style="font-style: italic">c</span></p>"#)
        guard case .paragraph(let runs, _, _) = section.blocks[0] else { return XCTFail("paragraph") }
        XCTAssertEqual(runs.map(\.text), ["a ", "b ", "c"])
        XCTAssertEqual(runs.map(\.style), [.bold, [], .italic])
    }

    func testHiddenPartsAreLeftOut() {
        let section = parse(".hide { display: none }",
                            #"<p>a<span class="hide">secret <b>x</b></span>b</p><div class="hide"><p>gone</p></div><p style="visibility: hidden">also</p><p>end</p>"#)
        XCTAssertEqual(section.blocks.map(\.plainText), ["ab", "end"])
    }

    func testAlignmentComesFromTheStylesheet() {
        let section = parse(".c { text-align: center } p.l { text-align: left } .r { text-align: right }",
                            #"<div class="c"><p>one</p><p class="l">two</p></div><p class="r">three</p><p class="center">four</p>"#)
        let alignments = section.blocks.map { block -> BlockAlignment? in
            if case .paragraph(_, let a, _) = block { return a } else { return nil }
        }
        // "center" as a bare class name is a guess used only without a stylesheet.
        XCTAssertEqual(alignments, [.center, .natural, .right, .natural])
    }

    func testBlockStylesIndentsMarginsAndSizes() {
        let css = """
        body { margin: 2em; text-indent: 0 }
        p { text-indent: 1.5em; margin: 0 }
        p.first { text-indent: 0 }
        blockquote.ind { margin-left: 2em; margin-right: 1em }
        blockquote.ind p { margin-left: 1em }
        .big { font-size: 1.5em }
        .big p { font-size: 120% }
        .gap { margin-top: 2em; margin-bottom: 3em }
        """
        let section = parse(css, #"<p class="first">a</p><p>b</p><blockquote class="ind"><p>c</p></blockquote><div class="big"><p>d</p></div><div class="gap"><p>e</p><p>f</p></div>"#)
        let s = section.blockStyles
        XCTAssertEqual(s[0]?.textIndent, 0)
        XCTAssertEqual(s[0]?.marginTop, 0)
        XCTAssertNil(s[0]?.marginLeft, "the page's own body margin is the reader's to set")
        XCTAssertEqual(s[1]?.textIndent, 1.5)
        XCTAssertEqual(s[2]?.marginLeft, 3)
        XCTAssertEqual(s[2]?.marginRight, 1)
        XCTAssertEqual(s[3]?.fontScale ?? 0, 1.8, accuracy: 0.0001)
        // A box's top margin goes on its first block, its bottom margin on its last.
        XCTAssertEqual(s[4]?.marginTop, 2)
        XCTAssertEqual(s[5]?.marginBottom, 3)
        XCTAssertEqual(s[4]?.marginBottom, 0)
    }

    func testUnclosedParagraphsDoNotNest() {
        let section = parse(".m { margin-left: 1em }", #"<p class="m">a<p class="m">b<p>c"#)
        XCTAssertEqual(section.blocks.map(\.plainText), ["a", "b", "c"])
        XCTAssertEqual(section.blockStyles[0]?.marginLeft, 1)
        XCTAssertEqual(section.blockStyles[1]?.marginLeft, 1)
        XCTAssertNil(section.blockStyles[2]?.marginLeft)
    }

    func testListMarkersAndPageBreaks() {
        let css = "ul.plain { list-style: none } h2 { page-break-before: always } .end { page-break-after: always }"
        let section = parse(css, #"<ul class="plain"><li>a</li><li>b</li></ul><ol><li>c</li></ol><p class="end">d</p><p>e</p><h2>f</h2>"#)
        let markers = section.blocks.compactMap { block -> String? in
            if case .listItem(let marker, _, _) = block { return marker } else { return nil }
        }
        XCTAssertEqual(markers, ["", "", "1."])
        XCTAssertEqual(section.blockStyles[4]?.pageBreakBefore, true, "after .end")
        XCTAssertEqual(section.blockStyles[5]?.pageBreakBefore, true, "h2")
        XCTAssertNotEqual(section.blockStyles[3]?.pageBreakBefore, true)
    }

    func testWritingModeAndDirectionOfThePage() {
        let vertical = parse("html.v { writing-mode: vertical-rl }", "<p>縦</p>", root: ["class": "v"])
        XCTAssertEqual(vertical.writingMode, .verticalRightToLeft)
        let rtl = parse("body { direction: rtl }", "<p>א</p>")
        XCTAssertTrue(rtl.isRightToLeft)
        XCTAssertNil(rtl.writingMode)
    }

    func testPackageCollectsLinkedAndInlineStylesheets() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("css-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("css"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try #"@import url("base.css"); p { text-indent: 2em }"#.write(to: folder.appendingPathComponent("css/main.css"), atomically: true, encoding: .utf8)
        try "p { font-style: italic; text-indent: 1em } h1 { text-align: center }".write(to: folder.appendingPathComponent("css/base.css"), atomically: true, encoding: .utf8)
        try "p { font-weight: bold }".write(to: folder.appendingPathComponent("css/print.css"), atomically: true, encoding: .utf8)
        let page = folder.appendingPathComponent("page.xhtml")
        let html = """
        <html><head>
        <link rel="stylesheet" type="text/css" href="css/main.css"/>
        <link rel="stylesheet" media="print" href="css/print.css"/>
        <link rel="stylesheet" href="../outside.css"/>
        <style type="text/css"><!-- h1 { text-align: right } --></style>
        </head><body><h1>t</h1><p>x</p></body></html>
        """
        let sheet = EPUBPackage.stylesheet(of: html, at: page, folder: folder)
        let p = BookTextStyle(sheet.declarations(for: [E(name: "html"), E(name: "body"), E(name: "p")]))
        XCTAssertEqual(p.textIndent, 2, "main.css comes after what it imports")
        XCTAssertEqual(p.italic, true)
        XCTAssertNil(p.bold, "print-only stylesheet skipped")
        let h1 = BookTextStyle(sheet.declarations(for: [E(name: "html"), E(name: "body"), E(name: "h1")]))
        XCTAssertEqual(h1.alignment, .right, "the <style> block comes last")
    }
}
