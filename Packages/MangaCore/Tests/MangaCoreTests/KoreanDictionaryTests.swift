import XCTest
@testable import MangaCore

/// Korean deinflection and the Korean dictionary files (docs/LOOKUP.md,
/// "Korean dictionary"). The forms are textbook conjugations; the entries
/// are written by KoreanDictionaryWriter.
final class KoreanDictionaryTests: XCTestCase {
    private func lemmas(_ text: String) -> [String] { KoreanDeinflector.candidates(text).map(\.text) }

    private func assertFinds(_ text: String, _ lemma: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(lemmas(text).contains(lemma), "\(text) should give \(lemma): \(lemmas(text).prefix(12))", file: file, line: line)
    }

    func testHangulSplitsAndJoins() throws {
        let s = try XCTUnwrap(Hangul.split("갔"))
        XCTAssertEqual(s, Hangul.Syllable(lead: "ㄱ", vowel: "ㅏ", tail: "ㅆ"))
        XCTAssertEqual(Hangul.join(.init(lead: "ㅎ", vowel: "ㅏ", tail: "ㄱ")), "학")
        XCTAssertNil(Hangul.split("a"))
        XCTAssertNil(Hangul.split("ㄱ"))
        XCTAssertTrue(KoreanDeinflector.candidates("cat").isEmpty)
    }

    func testRegularEndings() {
        assertFinds("먹어요", "먹다")
        assertFinds("먹어", "먹다")
        assertFinds("먹었다", "먹다")
        assertFinds("먹었어요", "먹다")
        assertFinds("먹습니다", "먹다")
        assertFinds("먹겠습니다", "먹다")
        assertFinds("먹는", "먹다")
        assertFinds("먹고", "먹다")
        assertFinds("먹으면", "먹다")
        assertFinds("먹지만", "먹다")
        assertFinds("먹어서", "먹다")
        assertFinds("먹는다", "먹다")
        assertFinds("갑니다", "가다")
        assertFinds("갔어요", "가다")
        assertFinds("가면", "가다")
        assertFinds("간다", "가다")
        assertFinds("가셨어요", "가다")
        assertFinds("가세요", "가다")
        assertFinds("했습니다", "하다")
        assertFinds("해요", "하다")
        assertFinds("공부했어요", "공부하다")
        assertFinds("와요", "오다")
        assertFinds("봐요", "보다")
        assertFinds("줘", "주다")
        assertFinds("배워요", "배우다")
        assertFinds("돼요", "되다")
        assertFinds("마셔요", "마시다")
        assertFinds("예쁜", "예쁘다")
        assertFinds("갈까요", "가다")
    }

    func testIrregularStems() {
        assertFinds("추워", "춥다")          // ㅂ
        assertFinds("추워서", "춥다")
        assertFinds("추운", "춥다")
        assertFinds("추웠다", "춥다")
        assertFinds("도와요", "돕다")
        assertFinds("들어요", "듣다")        // ㄷ
        assertFinds("들으면", "듣다")
        assertFinds("나아요", "낫다")        // ㅅ
        assertFinds("나으면", "낫다")
        assertFinds("하얘", "하얗다")        // ㅎ
        assertFinds("하얀", "하얗다")
        assertFinds("그래요", "그렇다")
        assertFinds("몰라요", "모르다")      // 르
        assertFinds("불러", "부르다")
        assertFinds("써요", "쓰다")          // 으 drops
        assertFinds("바빠요", "바쁘다")
        assertFinds("압니다", "알다")        // ㄹ drops
        assertFinds("사는", "살다")
    }

    func testNounsParticlesAndCopula() {
        assertFinds("학교에서", "학교")
        assertFinds("학교에서는", "학교")
        assertFinds("친구를", "친구")
        assertFinds("책이에요", "책")
        assertFinds("학생입니다", "학생")
        assertFinds("친구예요", "친구")
        // The printed text itself comes first, with no steps.
        XCTAssertEqual(KoreanDeinflector.candidates("학교").first, KoreanDeinflection(text: "학교", steps: []))
    }

    func testStepsSayWhatCameOff() throws {
        let past = try XCTUnwrap(KoreanDeinflector.candidates("먹었어요").first { $0.text == "먹다" })
        XCTAssertEqual(past.steps, ["past (었)", "informal (어)", "polite (요)"])
        let cold = try XCTUnwrap(KoreanDeinflector.candidates("추워").first { $0.text == "춥다" })
        XCTAssertEqual(cold.steps, ["ㅂ irregular", "informal (어)"])
        let school = try XCTUnwrap(KoreanDeinflector.candidates("학교에서는").first { $0.text == "학교" })
        XCTAssertEqual(school.steps.count, 2)
    }

    func testDictionaryAndMeanings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("korean-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let base = dir.appendingPathComponent("learner-ko.sqlite").path
        let writer = try KoreanDictionaryWriter(path: base)
        try writer.add(KoreanEntry(id: 73276, word: "학교", partOfSpeech: "명사", level: .beginner, origin: "學校",
                                   pronunciation: "학꾜", senses: [KoreanSense(definition: "학생을 교육하는 기관.", examples: ["학교 앞."])]))
        try writer.add(KoreanEntry(id: 72146, word: "춥다", partOfSpeech: "형용사", level: .beginner,
                                   senses: [KoreanSense(definition: "대기의 온도가 낮다.")]), forms: ["추워", "추운"])
        try writer.add(KoreanEntry(id: 74104, word: "듣다", homonym: 1, partOfSpeech: "동사", level: .beginner,
                                   senses: [KoreanSense(definition: "귀로 소리를 알아차리다.")]), forms: ["들어", "들으니"])
        try writer.add(KoreanEntry(id: 50557, word: "듣다", homonym: 2, partOfSpeech: "동사", level: .advanced,
                                   senses: [KoreanSense(definition: "눈물이나 빗물 등이 방울져 떨어지다.")]), forms: ["들어"])
        try writer.finish()
        let english = dir.appendingPathComponent("learner-ko-eng.sqlite").path
        let glossWriter = try KoreanGlossWriter(path: english, language: "eng")
        try glossWriter.add(entry: 73276, senses: [KoreanGloss(glosses: ["school"], explanation: "An institution that educates students.")])
        try glossWriter.add(entry: 50557, senses: [nil])
        try glossWriter.finish()

        let dictionary = try KoreanDictionary(path: base)
        let school = try XCTUnwrap(dictionary.entries(form: "학교").first)
        XCTAssertEqual(school.origin, "學校")
        XCTAssertEqual(school.level, .beginner)
        XCTAssertEqual(school.senses.first?.examples, ["학교 앞."])
        XCTAssertEqual(dictionary.entry(72146)?.word, "춥다")

        let finder = KoreanWordFinder(dictionary: dictionary)
        // Particles come off.
        XCTAssertEqual(finder.lookup("학교에서는 공부해요").first?.entry.id, 73276)
        // KRDict's own form, and the same word through the rules (추웠다 isn't listed).
        XCTAssertEqual(finder.lookup("추워").first?.entry.word, "춥다")
        XCTAssertEqual(finder.lookup("추웠다").first?.entry.word, "춥다")
        // Two 듣다 entries: the beginner one first.
        XCTAssertEqual(finder.lookup("들어요").map(\.entry.id), [74104, 50557])
        XCTAssertTrue(finder.lookup("cat").isEmpty)

        let meanings = try KoreanGlossDictionary(path: english)
        XCTAssertEqual(meanings.language, "eng")
        XCTAssertEqual(meanings.senses(73276)?.first??.glosses, ["school"])
        XCTAssertEqual(meanings.senses(50557)?.count, 1)
        XCTAssertNil(meanings.senses(50557)?.first ?? nil)
        XCTAssertNil(meanings.senses(1))

        // A file of the other kind is refused.
        XCTAssertThrowsError(try KoreanDictionary(path: english))
        XCTAssertThrowsError(try KoreanGlossDictionary(path: base))
    }

    /// A small dictionary for the page tests: verbs whose KRDict forms
    /// match a noun + particle reading too (가는, 사는, 나는).
    private func pageDictionary(_ dir: URL) throws -> (KoreanWordFinder, String) {
        let base = dir.appendingPathComponent("learner-ko.sqlite").path
        let writer = try KoreanDictionaryWriter(path: base)
        func add(_ id: Int, _ word: String, _ pos: String, _ level: KoreanLevel?, _ forms: [String] = [],
                 pronunciation: String? = nil, origin: String? = nil) throws {
            try writer.add(KoreanEntry(id: id, word: word, partOfSpeech: pos, level: level, origin: origin,
                                       pronunciation: pronunciation,
                                       senses: [KoreanSense(definition: "\(word)의 뜻.", examples: ["\(word) 예."])]), forms: forms)
        }
        try add(27500, "가다", "동사", .beginner, ["가는", "가"])
        try add(27733, "가", "명사", .advanced)
        try add(49419, "사다", "동사", .beginner, ["사는"])
        try add(69579, "살다", "동사", .beginner, ["사는"])
        try add(58114, "사", "수사", .beginner)
        try add(62210, "나다", "동사", .beginner, ["나는"])
        try add(60931, "나", "대명사", .beginner)
        try add(18795, "나-", "품사 없음", nil, ["나"])
        try add(73276, "학교", "명사", .beginner, pronunciation: "학꾜", origin: "學校")
        try add(70001, "생활", "명사", .intermediate)
        try add(72300, "먹다", "동사", .beginner, pronunciation: "먹따")
        try writer.finish()
        let english = dir.appendingPathComponent("learner-ko-eng.sqlite").path
        let glosses = try KoreanGlossWriter(path: english, language: "eng")
        try glosses.add(entry: 73276, senses: [KoreanGloss(glosses: ["school"], explanation: "An institution that educates students.")])
        try glosses.add(entry: 72300, senses: [KoreanGloss(glosses: ["eat"])])
        try glosses.finish()
        return (KoreanWordFinder(dictionary: try KoreanDictionary(path: base)), english)
    }

    private func temporaryDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("korean-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Words a verb form and a noun + particle could both be: the verb
    /// first, unless the noun is an easier word, and a pronoun ahead of a
    /// verb at the same level (나는 is "I").
    func testRankingOfVerbFormsAndParticles() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (finder, _) = try pageDictionary(dir)
        XCTAssertEqual(finder.lookup("가는").map(\.entry.word), ["가다", "가"])
        XCTAssertEqual(finder.lookup("사는").map(\.entry.word), ["사다", "살다", "사"])
        XCTAssertEqual(finder.lookup("나는").map(\.entry.word), ["나", "나다", "나-"])
    }

    /// A word known only by its start is split there, down to two syllables;
    /// a name the dictionary lacks stays one unknown word.
    func testSegmentsAKoreanBubble() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (finder, _) = try pageDictionary(dir)
        XCTAssertEqual(finder.lookup("학교생활").first?.partOf, "학교생활")
        XCTAssertNil(finder.lookup("학교").first?.partOf)
        // One syllable is too short a start: 민 isn't looked up for 민수.
        XCTAssertTrue(finder.lookup("민수").isEmpty)

        let tokens = finder.tokens("학교생활, 민수는 먹었어요!")
        XCTAssertEqual(tokens.map(\.surface), ["학교", "생활", ", ", "민수는", " ", "먹었어요", "!"])
        XCTAssertEqual(tokens.map(\.range), [0..<2, 2..<4, 4..<6, 6..<9, 9..<10, 10..<14, 14..<15])
        XCTAssertEqual(tokens[0].match?.korean?.entry.word, "학교")
        XCTAssertEqual(tokens[1].match?.korean?.partOf, "학교생활")
        XCTAssertNil(tokens[3].match)
        XCTAssertTrue(tokens[3].isUnknownJapanese)
        XCTAssertFalse(tokens[2].isUnknownJapanese)
        XCTAssertEqual(tokens[5].match?.korean?.entry.word, "먹다")
        // The stand-in entry never shares a number with a JMdict entry.
        XCTAssertEqual(tokens[5].match?.entry.id, -72300)
        XCTAssertEqual(finder.tokens("가는").first?.alternatives.map { $0.korean?.entry.word }, ["가"])
    }

    func testKoreanCard() throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (finder, englishPath) = try pageDictionary(dir)
        let english = try KoreanGlossDictionary(path: englishPath)
        let school = try XCTUnwrap(finder.lookup("학교에서").first)
        let card = LookupCard(korean: school, language: "en", glosses: english)
        XCTAssertTrue(card.isKorean)
        XCTAssertEqual(card.word, "학교")
        XCTAssertEqual(card.reading, "학꾜")
        XCTAssertEqual(card.origin, "學校")
        XCTAssertEqual(card.koreanLevel, .beginner)
        XCTAssertEqual(card.formDescription, "학교에서 = 학교 + particle 에서")
        XCTAssertEqual(card.senses.first?.partsOfSpeech, ["noun"])
        XCTAssertEqual(card.senses.first?.glosses, ["school"])
        XCTAssertEqual(card.senses.first?.explanations, ["An institution that educates students."])
        XCTAssertEqual(card.senses.first?.definition, "학교의 뜻.")
        XCTAssertEqual(card.senses.first?.examples, ["학교 예."])
        XCTAssertEqual(card.meaningSource, .target)

        // Korean: the definitions are the meanings.
        let korean = LookupCard(korean: school, language: "ko", glosses: nil)
        XCTAssertEqual(korean.meaningSource, .target)
        XCTAssertEqual(korean.senses.first?.glosses, [])
        // French isn't downloaded; German has no KRDict meanings, so English stands in.
        XCTAssertEqual(LookupCard(korean: school, language: "fr", glosses: nil).meaningSource, .englishNotDownloaded)
        XCTAssertEqual(LookupCard(korean: school, language: "de", glosses: english).meaningSource, .englishNoLanguage)
        let eat = try XCTUnwrap(finder.lookup("먹었어요").first)
        XCTAssertEqual(LookupCard(korean: eat, language: "en", glosses: english).formDescription,
                       "먹었어요 = 먹다 + past (었) + informal (어) + polite (요)")
        let life = try XCTUnwrap(finder.tokens("학교생활")[1].match?.korean)
        XCTAssertEqual(LookupCard(korean: life, language: "en", glosses: english).meaningSource, .englishMissingForWord)
        XCTAssertEqual(LookupCard(korean: life, language: "en", glosses: english).formDescription, "생활: part of 학교생활")

        XCTAssertEqual(KoreanDictionaryRelease.packCode(for: "fr"), "fre")
        XCTAssertEqual(KoreanDictionaryRelease.packCode(for: "zh-Hant"), "zho")
        XCTAssertEqual(KoreanDictionaryRelease.packCode(for: "de"), "eng")
        XCTAssertNil(KoreanDictionaryRelease.packCode(for: "ko"))
    }

    /// Korean lines stay in a bubble with their word spaces, one at the end
    /// of each line so two lines don't run together.
    func testKoreanPageLines() {
        XCTAssertTrue(PageTextGrouping.isLookUpText("안녕하세요"))
        XCTAssertFalse(PageTextGrouping.isLookUpText("123 OK"))
        let line = PageTextLine(text: "밥  먹었어?", box: TextBox(x: 0, y: 0, width: 0.5, height: 0.05),
                                characterBoxes: Array(repeating: TextBox(x: 0, y: 0, width: 0.01, height: 0.05), count: 7),
                                isVertical: false)
        let kept = PageTextGrouping.withoutSpaces(line)
        XCTAssertEqual(kept.text, "밥 먹었어? ")
        XCTAssertEqual(kept.characterBoxes.count, kept.text.count)
        XCTAssertNil(kept.characterBoxes[1])
        // Japanese still loses its spaces.
        let japanese = PageTextLine(text: "ね え", box: line.box, characterBoxes: [nil, nil, nil], isVertical: false)
        XCTAssertEqual(PageTextGrouping.withoutSpaces(japanese).text, "ねえ")
    }

    /// Automatic reads a page as Korean too when the Japanese read is
    /// hardly kana: Hangul read as Japanese comes out as stray kanji.
    func testWhatLooksJapanese() {
        XCTAssertTrue(LookUpPageLanguage.looksJapanese("お前、何してんの!?"))
        XCTAssertTrue(LookUpPageLanguage.looksJapanese("本当に"))
        XCTAssertFalse(LookUpPageLanguage.looksJapanese("口卜叶 曰リ"))
        XCTAssertFalse(LookUpPageLanguage.looksJapanese("OK!"))
    }

    /// Automatic's choice between the Japanese and the Korean read, with
    /// reads like the ones recognition gave in the PR 739 review.
    func testAutomaticPicksTheReadOfItsOwnScript() {
        func read(_ text: String, _ confidence: Double) -> [PageTextLine] {
            [PageTextLine(text: text, box: TextBox(x: 0, y: 0, width: 1, height: 1), characterBoxes: [],
                          isVertical: false, confidence: confidence)]
        }
        // A sure Japanese read needs no Korean one; an unsure one does.
        XCTAssertTrue(LookUpPageLanguage.japaneseIsSure(read("学校に行った", 0.9)))
        XCTAssertFalse(LookUpPageLanguage.japaneseIsSure(read("計のフトスト！", 0.3)))
        XCTAssertFalse(LookUpPageLanguage.japaneseIsSure([]))
        XCTAssertFalse(LookUpPageLanguage.japaneseIsSure(read("行方不明", 1)))
        // Korean that Japanese recognition read as nothing, or as kana.
        XCTAssertTrue(LookUpPageLanguage.prefersKorean(japanese: [], korean: read("안녕하세요", 0.5)))
        XCTAssertTrue(LookUpPageLanguage.prefersKorean(japanese: read("計のフトスト！", 0.3), korean: read("학교에 가자!", 0.8)))
        // A kanji-only Japanese bubble that Korean recognition turns into
        // stray Hangul stays Japanese, ties included.
        XCTAssertFalse(LookUpPageLanguage.prefersKorean(japanese: read("行方不明", 0.5), korean: read("소소스스", 0.3)))
        XCTAssertFalse(LookUpPageLanguage.prefersKorean(japanese: read("父上", 0.5), korean: read("소노", 0.5)))
        // Nothing in either: Japanese.
        XCTAssertFalse(LookUpPageLanguage.prefersKorean(japanese: [], korean: []))
    }
}
