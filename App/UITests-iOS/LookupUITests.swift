import XCTest

/// Japanese Look Up on iPhone and iPad (LKP-06 to LKP-09, docs/LOOKUP.md).
/// The demo reader's first two pages carry Japanese drawn in code
/// (`-readerDemoJapanese 1`, `DemoJapanesePage`), read by the system's
/// text recognition like any page, and only where a finger holds it
/// (nothing is read ahead), so the tests hold where the page draws it. Words come from the small fixture
/// dictionary in MangaCore's tests (CC BY-SA 4.0), which the simulator
/// reads straight from the Mac's checkout; nothing is downloaded.
final class LookupUITests: XCTestCase {
    private var app: XCUIApplication!

    /// `Fixtures/LookupDictionary/fixture.json`, found from this file's path.
    private static let fixture: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/fixture.json").path
    /// A published index of packs (`LookupPackIndex`).
    private static var packIndex: String {
        URL(fileURLWithPath: fixture).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lookup-pack-index.json").path
    }
    /// A made-up stroke drawing for 猫 (the real one comes from KanjiVG).
    private static var strokesFixture: String {
        (fixture as NSString).deletingLastPathComponent + "/strokes.json"
    }

    /// Text recognition runs when a finger holds the page; the first read in
    /// a fresh simulator loads the models and can take a while.
    private static let scanTimeout: TimeInterval = 40

    override func setUp() {
        continueAfterFailure = false
    }

    private func launchReader(_ extra: [String], dictionary: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoJapanese", "1"]
            + (dictionary ? ["-lookupDictionaryFixture", Self.fixture] : ["-lookupDictionaryRelease", "unpublished"])
            + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }

    /// Where the demo's first page draws its text (`DemoJapanesePage.pages`):
    /// the bubbles' corners in page fractions, glyphs 0.062 of the page's
    /// width in cells of 1.25 glyphs, padding 0.7 glyphs.
    private enum Text {
        /// 猫が魚を食べている, read by every supported iOS. Its left part.
        case horizontal
        /// 明日の材料 / を集めてる, below its middle: a system banner can come
        /// down over the page's top at launch.
        case vertical
        /// HELLO, which isn't Japanese.
        case english
        /// 結構おいしい, its 構.
        case quite
    }

    /// A point on the first page over `text`. The page's own aspect turns
    /// sizes in page widths into fractions of its height.
    private func spot(_ text: Text) -> XCUICoordinate {
        let page = element("reader.page.0")
        let frame = page.frame
        let aspect = frame.height > 0 ? frame.width / frame.height : 0.7
        let cell = 0.062 * 1.25, padding = 0.062 * 0.7
        let point: CGVector
        switch text {
        case .horizontal: point = CGVector(dx: 0.30, dy: 0.62 + (cell / 2 + padding) * aspect)
        case .vertical: point = CGVector(dx: 0.62 + padding + cell, dy: 0.08 + 0.8 * (5 * cell + 2 * padding) * aspect)
        case .english: point = CGVector(dx: 0.08 + padding + 2.5 * cell, dy: 0.40 + (cell / 2 + padding) * aspect)
        case .quite: point = CGVector(dx: 0.04 + padding + 1.5 * cell, dy: 0.15 + (cell / 2 + padding) * aspect)
        }
        return page.coordinate(withNormalizedOffset: point)
    }

    /// The reader's first page is on screen.
    private func waitForPage(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element("reader.page.0").waitForExistence(slow: 15),
                      "No first page:\n\(app.debugDescription)", file: file, line: line)
    }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        if !label.exists { window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    /// Readings are written in hiragana (and the long-vowel mark), never romaji.
    private func assertHiragana(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(text.isEmpty, "No reading", file: file, line: line)
        let allowed = text.unicodeScalars.allSatisfy { (0x3041...0x309F).contains($0.value) || $0 == "ー" || $0 == "・" }
        XCTAssertTrue(allowed, "Reading isn't hiragana only: \(text)", file: file, line: line)
    }

    /// The panel is up: a sheet on iPhone and an upright iPad, a side panel on a wide iPad.
    private func waitForPanel(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element("lookup.panel").waitForExistence(slow: 5),
                      "Look Up panel didn't open:\n\(app.debugDescription)", file: file, line: line)
    }

    // MARK: Paged reader

    /// Nothing to turn on (John, 2026-12-01): a hold on a bubble opens the
    /// panel with its card straight away, and doesn't turn or bookmark the page.
    func testAHoldOpensTheCardWithNothingToTurnOn() {
        launchReader([])
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "Reader did not appear")
        waitForPage()
        open(spot(.horizontal))
        XCTAssertTrue(element("lookup.sentence").label.contains("猫"), "Sentence: \(element("lookup.sentence").label)")
        XCTAssertTrue(element("lookup.card.word").exists, "No card")

        // A hold on text never turned the page or bookmarked it.
        closePanel()
        expectPage("1 / 6")
        XCTAssertFalse(isBookmarked, "A hold on text bookmarked the page")
        XCTAssertFalse(element("reader.bookmarked").exists, "A hold on text bookmarked the page")
        assertNoPageMenu()
    }

    /// Nothing on the page is read or drawn ahead (John, 2026-12-02: "isn't
    /// supposed to be a look up layer on at all times"): without VoiceOver
    /// the page has no Look Up elements until a hold reads the text under it.
    func testNothingIsReadBeforeAHold() {
        launchReader([])
        waitForPage()
        sleep(4)
        let bubbles = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.lookup.bubble.'"))
        XCTAssertEqual(bubbles.count, 0, "The page was read before any hold:\n\(app.debugDescription)")
        open(spot(.horizontal))
        XCTAssertTrue(element("lookup.sentence").label.contains("猫"), "Sentence: \(element("lookup.sentence").label)")
    }

    /// Scrolls the reader options up. iOS 27.2's iPad popover reports an
    /// empty frame for its scroll view, so `swipeUp()` on it fails: drag
    /// from one of its rows on screen instead.
    private func scrollOptionsUp() {
        let menu = element("reader.menu")
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            menu.swipeUp()
            return
        }
        let rows = menu.buttons.allElementsBoundByIndex + menu.switches.allElementsBoundByIndex
        guard let anchor = rows.first(where: { !$0.frame.isEmpty && $0.isHittable }) else {
            menu.swipeUp()
            return
        }
        let start = anchor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -250)))
    }

    /// Scrolls the reader options until `row` is fully on screen, a short
    /// drag at a time, back down if a drag carried it past the top. On an
    /// iPhone the options are a half-height sheet whose bottom edge cuts
    /// rows off (isHittable alone passes such a row), and a fast runner's
    /// swipe can fling the row out of view the other way. iPad's popover
    /// reports an empty scroll-view frame, so the window stands in there.
    private func scrollOptions(to row: XCUIElement) {
        let menu = element("reader.menu")
        for _ in 0..<24 {
            let area = menu.frame.isEmpty ? window.frame : menu.frame
            guard row.exists, !row.frame.isEmpty else { scrollOptionsUp(); continue }
            if area.contains(row.frame) && row.isHittable { return }
            let rows = menu.buttons.allElementsBoundByIndex
            guard let anchor = rows.first(where: { !$0.frame.isEmpty && area.contains($0.frame) }) else {
                scrollOptionsUp()
                continue
            }
            let start = anchor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let step: CGFloat = row.frame.midY > area.midY ? -120 : 120
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: step)))
        }
    }

    /// The page is bookmarked: the top bar's button says so while the bars
    /// show, or the ribbon shows while they're hidden. (Reading the label of
    /// a button that isn't there fails the test, so check it's there first.)
    private var isBookmarked: Bool {
        let button = element("reader.chrome.bookmark")
        return (button.exists && button.label == "Remove Bookmark") || element("reader.bookmarked").exists
    }

    /// The old hold menu (Bookmark This Page / Look Up / Share Page) is gone
    /// (John, 2026-12-01): no hold, on text or off it, opens it. Checked by
    /// its buttons' identifiers: the top bar's own bookmark button is also
    /// labelled "Bookmark This Page".
    private func assertNoPageMenu(file: StaticString = #filePath, line: UInt = #line) {
        for id in ["reader.pageMenu.bookmark", "reader.pageMenu.lookUp", "reader.pageMenu.share"] {
            XCTAssertFalse(app.buttons[id].firstMatch.exists, "A hold opened the old page menu (\(id))", file: file, line: line)
        }
        XCTAssertFalse(app.otherElements["ActivityListView"].exists, "A hold opened the share sheet", file: file, line: line)
    }

    /// Text that isn't Japanese (John, 2026-12-01): Look Up never reads it,
    /// a tap on it opens nothing, and a hold on it does nothing at all: no
    /// panel, no menu and, like a hold anywhere, no bookmark (2026-12-02).
    func testNonJapaneseTextNeverLooksUp() {
        launchReader(["-readerTapZones", "disabled"])
        waitForPage()
        let english = spot(.english)
        english.tap()
        XCTAssertFalse(element("lookup.panel").waitForExistence(slow: 2), "A tap on English text opened Look Up")
        english.press(forDuration: 1.5)
        XCTAssertFalse(element("lookup.panel").waitForExistence(slow: 2), "A hold on English text opened Look Up")
        assertNoPageMenu()
        XCTAssertFalse(isBookmarked, "A hold on English text bookmarked the page:\n\(app.debugDescription)")
        expectPage("1 / 6")
    }

    /// Hold Text to Look Up, the reader options' last row, turns it off for
    /// the series: a hold on text then does nothing, like a hold anywhere.
    func testTheOptionTurnsHoldToLookUpOff() {
        launchReader([])
        waitForPage()
        // The first touch after launch can go to putting away the
        // reading-direction arrow: try again until the options are up.
        for _ in 0..<3 where !element("reader.menu").exists {
            if !element("reader.chrome.options").exists { window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            if element("reader.chrome.options").waitForExistence(slow: 2) { element("reader.chrome.options").tap() }
            _ = element("reader.menu").waitForExistence(slow: 3)
        }
        XCTAssertTrue(element("reader.menu").exists, "Options didn't open:\n\(app.debugDescription)")
        let row = element("reader.menu.lookUp")
        scrollOptions(to: row)
        XCTAssertTrue(row.isHittable, "No Hold Text to Look Up row:\n\(app.debugDescription)")
        row.tap()
        closeOptions()
        spot(.horizontal).press(forDuration: Self.hold)
        XCTAssertFalse(element("lookup.panel").waitForExistence(slow: 3), "Look Up opened with the option off")
        XCTAssertFalse(isBookmarked, "With the option off, a hold on text bookmarked the page")
    }

    /// Look Up off (John, 2026-11-30): a hold on text does nothing of Look
    /// Up's (no reading of the page, no panel), and, like a hold anywhere,
    /// doesn't bookmark the page either (John, 2026-12-02).
    func testLookUpOffHoldOnTextDoesNothing() {
        launchReader(["-readerLookUp", "0"])
        waitForPage()
        sleep(3)
        spot(.horizontal).press(forDuration: 1.5)
        sleep(1)
        XCTAssertFalse(isBookmarked, "The hold bookmarked the page:\n\(app.debugDescription)")
        XCTAssertFalse(element("lookup.panel").exists, "Look Up opened while off")
        assertNoPageMenu()
        let bubbles = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'reader.lookup.bubble.'"))
        XCTAssertEqual(bubbles.count, 0, "The page was read while Look Up was off")
    }

    /// A tap on text is a tap: it never opens Look Up, before a hold has
    /// read the text or after.
    func testATapOnTextDoesNotLookUp() {
        launchReader(["-readerTapZones", "disabled"])
        waitForPage()
        spot(.horizontal).tap()
        XCTAssertFalse(element("lookup.panel").waitForExistence(slow: 2), "A tap on text opened Look Up")
        assertNoPageMenu()
        open(spot(.horizontal))
        closePanel()
        XCTAssertTrue(element("lookup.panel").waitForNonExistence(timeout: 5), "Panel didn't close")
        spot(.horizontal).tap()
        XCTAssertFalse(element("lookup.panel").waitForExistence(slow: 2), "A tap on text it had read opened Look Up")
        assertNoPageMenu()
    }

    /// Another target language: the panel's words follow it, and a card says
    /// its meanings are English until that language's meanings are downloaded.
    func testTargetLanguageChangesThePanel() {
        launchReader(["-readerLookUp", "1", "-readerLookUpLanguage", "de", "-lookupDictionaryRelease", "unpublished"])
        waitForPage()
        open(spot(.horizontal))
        let language = element("lookup.language")
        XCTAssertTrue(language.waitForExistence(slow: 3), "No language button:\n\(app.debugDescription)")
        XCTAssertEqual(language.value as? String, "Deutsch")
        if app.buttons["lookup.speakSentence"].exists {
            XCTAssertEqual(app.buttons["lookup.speakSentence"].label, "Vorlesen")
        }
        let note = element("lookup.card.meaningNote")
        XCTAssertTrue(note.waitForExistence(slow: 3), "No note on the English meanings:\n\(app.debugDescription)")
        XCTAssertTrue(note.label.contains("separat"), "Note: \(note.label)")
        // Speak and Translate Sentence share the language button's height.
        if app.buttons["lookup.speakSentence"].exists {
            XCTAssertEqual(app.buttons["lookup.speakSentence"].frame.height, language.frame.height, accuracy: 1)
        }
    }

    /// A language picked in the panel stays picked (John, 2026-12-03: it went
    /// back to English every time). The reader saves it as the default too.
    func testAPickedLanguageStaysPicked() {
        // The release is "unpublished": the pick's download of German
        // meanings starts (and fails) without reaching the internet.
        launchReader(["-readerLookUp", "1", "-lookupDictionaryRelease", "unpublished"])
        waitForPage()
        open(spot(.horizontal))
        let language = element("lookup.language")
        XCTAssertTrue(language.waitForExistence(slow: 3), "No language button:\n\(app.debugDescription)")
        language.tap()
        let german = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Deutsch'")).firstMatch
        XCTAssertTrue(german.waitForExistence(slow: 3), "No Deutsch in the menu:\n\(app.debugDescription)")
        german.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Deutsch'"), object: language)],
                                        timeout: 3 * ciSlow), .completed, "Language: \(String(describing: language.value))")
        // Picking German brings up German meanings: their download starts at once (John, 2026-12-04).
        XCTAssertTrue(element("lookup.card.downloadFailed").waitForExistence(slow: 5),
                      "Picking German didn't start its meanings' download:\n\(app.debugDescription)")
        closePanel()
        XCTAssertTrue(element("lookup.panel").waitForNonExistence(timeout: 5), "Panel didn't close")
        open(spot(.horizontal))
        XCTAssertTrue(language.waitForExistence(slow: 3))
        XCTAssertEqual(language.value as? String, "Deutsch", "The pick didn't stay")
    }

    /// While Speak reads aloud its speaker is filled (selected); a second
    /// tap stops it (John, 2026-12-03).
    func testSpeakShowsWhileItPlays() throws {
        launchReader(["-readerLookUp", "1"])
        waitForPage()
        open(spot(.horizontal))
        let speak = app.buttons["lookup.speakSentence"]
        XCTAssertTrue(speak.waitForExistence(slow: 3), "No Speak button")
        XCTAssertFalse(speak.isSelected)
        speak.tap()
        // Checked at once: the demo sentence takes only ~2.5 s to say, and a
        // wait for the Voice page first let it finish before the check (iPad).
        let deadline = Date().addingTimeInterval(3)
        while !speak.isSelected, Date() < deadline {
            if element("lookupVoice.tip").exists {
                throw XCTSkip("No Japanese voice on this simulator: Speak opened the Voice page")
            }
        }
        XCTAssertTrue(speak.isSelected, "Speak isn't shown as playing")
        speak.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == false"), object: speak)],
                                        timeout: 3 * ciSlow), .completed, "Speak still shown as playing after a second tap")
    }

    /// Vertical Japanese and a conjugated verb: the card shows the
    /// dictionary form, how the printed form is built and a hiragana reading.
    func testVerticalBubbleShowsTheDictionaryForm() throws {
        launchReader(["-readerLookUp", "1"])
        waitForPage()
        open(spot(.vertical))
        XCTAssertTrue(element("lookup.sentence").label.contains("材料"), "Sentence: \(element("lookup.sentence").label)")

        // The word chip for the conjugated verb: its card shows the dictionary form.
        let verb = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '集めてる'")).firstMatch
        XCTAssertTrue(verb.waitForExistence(slow: 3), "No 集めてる word:\n\(element("lookup.words").debugDescription)")
        verb.tap()
        let word = element("lookup.card.word")
        let lemma = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '集める'"), object: word)
        XCTAssertEqual(XCTWaiter().wait(for: [lemma], timeout: 3 * ciSlow), .completed, "Card shows \(word.label)")
        XCTAssertTrue(element("lookup.card.form").label.contains("集める"), "Form: \(element("lookup.card.form").label)")
        assertHiragana(element("lookup.card.reading").label)
        XCTAssertTrue(element("lookup.card.kanji").exists, "No kanji section")
        XCTAssertTrue(element("lookup.card.senses").label.contains("1."), "No numbered meanings")

        // A tap on text never turned the page.
        closePanel()
        expectPage("1 / 6")
    }

    /// Meaning in context, grammar layer: 結構 straight before an adjective
    /// is the adverb, so "rather, quite" leads under "In this sentence
    /// (likely)" and the other meanings are folded, one tap away.
    func testMeaningThatFitsTheSentenceLeads() {
        launchReader(["-readerLookUp", "1"])
        waitForPage()
        open(spot(.quite))
        XCTAssertTrue(element("lookup.sentence").label.contains("結構"), "Sentence: \(element("lookup.sentence").label)")
        let word = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '結構'")).firstMatch
        XCTAssertTrue(word.waitForExistence(slow: 3), "No 結構 word:\n\(element("lookup.words").debugDescription)")
        word.tap()
        XCTAssertTrue(element("lookup.card.inThisSentence").waitForExistence(slow: 3), "No In this sentence:\n\(element("lookup.card").debugDescription)")
        let senses = element("lookup.card.senses")
        XCTAssertTrue(senses.label.contains("rather"), "Picked: \(senses.label)")
        XCTAssertFalse(senses.label.contains("splendid"), "The other meanings start folded: \(senses.label)")
        attachScreenshot("in-this-sentence")
        // The fold's own button: the group's identifier can land on its parts,
        // so find it by its label.
        let others = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Other meanings'")).firstMatch
        XCTAssertTrue(others.waitForExistence(slow: 3), "No Other meanings:\n\(element("lookup.card").debugDescription)")
        others.tap()
        let unfolded = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'splendid'")).firstMatch
        XCTAssertTrue(unfolded.waitForExistence(slow: 3), "Other meanings didn't unfold:\n\(element("lookup.card").debugDescription)")
        attachScreenshot("other-meanings")
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The other bubble of the page: a word moves the highlight, the second
    /// tap picks the word under the finger, and closing the panel leaves the
    /// page where it was.
    func testHorizontalBubbleAndReadings() {
        launchReader(["-readerLookUp", "1"])
        waitForPage()
        open(spot(.horizontal))
        XCTAssertTrue(element("lookup.sentence").label.contains("猫"), "Sentence: \(element("lookup.sentence").label)")
        let cat = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '猫'")).firstMatch
        XCTAssertTrue(cat.waitForExistence(slow: 3), "No 猫 word")
        cat.tap()
        let word = element("lookup.card.word")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '猫'"), object: word)],
                                        timeout: 3 * ciSlow), .completed, "Card shows \(word.label)")
        assertHiragana(element("lookup.card.reading").label)
        // The JLPT level is plain ("JLPT N5"); its ⓘ says where levels come from.
        let tags = element("lookup.card.tags")
        if tags.exists, tags.label.contains("JLPT") {
            XCTAssertFalse(tags.label.contains("unofficial"), "Tags: \(tags.label)")
            app.buttons["lookup.card.jlptInfo"].tap()
            XCTAssertTrue(element("lookup.card.jlptNote").waitForExistence(slow: 3), "No JLPT note")
            XCTAssertTrue(element("lookup.card.jlptNote").label.contains("2010"))
            // A tap outside the note puts it away. The note opens over the
            // headword, so tap the system's outside-the-popover region (or,
            // where there is none, a spot well away from the card).
            let outside = app.otherElements["PopoverDismissRegion"]
            if outside.exists {
                outside.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
            }
            XCTAssertTrue(element("lookup.card.jlptNote").waitForNonExistence(timeout: 3), "The JLPT note stayed")
        }
        // A sound effect is not a dictionary word: no chip for it.
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == 'ゴゴゴ'")).firstMatch.exists)
        closePanel()
        XCTAssertTrue(element("lookup.panel").waitForNonExistence(timeout: 5), "Panel didn't close")
        expectPage("1 / 6")
    }

    /// A kanji in the card opens its own page (John, 2026-12-07): every
    /// meaning, on and kun readings, common words with it. One level only:
    /// the close button or one swipe down is back on the card.
    func testAKanjiOpensItsPageOneLevelDeep() {
        launchReader(["-readerLookUp", "1", "-lookupStrokesFixture", Self.strokesFixture])
        waitForPage()
        open(spot(.horizontal))
        let cat = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '猫'")).firstMatch
        XCTAssertTrue(cat.waitForExistence(timeout: 3), "No 猫 word")
        cat.tap()
        let kanji = app.buttons["lookup.kanji.猫"]
        XCTAssertTrue(kanji.waitForExistence(timeout: 3), "No 猫 kanji row:\n\(app.debugDescription)")
        for _ in 0..<4 where !kanji.isHittable { element("lookup.panel").swipeUp() }
        kanji.tap()
        let literal = element("lookup.kanjiDetail.literal")
        XCTAssertTrue(literal.waitForExistence(timeout: 5), "No kanji page:\n\(app.debugDescription)")
        XCTAssertTrue(literal.label.contains("猫"), "Page shows \(literal.label)")
        // Stroke order: the drawing (its value is the stroke count) and Replay.
        let strokes = element("lookup.kanjiDetail.strokes")
        XCTAssertTrue(strokes.waitForExistence(timeout: 5), "No stroke order:\n\(app.debugDescription)")
        XCTAssertEqual(strokes.value as? String, "10")
        XCTAssertTrue(app.buttons["lookup.kanjiDetail.replay"].exists, "No Replay")
        app.buttons["lookup.kanjiDetail.replay"].tap()
        // The last section, made only once it scrolls in (below the sheet on iPad).
        let words = element("lookup.kanjiDetail.words")
        for _ in 0..<4 where !words.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(words.exists, "No words section")
        // Nothing on the page opens a deeper one.
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.kanji.'")).firstMatch.isHittable,
                       "A kanji row is still tappable under the page")
        app.buttons["lookup.kanjiDetail.close"].tap()
        XCTAssertTrue(literal.waitForNonExistence(timeout: 3), "Close didn't go back")
        XCTAssertTrue(element("lookup.card.word").exists, "The card went away")

        for _ in 0..<4 where !kanji.isHittable { element("lookup.panel").swipeUp() }
        kanji.tap()
        XCTAssertTrue(literal.waitForExistence(timeout: 5), "No kanji page the second time")
        // One fast swipe down from the page's header, once the sheet has settled.
        sleep(1)
        let top = literal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: window.frame.height * 0.45)),
                  withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(literal.waitForNonExistence(timeout: 3), "A swipe down didn't go back")
        XCTAssertTrue(element("lookup.card.word").exists, "The card went away")
        closePanel()
    }

    /// Stroke order draws one stroke after another, and Replay starts it over
    /// at any point (John, 2026-12-14: it showed the whole character at once,
    /// even after Replay). Slowed to 2 s a stroke so the test can watch it.
    func testStrokeOrderDrawsAndReplays() {
        launchReader(["-readerLookUp", "1", "-lookupStrokesFixture", Self.strokesFixture, "-lookupStrokeTime", "2",
                      "-uiTestingAppearance", "dark"])
        waitForPage()
        open(spot(.horizontal))
        let cat = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '猫'")).firstMatch
        XCTAssertTrue(cat.waitForExistence(slow: 3), "No 猫 word")
        cat.tap()
        let kanji = app.buttons["lookup.kanji.猫"]
        XCTAssertTrue(kanji.waitForExistence(slow: 3), "No 猫 kanji row:\n\(app.debugDescription)")
        for _ in 0..<4 where !kanji.isHittable { element("lookup.panel").swipeUp() }
        kanji.tap()
        // "drawn/total": how many strokes are in so far.
        let probe = element("lookup.kanjiDetail.strokesDrawn")
        XCTAssertTrue(probe.waitForExistence(slow: 5), "No stroke order:\n\(app.debugDescription)")
        func drawn() -> Int { Int(probe.label.split(separator: "/").first ?? "") ?? -1 }
        func waitFor(_ count: Int, timeout: TimeInterval) -> Bool {
            let end = Date().addingTimeInterval(timeout * ciSlow)
            while Date() < end {
                if drawn() >= count { return true }
                usleep(200_000)
            }
            return false
        }
        XCTAssertTrue(probe.label.hasSuffix("/10"), "Strokes: \(probe.label)")
        let first = drawn()
        XCTAssertLessThan(first, 10, "The character was whole as soon as the page opened")
        XCTAssertTrue(waitFor(min(first + 2, 10), timeout: 12), "The drawing didn't move: \(probe.label)")

        // Midway: Replay starts again from the first stroke.
        XCTAssertTrue(waitFor(4, timeout: 12), "Didn't get to stroke 4: \(probe.label)")
        attachScreenshot("stroke-order-midway")
        app.buttons["lookup.kanjiDetail.replay"].tap()
        XCTAssertLessThan(drawn(), 4, "Replay didn't start over: \(probe.label)")

        // Finished: Replay draws it again.
        XCTAssertTrue(waitFor(10, timeout: 30), "The drawing never finished: \(probe.label)")
        attachScreenshot("stroke-order-done")
        app.buttons["lookup.kanjiDetail.replay"].tap()
        XCTAssertLessThan(drawn(), 10, "Replay after the end didn't start over: \(probe.label)")
        XCTAssertTrue(waitFor(10, timeout: 30), "The replay never finished: \(probe.label)")
        app.buttons["lookup.kanjiDetail.close"].tap()
        closePanel()
    }

    /// A page raised clear of the sheet keeps its background under it
    /// (John, 2026-12-14: a zoomed page raised for a scan showed the screen
    /// behind the reader). Light, so the page background is white and the
    /// window behind the reader isn't. Read at the screen's bottom corner,
    /// which the sheet leaves uncovered where it floats (iOS 26 and later).
    /// On iPad the bottom panel covers the screen's bottom edge to edge, so
    /// nothing behind the reader can show there: the picture is the check.
    func testRaisedPageKeepsItsBackground() {
        launchReader(["-readerLookUp", "1", "-uiTestingAppearance", "light"])
        waitForPage()
        let page = element("reader.page.0")
        let restTop = page.frame.minY
        let barTop = element("reader.chrome").frame.minY
        let frame = window.frame
        let corner = CGPoint(x: frame.minX + 2, y: frame.maxY - 3)
        let restShot = app.screenshot().image
        let atRest = column(in: restShot, window: frame)
        attachScreenshot("raised-page-at-rest")

        open(spot(.horizontal))
        let end = Date().addingTimeInterval(5 * ciSlow)
        while page.frame.minY > restTop - 10, Date() < end { usleep(200_000) }
        XCTAssertLessThan(page.frame.minY, restTop - 10, "The page wasn't raised (top \(page.frame.minY), was \(restTop))")
        sleep(1) // The move's 0.25 s animation.
        let shot = app.screenshot().image
        attachScreenshot("raised-page-backdrop")
        XCTAssertEqual(element("reader.chrome").frame.minY, barTop, accuracy: 1, "The top bar moved with the page")
        let raised = column(in: shot, window: frame)
        // Down the left edge, bottom 150 pt: colour every 6 pt, at rest and raised.
        let probe = element("lookup.presentation.probe")
        let layout = probe.exists ? probe.label : "no probe"
        print("Raised page backdrop, page top \(restTop) pt at rest, moved \(restTop - page.frame.minY) pt (\(layout))\n  rest:   \(atRest)\n  raised: \(raised)")
        if UIDevice.current.userInterfaceIdiom == .phone, !element("lookup.panel").frame.contains(corner),
           let rest = pixel(at: corner, in: restShot, window: frame),
           let now = pixel(at: corner, in: shot, window: frame) {
            XCTAssertTrue(abs(rest.r - now.r) + abs(rest.g - now.g) + abs(rest.b - now.b) <= 9,
                          "The corner under a raised page is \(now), at rest \(rest)\n  rest:   \(atRest)\n  raised: \(raised)")
        }
        closePanel()
    }

    private typealias RGB = (r: Int, g: Int, b: Int)

    /// The left edge's colours, bottom 150 pt, every 6 pt, as "y:r,g,b".
    private func column(in image: UIImage, window: CGRect) -> String {
        stride(from: 150, through: 3, by: -6).compactMap { up -> String? in
            let y = window.maxY - CGFloat(up)
            guard let c = pixel(at: CGPoint(x: window.minX + 2, y: y), in: image, window: window) else { return nil }
            return "\(Int(y)):\(c.r),\(c.g),\(c.b)"
        }.joined(separator: " ")
    }

    /// The colour of a portrait screenshot at a point in window points (as
    /// SettingsTitleUITests reads one).
    private func pixel(at point: CGPoint, in image: UIImage, window: CGRect) -> RGB? {
        guard let cg = image.cgImage, window.width > 0 else { return nil }
        let scale = CGFloat(cg.width) / window.width
        let spot = CGRect(x: ((point.x - window.minX) * scale).rounded(.down),
                          y: ((point.y - window.minY) * scale).rounded(.down), width: 1, height: 1)
        guard let crop = cg.cropping(to: spot) else { return nil }
        var pixels = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        return drawn ? (Int(pixels[0]), Int(pixels[1]), Int(pixels[2])) : nil
    }

    /// Word Chip Colors (John, 2026-12-07): by part of speech (the default) the chip says its
    /// kind, with no colour it says nothing about one, and the legend follows.
    func testWordColorsFollowTheSetting() {
        launchReader(["-readerLookUp", "1", "-uiTestingAppearance", "dark", "-lookup.chipColors", "partOfSpeech"])
        waitForPage()
        open(spot(.horizontal))
        let cat = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '猫'")).firstMatch
        XCTAssertTrue(cat.waitForExistence(timeout: 3), "No 猫 word")
        XCTAssertEqual(cat.value as? String, "Noun")
        app.buttons["lookup.words.legend"].tap()
        let legend = element("lookup.words.legendText")
        XCTAssertTrue(legend.waitForExistence(timeout: 3), "No legend")
        // Its title names the colouring in use (John, 2026-12-14: it said JLPT level here).
        XCTAssertTrue(app.staticTexts["Word colors: part of speech"].exists, "Legend title:\n\(app.debugDescription)")
        XCTAssertFalse(app.staticTexts["Word colors: JLPT level"].exists, "Legend still says JLPT level")
        XCTAssertTrue(app.staticTexts["Verb"].exists, "Legend lacks the parts of speech:\n\(app.debugDescription)")
        XCTAssertFalse(app.staticTexts["JLPT N5"].exists, "Legend still lists JLPT levels")
        attachScreenshot("word-colors-legend-part-of-speech")
        closePanel()

        app.terminate()
        launchReader(["-readerLookUp", "1", "-lookup.chipColors", "none"])
        waitForPage()
        open(spot(.horizontal))
        let plain = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '猫'")).firstMatch
        XCTAssertTrue(plain.waitForExistence(timeout: 3), "No 猫 word")
        XCTAssertEqual(plain.value as? String ?? "", "", "A grey chip has no colour to explain")
        closePanel()
    }

    /// Word List (docs/WORD_LIST.md): Save Word and Save Phrase fill in and
    /// say Saved; a second tap takes the word out again.
    func testSaveWordAndPhraseToTheWordList() {
        launchReader([])
        waitForPage()
        open(spot(.horizontal))
        let saveWord = app.buttons["lookup.card.saveWord"]
        XCTAssertTrue(saveWord.waitForExistence(slow: 5), "No Save Word:\n\(app.debugDescription)")
        XCTAssertEqual(saveWord.label, "Save Word")
        saveWord.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Saved'"), object: saveWord)],
                                        timeout: 3 * ciSlow), .completed, "Save Word says \(saveWord.label)")
        // Its chip carries the Word List's book, and VoiceOver says Saved.
        let savedChip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND value CONTAINS 'Saved'")).firstMatch
        XCTAssertTrue(savedChip.waitForExistence(timeout: 3 * ciSlow), "No saved chip:\n\(app.debugDescription)")
        saveWord.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Save Word'"), object: saveWord)],
                                        timeout: 3 * ciSlow), .completed, "A second tap didn't remove it: \(saveWord.label)")
        XCTAssertTrue(savedChip.waitForNonExistence(timeout: 3 * ciSlow), "The chip still says Saved")

        let savePhrase = app.buttons["lookup.savePhrase"]
        XCTAssertTrue(savePhrase.exists, "No Save Phrase")
        XCTAssertEqual(savePhrase.label, "Save Phrase")
        savePhrase.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Saved'"), object: savePhrase)],
                                        timeout: 3 * ciSlow), .completed, "Save Phrase says \(savePhrase.label)")
        closePanel()
    }

    /// Word List (docs/WORD_LIST.md): a tap on a saved word opens its
    /// dictionary card in Look Up, not the page (John, 2026-12-06). Saves in
    /// the demo reader, then relaunches on Stats, whose Words page counts
    /// the lookup and the save (FAV-32), and on Collection
    /// > Word List with the same list (`-wordListPersist`).
    func testTappingASavedWordOpensItsDictionaryCard() {
        launchReader(["-wordListPersist"])
        waitForPage()
        open(spot(.horizontal))
        let saveWord = app.buttons["lookup.card.saveWord"]
        XCTAssertTrue(saveWord.waitForExistence(timeout: 5), "No Save Word:\n\(app.debugDescription)")
        let word = element("lookup.card.word").label
        if saveWord.label != "Saved" { saveWord.tap() }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Saved'"), object: saveWord)],
                                        timeout: 3), .completed, "Save Word says \(saveWord.label)")
        // A lookup counts once the word has been on the card for a second.
        Thread.sleep(forTimeInterval: 1.5)
        // The same word again, for Most Looked Up.
        closePanel()
        XCTAssertTrue(saveWord.waitForNonExistence(timeout: 5), "The panel stayed open")
        open(spot(.horizontal))
        XCTAssertTrue(saveWord.waitForExistence(timeout: 5), "No word the second time:\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1.5)
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-wordListPersist", "-demoServers", "-demoHistory", "-uiTestingTab", "stats"]
        app.launch()
        let wordsRow = app.buttons["stats.more.words"]
        XCTAssertTrue(wordsRow.waitForExistence(timeout: 15), "No Words row:\n\(app.debugDescription)")
        for _ in 0..<12 where !wordsRow.isHittable { app.swipeUp() }
        wordsRow.tap()
        XCTAssertTrue(element("stats.lookups.lookedUp").waitForExistence(timeout: 8), "Words didn't open or the lookup isn't counted:\n\(app.debugDescription)")
        XCTAssertTrue(element("stats.chart").exists, "No bars")
        // The demo page's words are N5.
        XCTAssertTrue(element("stats.jlpt").exists, "No JLPT levels:\n\(app.debugDescription)")
        attachScreenshot("stats-words")
        XCTAssertTrue(element("stats.topWords").exists, "The word looked up twice isn't listed:\n\(app.debugDescription)")
        // The tiles further down are only made once they scroll into view.
        let count = element("stats.words.words")
        for _ in 0..<6 where !count.exists { app.swipeUp() }
        XCTAssertTrue(count.exists, "No Words Saved:\n\(app.debugDescription)")
        XCTAssertFalse(count.label.hasSuffix(" 0"), "The saved word isn't counted: \(count.label)")
        attachScreenshot("stats-words-top")
        // Demo reading has a series in Japanese, two days ago: All, since
        // that is last month on the first two days of a month.
        for _ in 0..<6 where !app.buttons["stats.range.all"].isHittable { app.swipeDown() }
        app.buttons["stats.range.all"].tap()
        let pages = element("stats.japanese.pages")
        for _ in 0..<8 where !pages.exists { app.swipeUp() }
        XCTAssertTrue(pages.exists, "No pages in Japanese:\n\(app.debugDescription)")
        app.swipeUp()
        attachScreenshot("stats-words-japanese")
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-wordListPersist", "-uiTestingTab", "wordList",
                               "-lookupDictionaryFixture", Self.fixture]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|' AND label BEGINSWITH %@", word)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "No \(word) row:\n\(app.debugDescription)")
        row.tap()
        let card = element("lookup.card.word")
        XCTAssertTrue(card.waitForExistence(timeout: 5), "No dictionary card:\n\(app.debugDescription)")
        XCTAssertEqual(card.label, word)
        XCTAssertTrue(element("lookup.sentence").label.contains(word), "Sentence: \(element("lookup.sentence").label)")
        // The demo reader's pages are placed (not the tutorial's), so the
        // word keeps its page and the sheet offers Open Page.
        XCTAssertTrue(app.buttons["wordList.lookup.openPage"].exists, "No Open Page:\n\(app.debugDescription)")
        attachScreenshot("word-list-lookup")
        // Saved here says so; a tap takes it out of the list, as in the reader.
        let saved = app.buttons["lookup.card.saveWord"]
        XCTAssertEqual(saved.label, "Saved")
        saved.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Save Word'"), object: saved)],
                                        timeout: 3), .completed, "Not removed: \(saved.label)")
        app.buttons["lookup.close"].tap()
        XCTAssertTrue(element("wordList.lookup").waitForNonExistence(timeout: 5), "The sheet stayed")
    }

    /// Word List (docs/WORD_LIST.md): a phrase saved from a book's text right
    /// after launch, with no page or Word List opened first, is in Collection
    /// > Word List at the next launch (`-wordListPersist`).
    func testAPhraseSavedInABookIsInTheWordList() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-wordListPersist",
                               "-lookupDictionaryFixture", Self.fixture]
        app.launch()
        let page = element("book.page")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load:\n\(app.debugDescription)")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '1.1'"), object: page)],
                                        timeout: 8 * ciSlow), .completed, "Not on the first page: \(String(describing: page.value))")
        // The hold on text that BookPageBarUITests uses.
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).press(forDuration: 0.8)
        XCTAssertTrue(element("book.selection.menu").waitForExistence(slow: 5), "No menu after a hold:\n\(app.debugDescription)")
        element("book.selection.lookUp").tap()
        let savePhrase = app.buttons["lookup.savePhrase"]
        XCTAssertTrue(savePhrase.waitForExistence(slow: 5), "No Save Phrase:\n\(app.debugDescription)")
        let phrase = element("lookup.sentence").label
        // Saved already when an earlier run on this simulator left it.
        if savePhrase.label != "Saved" { savePhrase.tap() }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Saved'"), object: savePhrase)],
                                        timeout: 3 * ciSlow), .completed, "Save Phrase says \(savePhrase.label)")
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-wordListPersist", "-uiTestingTab", "wordList",
                               "-lookupDictionaryFixture", Self.fixture]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.p|' AND label BEGINSWITH %@", phrase)).firstMatch
        XCTAssertTrue(row.waitForExistence(slow: 15), "No \(phrase) row:\n\(app.debugDescription)")
        // Leaves the kept list empty for the next run.
        row.press(forDuration: 1)
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5 * ciSlow), "Not removed")
    }

    /// Word List (docs/WORD_LIST.md): a note from the row's menu (a hold) shows
    /// under the row; the Recent chip lists the word looked up in the demo
    /// reader (without the note), and Clear empties it.
    func testWordListNoteAndRecentChip() {
        launchReader(["-wordListPersist"])
        waitForPage()
        open(spot(.horizontal))
        let saveWord = app.buttons["lookup.card.saveWord"]
        XCTAssertTrue(saveWord.waitForExistence(slow: 5), "No Save Word:\n\(app.debugDescription)")
        let word = element("lookup.card.word").label
        if saveWord.label != "Saved" { saveWord.tap() }
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-wordListPersist", "-uiTestingTab", "wordList",
                               "-lookupDictionaryFixture", Self.fixture]
        app.launch()
        // The row's menu opens with a hold (no ⋯ on every row).
        let menu = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|'")).firstMatch
        XCTAssertTrue(menu.waitForExistence(slow: 15), "No row menu:\n\(app.debugDescription)")
        menu.press(forDuration: 1)
        // Edit Note when an earlier run on this simulator left one.
        let addNote = app.buttons.matching(NSPredicate(format: "label IN {'Add Note', 'Edit Note'}")).firstMatch
        XCTAssertTrue(addNote.waitForExistence(slow: 5), "No Add Note:\n\(app.debugDescription)")
        addNote.tap()
        let field = element("wordNote.field")
        XCTAssertTrue(field.waitForExistence(slow: 5), "No note field:\n\(app.debugDescription)")
        field.tap()
        if let old = field.value as? String, !old.isEmpty, old != "Add a note" {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText("Kansai ending")
        app.buttons["wordNote.close"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|' AND label CONTAINS 'Kansai ending'")).firstMatch
        XCTAssertTrue(row.waitForExistence(slow: 5), "The note isn't on the row:\n\(app.debugDescription)")
        XCTAssertTrue(row.label.hasPrefix(word), "Row: \(row.label)")
        attachScreenshot("word-list-note")

        app.buttons["wordList.kind.recent"].tap()
        let recent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|' AND label BEGINSWITH %@", word)).firstMatch
        XCTAssertTrue(recent.waitForExistence(slow: 5), "\(word) isn't in Recent:\n\(app.debugDescription)")
        XCTAssertFalse(row.exists, "Recent shows the saved entry's note")
        attachScreenshot("word-list-recent")
        app.buttons["wordList.recent.clear"].tap()
        XCTAssertTrue(element("wordList.noMatch").waitForExistence(slow: 5), "Clear left rows:\n\(app.debugDescription)")
        app.buttons["wordList.kind.all"].tap()
        XCTAssertTrue(row.waitForExistence(slow: 5), "All doesn't bring the list back")
        // Leaves the kept list empty for the next run.
        menu.press(forDuration: 1)
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5 * ciSlow), "Not removed")
    }

    /// "Words from This Series" (docs/WORD_LIST.md, "Organize"), in the
    /// series page's "…" menu and the reader options: the page or the reader
    /// closes and the Word List shows only that series' word. Not in the
    /// menu while the gate is locked.
    func testWordsFromThisSeries() {
        let base = ["-uiTesting", "-demoServers", "-demoWords", "-uiTestingOpenLink"]
        func launch(_ extra: String...) {
            app = XCUIApplication()
            app.launchArguments = base + extra
            app.launch()
        }
        func expectOnlyItsWords(_ name: String) {
            let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.tag.' AND label ENDSWITH 'Chronicles 1'")).firstMatch
            XCTAssertTrue(chip.waitForExistence(slow: 10), "No Word List with its tags:\n\(app.debugDescription)")
            XCTAssertTrue(chip.isSelected, "The series' tag isn't picked")
            let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.'"))
            XCTAssertTrue(rows.firstMatch.waitForExistence(slow: 5), "No word")
            XCTAssertEqual(rows.count, 1, "Another series' word shows")
            XCTAssertTrue(rows.firstMatch.isHittable && chip.isHittable, "Something covers the Word List")
            attachScreenshot(name)
        }

        launch("series:Demo Kavita:1")
        let more = app.buttons["series.more"]
        XCTAssertTrue(more.waitForExistence(slow: 15), "No series page:\n\(app.debugDescription)")
        more.tap()
        let item = app.buttons["Words from This Series"]
        XCTAssertTrue(item.waitForExistence(slow: 5), "Not in the menu:\n\(app.debugDescription)")
        attachScreenshot("series-words-menu")
        item.tap()
        expectOnlyItsWords("series-words-list")
        app.terminate()

        // The reader half in Dark, and on its side on iPad.
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        launch("read:Demo Kavita:1:1-2", "-uiTestingAppearance", "dark")
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "No reader:\n\(app.debugDescription)")
        let options = element("reader.chrome.options")
        if !options.waitForExistence(slow: 3) { window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(options.waitForExistence(slow: 5), "No Reader Options button:\n\(app.debugDescription)")
        options.tap()
        let row = app.buttons["reader.menu.seriesWords"]
        XCTAssertTrue(row.waitForExistence(slow: 5), "Not in the reader options:\n\(app.debugDescription)")
        let panel = element("reader.options.panel").firstMatch
        for _ in 0..<6 where !row.isHittable {
            panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        }
        attachScreenshot("series-words-reader-options")
        row.tap()
        expectOnlyItsWords("series-words-from-reader")
        app.terminate()

        XCUIDevice.shared.orientation = .portrait
        launch("series:Demo Kavita:1", "-featureGate", "locked")
        XCTAssertTrue(more.waitForExistence(slow: 15), "No series page:\n\(app.debugDescription)")
        more.tap()
        XCTAssertTrue(app.buttons["Mark Series as Read"].waitForExistence(slow: 5), "No … menu")
        XCTAssertFalse(item.exists, "Shows with the gate locked")
    }

    /// Word List organizing (docs/WORD_LIST.md, "Organize"): Tags in the
    /// row menu adds one of your own, its chip narrows the list, and the
    /// row says the status picked. With the gate locked the tools hide.
    func testWordListTagsAndStatus() {
        launchReader(["-wordListPersist"])
        waitForPage()
        open(spot(.horizontal))
        let saveWord = app.buttons["lookup.card.saveWord"]
        XCTAssertTrue(saveWord.waitForExistence(slow: 5), "No Save Word:\n\(app.debugDescription)")
        if saveWord.label != "Saved" { saveWord.tap() }
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-wordListPersist", "-uiTestingTab", "wordList",
                               "-lookupDictionaryFixture", Self.fixture]
        app.launch()
        // The row's menu opens with a hold (no ⋯ on every row).
        let menu = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|'")).firstMatch
        XCTAssertTrue(menu.waitForExistence(slow: 15), "No row menu:\n\(app.debugDescription)")
        app.buttons["wordList.sort.menu"].tap()
        XCTAssertTrue(app.buttons["wordList.sort.kana"].waitForExistence(slow: 5), "The sort panel didn't open")
        attachScreenshot("word-list-sort")
        app.closePopover(app.buttons["wordList.sort.kana"])
        menu.press(forDuration: 1)
        app.buttons["Tags"].firstMatch.tap()
        let field = element("wordTags.new")
        XCTAssertTrue(field.waitForExistence(slow: 5), "No tag editor:\n\(app.debugDescription)")
        field.tap()
        field.typeText("Review\n")
        XCTAssertTrue(element("wordTags.own.Review").waitForExistence(slow: 5), "Review wasn't added")
        attachScreenshot("word-list-tags")
        app.buttons["wordTags.close"].tap()
        let chip = app.buttons["wordList.tag.Review"]
        XCTAssertTrue(chip.waitForExistence(slow: 5), "No Review chip:\n\(app.debugDescription)")
        chip.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|'")).firstMatch
        XCTAssertTrue(row.waitForExistence(slow: 5), "The tagged word is filtered out")
        menu.press(forDuration: 1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Status'")).firstMatch.tap()
        app.buttons["Known"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|' AND label CONTAINS 'Known'")).firstMatch
            .waitForExistence(slow: 5), "The row doesn't say Known:\n\(app.debugDescription)")
        attachScreenshot("word-list-organize")
        app.buttons["wordList.export"].tap()
        XCTAssertTrue(element("wordList.export.csv").waitForExistence(slow: 5), "No Export as CSV:\n\(app.debugDescription)")
        XCTAssertTrue(element("wordList.export.tsv").exists, "No Export as TSV")
        attachScreenshot("word-list-export")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        menu.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Send to Anki"].firstMatch.waitForExistence(slow: 5), "No Send to Anki")
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-wordListPersist", "-uiTestingTab", "wordList", "-featureGate", "locked",
                               "-lookupDictionaryFixture", Self.fixture]
        app.launch()
        XCTAssertTrue(app.buttons["wordList.export"].waitForExistence(slow: 15), "Export is free:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["wordList.sort.menu"].exists, "Sort shows with the gate locked")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|'")).firstMatch.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Remove"].firstMatch.waitForExistence(slow: 5), "No row menu")
        XCTAssertFalse(app.buttons["Send to Anki"].exists, "Send to Anki shows with the gate locked")
        XCTAssertFalse(app.buttons["Tags"].exists, "Tags shows with the gate locked")
        // Leaves the kept list empty for the next run.
        app.buttons["Remove"].firstMatch.tap()
    }

    /// A playlist from the chip row, a word added from its menu (a hold), and the
    /// open playlist showing it without Sort.
    func testWordListPlaylist() {
        launchReader(["-wordListPersist"])
        waitForPage()
        open(spot(.horizontal))
        let saveWord = app.buttons["lookup.card.saveWord"]
        XCTAssertTrue(saveWord.waitForExistence(slow: 5), "No Save Word:\n\(app.debugDescription)")
        if saveWord.label != "Saved" { saveWord.tap() }
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-wordListPersist", "-uiTestingTab", "wordList",
                               "-lookupDictionaryFixture", Self.fixture]
        app.launch()
        let newPlaylist = app.buttons["wordList.playlist.new"]
        XCTAssertTrue(newPlaylist.waitForExistence(slow: 15), "No New Playlist:\n\(app.debugDescription)")
        newPlaylist.tap()
        // An alert's field doesn't keep its identifier.
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(slow: 5), "No name field:\n\(app.debugDescription)")
        // Typed before the field had focus, a loaded CI Mac dropped letters ("Sty").
        field.tap()
        field.typeText("Study")
        app.buttons["Create"].tap()
        let chip = app.buttons["wordList.playlist.Study"]
        XCTAssertTrue(chip.waitForExistence(slow: 5), "No Study chip:\n\(app.debugDescription)")
        XCTAssertTrue(element("wordList.noMatch").waitForExistence(slow: 5), "The new playlist isn't open and empty")
        XCTAssertFalse(app.buttons["wordList.sort.menu"].exists, "Sort shows in a playlist")
        chip.tap()
        // The row's menu opens with a hold (no ⋯ on every row).
        let menu = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|'")).firstMatch
        XCTAssertTrue(menu.waitForExistence(slow: 5), "No row menu:\n\(app.debugDescription)")
        menu.press(forDuration: 1)
        app.buttons["Add to Playlist"].firstMatch.tap()
        app.buttons["Study"].firstMatch.tap()
        chip.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wordList.entry.w|'")).firstMatch
            .waitForExistence(slow: 5), "The word isn't in the playlist:\n\(app.debugDescription)")
        attachScreenshot("word-list-playlist")
        // Leaves the kept list empty for the next run.
        chip.press(forDuration: 1)
        app.buttons["Delete Playlist"].firstMatch.tap()
        XCTAssertFalse(chip.waitForExistence(timeout: 3), "The playlist wasn't deleted")
        menu.press(forDuration: 1)
        app.buttons["Remove"].firstMatch.tap()
    }

    /// Every Japanese word is a chip (John, 2026-12-04: one kanji pair was
    /// plain text). The demo's second page prints 学長 with the furigana
    /// がっこう (学校's reading): Look Up mends it to 学校 and says so; a
    /// made-up name gets a dashed chip whose card says it isn't in the dictionary.
    func testFuriganaMendsAWordAndUnknownWordsAreChips() {
        launchReader(["-readerLookUp", "1", "-lookup.chipColors", "jlpt"])
        waitForPage()
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        expectPage("2 / 6")
        let page = element("reader.page.1")
        XCTAssertTrue(page.waitForExistence(slow: 5), "No second page:\n\(app.debugDescription)")
        let aspect = page.frame.height > 0 ? page.frame.width / page.frame.height : 0.7
        let cell = 0.062 * 1.25, padding = 0.062 * 0.7
        // 学長に行く: its first two characters.
        open(page.coordinate(withNormalizedOffset: CGVector(dx: 0.10 + padding + cell, dy: 0.44 + (cell / 2 + padding) * aspect)))
        let mended = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '学校'")).firstMatch
        XCTAssertTrue(mended.waitForExistence(slow: 3), "学長 wasn't mended to 学校:\n\(app.debugDescription)")
        mended.tap()
        // Chips are coloured by JLPT level, and say the level to VoiceOver (John, 2026-12-05).
        XCTAssertEqual(mended.value as? String, "JLPT N5")
        let legend = app.buttons["lookup.words.legend"]
        XCTAssertTrue(legend.exists, "No ⓘ for the word colours")
        legend.tap()
        XCTAssertTrue(element("lookup.words.legendText").waitForExistence(slow: 3), "No word colour legend")
        XCTAssertTrue(app.staticTexts["Word colors: JLPT level"].exists, "Legend title:\n\(app.debugDescription)")
        attachScreenshot("word-colors-legend-jlpt")
        let outside = app.otherElements["PopoverDismissRegion"]
        if outside.exists { outside.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap() }
        XCTAssertTrue(element("lookup.words.legendText").waitForNonExistence(timeout: 3), "The legend stayed")
        let note = element("lookup.card.mended")
        XCTAssertTrue(note.waitForExistence(slow: 3), "No note on the mended word")
        XCTAssertTrue(note.label.contains("学長") && note.label.contains("がっこう"), "Note: \(note.label)")
        closePanel()
        XCTAssertTrue(element("lookup.panel").waitForNonExistence(timeout: 5), "Panel didn't close")
        // ピョンタ！: a name no dictionary has.
        open(page.coordinate(withNormalizedOffset: CGVector(dx: 0.10 + padding + 1.5 * cell, dy: 0.12 + (cell / 2 + padding) * aspect)))
        let unknown = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.unknown.'")).firstMatch
        XCTAssertTrue(unknown.waitForExistence(slow: 3), "No dashed chip for the name:\n\(app.debugDescription)")
        unknown.tap()
        XCTAssertTrue(element("lookup.card.unknown").waitForExistence(slow: 3), "No card for the unknown word")
        closePanel()
    }

    /// Hold then drag (John, 2026-12-04): a finger that held text and moves
    /// carries the selection with it, and the page neither turns nor closes.
    /// Held on 魚 of 猫が魚を食べている and dragged back to 猫: the run 猫が魚
    /// is no dictionary word, so the card follows the finger to 猫. Dragged
    /// straight down off the bubble, the nearest character (魚) stays and the
    /// reader stays open on the same page.
    func testHoldThenDragMovesTheSelection() {
        holdThenDrag(shot: "hold-then-drag")
    }

    /// The same sideways (side panel on iPad, a sideways iPhone's side panel
    /// or sheet): the drag still carries the card and nothing turns.
    func testHoldThenDragSideways() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        holdThenDrag(shot: "hold-then-drag-landscape")
    }

    private func holdThenDrag(shot name: String) {
        launchReader(["-readerLookUp", "1"])
        waitForPage()
        // A spread when sideways on iPad: whatever shows first must still show at the end.
        let pageNumber = element("reader.chrome.pageNumber")
        if !pageNumber.exists { window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let firstPage = pageNumber.waitForExistence(slow: 5) ? pageNumber.label : "1 / 6"
        // The first hold reads the bubble (slow in a fresh simulator).
        open(spot(.horizontal))
        closePanel()
        XCTAssertTrue(element("lookup.panel").waitForNonExistence(timeout: 5), "Panel didn't close")

        let fish = spot(.horizontal)
        let page = element("reader.page.0").frame
        let cat = fish.withOffset(CGVector(dx: -0.14 * page.width, dy: 0))
        fish.press(forDuration: Self.hold, thenDragTo: cat, withVelocity: .slow, thenHoldForDuration: 0.3)
        waitForPanel()
        let word = element("lookup.card.word")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '猫'"), object: word)],
                                        timeout: 3 * ciSlow), .completed, "Card shows \(word.label) after the drag")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        closePanel()
        XCTAssertTrue(element("lookup.panel").waitForNonExistence(timeout: 5), "Panel didn't close")

        fish.press(forDuration: Self.hold, thenDragTo: fish.withOffset(CGVector(dx: 0, dy: 0.2 * page.height)),
                   withVelocity: .fast, thenHoldForDuration: 0.2)
        waitForPanel()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '魚'"), object: word)],
                                        timeout: 3 * ciSlow), .completed, "Card shows \(word.label) after a drag off the bubble")
        XCTAssertTrue(element("reader.paged").exists, "A drag after a hold on text closed the reader")
        closePanel()
        expectPage(firstPage)
    }

    /// Without the dictionary, a hold on text asks for it, and a release
    /// that isn't out yet says so.
    func testWithoutTheDictionaryThePanelAsksForIt() {
        launchReader(["-readerLookUp", "1"], dictionary: false)
        waitForPage()
        open(spot(.horizontal))
        XCTAssertTrue(element("lookup.needsDictionary").exists, "No dictionary prompt:\n\(app.debugDescription)")
        let download = app.buttons["lookup.dictionary.download"]
        XCTAssertTrue(download.waitForExistence(slow: 3), "No Download button")
        download.tap()
        let message = element("lookup.dictionary.message")
        XCTAssertTrue(message.waitForExistence(slow: 10), "No message:\n\(app.debugDescription)")
        XCTAssertEqual(message.label, "Dictionary isn't available yet. Try again later.")
    }

    // MARK: Vertical reader

    /// The vertical reader reads its pages too: a hold on the bubble opens
    /// the panel. The strip's pages are one accessibility element each, so
    /// the test holds where the demo page draws the bubble.
    func testVerticalReaderLooksUpAHeldBubble() {
        // Disabled tap zones: nothing scrolls under the finger.
        launchReader(["-readerLookUp", "1", "-readerMode", "webtoon", "-readerTapZones", "disabled"])
        let page = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'reader.webtoon.page.' AND identifier ENDSWITH '.0'")).firstMatch
        XCTAssertTrue(page.waitForExistence(slow: 15), "No first strip page:\n\(app.debugDescription)")
        // The horizontal bubble's middle (`DemoJapanesePage`: starts at x 0.08, y 0.62 of the page),
        // which every supported iOS reads.
        let spot = page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.67))
        let deadline = Date().addingTimeInterval(Self.scanTimeout)
        while !element("lookup.panel").exists, Date() < deadline {
            spot.press(forDuration: Self.hold)
            if element("lookup.panel").waitForExistence(slow: 3) { break }
        }
        waitForPanel()
        XCTAssertTrue(element("lookup.sentence").label.contains("猫"), "Sentence: \(element("lookup.sentence").label)")
        XCTAssertTrue(element("lookup.card.word").exists, "No card")
    }

    // MARK: Settings

    /// Settings > Default Reader Settings > All Readers > Japanese Look Up: the switch,
    /// the language, hold and voice rows, the dictionary page and the
    /// credits the dictionary's licences ask for.
    func testSettingsShowTheDictionaryAndItsSources() {
        checkDictionarySettings(.portrait, "light")
        checkDictionarySettings(.landscapeLeft, "dark")
    }

    private func checkDictionarySettings(_ orientation: UIDeviceOrientation, _ appearance: String) {
        XCUIDevice.shared.orientation = orientation
        defer { XCUIDevice.shared.orientation = .portrait }
        let way = "\(appearance) \(orientation == .portrait ? "portrait" : "landscape")"
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-uiTestingAppearance", appearance, "-lookupDictionaryFixture", Self.fixture, "-lookupPackIndex", Self.packIndex]
        app.launch()
        let tab = app.tabBars.buttons["Settings"].exists ? app.tabBars.buttons["Settings"] : app.buttons["Settings"].firstMatch
        XCTAssertTrue(tab.waitForExistence(slow: 10), "No Settings tab")
        tab.tap()
        let readerDefaults = element("settings.readerDefaults")
        XCTAssertTrue(readerDefaults.waitForExistence(slow: 10), "No Default Reader Settings row")
        readerDefaults.tap()
        element("readerDefaults.allReaders").tap()
        // Each row is checked as it comes on screen, top to bottom: the form
        // drops rows that scroll away, so the switch can be gone by the time
        // the Dictionary row shows (the form grew a row above it).
        for id in ["readerDefaults.lookUp", "readerDefaults.lookUpLanguage", "readerDefaults.lookUpHold",
                   "readerDefaults.lookUpVoice", "readerDefaults.lookUpDictionary"] {
            let row = element(id)
            XCTAssertTrue(row.scrolledIntoView(in: app, swipes: 14), id == "readerDefaults.lookUp" ? "No Look Up switch" : "No \(id) row")
        }
        let dictionary = element("readerDefaults.lookUpDictionary")
        dictionary.tap()
        XCTAssertTrue(element("lookupSettings.installed").waitForExistence(slow: 5), "Test dictionary not shown as installed")
        // The test file can't be deleted.
        XCTAssertFalse(element("lookupSettings.delete").exists)
        // Every language of the index, with its size and a Download button.
        let meanings = element("lookupSettings.meanings")
        XCTAssertTrue(meanings.scrolledIntoView(in: app), "No Meanings in Other Languages row")
        meanings.tap()
        XCTAssertTrue(element("lookupMeanings.ger.button").waitForExistence(slow: 5), "German isn't listed")
        XCTAssertEqual(element("lookupMeanings.ger.status").label, "4.3 MB")
        attachScreenshot("Meanings in Other Languages, \(way)")
        app.navigationBars.buttons.firstMatch.tap()
        let sources = element("lookupSettings.sources")
        XCTAssertTrue(sources.scrolledIntoView(in: app), "No Dictionary Sources row")
        sources.tap()
        // Checked as each one comes on screen: the form drops rows that scroll away.
        let credits = [("lookupSources.edrdg", "Electronic Dictionary Research and Development Group"),
                       ("lookupSources.kanjium", "Kanjium"), ("lookupSources.jlpt", "unofficial"),
                       ("lookupSources.database", "CC BY-SA 4.0"),
                       ("lookupSources.file.learner-gloss-kor.sqlite.gz", "National Institute of Korean Language")]
        for (id, text) in credits {
            let credit = element(id)
            XCTAssertTrue(credit.scrolledIntoView(in: app, swipes: 24), "No \(id) credit:\n\(app.debugDescription)")
            XCTAssertTrue(credit.label.contains(text), "\(id) reads: \(credit.label)")
        }
        attachScreenshot("Dictionary Sources files, \(way)")
    }

    /// Settings > Default Reader Settings > All Readers > Japanese Look Up > Word Chip
    /// Colors (Look mockup): three choices with sample chips; a tap picks one
    /// at once and the row behind says it. Shot in both orientations, Light
    /// and Dark.
    func testWordChipColorsPage() {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            defer { XCUIDevice.shared.orientation = .portrait }
            for appearance in ["light", "dark"] {
                // No -lookup.chipColors argument here: an argument beats what the
                // page saves, so a tap would never show.
                app = XCUIApplication()
                app.launchArguments = ["-uiTesting", "-uiTestingAppearance", appearance]
                app.launch()
                let tab = app.tabBars.buttons["Settings"].exists ? app.tabBars.buttons["Settings"] : app.buttons["Settings"].firstMatch
                XCTAssertTrue(tab.waitForExistence(slow: 10), "No Settings tab")
                tab.tap()
                let readerDefaults = element("settings.readerDefaults")
                XCTAssertTrue(readerDefaults.waitForExistence(slow: 10), "No Default Reader Settings row")
                readerDefaults.tap()
                element("readerDefaults.allReaders").tap()
                let row = element("readerDefaults.lookUpChipColors")
                XCTAssertTrue(row.scrolledIntoView(in: app, swipes: 10), "No Word Chip Colors row")
                row.tap()
                let partOfSpeech = element("chipColors.partOfSpeech"), jlpt = element("chipColors.jlpt")
                XCTAssertTrue(jlpt.waitForExistence(slow: 5), "No JLPT Level choice")
                pick(partOfSpeech)
                attachScreenshot("word-chip-colors-\(orientation == .portrait ? "portrait" : "landscape")-\(appearance)")
                pick(jlpt)
                XCTAssertFalse(partOfSpeech.isSelected)
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(row.waitForExistence(slow: 5))
                XCTAssertTrue(row.label.contains("JLPT Level"), "Row reads: \(row.label)")
                // Put the default back: the setting outlives the app.
                row.tap()
                pick(partOfSpeech)
                app.terminate()
            }
        }
    }

    private func pick(_ choice: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        choice.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: choice)],
                                        timeout: 3 * ciSlow), .completed, "\(choice.identifier) didn't take", file: file, line: line)
    }

    // MARK: Helpers

    /// Longer than Look Up's hold (`LookupHold.standard`, 0.5 s; up to 1.0 s).
    private static let hold: TimeInterval = 1.3

    /// Holds text until the panel opens. Again after a moment: the first
    /// read in a fresh simulator loads the text recognition models and can
    /// outlast the hold, and the first touch after launch can only put away
    /// the reading-direction arrow.
    private func open(_ spot: XCUICoordinate, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(Self.scanTimeout)
        while Date() < deadline {
            spot.press(forDuration: Self.hold)
            if element("lookup.panel").waitForExistence(slow: 3) { return }
        }
        waitForPanel(file: file, line: line)
    }

    /// Closes the panel like a person: the side panel's close button, or the
    /// sheet dragged down.
    private func closePanel() {
        let close = app.buttons["lookup.close"]
        if close.exists {
            sleep(1) // Still sliding up, the tap lands on the button below it.
            close.tap()
            return
        }
        let panel = element("lookup.panel")
        for _ in 0..<3 where panel.exists {
            panel.swipeDown(velocity: .fast)
            _ = panel.waitForNonExistence(timeout: 2)
        }
    }

    /// As ReaderTouchUITests: drag the iPhone sheet down by its top edge, tap
    /// outside the iPad popover.
    private func closeOptions() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
        } else {
            let panel: CGRect = element("reader.options.panel").frame
            let screen: CGRect = window.frame
            let origin = window.coordinate(withNormalizedOffset: .zero)
            let grab = origin.withOffset(CGVector(dx: panel.midX, dy: max(screen.minY + 2, panel.minY - 6)))
            grab.press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: panel.midX, dy: screen.maxY - 10)))
            for _ in 0..<4 where element("reader.menu").exists {
                sleep(1)
                if element("reader.menu").exists { element("reader.menu").swipeDown(velocity: .fast) }
            }
        }
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Options didn't close")
    }
}
