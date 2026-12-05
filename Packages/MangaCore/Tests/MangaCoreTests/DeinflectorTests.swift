import XCTest
@testable import MangaCore

/// Every rule family of the deinflector, with forms that must resolve and
/// forms that must not (docs/LOOKUP.md). Uses the fixture dictionary.
final class DeinflectorTests: XCTestCase {
    private let finder = LookupTestDictionary.finder

    /// The best match's dictionary form and the step names shown in the card.
    private func top(_ surface: String, file: StaticString = #filePath, line: UInt = #line) -> (lemma: String, steps: [String])? {
        guard let m = finder.lookup(surface).first else {
            XCTFail("no match for \(surface)", file: file, line: line)
            return nil
        }
        return (m.lemma, m.steps.filter { !$0.isStem }.map(\.name))
    }

    private func expect(_ surface: String, _ lemma: String, _ steps: [String], file: StaticString = #filePath, line: UInt = #line) {
        guard let t = top(surface, file: file, line: line) else { return }
        XCTAssertEqual(t.lemma, lemma, surface, file: file, line: line)
        XCTAssertEqual(t.steps, steps, surface, file: file, line: line)
    }

    private func candidates(_ surface: String) -> Set<String> {
        Set(Deinflector.deinflect(surface).filter { $0.need == .all || !$0.need.isDisjoint(with: .dictionary) }.map(\.text))
    }

    // MARK: Godan

    func testGodanEveryEnding() {
        expect("買って", "買う", ["て-form"])
        expect("待った", "待つ", ["past"])
        expect("帰って", "帰る", ["て-form"])
        expect("読んで", "読む", ["て-form"])
        expect("遊んだ", "遊ぶ", ["past"])
        expect("死んだ", "死ぬ", ["past"])
        expect("書いた", "書く", ["past"])
        expect("泳いだ", "泳ぐ", ["past"])
        expect("話して", "話す", ["て-form"])
    }

    func testGodanRows() {
        expect("言わない", "言う", ["negative"])
        expect("書きます", "書く", ["polite"])
        expect("泳げば", "泳ぐ", ["conditional (ば)"])
        expect("話せる", "話す", ["potential"])
        expect("遊ぼう", "遊ぶ", ["volitional"])
        expect("待て", "待つ", ["imperative"])
        expect("書かれる", "書く", ["passive"])
        expect("待たされる", "待つ", ["causative-passive"])
        expect("知らん", "知る", ["negative (colloquial ん)"])
    }

    func testIkuIsIrregular() {
        expect("行って", "行く", ["て-form"])
        expect("行った", "行く", ["past"])
        XCTAssertEqual(finder.lookup("いって").first(where: { $0.entry.headword == "行く" })?.lemma, "いく")
    }

    func testGodanVerbsThatLookIchidan() {
        // 帰る, 切る, 知る, 走る, 入る are godan: って, not て.
        expect("切って", "切る", ["て-form"])
        expect("走った", "走る", ["past"])
        expect("入らない", "入る", ["negative"])
        // 着て is the ichidan 着る, never 切る.
        expect("着て", "着る", ["て-form"])
        XCTAssertFalse(finder.lookup("帰て").contains { $0.lemma == "帰る" }, "godan 帰る has no 帰て")
        XCTAssertFalse(finder.lookup("食べって").contains { $0.lemma == "食べる" }, "ichidan 食べる has no 食べって")
    }

    // MARK: Ichidan

    func testIchidan() {
        expect("食べた", "食べる", ["past"])
        expect("見て", "見る", ["て-form"])
        expect("寝ろ", "寝る", ["imperative"])
        expect("起きよう", "起きる", ["volitional"])
        expect("食べれば", "食べる", ["conditional (ば)"])
        expect("食べない", "食べる", ["negative"])
        expect("食べられる", "食べる", ["passive / potential"])
        expect("食べさせる", "食べる", ["causative"])
        expect("見れる", "見る", ["potential (ら dropped)"])
        expect("食べられなかった", "食べる", ["passive / potential", "negative", "past"])
    }

    // MARK: する and 来る

    func testSuru() {
        expect("した", "する", ["past"])
        expect("して", "する", ["て-form"])
        expect("しない", "する", ["negative"])
        expect("しろ", "する", ["imperative"])
        expect("すれば", "する", ["conditional (ば)"])
        expect("しよう", "する", ["volitional"])
        expect("される", "する", ["passive"])
        expect("させる", "する", ["causative"])
        expect("したい", "する", ["want to (たい)"])
        expect("愛して", "愛する", ["て-form"])
    }

    func testSuruNounsResolveToTheNoun() {
        expect("勉強した", "勉強", ["する", "past"])
        expect("勉強しなければ", "勉強", ["する", "negative", "conditional (ば)"])
        expect("勉強している", "勉強", ["する", "て-form", "progressive (ている)"])
        // A noun that doesn't take する is not conjugated.
        XCTAssertTrue(finder.lookup("学校した").isEmpty)
    }

    func testKuru() {
        expect("来た", "来る", ["past"])
        expect("来て", "来る", ["て-form"])
        expect("来ない", "来る", ["negative"])
        expect("来ます", "来る", ["polite"])
        expect("来い", "来る", ["imperative"])
        expect("来れば", "来る", ["conditional (ば)"])
        expect("こない", "くる", ["negative"])
    }

    // MARK: Polite forms

    func testPolite() {
        expect("見ました", "見る", ["polite past"])
        expect("行きません", "行く", ["polite negative"])
        expect("食べませんでした", "食べる", ["polite negative past"])
        expect("行きましょう", "行く", ["polite volitional"])
    }

    // MARK: て-form auxiliaries and contractions

    func testTeFormAuxiliaries() {
        expect("見ている", "見る", ["て-form", "progressive (ている)"])
        expect("集めてる", "集める", ["て-form", "progressive (てる)"])
        expect("読んでしまった", "読む", ["て-form", "completion (てしまう)", "past"])
        expect("書いています", "書く", ["て-form", "progressive (ている)", "polite"])
        expect("見てみる", "見る", ["て-form", "try (てみる)"])
        expect("買っておく", "買う", ["て-form", "in advance (ておく)"])
        expect("見せてください", "見せる", ["て-form", "please (てください)"])
        expect("待ってくれ", "待つ", ["て-form", "request (てくれ)"])
        expect("教えてあげる", "教える", ["て-form", "for someone (てあげる)"])
        expect("見てた", "見る", ["て-form", "progressive past (てた)"])
    }

    func testColloquialContractions() {
        expect("飲んじゃった", "飲む", ["て-form", "completion (じゃう)", "past"])
        expect("忘れちゃう", "忘れる", ["て-form", "completion (ちゃう)"])
        expect("買っとく", "買う", ["て-form", "in advance (とく)"])
        expect("食っとけ", "食う", ["て-form", "in advance (とく)", "imperative"])
        expect("言わねー", "言う", ["negative (colloquial ねー)"])
        expect("食べなきゃ", "食べる", ["must (なきゃ)"])
        expect("見たら", "見る", ["past", "conditional (たら)"])
        expect("読んだり", "読む", ["past", "listing (たり)"])
    }

    func testSlurredAdjectives() {
        expect("いてー", "いたい", ["colloquial sound change (ai/oi → ee)"])
        XCTAssertEqual(finder.lookup("いてー").first?.entry.headword, "痛い")
        expect("すげー", "すごい", ["colloquial sound change (ai/oi → ee)"])
        expect("すげえ", "すごい", ["colloquial sound change (ai/oi → ee)"])
        // The sound change is for adjectives only: a verb is never produced by it.
        XCTAssertFalse(finder.lookup("かけー").contains { m in
            m.steps.contains { $0.name == Deinflector.colloquialSound } && m.entry.allPartsOfSpeech.contains("v5k")
        })
    }

    // MARK: Stretched for emphasis (made-up sentences)

    private func stretched(_ surface: String, _ lemmas: Set<String>, plain: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let m = finder.lookup(surface).first else { return XCTFail("no match for \(surface)", file: file, line: line) }
        XCTAssertTrue(lemmas.contains(m.entry.headword), "\(surface) -> \(m.entry.headword)", file: file, line: line)
        XCTAssertEqual(m.steps.last?.name, Deinflector.stretched, surface, file: file, line: line)
        XCTAssertEqual(m.steps.last?.spelling, plain, surface, file: file, line: line)
    }

    func testStretchedSpellingCandidates() {
        XCTAssertEqual(Deinflector.stretchedSpellings("あっっつい").first, "あつい")
        XCTAssertTrue(Deinflector.stretchedSpellings("あっっつい").contains("あっつい"), "one っ kept is tried too")
        XCTAssertEqual(Deinflector.stretchedSpellings("あつーい").first, "あつい")
        XCTAssertEqual(Deinflector.stretchedSpellings("すご〜い").first, "すごい")
        XCTAssertEqual(Deinflector.stretchedSpellings("すごぉい").first, "すごい")
        XCTAssertEqual(Deinflector.stretchedSpellings("すごぉぉぉい").first, "すごい")
        XCTAssertTrue(Deinflector.stretchedSpellings("おいしぃ").contains("おいしい"), "a final small vowel is the last kana")
        XCTAssertTrue(Deinflector.stretchedSpellings("やだぁ").contains("やだ"), "or the drawn-out ending")
        XCTAssertTrue(Deinflector.stretchedSpellings("すごいいい").contains("すごい"))
        XCTAssertTrue(Deinflector.stretchedSpellings("かわいいいい").contains("かわいい"))
        // A small vowel that makes a new sound (ふぁ, てぃ) is kept; katakana long marks are spelling.
        XCTAssertFalse(Deinflector.stretchedSpellings("ふぁいと").contains("ふいと"))
        XCTAssertTrue(Deinflector.stretchedSpellings("ラーメン").allSatisfy { $0.contains("ー") })
        // Nothing to do for a short or plain word, or one that starts with a mark.
        XCTAssertEqual(Deinflector.stretchedSpellings("ねこ"), [])
        XCTAssertEqual(Deinflector.stretchedSpellings("っっつい"), [])
    }

    func testStretchedInsideTheWord() {
        // 「あっっつい！今日」「あつーい」: the stretch is inside the word, not at its end.
        stretched("あっっつい", ["暑い", "熱い", "厚い"], plain: "あつい")
        stretched("あつーい", ["暑い", "熱い", "厚い"], plain: "あつい")
        stretched("あつ〜い", ["暑い", "熱い", "厚い"], plain: "あつい")
        // 「すっっごい技だ」「すご〜い」「すごぉい」
        stretched("すっっごい", ["凄い", "すっごい"], plain: "すごい")
        // すご〜い is itself a spelling JMdict lists, so it needs no stretch rule.
        XCTAssertEqual(finder.lookup("すご〜い").first?.entry.headword, "凄い")
        stretched("すご～い", ["凄い"], plain: "すごい")
        stretched("すごぉい", ["凄い"], plain: "すごい")
        stretched("すごいいい", ["凄い"], plain: "すごい")
        // 「おいしぃ」「かわいぃ」: the last kana written small.
        stretched("おいしぃ", ["美味しい"], plain: "おいしい")
        stretched("かわいぃ", ["可愛い"], plain: "かわいい")
        // 「ほんっと？」
        stretched("ほんっと", ["本当"], plain: "ほんと")
    }

    func testStretchedThenInflected() {
        // 「昨日はあっっつかった」: the stretch comes off first, then the past.
        guard let m = finder.lookup("あっっつかった").first else { return XCTFail("no match") }
        XCTAssertEqual(m.lemma, "あつい")
        XCTAssertEqual(m.steps.map(\.name), ["past", Deinflector.stretched])
        XCTAssertEqual(m.steps.last?.spelling, "あつかった")
        // 「すっげー」: stretched, then the ee sound change.
        guard let s = finder.lookup("すっっげー").first else { return XCTFail("no match") }
        XCTAssertEqual(s.lemma, "すごい")
    }

    func testStretchingIsOnlyTriedWhenThePrintedFormIsNoWord() {
        // Real words keep their plain reading: もっと is not 元, 勝った is not stretched.
        XCTAssertFalse(finder.lookup("もっと").contains { $0.steps.contains { $0.name == Deinflector.stretched } })
        XCTAssertFalse(finder.lookup("すごい").contains { $0.steps.contains { $0.name == Deinflector.stretched } })
        // An extra っ is emphasis on adjectives and adverbs only, never verb grammar.
        XCTAssertFalse(finder.lookup("かっった").contains { m in
            m.steps.contains { $0.name == Deinflector.stretched } && !m.entry.allPartsOfSpeech.isDisjoint(with: ["v5k", "v5t", "v1"])
        })
        // A katakana sound effect stays one.
        XCTAssertEqual(finder.lookup("ドドド"), [])
    }

    // MARK: i-adjectives

    func testAdjectives() {
        expect("寒かった", "寒い", ["past"])
        expect("高くない", "高い", ["negative"])
        expect("高くなかった", "高い", ["negative", "past"])
        expect("早く", "早い", ["adverbial (く)"])
        expect("新しくて", "新しい", ["て-form"])
        expect("高ければ", "高い", ["conditional (ば)"])
        expect("高すぎる", "高い", ["too (すぎる)"])
        expect("楽しそう", "楽しい", ["looks (そう)"])
        expect("食べたくない", "食べる", ["want to (たい)", "negative"])
    }

    // MARK: Things that must not happen

    func testNaAdjectiveNeverBecomesNegative() {
        // A "bare adjective stem" rule once turned 必要な into 必要ない: the opposite meaning.
        XCTAssertFalse(candidates("必要な").contains("必要ない"))
        XCTAssertFalse(candidates("静かな").contains("静かない"))
        XCTAssertTrue(finder.lookup("必要な").isEmpty, "必要な is 必要 + な, two words")
        XCTAssertEqual(finder.lookup("必要").first?.lemma, "必要")
        XCTAssertEqual(finder.lookup("必要").first?.steps, [])
    }

    func testBareIrrealisStemIsNotAWord() {
        // 書か and あら (ある) are only stems; あら is the interjection.
        XCTAssertFalse(finder.lookup("書か").contains { $0.lemma == "書く" })
        XCTAssertNotEqual(finder.lookup("あら").first?.lemma, "ある")
    }

    func testDictionaryFormsHaveNoSteps() {
        for word in ["食べる", "書く", "高い", "する", "来る", "猫", "静か"] {
            XCTAssertEqual(finder.lookup(word).first?.lemma, word)
            XCTAssertEqual(finder.lookup(word).first?.steps, [], word)
        }
    }

    func testAmbiguousFormKeepsBothCandidatesInOrder() {
        // 分かって is the て-form of both 分かる (to understand) and 分かつ (to divide).
        let matches = finder.lookup("分かって")
        XCTAssertEqual(matches.map(\.lemma).prefix(2), ["分かる", "分かつ"])
        let polite = finder.lookup("分かっています")
        XCTAssertEqual(polite.map(\.lemma).prefix(2), ["分かる", "分かつ"])
        // 読める: the potential of 読む before the rarer verb 読める.
        XCTAssertEqual(finder.lookup("読める").first?.lemma, "読む")
    }

    func testEntryMustConjugateTheWayTheRulesAssume() {
        // 猫 is a noun: 猫った, 猫ない are nothing.
        XCTAssertTrue(finder.lookup("猫った").isEmpty)
        XCTAssertTrue(finder.lookup("猫くない").isEmpty)
        // 高い is an adjective, not a verb: 高います is nothing.
        XCTAssertTrue(finder.lookup("高います").isEmpty)
    }

    func testSoundEffectsAreNotWords() {
        XCTAssertTrue(WordFinder.looksLikeSoundEffect("ガ"))
        XCTAssertTrue(WordFinder.looksLikeSoundEffect("プルルル"))
        XCTAssertTrue(WordFinder.looksLikeSoundEffect("ゴゴゴ"))
        XCTAssertFalse(WordFinder.looksLikeSoundEffect("コンテスト"))
        XCTAssertFalse(WordFinder.looksLikeSoundEffect("スーパー"))
        XCTAssertTrue(finder.lookup("プルルル").isEmpty)
    }

    func testKatakanaSpellingOfANativeWord() {
        let meshi = finder.lookup("メシ").first
        XCTAssertEqual(meshi?.entry.headword, "飯")
        XCTAssertEqual(meshi?.steps.map(\.name), [Deinflector.katakanaSpelling])
        // Katakana is never deinflected as if it were hiragana.
        XCTAssertFalse(finder.lookup("タベタ").contains { $0.lemma == "たべる" })
    }

    func testRuleTableIsWellFormed() {
        XCTAssertGreaterThan(Deinflector.rules.count, 200)
        for rule in Deinflector.rules {
            XCTAssertFalse(rule.name.isEmpty)
            XCTAssertFalse(rule.from.isEmpty && rule.to.isEmpty, "a rule must change something")
            XCTAssertFalse(rule.form.isEmpty, rule.name)
            XCTAssertFalse(rule.base.isEmpty, rule.name)
        }
        // Chains end: a long nonsense string of endings returns.
        XCTAssertLessThan(Deinflector.deinflect("てててててててててててててて").count, 500)
    }

    func testWordClassesFromPartOfSpeechTags() {
        XCTAssertEqual(Deinflector.classes(ofPartsOfSpeech: ["v1", "vt"]), .v1)
        XCTAssertEqual(Deinflector.classes(ofPartsOfSpeech: ["v5k-s"]), .v5)
        XCTAssertEqual(Deinflector.classes(ofPartsOfSpeech: ["vs-i"]), .vs)
        XCTAssertEqual(Deinflector.classes(ofPartsOfSpeech: ["vk"]), .vk)
        XCTAssertEqual(Deinflector.classes(ofPartsOfSpeech: ["adj-i"]), .adjI)
        XCTAssertEqual(Deinflector.classes(ofPartsOfSpeech: ["n", "vs", "adj-na"]), [])
    }
}
