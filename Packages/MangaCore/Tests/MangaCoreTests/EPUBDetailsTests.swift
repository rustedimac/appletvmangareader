import XCTest
@testable import MangaCore

/// What an EPUB 3 package says about itself (`EPUBDetails`) and its
/// recorded narration (`MediaOverlay`). The books are written out by the
/// test, shaped like the W3C EPUB 3 test books (`w3c/epub-tests`).
final class EPUBDetailsTests: XCTestCase {
    var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("epub3-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    func write(_ path: String, _ text: String) {
        let url = folder.appendingPathComponent(path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url)
    }

    func page(_ body: String, head: String = "") -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
        <head><title>t</title>\(head)</head><body>\(body)</body></html>
        """
    }

    /// Writes a book with pages `p1.xhtml`… under `EPUB/` and opens it.
    func package(metadata: String = "", manifestExtra: String = "", spineAttributes: String = "",
                 itemrefs: [String], itemAttributes: [Int: String] = [:], guide: String = "",
                 version: String = "3.0") throws -> EPUBPackage {
        write("META-INF/container.xml", """
        <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
        <rootfiles><rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """)
        var items = ""
        var refs = ""
        for (i, attributes) in itemrefs.enumerated() {
            let n = i + 1
            if !FileManager.default.fileExists(atPath: folder.appendingPathComponent("EPUB/p\(n).xhtml").path) {
                write("EPUB/p\(n).xhtml", page("<p id=\"s\(n)\">Page \(n) has some words to read.</p>"))
            }
            items += "<item id=\"p\(n)\" href=\"p\(n).xhtml\" media-type=\"application/xhtml+xml\" \(itemAttributes[n] ?? "")/>\n"
            refs += "<itemref idref=\"p\(n)\" \(attributes)/>\n"
        }
        write("EPUB/package.opf", """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="\(version)" unique-identifier="pub-id">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:identifier id="pub-id">urn:uuid:1234</dc:identifier><dc:title>Test</dc:title><dc:language>en</dc:language>
        \(metadata)
        </metadata>
        <manifest>
        \(items)<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
        \(manifestExtra)
        </manifest>
        <spine \(spineAttributes)>
        \(refs)</spine>
        \(guide)
        </package>
        """)
        if !FileManager.default.fileExists(atPath: folder.appendingPathComponent("EPUB/nav.xhtml").path) {
            write("EPUB/nav.xhtml", page("<nav epub:type=\"toc\"><ol><li><a href=\"p1.xhtml\">One</a></li></ol></nav>"))
        }
        return try EPUBPackage(folder: folder)
    }

    // MARK: Direction

    func testPageProgression() throws {
        XCTAssertEqual(try package(itemrefs: [""]).details.pageProgression, .unspecified)
        XCTAssertEqual(try package(spineAttributes: "page-progression-direction=\"rtl\"", itemrefs: [""]).details.pageProgression, .rightToLeft)
        XCTAssertEqual(try package(spineAttributes: "page-progression-direction=\"ltr\"", itemrefs: [""]).details.pageProgression, .leftToRight)
        XCTAssertEqual(try package(spineAttributes: "page-progression-direction=\"default\"", itemrefs: [""]).details.pageProgression, .unspecified)
    }

    func testPrimaryWritingModeFromOlderJapaneseBooks() throws {
        let d = try package(metadata: "<meta name=\"primary-writing-mode\" content=\"vertical-rl\"/>", itemrefs: [""]).details
        XCTAssertEqual(d.writingMode, .verticalRightToLeft)
        XCTAssertEqual(d.pageProgression, .rightToLeft, "vertical right-to-left text turns pages right to left")
        XCTAssertNil(try package(itemrefs: [""]).details.writingMode)
    }

    // MARK: Fixed layout

    func testReflowableByDefault() throws {
        let d = try package(itemrefs: ["", ""]).details
        XCTAssertEqual(d.layout, .reflowable)
        XCTAssertFalse(d.hasFixedPages)
        XCTAssertFalse(d.isFixedLayout)
        XCTAssertEqual(d.version, "3.0")
        XCTAssertEqual(d.identifier, "urn:uuid:1234")
    }

    func testFixedLayoutWithSpreadsAndPageSides() throws {
        let p = try package(metadata: """
            <meta property="rendition:layout">pre-paginated</meta>
            <meta property="rendition:spread">landscape</meta>
            <meta property="rendition:orientation">portrait</meta>
            """, itemrefs: ["properties=\"rendition:page-spread-center\"", "properties=\"page-spread-left\"",
                            "properties=\"page-spread-right rendition:spread-none\"", ""])
        let d = p.details
        XCTAssertEqual(d.layout, .fixed)
        XCTAssertTrue(d.isFixedLayout)
        XCTAssertEqual(d.spread, .landscape)
        XCTAssertEqual(d.orientation, .portrait)
        XCTAssertEqual(d.spine.map(\.side), [.center, .left, .right, nil])
        XCTAssertEqual(d.spine.map(\.spread), [.landscape, .landscape, EPUBDetails.Spread.none, .landscape])
    }

    func testSpineItemsOverrideTheBookLayout() throws {
        let mixed = try package(metadata: "<meta property=\"rendition:layout\">pre-paginated</meta>",
                                itemrefs: ["", "properties=\"rendition:layout-reflowable\""]).details
        XCTAssertEqual(mixed.spine.map(\.layout), [.fixed, .reflowable])
        XCTAssertTrue(mixed.hasFixedPages)
        XCTAssertFalse(mixed.isFixedLayout)

        let onePlate = try package(itemrefs: ["", "properties=\"rendition:layout-pre-paginated\""]).details
        XCTAssertEqual(onePlate.layout, .reflowable)
        XCTAssertEqual(onePlate.spine.map(\.layout), [.reflowable, .fixed])
    }

    func testOlderFixedLayoutSwitches() throws {
        XCTAssertEqual(try package(metadata: "<meta name=\"fixed-layout\" content=\"true\"/>", itemrefs: [""], version: "2.0").details.layout, .fixed)
        write("META-INF/com.apple.ibooks.display-options.xml", """
        <display_options><platform name="*"><option name="fixed-layout">true</option></platform></display_options>
        """)
        XCTAssertEqual(try package(itemrefs: [""]).details.layout, .fixed)
    }

    func testFixedPageSize() throws {
        write("EPUB/p1.xhtml", page("<p>x</p>", head: "<meta name=\"viewport\" content=\"width=1200, height=1600\"/>"))
        write("EPUB/p2.xhtml", page("<p>x</p>", head: "<meta name=\"viewport\" content=\"width=800px;height=600px\"/>"))
        let p = try package(itemrefs: ["", "", ""])
        XCTAssertEqual(p.pageSize(ofSection: 0)?.width, 1200)
        XCTAssertEqual(p.pageSize(ofSection: 0)?.height, 1600)
        XCTAssertEqual(p.pageSize(ofSection: 1)?.width, 800)
        XCTAssertEqual(p.pageSize(ofSection: 1)?.height, 600)
        XCTAssertNil(p.pageSize(ofSection: 2), "a page that doesn't say")
        XCTAssertNil(p.pageSize(ofSection: 9))
        let svg = EPUBPackage.pageSize(in: "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 1000 1500\"></svg>")
        XCTAssertEqual(svg?.width, 1000)
        XCTAssertEqual(svg?.height, 1500)
    }

    // MARK: Reading order

    func testNonLinearItemsStayOutOfTheReadingOrder() throws {
        let p = try package(itemrefs: ["", "linear=\"no\"", "linear=\"yes\""])
        XCTAssertEqual(p.sections.count, 3, "section numbers still count every spine item")
        XCTAssertEqual(p.details.spine.map(\.isLinear), [true, false, true])
        XCTAssertEqual(p.details.readingOrder, [0, 2])
    }

    func testSpineStaysInStepWhenAnItemIsNotReadable() throws {
        // A spine item that isn't a page (dropped from `sections`) must not
        // shift the settings of the pages after it.
        write("EPUB/data.bin", "x")
        write("META-INF/container.xml", """
        <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
        <rootfiles><rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """)
        write("EPUB/p1.xhtml", page("<p>One</p>"))
        write("EPUB/p2.xhtml", page("<p>Two</p>"))
        write("EPUB/package.opf", """
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>T</dc:title></metadata>
        <manifest>
        <item id="a" href="p1.xhtml" media-type="application/xhtml+xml"/>
        <item id="b" href="data.bin" media-type="application/octet-stream"/>
        <item id="c" href="p2.xhtml" media-type="application/xhtml+xml"/>
        </manifest>
        <spine><itemref idref="a"/><itemref idref="b" linear="no"/><itemref idref="missing"/><itemref idref="c" properties="page-spread-left"/></spine>
        </package>
        """)
        let p = try EPUBPackage(folder: folder)
        XCTAssertEqual(p.sections.count, 2)
        XCTAssertEqual(p.details.spine.count, 2)
        XCTAssertEqual(p.details.spine.map(\.isLinear), [true, true])
        XCTAssertEqual(p.details.spine.map(\.side), [nil, .left])
    }

    func testForeignSpineItemUsesItsFallback() throws {
        // W3C pub-foreign_json-spine: a JSON spine item falling back to a page.
        write("EPUB/moby.json", "{}")
        write("EPUB/loop.bin", "x")
        let p = try package(manifestExtra: """
            <item id="data" href="moby.json" media-type="application/json" fallback="p2"/>
            <item id="loop" href="loop.bin" media-type="application/octet-stream" fallback="loop"/>
            """, itemrefs: ["", "linear=\"no\""])
        // Rewrite the spine to point at the foreign items.
        let opf = folder.appendingPathComponent("EPUB/package.opf")
        var text = try String(contentsOf: opf, encoding: .utf8)
        text = text.replacingOccurrences(of: "<itemref idref=\"p2\" linear=\"no\"/>",
                                         with: "<itemref idref=\"loop\"/><itemref idref=\"data\" linear=\"no\"/>")
        try Data(text.utf8).write(to: opf)
        let book = try EPUBPackage(folder: folder)
        XCTAssertEqual(p.sections.count, 2)
        XCTAssertEqual(book.sections.map(\.url.lastPathComponent), ["p1.xhtml", "p2.xhtml"])
        XCTAssertEqual(book.details.spine.map(\.isLinear), [true, false], "the fallback keeps the spine item's own settings")
    }

    // MARK: Landmarks and print pages

    func testLandmarksAndPageList() throws {
        write("EPUB/nav.xhtml", page("""
        <nav epub:type="toc"><ol><li><a href="p1.xhtml">One</a></li><li><a href="p2.xhtml">Two</a></li></ol></nav>
        <nav epub:type="landmarks" hidden=""><ol>
          <li><a epub:type="cover" href="p1.xhtml">Cover</a></li>
          <li><a epub:type="bodymatter" href="p2.xhtml#start">Start  of
             Content</a></li>
          <li><a epub:type="toc" href="nav.xhtml">Not in the spine</a></li>
        </ol></nav>
        <nav epub:type="page-list"><ol>
          <li><a href="p1.xhtml#pg1">i</a></li>
          <li><a href="p2.xhtml#pg2">1</a></li>
          <li><a href="p2.xhtml#pg3">2</a></li>
          <li><a href="p3.xhtml">3</a></li>
        </ol></nav>
        """))
        let p = try package(itemrefs: ["", "", ""])
        let d = p.details
        XCTAssertEqual(p.toc.map(\.title), ["One", "Two"], "the contents list is unchanged")
        XCTAssertEqual(d.landmarks.map(\.type), ["cover", "bodymatter"])
        XCTAssertEqual(d.landmarks.map(\.title), ["Cover", "Start of Content"])
        XCTAssertEqual(d.startOfText?.section, 1)
        XCTAssertEqual(d.startOfText?.anchor, "start")
        XCTAssertEqual(d.pageList.map(\.label), ["i", "1", "2", "3"])
        XCTAssertEqual(d.pageList.map(\.section), [0, 1, 1, 2])

        XCTAssertEqual(d.printPage(section: 0), "i")
        XCTAssertEqual(d.printPage(section: 1), "2", "without a place in the section: its last page")
        XCTAssertEqual(d.printPage(section: 1, anchorsSoFar: []), "i", "before the section's first page mark")
        XCTAssertEqual(d.printPage(section: 1, anchorsSoFar: ["pg2"]), "1")
        XCTAssertEqual(d.printPage(section: 1, anchorsSoFar: ["pg2", "pg3"]), "2")
        XCTAssertEqual(d.printPage(section: 2), "3")

        XCTAssertEqual(d.pageNumber(" I ")?.section, 0)
        XCTAssertEqual(d.pageNumber("2")?.anchor, "pg3")
        XCTAssertNil(d.pageNumber("4"))

        var manifest = p.manifest
        XCTAssertEqual(manifest.landmarkEntries.map(\.title), ["Start of Text"], "Contents already lists the cover's page")
        manifest.toc.removeFirst()
        XCTAssertEqual(manifest.landmarkEntries, [BookTOCEntry(title: "Cover", section: 0),
                                                  BookTOCEntry(title: "Start of Text", section: 1, anchor: "start")])
    }

    func testEPUB2GuideGivesLandmarks() throws {
        let d = try package(itemrefs: ["", ""], guide: """
            <guide><reference type="cover" title="Cover" href="p1.xhtml"/><reference type="text" title="Start" href="p2.xhtml#a"/></guide>
            """, version: "2.0").details
        XCTAssertEqual(d.landmarks.map(\.type), ["cover", "text"])
        XCTAssertEqual(d.startOfText?.section, 1)
        XCTAssertEqual(d.startOfText?.anchor, "a")
        XCTAssertNil(d.printPage(section: 0))
    }

    // MARK: Cover, fonts, flags, protection

    func testCoverFontsAndContentFlags() throws {
        write("EPUB/img/cover.jpg", "jpg")
        write("EPUB/fonts/Body.otf", "otf")
        write("EPUB/fonts/Head.woff2", "woff")
        let d = try package(manifestExtra: """
            <item id="cov" href="img/cover.jpg" media-type="image/jpeg" properties="cover-image"/>
            <item id="f1" href="fonts/Body.otf" media-type="font/otf"/>
            <item id="f2" href="fonts/Head.woff2" media-type="application/octet-stream"/>
            <item id="out" href="../../outside.otf" media-type="font/otf"/>
            """, itemrefs: ["", "", ""], itemAttributes: [1: "properties=\"scripted\"", 2: "properties=\"mathml svg\""]).details
        XCTAssertEqual(d.coverImage?.lastPathComponent, "cover.jpg")
        XCTAssertEqual(d.fonts.map(\.lastPathComponent), ["Body.otf", "Head.woff2"], "files outside the book are dropped")
        XCTAssertEqual(d.spine.map(\.isScripted), [true, false, false])
        XCTAssertEqual(d.spine.map(\.hasMathML), [false, true, false])
        XCTAssertEqual(d.spine.map(\.hasSVG), [false, true, false])
    }

    func testEPUB2CoverMeta() throws {
        write("EPUB/c.png", "png")
        let d = try package(metadata: "<meta name=\"cover\" content=\"cov\"/>",
                            manifestExtra: "<item id=\"cov\" href=\"c.png\" media-type=\"image/png\"/>", itemrefs: [""]).details
        XCTAssertEqual(d.coverImage?.lastPathComponent, "c.png")
    }

    func testObfuscatedFontsAreNotDRM() throws {
        write("EPUB/fonts/Body.otf", "otf")
        write("META-INF/encryption.xml", """
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
        <enc:EncryptedData><enc:EncryptionMethod Algorithm="http://www.idpf.org/2008/embedding"/>
        <enc:CipherData><enc:CipherReference URI="EPUB/fonts/Body.otf"/></enc:CipherData></enc:EncryptedData>
        </encryption>
        """)
        let d = try package(itemrefs: [""]).details
        XCTAssertEqual(d.encrypted.count, 1)
        XCTAssertEqual(d.encrypted.keys.first?.lastPathComponent, "Body.otf")
        XCTAssertFalse(d.hasDRM)
    }

    /// Adobe's older font algorithm isn't DRM either.
    func testAdobesObfuscatedFontsAreNotDRM() throws {
        write("META-INF/encryption.xml", """
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
        <enc:EncryptedData><enc:EncryptionMethod Algorithm="http://ns.adobe.com/pdf/enc#RC"/>
        <enc:CipherData><enc:CipherReference URI="EPUB/fonts/Body.otf"/></enc:CipherData></enc:EncryptedData>
        </encryption>
        """)
        XCTAssertFalse(try package(itemrefs: [""]).details.hasDRM)
    }

    func testACopyProtectedBookSaysSo() {
        write("META-INF/encryption.xml", """
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
        <enc:EncryptedData><enc:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes256-cbc"/>
        <enc:CipherData><enc:CipherReference URI="EPUB/p1.xhtml"/></enc:CipherData></enc:EncryptedData>
        </encryption>
        """)
        XCTAssertThrowsError(try package(itemrefs: [""])) { error in
            XCTAssertEqual(error as? BookImportError, .copyProtected)
        }
    }

    func testAccessibilityMetadata() throws {
        let d = try package(metadata: """
            <meta property="schema:accessMode">textual</meta>
            <meta property="schema:accessMode">visual</meta>
            <meta property="schema:accessModeSufficient">textual</meta>
            <meta property="schema:accessibilityFeature">alternativeText</meta>
            <meta property="schema:accessibilityHazard">none</meta>
            <meta property="schema:accessibilitySummary"> Pictures are described. </meta>
            <link rel="dcterms:conformsTo" href="http://www.idpf.org/epub/a11y/accessibility-20170105.html#wcag-aa"/>
            """, itemrefs: [""]).details
        XCTAssertEqual(d.accessibility.accessModes, ["textual", "visual"])
        XCTAssertEqual(d.accessibility.accessModesSufficient, ["textual"])
        XCTAssertEqual(d.accessibility.features, ["alternativeText"])
        XCTAssertEqual(d.accessibility.hazards, ["none"])
        XCTAssertEqual(d.accessibility.summary, "Pictures are described.")
        XCTAssertEqual(d.accessibility.conformsTo.count, 1)
        XCTAssertFalse(d.accessibility.isEmpty)
        XCTAssertTrue(try package(itemrefs: [""]).details.accessibility.isEmpty)
    }

    // MARK: Narration (media overlays)

    func testMediaOverlay() throws {
        write("EPUB/mo/p2.smil", """
        <smil xmlns="http://www.w3.org/ns/SMIL" xmlns:epub="http://www.idpf.org/2007/ops" version="3.0"><body>
        <seq epub:textref="../p2.xhtml">
          <par id="w1"><text src="../p2.xhtml#w1"/><audio src="../audio/a.mp4" clipBegin="0:00:29.268" clipEnd="0:00:29.441"/></par>
          <par id="w2"><text src="../p2.xhtml#w2"/><audio src="../audio/a.mp4" clipBegin="29.441s" clipEnd="30.5s"/></par>
          <seq epub:type="footnote">
            <par><text src="../p2.xhtml#fn1"/><audio src="../audio/b.mp4" clipEnd="2500ms"/></par>
          </seq>
          <par epub:type="pagebreak"><text src="../p2.xhtml#pg2"/><audio src="../audio/b.mp4" clipBegin="2.5"/></par>
          <par><text src="../p2.xhtml#tts"/></par>
          <par><audio src="../audio/b.mp4"/></par>
          <par><text src="../../../outside.xhtml#x"/><audio src="../audio/b.mp4"/></par>
        </seq></body></smil>
        """)
        let p = try package(metadata: """
            <meta property="media:duration" refines="#smil2">0:00:04.5</meta>
            <meta property="media:duration">00:00:04.500</meta>
            <meta property="media:active-class">-epub-media-overlay-active</meta>
            <meta property="media:playback-active-class">playing</meta>
            """, manifestExtra: """
            <item id="smil2" href="mo/p2.smil" media-type="application/smil+xml"/>
            <item id="a" href="audio/a.mp4" media-type="audio/mp4"/>
            """, itemrefs: ["", ""], itemAttributes: [2: "media-overlay=\"smil2\""])
        let d = p.details
        XCTAssertTrue(d.hasNarration)
        XCTAssertNil(d.spine[0].mediaOverlay)
        XCTAssertEqual(d.spine[1].mediaOverlay?.lastPathComponent, "p2.smil")
        XCTAssertEqual(d.spine[1].narrationDuration, 4.5)
        XCTAssertEqual(d.narrationDuration, 4.5)
        XCTAssertEqual(d.narrationActiveClass, "-epub-media-overlay-active")
        XCTAssertEqual(d.narrationPlaybackClass, "playing")

        XCTAssertNil(p.mediaOverlay(forSection: 0))
        let overlay = try XCTUnwrap(p.mediaOverlay(forSection: 1))
        XCTAssertEqual(overlay.clips.count, 5, "clips without text, or pointing outside the book, are dropped")
        XCTAssertEqual(overlay.clips.map(\.textAnchor), ["w1", "w2", "fn1", "pg2", "tts"])
        XCTAssertEqual(overlay.clips[0].textURL.lastPathComponent, "p2.xhtml")
        XCTAssertEqual(overlay.clips[0].audioURL?.lastPathComponent, "a.mp4")
        XCTAssertEqual(overlay.clips[0].begin, 29.268, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(overlay.clips[0].end), 29.441, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(overlay.clips[1].end), 30.5, accuracy: 0.0001)
        XCTAssertEqual(overlay.clips[2].begin, 0)
        XCTAssertEqual(overlay.clips[2].end, 2.5)
        XCTAssertTrue(overlay.clips[2].isSkippable, "a clip inside a footnote seq")
        XCTAssertEqual(overlay.clips[3].begin, 2.5)
        XCTAssertNil(overlay.clips[3].end, "plays to the end of the file")
        XCTAssertTrue(overlay.clips[3].isSkippable)
        XCTAssertFalse(overlay.clips[0].isSkippable)
        XCTAssertNil(overlay.clips[4].audioURL, "text with no audio is left to text-to-speech")
        XCTAssertEqual(overlay.audioFiles.map(\.lastPathComponent), ["a.mp4", "b.mp4"])
        XCTAssertNil(overlay.duration, "one clip has no end")

        XCTAssertEqual(overlay.clipIndex(forAnchor: "w2"), 1)
        XCTAssertNil(overlay.clipIndex(forAnchor: "nope"))
        let a = try XCTUnwrap(overlay.clips[0].audioURL)
        XCTAssertEqual(overlay.clipIndex(at: 29.3, in: a), 0)
        XCTAssertEqual(overlay.clipIndex(at: 29.441, in: a), 1)
        XCTAssertNil(overlay.clipIndex(at: 5, in: a))
        let b = try XCTUnwrap(overlay.clips[3].audioURL)
        XCTAssertEqual(overlay.clipIndex(at: 100, in: b), 3)
    }

    /// The W3C test book `mol-timing-synchronization` (w3c/epub-tests,
    /// shortened: fewer spans and clips, one extra paragraph clip and two
    /// broken ones added). Copyright W3C, W3C Software and Document License,
    /// https://www.w3.org/Consortium/Legal/copyright-software. Text from
    /// Moby-Dick (public domain). Word and sentence clips become Read
    /// Aloud's pieces, placed in the section's spoken text.
    func testNarrationPieces() throws {
        write("EPUB/p2.xhtml", page("""
        <section id="mobyexcerpt"><p>
          <span id="c01w00001">Call</span>
          <span id="c01w00002">me</span>
          <span id="c01w00003">Ishmael.</span>
          <span id="c01s0003">It is a way I have of driving off the spleen and regulating the circulation.</span>
        </p>
        <p id="c01p0002">There now is your insular city of the Manhattoes.</p></section>
        """))
        write("EPUB/mo/p2.smil", """
        <smil xmlns="http://www.w3.org/ns/SMIL" version="3.0"><body><seq>
          <par id="word1"><text src="../p2.xhtml#c01w00001"/><audio src="../audio/m.mp4" clipBegin="0:00:29.268" clipEnd="0:00:29.441"/></par>
          <par id="word3"><text src="../p2.xhtml#c01w00003"/><audio src="../audio/m.mp4" clipBegin="0:00:29.640" clipEnd="0:00:30.397"/></par>
          <par id="sentence3"><text src="../p2.xhtml#c01s0003"/><audio src="../audio/m.mp4" clipBegin="0:00:44.783" clipEnd="0:00:50.450"/></par>
          <par id="para2"><text src="../p2.xhtml#c01p0002"/><audio src="../audio/m.mp4" clipBegin="0:00:50.450"/></par>
          <par id="elsewhere"><text src="../p1.xhtml#s1"/><audio src="../audio/m.mp4"/></par>
          <par id="missing"><text src="../p2.xhtml#nope"/><audio src="../audio/m.mp4"/></par>
        </seq></body></smil>
        """)
        let p = try package(manifestExtra: """
            <item id="smil2" href="mo/p2.smil" media-type="application/smil+xml"/>
            """, itemrefs: ["", ""], itemAttributes: [2: "media-overlay=\"smil2\""])
        XCTAssertNil(try p.section(0).narration)
        let section = try p.section(1)
        let overlay = try XCTUnwrap(section.narration)
        XCTAssertEqual(overlay.clips.map(\.id), ["word1", "word3", "sentence3", "para2", "missing"],
                       "a clip reading another page isn't this section's")
        let pieces = ReadAloudText.narration(overlay, in: section)
        XCTAssertEqual(pieces.map(\.sentence.text), [
            "Call", "Ishmael.", "It is a way I have of driving off the spleen and regulating the circulation.",
            "There now is your insular city of the Manhattoes.", "",
        ])
        let text = ReadAloudText.spokenBlocks(section.blocks).compactMap { $0 }.map(ReadAloudText.compact).joined()
        for (sentence, _) in pieces.prefix(4) {
            XCTAssertEqual(ReadAloudText.offset(of: ReadAloudText.compact(sentence.text), ordinal: 0, in: text), sentence.start,
                           "\(sentence.text) starts where the text has it")
        }
        XCTAssertEqual(pieces[4].sentence.start, pieces[3].sentence.start, "a missing element keeps the place")
    }

    func testClockValues() {
        XCTAssertEqual(SMILClock.seconds("0:00:29.268")!, 29.268, accuracy: 0.0001)
        XCTAssertEqual(SMILClock.seconds("1:02:03.5"), 3723.5)
        XCTAssertEqual(SMILClock.seconds("02:03"), 123)
        XCTAssertEqual(SMILClock.seconds("12.5s"), 12.5)
        XCTAssertEqual(SMILClock.seconds("250ms"), 0.25)
        XCTAssertEqual(SMILClock.seconds("2min"), 120)
        XCTAssertEqual(SMILClock.seconds("1.5h"), 5400)
        XCTAssertEqual(SMILClock.seconds(" 7 "), 7)
        XCTAssertNil(SMILClock.seconds(""))
        XCTAssertNil(SMILClock.seconds("soon"))
        XCTAssertNil(SMILClock.seconds("-3s"))
        XCTAssertNil(SMILClock.seconds("1:2:3:4"))
        XCTAssertNil(SMILClock.seconds("inf"))
        XCTAssertNil(SMILClock.seconds("0:nan"))
        XCTAssertNil(SMILClock.seconds("1e400s"))
    }

    // MARK: Pages for the web engine (BookDocument)

    func testDocumentIsTheSpineItemsOwnFile() throws {
        let book = try package(manifestExtra: #"<item id="pic" href="img/plate.jpg" media-type="image/jpeg"/>"#,
                               itemrefs: ["", ""])
        let doc = try book.document(1)
        XCTAssertEqual(doc.section, 1)
        guard case .file(let url, let root) = doc.source else { return XCTFail("file") }
        XCTAssertEqual(url.lastPathComponent, "p2.xhtml")
        XCTAssertEqual(root.standardizedFileURL, folder.standardizedFileURL)
        XCTAssertThrowsError(try book.document(5))
    }

    func testTappedLinksFindTheirSection() throws {
        let book = try package(itemrefs: ["", "", ""])
        let paths = book.manifest.sectionPaths
        XCTAssertEqual(paths, ["EPUB/p1.xhtml", "EPUB/p2.xhtml", "EPUB/p3.xhtml"])
        func tap(_ href: String, _ address: String?, note: Bool = false) -> BookLink? {
            BookLink.tapped(href: href, address: address.flatMap(URL.init(string:)), isNote: note, section: 0,
                            sectionPaths: paths)
        }
        XCTAssertEqual(tap("#fn%201", "atobook://book/EPUB/p1.xhtml#fn%201", note: true),
                       BookLink(.place(section: nil, anchor: "fn 1"), isNote: true))
        XCTAssertEqual(tap("p3.xhtml#s3", "atobook://book/EPUB/p3.xhtml#s3"), BookLink(.place(section: 2, anchor: "s3")))
        XCTAssertEqual(tap("p1.xhtml", "atobook://book/EPUB/p1.xhtml"), BookLink(.place(section: nil, anchor: nil)))
        XCTAssertEqual(tap("https://example.org", "https://example.org"), BookLink(.web(URL(string: "https://example.org")!)))
        XCTAssertNil(tap("style.css", "atobook://book/EPUB/style.css"))
        XCTAssertEqual(BookLink.tapped(href: "", address: nil, kavitaPage: 4, kavitaPart: "", isNote: false, section: 0,
                                       sectionPaths: []), BookLink(.place(section: 4, anchor: nil)))
    }

    func testNoteTextIsTheNoteOrItsParagraph() {
        let section = HTMLBookParser().parse("""
        <p id="a">Text<a epub:type="noteref" href="#n1">1</a>.</p>
        <aside epub:type="footnote" id="n1"><p>The note itself.</p></aside>
        """)
        XCTAssertEqual(section.noteText("n1"), "The note itself.")
        XCTAssertEqual(section.noteText("a"), "Text1.")
        XCTAssertNil(section.noteText("missing"))
    }

    func testPlainTextBecomesEscapedParagraphs() {
        let doc = BookDocument.plainText("One <b> & two.\n\nRoses are red\nViolets blue\n\n***", section: 3,
                                         base: URL(fileURLWithPath: "/tmp"))
        guard case .html(let html, _) = doc.source else { return XCTFail("html") }
        XCTAssertTrue(html.contains("<p>One &lt;b&gt; &amp; two.</p>"))
        XCTAssertTrue(html.contains("<p>Roses are red<br/>Violets blue</p>"))
        XCTAssertTrue(html.contains("<hr/>"))
        XCTAssertEqual(doc.section, 3)
    }

    func testPictureSectionIsAPageWithTheImage() {
        let url = URL(fileURLWithPath: "/books/b/EPUB/img/a \"b\".jpg")
        let doc = BookDocument.picture(url, section: 0, root: URL(fileURLWithPath: "/books/b"))
        guard case .html(let html, let base) = doc.source else { return XCTFail("html") }
        XCTAssertTrue(html.contains(#"src="a &quot;b&quot;.jpg""#))
        XCTAssertEqual(base.path, "/books/b/EPUB/img")
    }

    /// A page's pictures come only from inside the book: not from the
    /// internet (it would learn what's being read), not from elsewhere on
    /// the device, and not from a sibling folder whose name starts the same.
    func testImagesStayInsideTheBook() throws {
        write("EPUB/p1.xhtml", page("""
        <p>Words enough to make this a text page and not a picture page.</p>
        <img src="pic.png"/><img src="https://tracker.example/pixel.gif"/>
        <img src="file:///etc/hosts"/><img src="../../\(folder.lastPathComponent)-other/x.png"/>
        """))
        let book = try package(itemrefs: [""])
        let images = try book.section(0).blocks.compactMap { block -> URL? in
            if case .image(let url, _) = block { return url }
            return nil
        }
        XCTAssertEqual(images.map(\.lastPathComponent), ["pic.png"])
        XCTAssertFalse(EPUBPackage.isInside(URL(fileURLWithPath: folder.path + "-other/x.png"), folder))
        XCTAssertTrue(EPUBPackage.isInside(folder.appendingPathComponent("EPUB/pic.png"), folder))
    }
}
