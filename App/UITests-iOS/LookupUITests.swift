import XCTest

/// Japanese Look Up on iPhone and iPad (LKP-06 to LKP-09, docs/LOOKUP.md).
/// The demo reader's first two pages carry Japanese drawn in code
/// (`-readerDemoJapanese 1`, `DemoJapanesePage`), read by the system's
/// text recognition like any page. Words come from the small fixture
/// dictionary in MangaCore's tests (CC BY-SA 4.0), which the simulator
/// reads straight from the Mac's checkout; nothing is downloaded.
final class LookupUITests: XCTestCase {
    private var app: XCUIApplication!

    /// `Fixtures/LookupDictionary/fixture.json`, found from this file's path.
    private static let fixture: String = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/MangaCore/Tests/MangaCoreTests/Fixtures/LookupDictionary/fixture.json").path

    /// Text recognition runs once a page is on screen; the first scan in a
    /// fresh simulator loads the models and can take a while.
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

    /// The tap target over the recognised bubble whose text contains `text`.
    private func bubble(containing text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'reader.lookup.bubble.' AND label CONTAINS %@", text))
            .firstMatch
    }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        if !label.exists { window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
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
        XCTAssertTrue(element("lookup.panel").waitForExistence(timeout: 5),
                      "Look Up panel didn't open:\n\(app.debugDescription)", file: file, line: line)
    }

    // MARK: Paged reader

    /// The reader option turns Look Up on; a hold on a bubble then opens the
    /// panel with its card, and doesn't turn the page.
    func testReaderOptionTurnsLookUpOnAndAHoldOpensTheCard() {
        launchReader([])
        XCTAssertTrue(element("reader.paged").waitForExistence(timeout: 15), "Reader did not appear")
        // Off by default: the page's text isn't read and there's no Look Up cue.
        sleep(2)
        XCTAssertFalse(bubble(containing: "魚").exists, "Look Up was on before it was turned on")
        XCTAssertFalse(element("reader.lookupBadge").exists, "Look Up cue showed while off")

        // The first touch after launch can go to putting away the
        // reading-direction arrow: try again until the options are up.
        for _ in 0..<3 where !element("reader.menu").exists {
            if !element("reader.chrome.options").exists { window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            if element("reader.chrome.options").waitForExistence(timeout: 2) { element("reader.chrome.options").tap() }
            _ = element("reader.menu").waitForExistence(timeout: 3)
        }
        XCTAssertTrue(element("reader.menu").exists, "Options didn't open:\n\(app.debugDescription)")
        let row = element("reader.menu.lookUp")
        let menu = element("reader.menu")
        // On an iPhone the options open as a half-height sheet, where each
        // swipe scrolls only a little: pull it to full height first. Then
        // scroll until the row lies inside the menu (isHittable alone
        // passes a row cut off at the sheet's bottom edge).
        let grabber = app.descendants(matching: .any)["Sheet Grabber"]
        if grabber.exists && grabber.isHittable { grabber.swipeUp() ; sleep(1) }
        func rowShown() -> Bool {
            row.exists && !row.frame.isEmpty && menu.frame.contains(row.frame) && row.isHittable
        }
        for _ in 0..<15 where !rowShown() { menu.swipeUp() }
        XCTAssertTrue(row.isHittable, "No Look Up row:\n\(app.debugDescription)")
        row.tap()
        closeOptions()

        // The horizontal bubble: every supported iOS reads it.
        let target = bubble(containing: "魚")
        XCTAssertTrue(target.waitForExistence(timeout: Self.scanTimeout), "The horizontal bubble wasn't read:\n\(app.debugDescription)")
        open(target)
        XCTAssertTrue(element("lookup.sentence").label.contains("猫"), "Sentence: \(element("lookup.sentence").label)")
        XCTAssertTrue(element("lookup.card.word").exists, "No card")
        XCTAssertTrue(element("reader.lookupBadge").exists, "No Look Up cue while on")

        // A hold on text never turned the page or bookmarked it.
        closePanel()
        expectPage("1 / 6")
        let notice = element("reader.notice")
        XCTAssertFalse(notice.exists && notice.label.contains("Bookmarked"), "A hold on text bookmarked the page")
    }

    /// Look Up off (John, 2026-11-30): a hold on text does nothing of Look
    /// Up's (no reading of the page, no panel, no cue); it bookmarks the page
    /// like a hold anywhere.
    func testLookUpOffHoldOnTextOnlyBookmarks() {
        launchReader(["-readerLookUp", "0"])
        let page = element("reader.page.0")
        XCTAssertTrue(page.waitForExistence(timeout: 15), "No first page:\n\(app.debugDescription)")
        sleep(3)
        // Where the demo page draws its horizontal bubble (`DemoJapanesePage`).
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.67)).press(forDuration: 1.5)
        // Bookmarked: the top bar's button says so, or the ribbon shows with the bars hidden.
        let marked = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.element("reader.chrome.bookmark").label == "Remove Bookmark" || self.element("reader.bookmarked").exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [marked], timeout: 5), .completed,
                       "The hold didn't bookmark:\n\(app.debugDescription)")
        XCTAssertFalse(element("lookup.panel").exists, "Look Up opened while off")
        XCTAssertFalse(bubble(containing: "魚").exists, "The page was read while Look Up was off")
        XCTAssertFalse(element("reader.lookupBadge").exists, "Look Up cue showed while off")
    }

    /// With Look Up on, a tap on text is a tap: it never opens Look Up.
    func testATapOnTextDoesNotLookUp() {
        launchReader(["-readerLookUp", "1", "-readerTapZones", "disabled"])
        let target = bubble(containing: "魚")
        XCTAssertTrue(target.waitForExistence(timeout: Self.scanTimeout), "The horizontal bubble wasn't read:\n\(app.debugDescription)")
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        XCTAssertFalse(element("lookup.panel").waitForExistence(timeout: 2), "A tap on text opened Look Up")
    }

    /// The cue's menu turns Look Up off for the series: the outlines and the cue go.
    func testTheCueTurnsLookUpOff() {
        launchReader(["-readerLookUp", "1"])
        let target = bubble(containing: "魚")
        XCTAssertTrue(target.waitForExistence(timeout: Self.scanTimeout), "The horizontal bubble wasn't read")
        let badge = element("reader.lookupBadge")
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "No Look Up cue:\n\(app.debugDescription)")
        // The first touch after launch can go to putting away the
        // reading-direction arrow or the tap zones: try again.
        // iPad shows the dialog as a popover whose button can appear twice.
        let off = app.buttons["reader.lookupBadge.turnOff"].firstMatch
        for _ in 0..<3 where !off.exists {
            badge.tap()
            _ = off.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(off.exists, "No Turn Off in the cue's menu:\n\(app.debugDescription)")
        off.tap()
        XCTAssertTrue(badge.waitForNonExistence(timeout: 5), "The cue stayed after turning Look Up off")
        XCTAssertTrue(target.waitForNonExistence(timeout: 5), "The page kept its Look Up layer")
    }

    /// Another target language: the panel's words follow it, and a card says
    /// its meanings are English until that language's meanings are downloaded.
    func testTargetLanguageChangesThePanel() {
        launchReader(["-readerLookUp", "1", "-readerLookUpLanguage", "de", "-lookupDictionaryRelease", "unpublished"])
        let target = bubble(containing: "魚")
        XCTAssertTrue(target.waitForExistence(timeout: Self.scanTimeout), "The horizontal bubble wasn't read")
        open(target)
        let language = element("lookup.language")
        XCTAssertTrue(language.waitForExistence(timeout: 3), "No language button:\n\(app.debugDescription)")
        XCTAssertEqual(language.value as? String, "Deutsch")
        if app.buttons["lookup.speakSentence"].exists {
            XCTAssertEqual(app.buttons["lookup.speakSentence"].label, "Vorlesen")
        }
        let note = element("lookup.card.meaningNote")
        XCTAssertTrue(note.waitForExistence(timeout: 3), "No note on the English meanings:\n\(app.debugDescription)")
        XCTAssertTrue(note.label.contains("separat"), "Note: \(note.label)")
        // Speak and Translate Sentence share the language button's height.
        if app.buttons["lookup.speakSentence"].exists {
            XCTAssertEqual(app.buttons["lookup.speakSentence"].frame.height, language.frame.height, accuracy: 1)
        }
    }

    /// Vertical Japanese and a conjugated verb: the card shows the
    /// dictionary form, how the printed form is built and a hiragana reading.
    /// The system's text recognition reads vertical lines from iOS 26; on
    /// iOS 18 it returns nothing for them (docs/LOOKUP.md, "Which iOS").
    func testVerticalBubbleShowsTheDictionaryForm() throws {
        guard #available(iOS 26, *) else {
            throw XCTSkip("iOS 18's text recognition doesn't read vertical Japanese; Look Up reads it from iOS 26")
        }
        launchReader(["-readerLookUp", "1"])
        let target = bubble(containing: "集め")
        XCTAssertTrue(target.waitForExistence(timeout: Self.scanTimeout), "The vertical bubble wasn't read:\n\(app.debugDescription)")
        open(target)
        XCTAssertTrue(element("lookup.sentence").label.contains("材料"), "Sentence: \(element("lookup.sentence").label)")

        // The word chip for the conjugated verb: its card shows the dictionary form.
        let verb = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '集めてる'")).firstMatch
        XCTAssertTrue(verb.waitForExistence(timeout: 3), "No 集めてる word:\n\(element("lookup.words").debugDescription)")
        verb.tap()
        let word = element("lookup.card.word")
        let lemma = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '集める'"), object: word)
        XCTAssertEqual(XCTWaiter().wait(for: [lemma], timeout: 3), .completed, "Card shows \(word.label)")
        XCTAssertTrue(element("lookup.card.form").label.contains("集める"), "Form: \(element("lookup.card.form").label)")
        assertHiragana(element("lookup.card.reading").label)
        XCTAssertTrue(element("lookup.card.kanji").exists, "No kanji section")
        XCTAssertTrue(element("lookup.card.senses").label.contains("1."), "No numbered meanings")

        // A tap on text never turned the page.
        closePanel()
        expectPage("1 / 6")
    }

    /// The other bubble of the page: a word moves the highlight, the second
    /// tap picks the word under the finger, and closing the panel leaves the
    /// page where it was.
    func testHorizontalBubbleAndReadings() {
        launchReader(["-readerLookUp", "1"])
        let target = bubble(containing: "魚")
        XCTAssertTrue(target.waitForExistence(timeout: Self.scanTimeout), "The horizontal bubble wasn't read:\n\(app.debugDescription)")
        open(target)
        XCTAssertTrue(element("lookup.sentence").label.contains("猫"), "Sentence: \(element("lookup.sentence").label)")
        let cat = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == '猫'")).firstMatch
        XCTAssertTrue(cat.waitForExistence(timeout: 3), "No 猫 word")
        cat.tap()
        let word = element("lookup.card.word")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '猫'"), object: word)],
                                        timeout: 3), .completed, "Card shows \(word.label)")
        assertHiragana(element("lookup.card.reading").label)
        // A sound effect is not a dictionary word: no chip for it.
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lookup.word.' AND label == 'ゴゴゴ'")).firstMatch.exists)
        closePanel()
        XCTAssertTrue(element("lookup.panel").waitForNonExistence(timeout: 5), "Panel didn't close")
        expectPage("1 / 6")
    }

    /// Without the dictionary, a hold on text asks for it, and a release
    /// that isn't out yet says so.
    func testWithoutTheDictionaryThePanelAsksForIt() {
        launchReader(["-readerLookUp", "1"], dictionary: false)
        let target = bubble(containing: "魚")
        XCTAssertTrue(target.waitForExistence(timeout: Self.scanTimeout), "The bubble wasn't read:\n\(app.debugDescription)")
        open(target)
        XCTAssertTrue(element("lookup.needsDictionary").exists, "No dictionary prompt:\n\(app.debugDescription)")
        let download = app.buttons["lookup.dictionary.download"]
        XCTAssertTrue(download.waitForExistence(timeout: 3), "No Download button")
        download.tap()
        let message = element("lookup.dictionary.message")
        XCTAssertTrue(message.waitForExistence(timeout: 10), "No message:\n\(app.debugDescription)")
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
        XCTAssertTrue(page.waitForExistence(timeout: 15), "No first strip page:\n\(app.debugDescription)")
        // The horizontal bubble's middle (`DemoJapanesePage`: starts at x 0.08, y 0.62 of the page),
        // which every supported iOS reads.
        let spot = page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.67))
        let deadline = Date().addingTimeInterval(Self.scanTimeout)
        while !element("lookup.panel").exists, Date() < deadline {
            spot.press(forDuration: Self.hold)
            if element("lookup.panel").waitForExistence(timeout: 3) { break }
        }
        waitForPanel()
        XCTAssertTrue(element("lookup.sentence").label.contains("猫"), "Sentence: \(element("lookup.sentence").label)")
        XCTAssertTrue(element("lookup.card.word").exists, "No card")
    }

    // MARK: Settings

    /// Settings > Default Reader Settings > Japanese Look Up: the switch,
    /// the language, hold and voice rows, the dictionary page and the
    /// credits the dictionary's licences ask for.
    func testSettingsShowTheDictionaryAndItsSources() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-lookupDictionaryFixture", Self.fixture]
        app.launch()
        let tab = app.tabBars.buttons["Settings"].exists ? app.tabBars.buttons["Settings"] : app.buttons["Settings"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "No Settings tab")
        tab.tap()
        let readerDefaults = element("settings.readerDefaults")
        XCTAssertTrue(readerDefaults.waitForExistence(timeout: 10), "No Default Reader Settings row")
        readerDefaults.tap()
        let dictionary = element("readerDefaults.lookUpDictionary")
        for _ in 0..<8 where !(dictionary.exists && dictionary.isHittable) { app.swipeUp() }
        XCTAssertTrue(element("readerDefaults.lookUp").exists, "No Look Up switch")
        for id in ["readerDefaults.lookUpLanguage", "readerDefaults.lookUpHold", "readerDefaults.lookUpVoice"] {
            XCTAssertTrue(element(id).exists, "No \(id) row")
        }
        dictionary.tap()
        XCTAssertTrue(element("lookupSettings.installed").waitForExistence(timeout: 5), "Test dictionary not shown as installed")
        // The test file can't be deleted.
        XCTAssertFalse(element("lookupSettings.delete").exists)
        let sources = element("lookupSettings.sources")
        for _ in 0..<4 where !(sources.exists && sources.isHittable) { app.swipeUp() }
        sources.tap()
        // Checked as each one comes on screen: the form drops rows that scroll away.
        let credits = [("lookupSources.edrdg", "Electronic Dictionary Research and Development Group"),
                       ("lookupSources.kanjium", "Kanjium"), ("lookupSources.jlpt", "unofficial"),
                       ("lookupSources.database", "CC BY-SA 4.0")]
        for (id, text) in credits {
            let credit = element(id)
            for _ in 0..<6 where !credit.exists { app.swipeUp() }
            XCTAssertTrue(credit.exists, "No \(id) credit:\n\(app.debugDescription)")
            XCTAssertTrue(credit.label.contains(text), "\(id) reads: \(credit.label)")
        }
    }

    // MARK: Helpers

    /// Longer than Look Up's hold (`LookupHold.standard`, 0.8 s).
    private static let hold: TimeInterval = 1.3

    /// Holds a bubble until the panel opens. Below its middle: the vertical
    /// bubble sits at the top of the page, where a system banner can come
    /// down over it at launch. Again after a moment: right after launch the
    /// page text can come from the cache before the reader has settled, and
    /// the first touch only puts away the reading-direction arrow.
    private func open(_ bubble: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<3 {
            bubble.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(forDuration: Self.hold)
            if element("lookup.panel").waitForExistence(timeout: 3) { return }
        }
        waitForPanel(file: file, line: line)
    }

    /// Closes the panel like a person: the side panel's close button, or the
    /// sheet dragged down.
    private func closePanel() {
        let close = app.buttons["lookup.close"]
        if close.exists {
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
