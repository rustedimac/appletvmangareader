import AVFoundation
import Foundation
import MangaCore

/// A small public-domain book for UI tests of the book reader: the opening
/// of Lewis Carroll's "Alice's Adventures in Wonderland" (1865) as two
/// EPUB-style chapters (volumes), the first split into three sections with
/// a table of contents. Launch with `-uiTesting -readerDemo -readerBook`.
/// `-readerBookLong` makes the first section a long chapter (its text
/// repeated), the size the open-time budget is measured on.
///
/// `-readerBookJapanese` swaps Part One's text for the opening of Natsume
/// Sōseki's "I Am a Cat" (吾輩は猫である, 1905, public domain; text as on
/// Aozora Bunko), with no declared language, for the fonts-per-language
/// checks (the reader tells it's Japanese from the text). It declares
/// right-to-left pages, for Book Direction's Automatic.
///
/// `-readerBookNarration` swaps the third section for the opening of
/// Herman Melville's "Moby-Dick" (1851, public domain) with recorded
/// narration timed word by word and sentence by sentence, as in the W3C
/// test book `mol-timing-synchronization`, and an audio player on the page.
/// The recording is code-made silence (a test pattern).
///
/// `-readerBookVertical` (with `-readerBookJapanese`) sets the same opening
/// vertically, as a Japanese EPUB does: the page's style says
/// `writing-mode: vertical-rl`, the text keeps Aozora Bunko's ruby readings,
/// and Aozora's colophon line has its two-digit numbers set upright
/// (`text-combine-upright`, tate-chu-yoko). Like a Kavita book it declares
/// no page direction: Book Writing's Automatic finds the vertical style.
///
/// `-readerBookStyled` gives the page a stylesheet of its own (a centered
/// heading, centered, indented, wide-set paragraphs in a typewriter face),
/// for Publisher Styles on iPhone and iPad.
///
/// `-readerBookSmallCaps` sets the first section's paragraphs in small
/// capitals (Word by Word finding its place on Apple TV).
///
/// `-readerBookFixed` makes Part One a fixed-layout book: each section is
/// one 600 × 800 page, the first a right-hand cover that stands alone,
/// so in landscape sections 2 and 3 show side by side as a spread.
///
/// `-readerBookRightToLeft` sets the first section right to left
/// (`<html dir="rtl">`), as Arabic and Hebrew books are: made-up Arabic
/// sentences over several pages. With `-readerBookFixed` the text stays
/// Alice's and only the page says right to left.
///
/// `-readerBookPrintPages` gives Part One landmarks (the first section is
/// the cover, the text starts at the second) and print page numbers.
///
/// `-readerBookNoCharset` hands the pages over as `.html` files that don't
/// name their encoding (iPhone and iPad).
///
/// `-readerPageFaults book.2=fail1` makes the text of Part One's third
/// section fail to load once: its page on Apple TV; on iPhone and iPad what
/// Read Aloud and Word by Word read (the page still shows).
/// `book.2.page=fail1` is the page there. `-readerStartChapter 2` opens
/// Part Two.
struct DemoBookServer: MangaServer, BookProviding {
    let config = ServerConfig(id: UUID(uuidString: "00000000-0000-0000-0000-00000000B00C")!,
                              kind: .kavita, name: "Demo Books", baseURL: URL(string: "demo://books")!)

    static let seriesRef = SeriesRef(serverID: UUID(uuidString: "00000000-0000-0000-0000-00000000B00C")!, seriesID: "alice")
    static let series = SeriesSummary(ref: seriesRef, title: "Alice's Adventures in Wonderland", coverURL: nil,
                                      format: .epub)

    static let chapters: [Chapter] = [
        Chapter(id: "alice-1", seriesRef: seriesRef, title: "Part One", number: 1, pageCount: sections.count,
                format: .epub),
        Chapter(id: "alice-2", seriesRef: seriesRef, title: "Part Two", number: 2, pageCount: 1, format: .text),
    ]

    static let sections: [String] = [
        """
        <div class="body"><h1 id="ch1">Chapter I. Down the Rabbit-Hole</h1>
        <p>Alice was beginning to get very tired of sitting by her sister on the bank, and of having nothing to do: once or twice she had peeped into the book her sister was reading, but it had no pictures or conversations in it, &ldquo;and what is the use of a book,&rdquo; thought Alice &ldquo;without pictures or conversations?&rdquo;</p>
        <p>So she was considering in her own mind (as well as she could, for the hot day made her feel very sleepy and stupid), whether the pleasure of making a daisy-chain would be worth the trouble of getting up and picking the daisies, when suddenly a White Rabbit with pink eyes ran close by her.</p>
        <p>There was nothing so <i>very</i> remarkable in that; nor did Alice think it so <i>very</i> much out of the way to hear the Rabbit say to itself, &ldquo;Oh dear! Oh dear! I shall be late!&rdquo; (when she thought it over afterwards, it occurred to her that she ought to have wondered at this, but at the time it all seemed quite natural); but when the Rabbit actually <i>took a watch out of its waistcoat-pocket</i>, and looked at it, and then hurried on, Alice started to her feet, for it flashed across her mind that she had never before seen a rabbit with either a waistcoat-pocket, or a watch to take out of it, and burning with curiosity, she ran across the field after it, and fortunately was just in time to see it pop down a large rabbit-hole under the hedge.</p>
        <p>In another moment down went Alice after it, never once considering how in the world she was to get out again.</p>
        <p>The rabbit-hole went straight on like a tunnel for some way, and then dipped suddenly down, so suddenly that Alice had not a moment to think about stopping herself before she found herself falling down a very deep well.</p>
        <p>Either the well was very deep, or she fell very slowly, for she had plenty of time as she went down to look about her and to wonder what was going to happen next. First, she tried to look down and make out what she was coming to, but it was too dark to see anything; then she looked at the sides of the well, and noticed that they were filled with cupboards and book-shelves; here and there she saw maps and pictures hung upon pegs. She took down a jar from one of the shelves as she passed; it was labelled &ldquo;ORANGE MARMALADE&rdquo;, but to her great disappointment it was empty: she did not like to drop the jar for fear of killing somebody underneath, so managed to put it into one of the cupboards as she fell past it.</p>
        <p>&ldquo;Well!&rdquo; thought Alice to herself, &ldquo;after such a fall as this, I shall think nothing of tumbling down stairs! How brave they&rsquo;ll all think me at home! Why, I wouldn&rsquo;t say anything about it, even if I fell off the top of the house!&rdquo; (Which was very likely true.)</p>
        <p>Down, down, down. Would the fall <i>never</i> come to an end? &ldquo;I wonder how many miles I&rsquo;ve fallen by this time?&rdquo; she said aloud. &ldquo;I must be getting somewhere near the centre of the earth. Let me see: that would be four thousand miles down, I think&mdash;&rdquo; (for, you see, Alice had learnt several things of this sort in her lessons in the schoolroom, and though this was not a <i>very</i> good opportunity for showing off her knowledge, as there was no one to listen to her, still it was good practice to say it over) &ldquo;&mdash;yes, that&rsquo;s about the right distance&mdash;but then I wonder what Latitude or Longitude I&rsquo;ve got to?&rdquo; (Alice had no idea what Latitude was, or Longitude either, but thought they were nice grand words to say.)</p>
        <hr/>
        <p id="presently">Presently she began again. &ldquo;I wonder if I shall fall right <i>through</i> the earth! How funny it&rsquo;ll seem to come out among the people that walk with their heads downward! The Antipathies, I think&mdash;&rdquo; (she was rather glad there <i>was</i> no one listening, this time, as it didn&rsquo;t sound at all the right word) &ldquo;&mdash;but I shall have to ask them what the name of the country is, you know. Please, Ma&rsquo;am, is this New Zealand or Australia?&rdquo; (and she tried to curtsey as she spoke&mdash;fancy <i>curtseying</i> as you&rsquo;re falling through the air! Do you think you could manage it?) &ldquo;And what an ignorant little girl she&rsquo;ll think me for asking! No, it&rsquo;ll never do to ask: perhaps I shall see it written up somewhere.&rdquo;</p>
        </div>
        """,
        """
        <div class="body"><h1 id="ch2">Chapter II. The Pool of Tears</h1>
        <p>&ldquo;Curiouser and curiouser!&rdquo; cried Alice (she was so much surprised, that for the moment she quite forgot how to speak good English); &ldquo;now I&rsquo;m opening out like the largest telescope that ever was! Good-bye, feet!&rdquo; (for when she looked down at her feet, they seemed to be almost out of sight, they were getting so far off).</p>
        <p id="tears">Just then her head struck against the roof of the hall: in fact she was now more than nine feet high, and she at once took up the little golden
          key and hurried off to the garden door.</p>
        </div>
        """,
        """
        <div class="body"><h1 id="ch3">Chapter III. A Caucus-Race and a Long Tale</h1>
        <p>They were indeed a queer-looking party that assembled on the bank&mdash;the birds with draggled feathers, the animals with their fur clinging close to them, and all dripping wet, cross, and uncomfortable.</p>
        </div>
        """,
    ]

    static var japanese: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookJapanese") }

    static var vertical: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookVertical") }

    static var rightToLeft: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookRightToLeft") }

    /// One short line second, and the word for "the end" last.
    static let rightToLeftSection: String = {
        let text = String(repeating: "في الصباح فتحت ليلى النافذة ونظرت إلى الحديقة. كانت الطيور تغني فوق الشجرة الكبيرة، وكان الهواء باردا. ", count: 3)
        let paragraphs = (2...30).map { "<p>\($0). \(text)</p>" }.joined(separator: "\n")
        return "<p id=\"ch1\">\(text)</p>\n<p>قالت: صباح الخير.</p>\n\(paragraphs)\n<p>\(text)النهاية.</p>"
    }()

    /// The opening paragraphs as on Aozora Bunko (card 789), with its ruby,
    /// and the first lines of its colophon.
    static let verticalSection = """
    <div class="body"><h1 id="ch1">一</h1>
    <p><ruby>吾輩<rp>（</rp><rt>わがはい</rt><rp>）</rp></ruby>は猫である。名前はまだ無い。</p>
    <p>どこで生れたかとんと<ruby>見当<rp>（</rp><rt>けんとう</rt><rp>）</rp></ruby>がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。吾輩はここで始めて人間というものを見た。しかもあとで聞くとそれは書生という人間中で一番<ruby>獰悪<rp>（</rp><rt>どうあく</rt><rp>）</rp></ruby>な種族であったそうだ。この書生というのは時々我々を<ruby>捕<rp>（</rp><rt>つかま</rt><rp>）</rp></ruby>えて<ruby>煮<rp>（</rp><rt>に</rt><rp>）</rp></ruby>て食うという話である。しかしその当時は何という考もなかったから別段恐しいとも思わなかった。ただ彼の<ruby>掌<rp>（</rp><rt>てのひら</rt><rp>）</rp></ruby>に載せられてスーと持ち上げられた時何だかフワフワした感じがあったばかりである。掌の上で少し落ちついて書生の顔を見たのがいわゆる人間というものの<ruby>見始<rp>（</rp><rt>みはじめ</rt><rp>）</rp></ruby>であろう。この時妙なものだと思った感じが今でも残っている。第一毛をもって装飾されべきはずの顔がつるつるしてまるで<ruby>薬缶<rp>（</rp><rt>やかん</rt><rp>）</rp></ruby>だ。その<ruby>後<rp>（</rp><rt>ご</rt><rp>）</rp></ruby>猫にもだいぶ<ruby>逢<rp>（</rp><rt>あ</rt><rp>）</rp></ruby>ったがこんな<ruby>片輪<rp>（</rp><rt>かたわ</rt><rp>）</rp></ruby>には一度も<ruby>出会<rp>（</rp><rt>でく</rt><rp>）</rp></ruby>わした事がない。のみならず顔の真中があまりに突起している。そうしてその穴の中から時々ぷうぷうと<ruby>煙<rp>（</rp><rt>けむり</rt><rp>）</rp></ruby>を吹く。どうも<ruby>咽<rp>（</rp><rt>む</rt><rp>）</rp></ruby>せぽくて実に弱った。これが人間の飲む<ruby>煙草<rp>（</rp><rt>たばこ</rt><rp>）</rp></ruby>というものである事はようやくこの頃知った。</p>
    <p>この書生の掌の<ruby>裏<rp>（</rp><rt>うち</rt><rp>）</rp></ruby>でしばらくはよい心持に坐っておったが、しばらくすると非常な速力で運転し始めた。書生が動くのか自分だけが動くのか分らないが<ruby>無暗<rp>（</rp><rt>むやみ</rt><rp>）</rp></ruby>に眼が廻る。胸が悪くなる。<ruby>到底<rp>（</rp><rt>とうてい</rt><rp>）</rp></ruby>助からないと思っていると、どさりと音がして眼から火が出た。それまでは記憶しているがあとは何の事やらいくら考え出そうとしても分らない。</p>
    <p>ふと気が付いて見ると書生はいない。たくさんおった兄弟が一<ruby>疋<rp>（</rp><rt>ぴき</rt><rp>）</rp></ruby>も見えぬ。<ruby>肝心<rp>（</rp><rt>かんじん</rt><rp>）</rp></ruby>の母親さえ姿を隠してしまった。その上<ruby>今<rp>（</rp><rt>いま</rt><rp>）</rp></ruby>までの所とは違って<ruby>無暗<rp>（</rp><rt>むやみ</rt><rp>）</rp></ruby>に明るい。眼を明いていられぬくらいだ。はてな何でも<ruby>容子<rp>（</rp><rt>ようす</rt><rp>）</rp></ruby>がおかしいと、のそのそ<ruby>這<rp>（</rp><rt>は</rt><rp>）</rp></ruby>い出して見ると非常に痛い。吾輩は<ruby>藁<rp>（</rp><rt>わら</rt><rp>）</rp></ruby>の上から急に笹原の中へ棄てられたのである。</p>
    <p class="colophon">底本：「夏目漱石全集1」ちくま文庫、筑摩書房<br/>1987（昭和<span class="tcy">62</span>）年9月<span class="tcy">29</span>日第1刷発行</p>
    </div>
    """

    static let verticalStyle = """
    <style>html { writing-mode: vertical-rl; -epub-writing-mode: vertical-rl; }
    .tcy { text-combine-upright: all; -webkit-text-combine: horizontal; -epub-text-combine: horizontal; }</style>
    """

    static var isStyled: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookStyled") }

    static let publisherStyle = """
    <style>h1 { text-align: center; } p { text-align: center; text-indent: 3em; letter-spacing: 0.1em; font-family: "American Typewriter"; }</style>
    """

    static let japaneseSection = """
    <div class="body"><h1 id="ch1">一</h1>
    <p>吾輩は猫である。名前はまだ無い。</p>
    <p>どこで生れたかとんと見当がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。吾輩はここで始めて人間というものを見た。しかもあとで聞くとそれは書生という人間中で一番獰悪な種族であったそうだ。この書生というのは時々我々を捕えて煮て食うという話である。しかしその当時は何という考もなかったから別段恐しいとも思わなかった。</p>
    <p>ただ彼の掌に載せられてスーと持ち上げられた時何だかフワフワした感じがあったばかりである。掌の上で少し落ちついて書生の顔を見たのがいわゆる人間というものの見始であろう。この時妙なものだと思った感じが今でも残っている。第一毛をもって装飾されべきはずの顔がつるつるしてまるで薬缶だ。その後猫にもだいぶ逢ったがこんな片輪には一度も出会わした事がない。</p>
    </div>
    """

    static let partTwo = """
    CHAPTER IV. THE RABBIT SENDS IN A LITTLE BILL

    It was the White Rabbit, trotting slowly back again, and looking
    anxiously about as it went, as if it had lost something; and she heard
    it muttering to itself "The Duchess! The Duchess!"
    """

    func validate() async throws -> String { "Demo" }
    func categories() async throws -> [MangaCategory] { [] }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        Paged(items: [], hasMore: false)
    }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { [] }
    func search(_ query: String) async throws -> [SeriesSummary] { [] }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { throw MangaError.notFound }
    func pages(for chapter: Chapter) async throws -> [PageDescriptor] { [] }
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
    func markUnread(chapters: [Chapter]) async throws {}
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }

    static var isFixed: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookFixed") }

    func bookManifest(for chapter: Chapter) async throws -> BookManifest {
        if chapter.id == "alice-2" { return BookManifest(title: "Part Two", sectionCount: 1) }
        var manifest = BookManifest(title: "Alice's Adventures in Wonderland", sectionCount: Self.sections.count, toc: [
            BookTOCEntry(title: "Down the Rabbit-Hole", section: 0, anchor: "ch1"),
            BookTOCEntry(title: "The Pool of Tears", section: 1, anchor: "ch2",
                         children: [BookTOCEntry(title: "Nine Feet High", section: 1, anchor: "tears")]),
            BookTOCEntry(title: "A Caucus-Race", section: 2, anchor: "ch3"),
        ], pageProgression: Self.japanese && !Self.vertical ? .rightToLeft : nil)
        if ProcessInfo.processInfo.arguments.contains("-readerBookPrintPages") {
            manifest.toc.removeFirst()
            manifest.details.landmarks = [.init(type: "cover", title: "Cover", section: 0),
                                          .init(type: "bodymatter", title: "Text", section: 1, anchor: "ch2")]
            manifest.details.pageList = [.init(label: "iii", section: 0), .init(label: "v", section: 0, anchor: "presently"),
                                         .init(label: "7", section: 1, anchor: "ch2"),
                                         .init(label: "123", section: 2, anchor: "ch3")]
        }
        if Self.isFixed {
            manifest.fixedPages = Self.sections.indices.map { BookFixedLayout.Page(width: 600, height: 800, side: $0 == 0 ? .right : nil) }
        }
        return manifest
    }

    static var hasNarration: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookNarration") }

    static let narrationSection = """
    <div class="body"><h1 id="ch3">Loomings</h1>
    <p><span id="w1">Call</span> <span id="w2">me</span> <span id="w3">Ishmael.</span> <span id="s2">Some years ago&mdash;never mind how long precisely&mdash;having little or no money in my purse, and nothing particular to interest me on shore, I thought I would sail about a little and see the watery part of the world.</span> <span id="s3">It is a way I have of driving off the spleen and regulating the circulation.</span></p>
    <p><audio controls="controls" src="demo-narration.caf" title="Loomings">Audio</audio></p>
    </div>
    """

    static let narrationSMIL = """
    <smil xmlns="http://www.w3.org/ns/SMIL" version="3.0"><body><seq>
    <par><text src="demo.xhtml#w1"/><audio src="demo-narration.caf" clipBegin="0s" clipEnd="0.4s"/></par>
    <par><text src="demo.xhtml#w2"/><audio src="demo-narration.caf" clipBegin="0.4s" clipEnd="0.8s"/></par>
    <par><text src="demo.xhtml#w3"/><audio src="demo-narration.caf" clipBegin="0.8s" clipEnd="1.4s"/></par>
    <par><text src="demo.xhtml#s2"/><audio src="demo-narration.caf" clipBegin="1.4s" clipEnd="4s"/></par>
    <par><text src="demo.xhtml#s3"/><audio src="demo-narration.caf" clipBegin="4s" clipEnd="6s"/></par>
    </seq></body></smil>
    """

    /// Six seconds of silence for the narration, written once.
    static let narrationAudio: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("demo-narration.caf")
        guard !FileManager.default.fileExists(atPath: url.path),
              let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000 * 6),
              let file = try? AVAudioFile(forWriting: url, settings: format.settings) else { return url }
        buffer.frameLength = buffer.frameCapacity
        if let samples = buffer.floatChannelData?[0] { samples.initialize(repeating: 0, count: Int(buffer.frameLength)) }
        try? file.write(from: buffer)
        return url
    }()

    static var isLong: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookLong") }

    static var hasNotes: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookNotes") }

    /// `-readerBookNotes`: the first section opens with a footnote
    /// reference and a link to Chapter III, and keeps the note at its end
    /// (link and note pop-up tests).
    static let notesOpening = """
    <p><a epub:type="noteref" href="#note1">*</a> <a kavita-page="2" kavita-part="ch3">To the Caucus-Race</a></p>
    """
    static let noteBody = """
    <aside epub:type="footnote" id="note1"><p>First published in 1865.</p></aside>
    """

    /// Section `index`'s HTML; with `-readerBookLong` the first section's
    /// paragraphs come 30 times (about 200,000 characters).
    static func html(_ index: Int) -> String {
        if index == 0, rightToLeft { return rightToLeftSection }
        if index == 2, hasNarration {
            _ = narrationAudio
            return narrationSection
        }
        if index == 0, hasNotes {
            return notesOpening + sections[0] + noteBody
        }
        guard index == 0, isLong else { return sections[index] }
        let text = sections[0]
        guard let start = text.range(of: "<p>"), let end = text.range(of: "</div>", options: .backwards) else { return text }
        let paragraphs = String(text[start.lowerBound..<end.lowerBound])
        return String(text[..<start.lowerBound]) + String(repeating: paragraphs, count: 30) + "</div>"
    }

    /// The page for WebKit (iPhone and iPad): the same HTML, with the
    /// plates as pictures from the temporary folder.
    func bookDocument(_ index: Int, of chapter: Chapter) async throws -> BookDocument? {
        let folder = FileManager.default.temporaryDirectory
        if chapter.id == "alice-2" { return .plainText(Self.partTwo, section: 0, base: folder) }
        guard Self.sections.indices.contains(index) else { throw MangaError.notFound }
        try await DemoPageFaults.shared.apply(key: "book.\(index).page")
        var pictures = ""
        for block in DemoBookPlates.blocks(forSection: index) {
            if case .image(let url, let alt) = block {
                pictures += "<p><img src=\"DemoBookPlates/\(url.lastPathComponent)\" alt=\"\(alt ?? "")\"/></p>\n"
            }
        }
        let direction = index == 0 && Self.rightToLeft ? " dir=\"rtl\"" : ""
        let html = Self.isFixed ? """
        <!DOCTYPE html>
        <html\(direction)><head><meta charset="utf-8"/><meta name="viewport" content="width=600, height=800"/><title>Alice</title>
        <style>body { width: 600px; height: 800px; margin: 0; font: 22px Georgia, serif; color: #222; }
        .body { padding: 40px; }</style></head><body>
        \(Self.sections[index])</body></html>
        """ : """
        <!DOCTYPE html>
        <html\(direction)><head><meta charset="utf-8"/><title>Alice</title>\(Self.vertical ? Self.verticalStyle : Self.isStyled ? Self.publisherStyle : "")</head><body>
        \(Self.vertical ? Self.verticalSection : Self.japanese ? Self.japaneseSection : Self.html(index))
        \(pictures)</body></html>
        """
        if ProcessInfo.processInfo.arguments.contains("-readerBookNoCharset") {
            let file = folder.appendingPathComponent("demo-\(index).html")
            try Data(html.replacingOccurrences(of: "<meta charset=\"utf-8\"/>", with: "").utf8).write(to: file)
            return BookDocument(section: index, source: .file(file, root: folder))
        }
        return BookDocument(section: index, source: .html(html, base: folder))
    }

    func bookSection(_ index: Int, of chapter: Chapter) async throws -> BookSection {
        if chapter.id == "alice-2" { return PlainTextBookParser.parse(Self.partTwo, section: 0) }
        guard Self.sections.indices.contains(index) else { throw MangaError.notFound }
        try await DemoPageFaults.shared.apply(key: "book.\(index)")
        if Self.japanese {
            return HTMLBookParser().parse(Self.vertical ? Self.verticalSection : Self.japaneseSection, section: index)
        }
        var html = Self.html(index)
        if index == 0, ProcessInfo.processInfo.arguments.contains("-readerBookSmallCaps") {
            html = html.replacingOccurrences(of: "<p>", with: "<p style=\"font-variant: small-caps\">")
        }
        var section = HTMLBookParser().parse(html, section: index)
        if index == 2, Self.hasNarration {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("demo.smil")
            section.narration = MediaOverlay(smil: Data(Self.narrationSMIL.utf8), base: base)
        }
        // `-readerBookImages`: code-drawn plates for the Images gallery.
        section.blocks.append(contentsOf: DemoBookPlates.blocks(forSection: index))
        return section
    }
}
