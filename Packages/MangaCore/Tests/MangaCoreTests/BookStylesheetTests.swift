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
        XCTAssertEqual(four.marginLeft ?? 0, 0.1, accuracy: 0.0001)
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
}
