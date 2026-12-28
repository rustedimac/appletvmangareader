import XCTest
@testable import MangaCore

/// The Look Up target language (docs/LOOKUP.md, "Target language"): which
/// language results show in, the panel's words in it, and meanings from a
/// language's own download.
final class LookupLanguageTests: XCTestCase {
    func testNormalizedKeepsTheLanguageAndChineseScript() {
        XCTAssertEqual(LookupLanguage.normalized("de-AT"), "de")
        XCTAssertEqual(LookupLanguage.normalized("en_US"), "en")
        XCTAssertEqual(LookupLanguage.normalized("pt-BR"), "pt")
        XCTAssertEqual(LookupLanguage.normalized("zh-Hans-CN"), "zh-Hans")
        XCTAssertEqual(LookupLanguage.normalized("zh-TW"), "zh-Hant")
        XCTAssertEqual(LookupLanguage.normalized("zh-HK"), "zh-Hant")
        XCTAssertEqual(LookupLanguage.normalized("zh"), "zh-Hans")
    }

    func testResolveFollowsTheDeviceButNeverJapanese() {
        XCTAssertEqual(LookupLanguage.resolve("", preferred: ["de-DE", "en-US"]), "de")
        XCTAssertEqual(LookupLanguage.resolve("", preferred: ["ja-JP", "ko-KR"]), "ko")
        XCTAssertEqual(LookupLanguage.resolve("", preferred: ["ja-JP"]), "en")
        XCTAssertEqual(LookupLanguage.resolve("", preferred: []), "en")
        XCTAssertEqual(LookupLanguage.resolve("fr", preferred: ["de-DE"]), "fr")
        XCTAssertEqual(LookupLanguage.resolve("ja", preferred: ["de-DE"]), "en")
    }

    func testJMdictCodes() {
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "de-CH"), "ger")
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "en"), "eng")
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "sl"), "slv")
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "ko-KR"), "kor")
        // Through Korean (KRDict).
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "vi-VN"), "vie")
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "th"), "tha")
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "id"), "ind")
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "mn"), "mon")
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "ar-SA"), "ara")
        // Chinese Wiktionary: one file for both scripts.
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "zh-Hans"), "zho")
        XCTAssertEqual(LookupLanguage.jmdictCode(for: "zh-TW"), "zho")
        XCTAssertNil(LookupLanguage.jmdictCode(for: "it"))
    }

    func testTargetsHaveNoJapaneseAndNoDuplicates() {
        let targets = LookupLanguage.targets(available: ["de-DE", "ja", "zh-Hant-TW", "en-GB"])
        XCTAssertFalse(targets.contains("ja"))
        XCTAssertEqual(Set(targets).count, targets.count)
        for code in ["de", "zh-Hant", "en", "hu", "sl", "sv", "vi", "th", "id", "mn", "ar"] { XCTAssertTrue(targets.contains(code), code) }
    }

    // MARK: Panel words

    func testEveryRowHasOneCellPerLanguage() {
        XCTAssertEqual(LookupText.malformedRows, [])
        for key in LookupText.Key.allCases {
            XCTAssertNotNil(LookupText.table[key.rawValue], "no row for \(key)")
        }
    }

    /// The ⓘ legend's title names the colouring in use, in every panel
    /// language (it once said JLPT level over part-of-speech rows).
    func testWordColorTitlesNameTheirColouring() {
        for language in LookupText.languages {
            let text = LookupText(language)
            let jlpt = text(.wordColorsJLPT), kinds = text(.wordColorsPartOfSpeech), plain = text(.wordColors)
            XCTAssertTrue(jlpt.contains("JLPT"), "\(language): \(jlpt)")
            XCTAssertFalse(kinds.contains("JLPT"), "\(language): \(kinds)")
            XCTAssertNotEqual(kinds, plain, language)
            XCTAssertTrue(jlpt.hasPrefix(plain) && kinds.hasPrefix(plain), "\(language): \(plain) / \(jlpt) / \(kinds)")
        }
        XCTAssertEqual(LookupText("ko")(.wordColorsPartOfSpeech), "단어 색: 품사")
    }

    func testEveryPartOfSpeechAndNoteIsTranslated() {
        let text = LookupText("de")
        let english = Set(PartOfSpeechNames.names.values).union(PartOfSpeechNames.miscNotes.values).union(PartOfSpeechNames.fieldNotes.values)
        for term in english {
            XCTAssertNotEqual(text.term(term), term, "\(term) has no German name")
        }
    }

    func testTermsAndTemplates() {
        let de = LookupText("de-DE")
        XCTAssertEqual(de.term("noun"), "Substantiv")
        XCTAssertEqual(de.term("な-adjective"), "な-Adjektiv")
        XCTAssertEqual(de.term("する verb"), "する-Verb")
        XCTAssertEqual(de.term("irregular ぬ verb"), "unregelmäßiges ぬ-Verb")
        XCTAssertEqual(de.term("godan verb (行く)"), "Godan-Verb (行く)")
        XCTAssertEqual(de.term("godan verb (irregular)"), "Godan-Verb (unregelmäßig)")
        XCTAssertEqual(de.term("something new"), "something new")
        XCTAssertEqual(de(.jlpt, "4"), "JLPT N4")
        XCTAssertTrue(de(.jlptNote).contains("2010"))
        XCTAssertEqual(LookupText("fr")(.translateSentence), "Traduire la phrase")
        XCTAssertEqual(LookupText("zh-TW")(.speak), "朗讀")
    }

    func testUntranslatedLanguagesUseEnglish() {
        let thai = LookupText("th")
        XCTAssertEqual(thai.language, "en")
        XCTAssertEqual(thai(.speak), "Speak")
        XCTAssertEqual(thai.term("noun"), "noun")
        XCTAssertFalse(LookupText.covers("th"))
        XCTAssertTrue(LookupText.covers("sv-SE"))
    }

    // MARK: Meanings in another language

    private func glosses(_ language: String, _ rows: [Int: [LookupSense]]) throws -> LookupGlossDictionary {
        let path = NSTemporaryDirectory() + "glosses-\(language)-\(UUID().uuidString).sqlite"
        let writer = try LookupGlossWriter(path: path, language: language)
        for (entry, senses) in rows { try writer.add(entry: entry, senses: senses) }
        try writer.finish()
        return try LookupGlossDictionary(path: path)
    }

    func testCardUsesTheLanguagesMeaningsWhenItHasThem() throws {
        let finder = LookupTestDictionary.finder
        let match = try XCTUnwrap(finder.lookup("猫").first)
        let german = try glosses("ger", [match.entry.id: [LookupSense(partsOfSpeech: ["n"], glosses: ["Katze"])]])
        XCTAssertEqual(german.language, "ger")

        let card = LookupCard(match: match, dictionary: LookupTestDictionary.dictionary, meaningLanguage: "ger", glosses: german)
        XCTAssertEqual(card.meaningSource, .target)
        XCTAssertEqual(card.senses.first?.glosses, ["Katze"])
        XCTAssertEqual(card.senses.first?.partsOfSpeech, ["noun"])
        XCTAssertFalse(card.meaningSource.isFallback)
    }

    /// Chinese Wiktionary mixes the scripts: the card shows the reader's.
    func testChineseMeaningsShowInTheReadersScript() throws {
        XCTAssertEqual(LookupChineseScript(target: "zh-Hans-CN"), .simplified)
        XCTAssertEqual(LookupChineseScript(target: "zh-HK"), .traditional)
        XCTAssertNil(LookupChineseScript(target: "ja"))
        XCTAssertEqual(LookupChineseScript.simplified.convert("學校，貓"), "学校，猫")
        XCTAssertEqual(LookupChineseScript.traditional.convert("学校，猫"), "學校，貓")

        let finder = LookupTestDictionary.finder
        let match = try XCTUnwrap(finder.lookup("猫").first)
        let chinese = try glosses("zho", [match.entry.id: [LookupSense(partsOfSpeech: [], glosses: ["貓"]),
                                                          LookupSense(partsOfSpeech: [], glosses: ["猫"])]])
        let simplified = LookupCard(match: match, dictionary: LookupTestDictionary.dictionary, meaningLanguage: "zho",
                                    glosses: chinese, script: .simplified)
        XCTAssertEqual(simplified.meaningSource, .target)
        // The two spellings are one meaning once converted.
        XCTAssertEqual(simplified.senses.map(\.glosses), [["猫"]])
        let traditional = LookupCard(match: match, dictionary: LookupTestDictionary.dictionary, meaningLanguage: "zho",
                                     glosses: chinese, script: .traditional)
        XCTAssertEqual(traditional.senses.map(\.glosses), [["貓"]])
    }

    func testCardSaysWhyItShowsEnglish() throws {
        let finder = LookupTestDictionary.finder
        let match = try XCTUnwrap(finder.lookup("猫").first)
        let dictionary = LookupTestDictionary.dictionary
        let english = LookupCard(match: match, dictionary: dictionary)
        XCTAssertEqual(english.meaningSource, .english)

        let korean = LookupCard(match: match, dictionary: dictionary, meaningLanguage: "")
        XCTAssertEqual(korean.meaningSource, .englishNoLanguage)
        XCTAssertEqual(korean.senses, english.senses)

        let notDownloaded = LookupCard(match: match, dictionary: dictionary, meaningLanguage: "ger")
        XCTAssertEqual(notDownloaded.meaningSource, .englishNotDownloaded)

        let empty = try glosses("ger", [1: [LookupSense(partsOfSpeech: [], glosses: ["eins"])]])
        let missing = LookupCard(match: match, dictionary: dictionary, meaningLanguage: "ger", glosses: empty)
        XCTAssertEqual(missing.meaningSource, .englishMissingForWord)
        XCTAssertEqual(missing.senses, english.senses)
        XCTAssertTrue(missing.meaningSource.isFallback)
    }

    func testGlossFilesInstallUnderTheirOwnName() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gloss-files-\(UUID().uuidString)")
        let files = LookupDictionaryFiles(directory: directory, kind: .glosses("ger"))
        XCTAssertEqual(files.database.lastPathComponent, "glosses-ger.sqlite")
        XCTAssertEqual(files.manifestFile.lastPathComponent, "glosses-ger.json")
        XCTAssertEqual(files.schema, LookupGlossSchema.version)
        XCTAssertEqual(files.assetName, "learner-gloss-ger.sqlite.gz")
    }

    func testReaderSettingsKeepTheLanguageAndOldSavesDecode() throws {
        let settings = ReaderSettings(lookUp: true, lookUpLanguage: "de")
        let decoded = try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded.lookUpLanguage, "de")
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"lookUp":true}"#.utf8))
        XCTAssertEqual(old.lookUpLanguage, LookupLanguage.device)
    }
}
