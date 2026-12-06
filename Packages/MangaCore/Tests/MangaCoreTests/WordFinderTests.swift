import XCTest
@testable import MangaCore

/// Word finding, furigana and the card on Pepper&Carrot sentences (episode 3,
/// Japanese translation by guruguru, CC BY 4.0) and plain textbook sentences.
/// Tokenizer hints are written out here so the results don't depend on the
/// OS version's tokenizer.
final class WordFinderTests: XCTestCase {
    private let finder = LookupTestDictionary.finder
    private let dictionary = LookupTestDictionary.dictionary

    private func hints(_ boundaries: [Int], _ readings: [(Int, Int, String)] = []) -> TokenizerHints {
        TokenizerHints(boundaries: Set(boundaries), readings: readings.map { (range: $0.0..<$0.1, reading: $0.2) })
    }

    /// "surface=lemma" for words, "‹surface›" for everything else.
    private func summary(_ tokens: [LookupToken]) -> [String] {
        tokens.map { token in token.match.map { "\(token.surface)=\($0.lemma)" } ?? "‹\(token.surface)›" }
    }

    // MARK: Segmentation

    /// John's page (2026-12-04): recognition read 卑猥 as 卑潤, which no
    /// dictionary has, so it was plain text. The furigana printed beside it
    /// (ひわい) is the reading of 卑猥, which shares 卑: the word is mended.
    func testFuriganaMendsAMisreadKanji() {
        let tokens = finder.segment("この卑潤な", hints: .none, furigana: [PageTextRuby(range: 2..<4, reading: "ひわい")])
        let word = tokens.first { $0.range.contains(2) }
        XCTAssertEqual(word?.surface, "卑猥")
        XCTAssertEqual(word?.misread, "卑潤")
        XCTAssertEqual(word?.match?.entry.id, 1482840)
        XCTAssertNil(tokens.first { $0.range.contains(0) }?.misread)
    }

    /// The demo page's case: 学長 printed with 学校's furigana がっこう.
    func testFuriganaOfAnotherWordMendsTheDemoWord() {
        let mended = finder.mend("学長に行く", furigana: [PageTextRuby(range: 0..<2, reading: "がっこう")])
        XCTAssertEqual(mended.text, "学校に行く")
        XCTAssertEqual(mended.fixes, [0..<2])
    }

    /// Furigana that is a reading of what was read changes nothing.
    func testFuriganaThatFitsChangesNothing() {
        let tokens = finder.segment("この卑猥な", hints: .none, furigana: [PageTextRuby(range: 2..<4, reading: "ひわい")])
        XCTAssertEqual(tokens.first { $0.range.contains(2) }?.surface, "卑猥")
        XCTAssertTrue(tokens.allSatisfy { $0.misread == nil })
    }

    /// No word of that reading shares a kanji: the text stays as read.
    func testFuriganaWithNoFittingWordLeavesTheText() {
        let mended = finder.mend("この卑潤な", furigana: [PageTextRuby(range: 2..<4, reading: "あいう")])
        XCTAssertEqual(mended.text, "この卑潤な")
        XCTAssertTrue(mended.fixes.isEmpty)
        // Out-of-range notes are ignored.
        XCTAssertEqual(finder.mend("この", furigana: [PageTextRuby(range: 1..<5, reading: "ひわい")]).text, "この")
    }

    /// Japanese the dictionary doesn't know is still a word to the panel (a
    /// dashed chip with its kanji); punctuation is not.
    func testUnknownJapaneseIsMarkedAndPunctuationIsNot() {
        let tokens = finder.segment("卑潤！？", hints: .none)
        XCTAssertEqual(tokens.map(\.surface), ["卑潤", "！？"])
        XCTAssertTrue(tokens[0].isUnknownJapanese)
        XCTAssertFalse(tokens[0].isWord)
        XCTAssertFalse(tokens[1].isUnknownJapanese)
    }

    func testPepperAndCarrotGreeting() {
        let tokens = finder.segment("ごめんなさい4個だけでいいです", hints: hints([3, 6, 7, 8, 10, 11, 13, 15]))
        XCTAssertEqual(summary(tokens), ["ごめんなさい=ごめんなさい", "‹4›", "個=個", "だけ=だけ", "で=で", "いい=いい", "です=です"])
        XCTAssertEqual(tokens[2].surfaceReading, "こ", "after a digit 個 is the counter")
    }

    func testPepperAndCarrotOrder() {
        let text = "全部の材料、最上級を2ダース詰め合わせでいただけるかしら"
        let tokens = finder.segment(text, hints: hints([2, 3, 5, 8, 9, 10, 11, 14, 19, 20, 25, 28]))
        XCTAssertEqual(summary(tokens), ["全部=全部", "の=の", "材料=材料", "‹、›", "最上級=最上級", "を=を", "‹2›", "ダース=ダース",
                                         "詰め合わせ=詰め合わせ", "で=で", "いただける=いただく", "かしら=かしら"])
        XCTAssertEqual(tokens.first { $0.surface == "いただける" }?.match?.steps.map(\.name), ["potential"])
        // The ranges tile the text with no gap or overlap.
        XCTAssertEqual(tokens.map(\.surface).joined(), text)
        XCTAssertEqual(tokens.first?.range.lowerBound, 0)
        for (a, b) in zip(tokens, tokens.dropFirst()) { XCTAssertEqual(a.range.upperBound, b.range.lowerBound) }
    }

    func testPepperAndCarrotGuess() {
        let text = "当ててみせるわ。あなたは明日の魔法薬コンテストの材料を集めてる、そうでしょう？"
        let h = hints([2, 3, 6, 7, 11, 12, 14, 15, 17, 18, 23, 24, 26, 27, 29, 31, 34, 38],
                      [(12, 14, "あす"), (15, 17, "まほう"), (17, 18, "やく"), (24, 26, "ざいりょう"), (27, 29, "あつめ"), (29, 31, "てる")])
        let tokens = finder.segment(text, hints: h)
        XCTAssertEqual(summary(tokens), ["当てて=当てる", "みせる=みせる", "わ=わ", "‹。›", "あなた=あなた", "は=は", "明日=明日", "の=の",
                                         "魔法=魔法", "薬=薬", "コンテスト=コンテスト", "の=の", "材料=材料", "を=を", "集めてる=集める",
                                         "‹、›", "そう=そう", "でしょう=でしょう", "‹？›"])
        let atsumeteru = tokens.first { $0.surface == "集めてる" }!
        XCTAssertEqual(atsumeteru.surfaceReading, "あつめてる")
        XCTAssertEqual(atsumeteru.range, 27..<31)
        // The tokenizer's context reading picks the entry reading: あす here, やく for the suffix-like 薬.
        XCTAssertEqual(tokens.first { $0.surface == "明日" }?.surfaceReading, "あす")
        XCTAssertEqual(tokens.first { $0.surface == "薬" }?.surfaceReading, "やく")
    }

    func testWithoutReadingHintsTheDictionaryReadingIsUsed() {
        let tokens = finder.segment("明日の薬", hints: hints([2, 3, 4]))
        XCTAssertEqual(tokens.map(\.surfaceReading), ["あした", "の", "くすり"])
    }

    func testPepperAndCarrotNames() {
        // ペッパー is a name, not in the dictionary as a person; the katakana run stays one token.
        let tokens = finder.segment("あら、ペッパーじゃないの", hints: hints([2, 7, 9, 11, 12]))
        XCTAssertEqual(tokens.map(\.surface), ["あら", "、", "ペッパー", "じゃない", "の"])
        XCTAssertEqual(tokens[0].match?.lemma, "あら", "the interjection, not a stem of ある")
        XCTAssertEqual(tokens[3].match?.lemma, "じゃない")
    }

    func testTextbookSentences() {
        XCTAssertEqual(summary(finder.segment("猫が魚を食べている。", hints: hints([1, 2, 3, 4, 6, 7, 9]))),
                       ["猫=猫", "が=が", "魚=魚", "を=を", "食べている=食べる", "‹。›"])
        XCTAssertEqual(summary(finder.segment("この本は面白くなかった。", hints: hints([2, 3, 4, 7, 10, 11]))),
                       ["この=この", "本=本", "は=は", "面白くなかった=面白い", "‹。›"])
        XCTAssertEqual(summary(finder.segment("私は昨日友達と映画を見ました。", hints: hints([1, 2, 4, 6, 7, 9, 10, 11, 13, 14]))),
                       ["私=私", "は=は", "昨日=昨日", "友達=友達", "と=と", "映画=映画", "を=を", "見ました=見る", "‹。›"])
    }

    func testCounterReadingAfterADigitFollowsTheTokenizer() {
        let withHint = finder.segment("3人で学校に行った。", hints: hints([1, 2, 3, 5, 6, 8, 9], [(1, 2, "にん")]))
        XCTAssertEqual(withHint[1].surfaceReading, "にん")
        XCTAssertEqual(summary(withHint), ["‹3›", "人=人", "で=で", "学校=学校", "に=に", "行った=行く", "‹。›"])
        // A bare 人 is ひと.
        XCTAssertEqual(finder.segment("人", hints: .none).first?.surfaceReading, "ひと")
    }

    func testAParticleDoesNotSwallowTheNextWord() {
        // は + こ… must not become はこ (箱, box): the tokenizer ends the particle after は.
        let tokens = finder.segment("私はこの本", hints: hints([1, 2, 4, 5]))
        XCTAssertEqual(summary(tokens), ["私=私", "は=は", "この=この", "本=本"])
        // A common kana word may still cross a particle boundary.
        XCTAssertEqual(summary(finder.segment("家には", hints: hints([1, 2, 3]))), ["家=家", "には=には"])
    }

    func testNaAdjectiveIsTwoWords() {
        let tokens = finder.segment("必要な本", hints: hints([2, 3, 4]))
        XCTAssertEqual(summary(tokens), ["必要=必要", "な=な", "本=本"])
    }

    func testStretchedWordInABubble() {
        // Made-up bubble: 「今日はあっっつい〜！」 and 「すご〜いね」
        let tokens = finder.segment("今日はあっっつい〜！", hints: hints([2, 3, 8, 9, 10]))
        XCTAssertEqual(summary(tokens), ["今日=今日", "は=は", "あっっつい=あつい", "‹〜！›"])
        let wave = finder.segment("すごぉ〜いね", hints: hints([5, 6]))
        XCTAssertEqual(summary(wave), ["すごぉ〜い=すごい", "ね=ね"])
    }

    func testSoundEffectsAndPunctuationAreNotWords() {
        let tokens = finder.segment("プルルル…猫！", hints: .none)
        XCTAssertEqual(summary(tokens), ["‹プルルル›", "‹…›", "猫=猫", "‹！›"])
        XCTAssertFalse(tokens[0].isWord)
        XCTAssertTrue(tokens[2].isWord)
    }

    func testAlternativesAreKept() {
        let token = finder.segment("分かっています", hints: hints([7])).first!
        XCTAssertEqual(token.match?.lemma, "分かる")
        XCTAssertEqual(token.alternatives.first?.lemma, "分かつ")
        XCTAssertEqual(token.alternatives.first?.surface, "分かっています")
    }

    func testEmptyAndNonJapaneseText() {
        XCTAssertTrue(finder.segment("", hints: .none).isEmpty)
        let latin = finder.segment("OK!?", hints: .none)
        XCTAssertEqual(latin.map(\.surface).joined(), "OK!?")
        XCTAssertFalse(latin.contains { $0.isWord })
    }

    func testSystemTokenizerRoute() {
        // The system tokenizers differ between OS versions; only what any version gets right is checked.
        let text = "猫が魚を食べている。"
        let tokens = finder.segment(text)
        XCTAssertEqual(tokens.map(\.surface).joined(), text)
        XCTAssertEqual(tokens.first?.match?.lemma, "猫")
        XCTAssertTrue(tokens.contains { $0.match?.lemma == "食べる" })
        XCTAssertEqual(JapaneseTokenizer.words(text).last?.upperBound, 9)
        XCTAssertFalse(JapaneseTokenizer.readings(text).isEmpty)
    }

    // MARK: Readings and furigana

    func testSurfaceReadingKeepsTheStemAndFollowsTheOkurigana() {
        XCTAssertEqual(WordFinder.surfaceReading(surface: "食べられなかった", lemma: "食べる", lemmaReading: "たべる"), "たべられなかった")
        XCTAssertEqual(WordFinder.surfaceReading(surface: "書いて", lemma: "書く", lemmaReading: "かく"), "かいて")
        XCTAssertEqual(WordFinder.surfaceReading(surface: "高くない", lemma: "高い", lemmaReading: "たかい"), "たかくない")
        XCTAssertEqual(WordFinder.surfaceReading(surface: "タベル", lemma: "たべる", lemmaReading: "たべる"), "たべる")
    }

    func testKuruChangesItsStemReading() {
        XCTAssertEqual(WordFinder.surfaceReading(surface: "来ます", lemma: "来る", lemmaReading: "くる"), "きます")
        XCTAssertEqual(WordFinder.surfaceReading(surface: "来ない", lemma: "来る", lemmaReading: "くる"), "こない")
        XCTAssertEqual(WordFinder.surfaceReading(surface: "来れば", lemma: "来る", lemmaReading: "くる"), "くれば")
        XCTAssertEqual(WordFinder.surfaceReading(surface: "来い", lemma: "来る", lemmaReading: "くる"), "こい")
        XCTAssertEqual(WordFinder.surfaceReading(surface: "来れる", lemma: "来る", lemmaReading: "くる"), "これる")
        XCTAssertEqual(WordFinder.surfaceReading(surface: "来る", lemma: "来る", lemmaReading: "くる"), "くる")
    }

    func testRubySpans() {
        XCTAssertEqual(WordFinder.ruby(word: "食べる", reading: "たべる"), [RubySpan(text: "食", ruby: "た"), RubySpan(text: "べる")])
        XCTAssertEqual(WordFinder.ruby(word: "詰め合わせ", reading: "つめあわせ"),
                       [RubySpan(text: "詰", ruby: "つ"), RubySpan(text: "め"), RubySpan(text: "合", ruby: "あ"), RubySpan(text: "わせ")])
        XCTAssertEqual(WordFinder.ruby(word: "材料", reading: "ざいりょう"), [RubySpan(text: "材料", ruby: "ざいりょう")])
        XCTAssertEqual(WordFinder.ruby(word: "ご機嫌よう", reading: "ごきげんよう"),
                       [RubySpan(text: "ご"), RubySpan(text: "機嫌", ruby: "きげん"), RubySpan(text: "よう")])
        XCTAssertEqual(WordFinder.ruby(word: "コンテスト", reading: "こんてすと"), [RubySpan(text: "コンテスト")])
        // A reading that doesn't fit the kana in the word goes over the whole word.
        XCTAssertEqual(WordFinder.ruby(word: "今日は", reading: "こんにちわ"), [RubySpan(text: "今日は", ruby: "こんにちわ")])
    }

    func testFuriganaForABubbleIsHiraganaOnly() {
        let tokens = finder.segment("全部の材料を集めてる", hints: hints([2, 3, 5, 6, 8, 10]))
        let spans = WordFinder.furigana(tokens)
        XCTAssertEqual(spans.map(\.text).joined(), "全部の材料を集めてる")
        XCTAssertEqual(spans.compactMap(\.ruby), ["ぜんぶ", "ざいりょう", "あつ"])
        for ruby in spans.compactMap(\.ruby) {
            XCTAssertTrue(ruby.allSatisfy(JapaneseText.isHiragana), "furigana is hiragana, never romaji: \(ruby)")
        }
        // Kana words get no reading.
        XCTAssertNil(spans.first { $0.text == "の" }?.ruby)
    }

    func testSpokenTextUsesTheReadingsShown() {
        let spans = [RubySpan(text: "三次元", ruby: "さんじげん"), RubySpan(text: "の"), RubySpan(text: "断面", ruby: "だんめん"),
                     RubySpan(text: "に"), RubySpan(text: "過", ruby: "す"), RubySpan(text: "ぎず")]
        XCTAssertEqual(WordFinder.spokenText(spans), "さんじげんのだんめんにすぎず")
        XCTAssertEqual(WordFinder.spokenText([RubySpan(text: "コンテスト")]), "コンテスト")
        let tokens = finder.segment("全部の材料を集めてる", hints: hints([2, 3, 5, 6, 8, 10]))
        XCTAssertEqual(WordFinder.spokenText(WordFinder.furigana(tokens)), "ぜんぶのざいりょうをあつめてる")
    }

    // MARK: Card

    private func card(_ surface: String) -> LookupCard {
        LookupCard(match: finder.lookup(surface).first!, dictionary: dictionary)
    }

    func testCardForAConjugatedVerb() {
        let c = card("集めてる")
        XCTAssertEqual(c.word, "集める")
        XCTAssertEqual(c.surface, "集めてる")
        XCTAssertEqual(c.reading, "あつめる")
        XCTAssertEqual(c.formDescription, "集めてる = 集める + て-form + progressive (てる)")
        XCTAssertTrue(c.isCommon)
        XCTAssertEqual(c.jlpt, 4)
        XCTAssertTrue(c.senses[0].glosses.contains { $0.contains("collect") })
        XCTAssertTrue(c.senses[0].partsOfSpeech.contains("ichidan verb"))
        XCTAssertTrue(c.senses[0].partsOfSpeech.contains("transitive"))
        XCTAssertEqual(c.kanji.map(\.literal), ["集"])
        XCTAssertTrue(c.kanji[0].meanings.contains("gather"))
        XCTAssertEqual(c.kanji[0].strokes, 12)
        XCTAssertEqual(c.pitch.first?.morae, ["あ", "つ", "め", "る"])
        XCTAssertEqual(c.pitch.first?.accent, 3)
        XCTAssertEqual(c.pitch.first?.pattern, [false, true, true, false])
        XCTAssertEqual(c.pitch.first?.name, "中高")
    }

    func testFormDescriptionStrings() {
        XCTAssertNil(card("食べる").formDescription, "a dictionary form has no build-up line")
        XCTAssertEqual(card("食べられなかった").formDescription, "食べられなかった = 食べる + passive / potential + negative + past")
        XCTAssertEqual(card("食っとけ").formDescription, "食っとけ = 食う + て-form + in advance (とく) + imperative")
        XCTAssertEqual(card("勉強しなければ").formDescription, "勉強しなければ = 勉強 + する + negative + conditional (ば)")
        XCTAssertEqual(card("高くなかった").formDescription, "高くなかった = 高い + negative + past")
        XCTAssertEqual(card("来ます").formDescription, "来ます = 来る + polite")
        // Only a stem was removed: say so instead of an empty right-hand side.
        XCTAssertEqual(LookupCard.formDescription(surface: "書き", word: "書く", steps: [DeinflectionStep("連用形", isStem: true)]),
                       "書き = 書く + stem")
        XCTAssertNil(LookupCard.formDescription(surface: "猫", word: "猫", steps: []))
        // A stretched spelling says what it was read as, in kana, before any other step.
        XCTAssertEqual(card("あっっつい").formDescription, "あっっつい = あつい, stretched for emphasis")
        XCTAssertEqual(card("すっっごかった").formDescription, "すっっごかった = すごかった, stretched for emphasis; すごかった = すごい + past")
    }

    func testKanaWordHasNoReadingLineAndNoRomaji() {
        let c = card("コンテスト")
        XCTAssertEqual(c.word, "コンテスト")
        XCTAssertNil(c.reading, "a kana word needs no reading for someone who reads kana")
        XCTAssertTrue(c.kanji.isEmpty)
        let adjective = card("すごい")
        XCTAssertEqual(adjective.word, "すごい")
        XCTAssertNil(adjective.reading)
        for c in [card("集めてる"), card("材料"), card("明日")] {
            XCTAssertTrue(c.reading!.allSatisfy(JapaneseText.isHiragana))
        }
    }

    func testUnofficialJLPTAndNotes() {
        XCTAssertEqual(card("猫").jlpt, 5)
        XCTAssertNil(card("最上級").jlpt)
        XCTAssertTrue(card("すごい").senses.contains { $0.notes.contains("usually written in kana") })
        // Tag codes are never shown raw.
        for c in [card("集めてる"), card("する"), card("いい"), card("そう")] {
            for sense in c.senses {
                for name in sense.partsOfSpeech + sense.notes { XCTAssertFalse(["v1", "vt", "uk", "adj-ix", "vs-i"].contains(name)) }
            }
        }
    }

    func testPitchPatterns() {
        XCTAssertEqual(PitchAccent.pattern(moraCount: 3, accent: 0), [false, true, true])
        XCTAssertEqual(PitchAccent.pattern(moraCount: 3, accent: 1), [true, false, false])
        XCTAssertEqual(PitchAccent.pattern(moraCount: 4, accent: 2), [false, true, false, false])
        XCTAssertEqual(PitchAccent.pattern(moraCount: 2, accent: 2), [false, true])
        XCTAssertTrue(PitchAccent.dropsAfterWord(moraCount: 2, accent: 2))
        XCTAssertFalse(PitchAccent.dropsAfterWord(moraCount: 2, accent: 0))
        XCTAssertEqual([0, 1, 2, 3].map { PitchAccent.name(moraCount: 3, accent: $0) }, ["平板", "頭高", "中高", "尾高"])
        XCTAssertEqual(JapaneseText.morae("きょうしつ"), ["きょ", "う", "し", "つ"])
    }

    func testKanaHelpers() {
        XCTAssertEqual(JapaneseText.toHiragana("コンテスト"), "こんてすと")
        XCTAssertEqual(JapaneseText.toKatakana("めし"), "メシ")
        XCTAssertTrue(JapaneseText.hasKanji("食べる"))
        XCTAssertFalse(JapaneseText.hasKanji("たべる"))
        XCTAssertTrue(JapaneseText.isKanji("々"))
        XCTAssertFalse(JapaneseText.hasJapanese("OK 123"))
    }
}
