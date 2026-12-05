import Foundation

// Japanese deinflection: a conjugated form as printed -> the dictionary forms
// it could come from. The rule table was written for this app from grammar
// tables (godan / ichidan paradigms, する / 来る, i-adjectives, て-form
// auxiliaries, common colloquial contractions). It is not derived from any
// other project's rule file.

public struct WordClass: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let v1 = WordClass(rawValue: 1 << 0)        // ichidan verb
    public static let v5 = WordClass(rawValue: 1 << 1)        // godan verb
    public static let vs = WordClass(rawValue: 1 << 2)        // する
    public static let vk = WordClass(rawValue: 1 << 3)        // 来る
    public static let adjI = WordClass(rawValue: 1 << 4)      // i-adjective, ない and たい forms
    // In-between forms, never looked up as they are.
    public static let te = WordClass(rawValue: 1 << 5)        // …て / …で
    public static let ta = WordClass(rawValue: 1 << 6)        // …た / …だ
    public static let stemI = WordClass(rawValue: 1 << 7)     // 連用形: 書き, 食べ, し, 来
    public static let stemA5 = WordClass(rawValue: 1 << 8)    // godan 未然形: 書か
    public static let stem1 = WordClass(rawValue: 1 << 9)     // ichidan stem as 未然形: 食べ
    public static let stemSA = WordClass(rawValue: 1 << 10)   // する negative stems: し, せ
    public static let term = WordClass(rawValue: 1 << 11)     // finished, nothing more comes off

    public static let dictionary: WordClass = [.v1, .v5, .vs, .vk, .adjI]
    public static let all = WordClass(rawValue: (1 << 12) - 1)
}

public struct DeinflectionRule: Sendable {
    public let from: String
    public let to: String
    /// What the inflected string is.
    public let form: WordClass
    /// What the result must be.
    public let base: WordClass
    /// Shown in the card ("て-form", "progressive (てる)").
    public let name: String
    /// A bare stem step (連用形, 未然形) that only links two other steps.
    public let isStem: Bool
}

/// One step from the dictionary form towards the printed form.
public struct DeinflectionStep: Sendable, Equatable {
    public var name: String
    public var isStem: Bool
    /// The plain spelling a stretched one was read as (あっっつい -> あつい), for the card's form line.
    public var spelling: String?
    public init(_ name: String, isStem: Bool = false, spelling: String? = nil) {
        self.name = name; self.isStem = isStem; self.spelling = spelling
    }
}

public struct Deinflection: Sendable {
    public var text: String
    /// Classes the dictionary entry must have; `.all` is the form as printed.
    public var need: WordClass
    /// Steps from the dictionary form outwards: 集めてる is [て-form, progressive (てる)].
    public var steps: [DeinflectionStep]
}

public enum Deinflector {
    public static let rules: [DeinflectionRule] = buildRules()
    static let byLastCharacter: [Character: [DeinflectionRule]] =
        Dictionary(grouping: rules.filter { !$0.from.isEmpty }, by: { $0.from.last! })
    static let emptyFrom: [DeinflectionRule] = rules.filter { $0.from.isEmpty }

    static let colloquialSound = "colloquial sound change (ai/oi → ee)"
    static let trailingDropped = "drawn-out ending dropped"
    public static let katakanaSpelling = "katakana spelling"
    public static let stretched = "stretched for emphasis"
    static let irrealisStem = "未然形"
    public static let suruVerb = "する"

    // swiftlint:disable:next function_body_length
    static func buildRules() -> [DeinflectionRule] {
        var r: [DeinflectionRule] = []
        func add(_ from: String, _ to: String, _ form: WordClass, _ base: WordClass, _ name: String, stem: Bool = false) {
            r.append(DeinflectionRule(from: from, to: to, form: form, base: base, name: name, isStem: stem))
        }

        // Godan: dictionary ending, a / i / e / o rows, て, た.
        let godan: [(String, String, String, String, String, String, String)] = [
            ("う", "わ", "い", "え", "お", "って", "った"), ("つ", "た", "ち", "て", "と", "って", "った"),
            ("る", "ら", "り", "れ", "ろ", "って", "った"), ("む", "ま", "み", "め", "も", "んで", "んだ"),
            ("ぶ", "ば", "び", "べ", "ぼ", "んで", "んだ"), ("ぬ", "な", "に", "ね", "の", "んで", "んだ"),
            ("く", "か", "き", "け", "こ", "いて", "いた"), ("ぐ", "が", "ぎ", "げ", "ご", "いで", "いだ"),
            ("す", "さ", "し", "せ", "そ", "して", "した"),
        ]
        for (u, a, i, e, o, te, ta) in godan {
            add(a, u, .stemA5, .v5, "未然形", stem: true)
            add(i, u, .stemI, .v5, "連用形", stem: true)
            add(e, u, .term, .v5, "imperative")
            add(e + "ば", u, .term, .v5, "conditional (ば)")
            add(e + "る", u, .v1, .v5, "potential")
            add(o + "う", u, .term, .v5, "volitional")
            add(te, u, .te, .v5, "て-form")
            add(ta, u, .ta, .v5, "past")
        }
        // 行く is irregular in て / た.
        for stem in ["行", "い", "逝", "往"] {
            add(stem + "って", stem + "く", .te, .v5, "て-form")
            add(stem + "った", stem + "く", .ta, .v5, "past")
        }
        // Honorific godan verbs with an い stem and imperative.
        for (i, u) in [("ください", "くださる"), ("下さい", "下さる"), ("なさい", "なさる"),
                       ("いらっしゃい", "いらっしゃる"), ("おっしゃい", "おっしゃる"), ("ござい", "ござる")] {
            add(i, u, [.stemI, .term], .v5, "連用形 / imperative", stem: true)
        }

        // Ichidan.
        add("", "る", [.stemI, .stem1], .v1, "stem", stem: true)
        add("て", "る", .te, .v1, "て-form")
        add("た", "る", .ta, .v1, "past")
        add("ろ", "る", .term, .v1, "imperative")
        add("よ", "る", .term, .v1, "imperative")
        add("れば", "る", .term, .v1, "conditional (ば)")
        add("りゃ", "る", .term, [.v1, .v5], "conditional (colloquial)")

        // する.
        add("し", "する", [.stemI, .stemSA], .vs, "連用形", stem: true)
        add("せ", "する", .stemSA, .vs, "未然形", stem: true)
        add("して", "する", .te, .vs, "て-form")
        add("した", "する", .ta, .vs, "past")
        add("しろ", "する", .term, .vs, "imperative")
        add("せよ", "する", .term, .vs, "imperative")
        add("すれば", "する", .term, .vs, "conditional (ば)")
        add("しよう", "する", .term, .vs, "volitional")
        add("される", "する", .v1, .vs, "passive")
        add("させる", "する", .v1, .vs, "causative")
        add("できる", "する", .v1, .vs, "potential")

        // 来る, in kana and kanji.
        for (ki, ko, kuru) in [("き", "こ", "くる"), ("来", "来", "来る")] {
            add(ki, kuru, .stemI, .vk, "連用形", stem: true)
            add(ko, kuru, .stem1, .vk, "未然形", stem: true)
            add(ki + "て", kuru, .te, .vk, "て-form")
            add(ki + "た", kuru, .ta, .vk, "past")
            add(ko + "い", kuru, .term, .vk, "imperative")
        }
        add("くれば", "くる", .term, .vk, "conditional (ば)")
        add("来れば", "来る", .term, .vk, "conditional (ば)")

        // What attaches to the 未然形.
        let neg: WordClass = [.stemA5, .stem1, .stemSA]
        add("ない", "", .adjI, neg, "negative")
        add("ねえ", "", .term, neg, "negative (colloquial ねえ)")
        add("ねー", "", .term, neg, "negative (colloquial ねー)")
        add("ねぇ", "", .term, neg, "negative (colloquial ねぇ)")
        add("ん", "", .term, neg, "negative (colloquial ん)")
        add("ず", "", .term, neg, "negative (ず)")
        add("ずに", "", .term, neg, "without doing (ずに)")
        add("ぬ", "", .term, neg, "negative (ぬ)")
        add("なきゃ", "", .term, neg, "must (なきゃ)")
        add("なくちゃ", "", .term, neg, "must (なくちゃ)")
        add("ないで", "", .term, neg, "without doing (ないで)")
        add("れる", "", .v1, .stemA5, "passive")
        add("せる", "", .v1, .stemA5, "causative")
        add("す", "", .v5, .stemA5, "causative (short)")
        add("される", "", .v1, .stemA5, "causative-passive")
        add("られる", "", .v1, .stem1, "passive / potential")
        add("れる", "", .v1, .stem1, "potential (ら dropped)")
        add("させる", "", .v1, .stem1, "causative")
        add("さす", "", .v5, .stem1, "causative (short)")
        add("よう", "", .term, .stem1, "volitional")

        // What attaches to the 連用形.
        let ren: WordClass = [.stemI]
        for (s, n) in [("ます", "polite"), ("ました", "polite past"), ("ません", "polite negative"),
                       ("ませんでした", "polite negative past"), ("ましょう", "polite volitional"),
                       ("まして", "polite て-form"), ("ますか", "polite question")] {
            add(s, "", .term, ren, n)
        }
        add("たい", "", .adjI, ren, "want to (たい)")
        add("たがる", "", .v5, ren, "seems to want to (たがる)")
        add("そう", "", .term, ren, "looks like (そう)")
        add("ながら", "", .term, ren, "while doing (ながら)")
        add("すぎる", "", .v1, ren, "too much (すぎる)")
        add("やすい", "", .adjI, ren, "easy to (やすい)")
        add("にくい", "", .adjI, ren, "hard to (にくい)")
        add("なさい", "", .term, ren, "command (なさい)")
        add("な", "", .term, ren, "command (な)")
        add("つつ", "", .term, ren, "while (つつ)")
        add("やがる", "", .v5, ren, "contempt (やがる)")

        // What attaches to the て-form; the て / で stays in the base.
        for te in ["て", "で"] {
            add(te + "いる", te, .v1, .te, "progressive (ている)")
            add(te + "る", te, .v1, .te, "progressive (てる)")
            add(te + "おる", te, .v5, .te, "progressive (ておる)")
            add(te + "しまう", te, .v5, .te, "completion (てしまう)")
            add(te + "おく", te, .v5, .te, "in advance (ておく)")
            add(te + "ある", te, .v5, .te, "resulting state (てある)")
            add(te + "いく", te, .v5, .te, "going on (ていく)")
            add(te + "く", te, .v5, .te, "going on (てく)")
            add(te + "くる", te, .vk, .te, "coming to (てくる)")
            add(te + "みる", te, .v1, .te, "try (てみる)")
            add(te + "くれる", te, .v1, .te, "for me (てくれる)")
            add(te + "もらう", te, .v5, .te, "have someone do (てもらう)")
            add(te + "あげる", te, .v1, .te, "for someone (てあげる)")
            add(te + "やる", te, .v5, .te, "for someone (てやる)")
            add(te + "ほしい", te, .adjI, .te, "want someone to (てほしい)")
            add(te + "ください", te, .term, .te, "please (てください)")
            add(te + "下さい", te, .term, .te, "please (て下さい)")
            add(te + "くれ", te, .term, .te, "request (てくれ)")
            add(te + "は", te, .term, .te, "ては")
            add(te + "も", te, .term, .te, "even if (ても)")
            add(te + "から", te, .term, .te, "after (てから)")
            add(te + "ん", te, .term, .te, "progressive + の (てん)")
            add(te + "た", te, .ta, .te, "progressive past (てた)")
            add(te + "て", te, .te, .te, "progressive て-form (てて)")
            add(te + "ない", te, .adjI, .te, "progressive negative (てない)")
            add(te + "ます", te, .term, .te, "progressive polite (てます)")
            add(te + "ました", te, .term, .te, "progressive polite past (てました)")
            add(te + "ろ", te, .term, .te, "progressive imperative (てろ)")
        }
        add("ちゃう", "て", .v5, .te, "completion (ちゃう)")
        add("じゃう", "で", .v5, .te, "completion (じゃう)")
        add("ちまう", "て", .v5, .te, "completion (ちまう)")
        add("じまう", "で", .v5, .te, "completion (じまう)")
        add("とく", "て", .v5, .te, "in advance (とく)")
        add("どく", "で", .v5, .te, "in advance (どく)")
        add("ちゃ", "て", .term, .te, "ては (ちゃ)")
        add("じゃ", "で", .term, .te, "では (じゃ)")
        add("たって", "た", .term, .ta, "even if (たって)")

        // What attaches to た.
        add("たら", "た", .term, .ta, "conditional (たら)")
        add("だら", "だ", .term, .ta, "conditional (たら)")
        add("たり", "た", .term, .ta, "listing (たり)")
        add("だり", "だ", .term, .ta, "listing (たり)")
        add("たっけ", "た", .term, .ta, "past + っけ")

        // i-adjectives.
        add("かった", "い", .ta, .adjI, "past")
        add("くて", "い", .te, .adjI, "て-form")
        add("く", "い", .term, .adjI, "adverbial (く)")
        add("くない", "い", .adjI, .adjI, "negative")
        add("ければ", "い", .term, .adjI, "conditional (ば)")
        add("けりゃ", "い", .term, .adjI, "conditional (colloquial)")
        add("きゃ", "い", .term, .adjI, "conditional (colloquial)")
        add("さ", "い", .term, .adjI, "noun form (さ)")
        add("そう", "い", .term, .adjI, "looks (そう)")
        add("すぎる", "い", .v1, .adjI, "too (すぎる)")
        add("かろう", "い", .term, .adjI, "presumptive")
        add("がる", "い", .v5, .adjI, "shows signs of (がる)")
        // No "bare adjective stem" rule on purpose: it turned 必要な into
        // 必要ない, the opposite meaning (DeinflectorTests).
        return r
    }

    /// e-row kana -> the a-row and o-row kana it can stand for when ai / oi
    /// is slurred to ee: いてー is いたい, すげー is すごい.
    static let slurred: [Character: [Character]] = {
        let e = Array("えけげせぜてでねへべぺめれ")
        let a = Array("あかがさざただなはばぱまら")
        let o = Array("おこごそぞとどのほぼぽもろ")
        var d: [Character: [Character]] = [:]
        for (n, c) in e.enumerated() { d[c] = [a[n], o[n]] }
        return d
    }()

    /// Colloquial spellings to try besides the printed one.
    public static func colloquialVariants(_ s: String) -> [(text: String, step: String)] {
        var out: [(String, String)] = []
        let chars = Array(s)
        if chars.count >= 2, let last = chars.last, "ーえぇ".contains(last),
           let bases = slurred[chars[chars.count - 2]] {
            for b in bases { out.append((String(chars.dropLast(2)) + String(b) + "い", colloquialSound)) }
        }
        var t = chars
        while let l = t.last, "ッー〜～！!?？…".contains(l), t.count > 1 { t.removeLast() }
        if t.count != chars.count, t.count >= 2 || JapaneseText.isHiragana(t[0]) {
            out.append((String(t), trailingDropped))
        }
        return out
    }

    static let smallVowels: [Character: Character] = [
        "ぁ": "あ", "ぃ": "い", "ぅ": "う", "ぇ": "え", "ぉ": "お",
        "ァ": "ア", "ィ": "イ", "ゥ": "ウ", "ェ": "エ", "ォ": "オ",
    ]

    /// The vowel a kana ends in, as a hiragana vowel (か -> あ, ぉ -> お).
    static let vowelOf: [Character: Character] = {
        let rows = ["あかがさざただなはばぱまやらわぁゃゎ", "いきぎしじちぢにひびぴみりぃ",
                    "うくぐすずつづぬふぶぷむゆるぅゅ", "えけげせぜてでねへべぺめれぇ", "おこごそぞとどのほぼぽもよろをぉょ"]
        var d: [Character: Character] = [:]
        for (row, vowel) in zip(rows, Array("あいうえお")) {
            for c in row {
                d[c] = vowel
                if let k = JapaneseText.toKatakana(String(c)).first { d[k] = vowel }
            }
        }
        return d
    }()

    /// Plain spellings of a word stretched for emphasis inside it, best
    /// guess first: あっっつい and あつーい -> あつい, すご〜い -> すごい,
    /// すごぉい -> すごい, おいしぃ -> おいしい, すごいいい -> すごい.
    /// Only tried when the printed form isn't a word (WordFinder.lookup).
    public static func stretchedSpellings(_ s: String) -> [String] {
        let chars = Array(s)
        guard chars.count >= 3, let first = chars.first, JapaneseText.isJapanese(first),
              !"っッーぁぃぅぇぉァィゥェォ〜～".contains(first) else { return [] }
        // Long marks and wave dashes after hiragana, a run of small っ cut to
        // one, and a small vowel that only repeats the vowel before it.
        var base: [Character] = []
        for (n, c) in chars.enumerated() {
            let previous = base.last
            // A mark at the very end is the drawn-out ending's (colloquialVariants: すげー).
            let last = n == chars.count - 1
            if "〜～".contains(c), !last { continue }
            if c == "ー", !last, let p = previous, JapaneseText.isHiragana(p) { continue }
            if "っッ".contains(c), let p = previous, "っッ".contains(p) { continue }
            if let big = smallVowels[c], let p = previous {
                let vowel = vowelOf[c]
                if n == chars.count - 1 {
                    // おいしぃ: a final small vowel is the word's last kana written small.
                    base.append(big); continue
                }
                if vowelOf[p] == vowel || smallVowels[p] != nil { continue }
            }
            base.append(c)
        }
        // A kana said three or more times running is one kana or two (すごいいい, かわいいいい).
        func collapsed(_ text: [Character], keep: Int) -> [Character] {
            var out: [Character] = []
            var i = 0
            while i < text.count {
                var j = i
                while j < text.count, text[j] == text[i] { j += 1 }
                let run = j - i
                let n = run >= 3 && JapaneseText.isKana(text[i]) && text[i] != "ー" ? keep : run
                out.append(contentsOf: repeatElement(text[i], count: n))
                i = j
            }
            return out
        }
        // Emphasis っ dropped altogether: あっつい -> あつい, すっごい -> すごい.
        // It follows the first kana or two (あっつい, ほんっと), never ends the word.
        let noSokuon = base.enumerated().filter { n, c in !("っッ".contains(c) && (1...2).contains(n) && n < base.count - 1) }.map(\.element)
        var bases = [noSokuon, base]
        // やだぁ, まじでぇ: a final small vowel that repeats the vowel before is the drawn-out ending.
        if chars.count >= 2, let small = chars.last, smallVowels[small] != nil, vowelOf[small] == vowelOf[chars[chars.count - 2]] {
            bases += bases.map { Array($0.dropLast()) }
        }
        var out: [String] = []
        for candidate in bases {
            for text in [collapsed(candidate, keep: 1), collapsed(candidate, keep: 2), candidate] {
                let t = String(text)
                if t != s, text.count >= 2, !out.contains(t) { out.append(t) }
            }
        }
        return out
    }

    /// Every dictionary form the printed form could come from, the printed
    /// form itself first. With `stretched`, also the forms of its plain
    /// spellings (stretchedSpellings), each marked as stretched.
    public static func deinflect(_ surface: String, maxDepth: Int = 6, stretched: Bool = false) -> [Deinflection] {
        var out = [Deinflection(text: surface, need: .all, steps: [])]
        var seen: Set<String> = ["\(surface)|\(WordClass.all.rawValue)"]
        var frontier = out
        var seeds: [(String, [DeinflectionStep])] = colloquialVariants(surface).map { ($0.text, [DeinflectionStep($0.step)]) }
        if stretched {
            for plain in stretchedSpellings(surface) {
                let step = DeinflectionStep(Self.stretched, spelling: plain)
                seeds.append((plain, [step]))
                // すっげー: stretched, then the ee sound change.
                seeds += colloquialVariants(plain).map { ($0.text, [DeinflectionStep($0.step), step]) }
            }
        }
        for (variant, steps) in seeds {
            let d = Deinflection(text: variant, need: .all, steps: steps)
            if seen.insert("\(variant)|\(WordClass.all.rawValue)").inserted { out.append(d); frontier.append(d) }
        }
        for _ in 0..<maxDepth {
            var next: [Deinflection] = []
            for candidate in frontier {
                guard let last = candidate.text.last else { continue }
                let rules = (byLastCharacter[last] ?? []) + emptyFrom
                for rule in rules where !candidate.need.isDisjoint(with: rule.form) && candidate.text.hasSuffix(rule.from) {
                    let stem = String(candidate.text.dropLast(rule.from.count))
                    if stem.isEmpty && rule.to.isEmpty { continue }
                    let text = stem + rule.to
                    if text == candidate.text { continue }
                    guard seen.insert("\(text)|\(rule.base.rawValue)").inserted else { continue }
                    let step = DeinflectionStep(rule.name, isStem: rule.isStem)
                    let d = Deinflection(text: text, need: rule.base, steps: [step] + candidate.steps)
                    out.append(d); next.append(d)
                }
            }
            if next.isEmpty { break }
            frontier = next
        }
        return out
    }

    /// Word classes of a dictionary entry from its JMdict part-of-speech tags.
    public static func classes(ofPartsOfSpeech pos: Set<String>) -> WordClass {
        var c: WordClass = []
        for p in pos {
            if p == "v1" || p == "v1-s" || p == "vz" { c.insert(.v1) }
            else if p.hasPrefix("v5") || p.hasPrefix("v4") { c.insert(.v5) }
            else if p == "vs-i" || p == "vs-s" || p == "vs-c" { c.insert(.vs) }
            else if p == "vk" { c.insert(.vk) }
            else if p == "adj-i" || p == "adj-ix" || p == "aux-adj" { c.insert(.adjI) }
        }
        return c
    }
}
