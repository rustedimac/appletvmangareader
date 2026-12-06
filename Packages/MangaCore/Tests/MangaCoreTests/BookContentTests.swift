import XCTest
@testable import MangaCore

/// EPUB 3 content the parser keeps beyond plain text: furigana, links and
/// footnotes, tables, audio and video, language, and where each `id` sits
/// (`docs/EPUB3.md`).
final class BookContentTests: XCTestCase {
    func section(_ html: String, popUpNotes: Bool = false) -> BookSection {
        var parser = HTMLBookParser(resolveURL: { URL(string: $0, relativeTo: URL(string: "http://book.test/"))?.absoluteURL },
                                    resolveLink: { href in
                                        href.hasPrefix("ch2.xhtml") ? .place(section: 1, anchor: href.split(separator: "#").dropFirst().first.map(String.init)) : nil
                                    })
        parser.popUpNotes = popUpNotes
        return parser.parse(html)
    }

    func runs(_ html: String) -> [TextRun] {
        guard case .paragraph(let runs, _, _)? = section(html).blocks.first else { return [] }
        return runs
    }

    // MARK: Furigana

    func testRubyKeepsTheReadingOffTheLine() {
        let r = runs("<p>吾輩は<ruby>猫<rp>(</rp><rt>ねこ</rt><rp>)</rp></ruby>である</p>")
        XCTAssertEqual(r, [TextRun("吾輩は"), TextRun("猫", ruby: "ねこ"), TextRun("である")])
        XCTAssertEqual(section("<p>吾輩は<ruby>猫<rt>ねこ</rt></ruby>である</p>").blocks.first?.plainText, "吾輩は猫である",
                       "the reading isn't part of the text")
    }

    func testRubyPairsInOneElement() {
        // One <ruby> holding several base/reading pairs, with and without <rb>.
        XCTAssertEqual(runs("<p><ruby>漢<rt>かん</rt>字<rt>じ</rt></ruby></p>"),
                       [TextRun("漢", ruby: "かん"), TextRun("字", ruby: "じ")])
        XCTAssertEqual(runs("<p><ruby><rb>東</rb><rt>とう</rt><rb>京</rb><rt>きょう</rt></ruby>へ</p>"),
                       [TextRun("東", ruby: "とう"), TextRun("京", ruby: "きょう"), TextRun("へ")])
    }

    func testRubyWithoutAReadingStylesAndSecondAnnotations() {
        XCTAssertEqual(runs("<p>a<ruby>b</ruby>c</p>"), [TextRun("abc")])
        XCTAssertEqual(runs("<p><b><ruby>\n  強\n  <rt> つよ </rt>\n</ruby>い</b></p>"),
                       [TextRun("強", style: .bold, ruby: "つよ"), TextRun("い", style: .bold)])
        XCTAssertEqual(runs("<p><ruby>旧<rt>きゅう</rt><rtc><rt>old</rt></rtc></ruby></p>"),
                       [TextRun("旧", ruby: "きゅう")], "a second annotation level is left out")
        XCTAssertEqual(runs("<p><ruby><rt>よみ</rt></ruby>x</p>"), [TextRun("x")], "a reading with no base is dropped")
    }

    func testRubyAtBlockEdgesAndUnclosed() {
        XCTAssertEqual(runs("<p><ruby>山<rt>やま</rt></ruby></p>"), [TextRun("山", ruby: "やま")])
        XCTAssertEqual(runs("<p>登る <ruby>山<rt>やま</p><p>次</p>"), [TextRun("登る "), TextRun("山", ruby: "やま")])
    }

    // MARK: Links

    func testLinksInsideTheSectionAcrossTheBookAndToTheWeb() {
        let r = runs(##"<p>See <a href="#fig1">the figure</a>, <a href="ch2.xhtml#start">chapter two</a>, <a href="https://example.org/a?b=1">the site</a> and <a href="missing.xhtml">nowhere</a>.</p>"##)
        XCTAssertEqual(r, [
            TextRun("See "),
            TextRun("the figure", link: BookLink(.place(section: nil, anchor: "fig1"))),
            TextRun(", "),
            TextRun("chapter two", link: BookLink(.place(section: 1, anchor: "start"))),
            TextRun(", "),
            TextRun("the site", link: BookLink(.web(URL(string: "https://example.org/a?b=1")!))),
            TextRun(" and nowhere."),
        ])
    }

    func testLinkStylesAndScriptLinks() {
        XCTAssertEqual(runs(##"<p><a href="#a">plain <i>slanted</i></a> after</p>"##), [
            TextRun("plain ", link: BookLink(.place(section: nil, anchor: "a"))),
            TextRun("slanted", style: .italic, link: BookLink(.place(section: nil, anchor: "a"))),
            TextRun(" after"),
        ])
        XCTAssertEqual(runs(##"<p><a href="javascript:alert(1)">x</a><a href="#">y</a><a>z</a></p>"##), [TextRun("xyz")])
    }

    func testKavitaRewrittenLinks() {
        let r = runs(##"<p><a href="javascript:void(0)" kavita-page="4" kavita-part="note-2">2</a> <a kavita-page="7" kavita-part="">next</a></p>"##)
        XCTAssertEqual(r, [
            TextRun("2", link: BookLink(.place(section: 4, anchor: "note-2"))),
            TextRun(" "),
            TextRun("next", link: BookLink(.place(section: 7, anchor: nil))),
        ])
    }

    // MARK: Footnotes

    func testAsideFootnoteIsKeptOutOfThePageAndFoundByItsReference() {
        let s = section("""
        <p>Whale<a epub:type="noteref" href="#fn1"><sup>1</sup></a> oil.</p>
        <aside epub:type="footnote" id="fn1"><p>A large sea animal.</p><p>Second line.</p></aside>
        <p>After.</p>
        """, popUpNotes: true)
        XCTAssertEqual(s.blocks.map(\.plainText), ["Whale1 oil.", "After."])
        guard case .paragraph(let r, _, _) = s.blocks[0] else { return XCTFail() }
        XCTAssertEqual(r[1], TextRun("1", style: .raised, link: BookLink(.place(section: nil, anchor: "fn1"), isNote: true)))
        XCTAssertEqual(s.notes["fn1"]?.map(\.plainText), ["A large sea animal.", "Second line."])
        XCTAssertNil(s.anchors["fn1"], "a hidden note has no place on the page")
        XCTAssertEqual(s.blockIndex(forAnchor: "nope"), nil)
    }

    func testAsideFootnoteStaysOnThePageUntilTheReaderShowsPopUps() {
        let s = section(##"<p>Whale<a epub:type="noteref" href="#fn1">1</a>.</p><aside epub:type="footnote" id="fn1"><p>A sea animal.</p></aside>"##)
        XCTAssertEqual(s.blocks.map(\.plainText), ["Whale1.", "A sea animal."])
        XCTAssertEqual(s.notes["fn1"]?.map(\.plainText), ["A sea animal."])
        XCTAssertEqual(s.anchors["fn1"]?.block, 1)
    }

    func testEndnoteListStaysOnThePageAndIsAlsoANote() {
        // Standard Ebooks: an endnotes page of <li epub:type="endnote">.
        let s = section("""
        <section epub:type="endnotes"><h2>Endnotes</h2><ol>
        <li id="note-1" epub:type="endnote"><p>First note. <a href="ch2.xhtml#noteref-1" epub:type="backlink">↩</a></p></li>
        <li id="note-2" role="doc-endnote"><p>Second note.</p></li>
        </ol></section>
        """)
        XCTAssertEqual(s.blocks.map(\.plainText), ["Endnotes", "First note. ↩", "Second note."])
        XCTAssertEqual(s.notes["note-1"]?.map(\.plainText), ["First note. ↩"])
        XCTAssertEqual(s.notes["note-2"]?.map(\.plainText), ["Second note."])
        XCTAssertEqual(s.anchors["note-2"]?.block, 2)
        XCTAssertEqual(s.blockIndex(forAnchor: "note-2"), 2, "list items can be link targets now")
    }

    func testNestedAsideInsideANote() {
        let s = section(##"<aside epub:type="footnote" id="n"><p>Outer</p><aside><p>Inner</p></aside><p>Tail</p></aside><p>Body</p>"##, popUpNotes: true)
        XCTAssertEqual(s.blocks.map(\.plainText), ["Body"])
        XCTAssertEqual(s.notes["n"]?.map(\.plainText), ["Outer", "Inner", "Tail"])
    }

    // MARK: Anchors

    func testAnchorsForWordsSentencesAndBlocks() {
        // Shaped like the W3C media overlay books: ids on sentence spans.
        let s = section("""
        <h1 id="t">Loomings</h1>
        <p id="p1"><span id="s1">Call me Ishmael.</span> <span id="s2">Some years ago, <i id="w">never</i> mind.</span></p>
        <div id="box"><p>One</p><p>Two</p></div>
        <p>Last<a id="end"></a></p>
        """)
        XCTAssertEqual(s.anchors["t"], BookAnchor(block: 0, offset: 0, length: 8))
        XCTAssertEqual(s.anchors["s1"], BookAnchor(block: 1, offset: 0, length: 16))
        XCTAssertEqual(s.anchors["s2"], BookAnchor(block: 1, offset: 17, length: 27))
        XCTAssertEqual(s.anchors["w"], BookAnchor(block: 1, offset: 33, length: 5))
        XCTAssertEqual(s.anchors["p1"]?.block, 1)
        XCTAssertEqual(s.anchors["box"], BookAnchor(block: 2, offset: 0, length: nil, lastBlock: 3))
        XCTAssertEqual(s.anchors["end"], BookAnchor(block: 4, offset: 4))
        let text = s.blocks[1].plainText as NSString
        XCTAssertEqual(text.substring(with: NSRange(location: 17, length: 27)), "Some years ago, never mind.")
    }

    func testAnchorsOnPicturesEmptyTailAndFirstWins() {
        let s = section(##"<p id="a">One</p><img id="pic" src="a.png"/><p id="a">Two</p><span id="tail"></span>"##)
        XCTAssertEqual(s.anchors["a"]?.block, 0, "a repeated id keeps its first place")
        XCTAssertEqual(s.anchors["pic"], BookAnchor(block: 1))
        XCTAssertEqual(s.anchors["tail"]?.block, 2, "an id after the last block points at it")
        XCTAssertTrue(section("").anchors.isEmpty)
    }

    func testAnchorOffsetsCountFuriganaBaseOnly() {
        let s = section("<p><ruby>猫<rt>ねこ</rt></ruby>の<span id=\"x\">手</span></p>")
        XCTAssertEqual(s.anchors["x"], BookAnchor(block: 0, offset: 2, length: 1))
    }

    // MARK: Tables

    func testTableKeepsRowsCellsHeadersAndSpans() {
        let s = section("""
        <p>Before</p>
        <table id="t1"><caption>Ship <b>stores</b></caption>
        <thead><tr><th>Item</th><th colspan="2">Count</th></tr></thead>
        <tbody><tr><td rowspan="2">Oil</td><td>12</td><td><i>casks</i></td></tr>
        <tr><td><p>3</p><p>more</p></td><td></td></tr></tbody></table>
        <p>After</p>
        """)
        XCTAssertEqual(s.blocks.count, 3)
        guard case .table(let table) = s.blocks[1] else { return XCTFail("expected a table") }
        XCTAssertEqual(table.caption, [TextRun("Ship "), TextRun("stores", style: .bold)])
        XCTAssertEqual(table.rows.count, 3)
        XCTAssertEqual(table.columnCount, 3)
        XCTAssertEqual(table.rows[0].map(\.isHeader), [true, true])
        XCTAssertEqual(table.rows[0][1].columnSpan, 2)
        XCTAssertEqual(table.rows[1][0].rowSpan, 2)
        XCTAssertEqual(table.rows[1][2].runs, [TextRun("casks", style: .italic)])
        XCTAssertEqual(table.rows[2][0].plainText, "3\nmore", "paragraphs in a cell stay in the cell")
        XCTAssertEqual(table.rows[2].count, 2, "an empty cell still holds its column")
        XCTAssertEqual(s.blocks[1].plainText, "Ship stores\nItem\tCount\nOil\t12\tcasks\n3\nmore\t")
        XCTAssertEqual(s.anchors["t1"]?.block, 1)
        XCTAssertEqual(s.blocks[2].plainText, "After")
    }

    func testOneColumnLayoutTableReadsAsParagraphs() {
        let s = section("<table><tr><td>First line</td></tr><tr><td>Second <b>line</b></td></tr></table>")
        XCTAssertEqual(s.blocks, [
            .paragraph(runs: [TextRun("First line")], alignment: .natural, anchor: nil),
            .paragraph(runs: [TextRun("Second "), TextRun("line", style: .bold)], alignment: .natural, anchor: nil),
        ])
    }

    func testNestedAndUnclosedTables() {
        let nested = section("<table><tr><td>A</td><td><table><tr><td>in</td><td>ner</td></tr></table></td></tr></table>")
        guard case .table(let table)? = nested.blocks.first else { return XCTFail("expected a table") }
        XCTAssertEqual(table.rows.map { $0.map(\.plainText) }, [["A", "in ner"]])

        let unclosed = section("<table><tr><td>A<td>B<tr><td>C<td>D")
        guard case .table(let open)? = unclosed.blocks.first else { return XCTFail("expected a table") }
        XCTAssertEqual(open.rows.map { $0.map(\.plainText) }, [["A", "B"], ["C", "D"]])
        XCTAssertTrue(section("<table><tr><td> </td></tr></table>").blocks.isEmpty)
    }

    // MARK: Audio and video

    func testAudioAndVideo() {
        let s = section("""
        <p>Listen:</p>
        <audio id="a1" src="audio/whale.mp3" controls="controls" title="Whale song">Your reader can't play audio.</audio>
        <video poster="img/poster.jpg" aria-label="The launch" controls="">
          <source src="video/launch.mp4" type="video/mp4"/>
          <source src="video/launch.webm" type="video/webm"/>
          <track kind="captions" src="video/launch.en.vtt" srclang="en" label="English" default=""/>
          <track src="video/launch.ja.vtt" srclang="ja"/>
          <p>Fallback <a href="video/launch.mp4">link</a>.</p>
        </video>
        <audio controls=""></audio>
        <p>Done.</p>
        """)
        XCTAssertEqual(s.blocks.count, 4, "fallback text is dropped, and so is a player with nothing to play")
        guard case .media(let audio) = s.blocks[1], case .media(let video) = s.blocks[2] else { return XCTFail("expected media") }
        XCTAssertEqual(audio.kind, .audio)
        XCTAssertEqual(audio.sources.map(\.url.absoluteString), ["http://book.test/audio/whale.mp3"])
        XCTAssertEqual(audio.title, "Whale song")
        XCTAssertEqual(s.anchors["a1"]?.block, 1)
        XCTAssertEqual(video.kind, .video)
        XCTAssertEqual(video.sources.map(\.type), ["video/mp4", "video/webm"])
        XCTAssertEqual(video.poster?.absoluteString, "http://book.test/img/poster.jpg")
        XCTAssertEqual(video.title, "The launch")
        XCTAssertEqual(video.tracks.map(\.kind), ["captions", "subtitles"])
        XCTAssertEqual(video.tracks.map(\.language), ["en", "ja"])
        XCTAssertEqual(video.tracks.map(\.isDefault), [true, false])
        XCTAssertEqual(video.tracks.first?.label, "English")
        XCTAssertEqual(s.blocks[3].plainText, "Done.")
    }

    func testUnclosedMediaAtTheEnd() {
        let s = section(##"<p>x</p><video src="v.mp4">"##)
        XCTAssertEqual(s.blocks.count, 2)
    }

    // MARK: Language, direction, math

    func testLanguageOnPassagesAndTheSection() {
        let s = section(##"<body lang="en" xml:lang="en-GB"><p>He said <span lang="fr">bonjour <i>mes amis</i></span> and <span xml:lang="ja">こんにちは</span>.</p><p lang="de">Guten Tag</p><p>plain</p></body>"##)
        XCTAssertEqual(s.language, "en-GB")
        XCTAssertFalse(s.isRightToLeft)
        guard case .paragraph(let r, _, _) = s.blocks[0] else { return XCTFail() }
        XCTAssertEqual(r.map(\.language), [nil, "fr", "fr", nil, "ja", nil])
        guard case .paragraph(let de, _, _) = s.blocks[1], case .paragraph(let plain, _, _) = s.blocks[2] else { return XCTFail() }
        XCTAssertEqual(de.map(\.language), ["de"])
        XCTAssertEqual(plain.map(\.language), [nil])
    }

    func testRightToLeftSection() {
        XCTAssertTrue(section(##"<body dir="rtl"><p>שלום</p></body>"##).isRightToLeft)
    }

    func testMathReadsItsSpokenText() {
        XCTAssertEqual(section(##"<p>So <math alttext="x squared plus one"><msup><mi>x</mi><mn>2</mn></msup><mo>+</mo><mn>1</mn></math> holds.</p>"##).blocks.first?.plainText,
                       "So x squared plus one holds.")
        XCTAssertEqual(section("<p><math><mi>a</mi><mo>=</mo><mi>b</mi><annotation encoding=\"application/x-tex\">a=b</annotation></math></p>").blocks.first?.plainText,
                       "a=b", "without spoken text the symbols are read; the TeX source is not repeated")
    }
}
