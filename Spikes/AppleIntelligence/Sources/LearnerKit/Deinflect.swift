import Foundation

// Japanese deinflection: conjugated surface form -> candidate dictionary forms.
// The rule table below was written for this spike from grammar knowledge (godan/ichidan paradigms,
// suru/kuru, i-adjectives, te-form auxiliaries and common colloquial contractions).
// It is NOT derived from any other project's rule file.

public struct WordClass: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let v1 = WordClass(rawValue: 1 << 0)        // ichidan verb (dictionary form ends in る)
    public static let v5 = WordClass(rawValue: 1 << 1)        // godan verb
    public static let vs = WordClass(rawValue: 1 << 2)        // する
    public static let vk = WordClass(rawValue: 1 << 3)        // 来る
    public static let adjI = WordClass(rawValue: 1 << 4)      // i-adjective (also ない, たい forms)
    // intermediate forms (never looked up directly)
    public static let te = WordClass(rawValue: 1 << 5)        // ...て / ...で
    public static let ta = WordClass(rawValue: 1 << 6)        // ...た / ...だ
    public static let stemI = WordClass(rawValue: 1 << 7)     // 連用形: 書き, 食べ, し, 来
    public static let stemA5 = WordClass(rawValue: 1 << 8)    // godan 未然形: 書か
    public static let stem1 = WordClass(rawValue: 1 << 9)     // ichidan stem used as 未然形: 食べ
    public static let stemSA = WordClass(rawValue: 1 << 10)   // する negative stems: し, せ
    public static let term = WordClass(rawValue: 1 << 11)     // finished form, nothing more can be removed
    public static let dictionary: WordClass = [.v1, .v5, .vs, .vk, .adjI]
    public static let all = WordClass(rawValue: (1 << 12) - 1)
}

public struct DeinflectionRule: Sendable {
    public let from: String, to: String
    public let form: WordClass     // what the inflected string is
    public let base: WordClass     // what the result must be
    public let name: String
}

public struct Deinflection: Sendable {
    public var text: String
    public var need: WordClass     // classes the dictionary entry must have (.all = surface form as is)
    public var reasons: [String]
}

public enum Deinflector {
    public static let rules: [DeinflectionRule] = buildRules()
    static let byLastChar: [Character: [DeinflectionRule]] = Dictionary(grouping: rules.filter { !$0.from.isEmpty }, by: { $0.from.last! })
    static let emptyFrom: [DeinflectionRule] = rules.filter { $0.from.isEmpty }

    static func buildRules() -> [DeinflectionRule] {
        var r: [DeinflectionRule] = []
        func add(_ from: String, _ to: String, _ form: WordClass, _ base: WordClass, _ name: String) { r.append(DeinflectionRule(from: from, to: to, form: form, base: base, name: name)) }

        // --- godan: dictionary ending, a/i/e/o rows, te, ta
        let godan: [(String, String, String, String, String, String, String)] = [
            ("う", "わ", "い", "え", "お", "って", "った"), ("つ", "た", "ち", "て", "と", "って", "った"), ("る", "ら", "り", "れ", "ろ", "って", "った"),
            ("む", "ま", "み", "め", "も", "んで", "んだ"), ("ぶ", "ば", "び", "べ", "ぼ", "んで", "んだ"), ("ぬ", "な", "に", "ね", "の", "んで", "んだ"),
            ("く", "か", "き", "け", "こ", "いて", "いた"), ("ぐ", "が", "ぎ", "げ", "ご", "いで", "いだ"), ("す", "さ", "し", "せ", "そ", "して", "した"),
        ]
        for (u, a, i, e, o, te, ta) in godan {
            add(a, u, .stemA5, .v5, "未然形")
            add(i, u, .stemI, .v5, "連用形")
            add(e, u, .term, .v5, "imperative")
            add(e + "ば", u, .term, .v5, "conditional -ば")
            add(e + "る", u, .v1, .v5, "potential")
            add(o + "う", u, .term, .v5, "volitional")
            add(te, u, .te, .v5, "て-form")
            add(ta, u, .ta, .v5, "past")
        }
        // 行く is irregular in て/た
        for stem in ["行", "い", "逝", "往"] { add(stem + "って", stem + "く", .te, .v5, "て-form"); add(stem + "った", stem + "く", .ta, .v5, "past") }
        // honorific godan verbs with い stems / imperatives
        for (i, u) in [("ください", "くださる"), ("下さい", "下さる"), ("なさい", "なさる"), ("いらっしゃい", "いらっしゃる"), ("おっしゃい", "おっしゃる"), ("ござい", "ござる")] {
            add(i, u, [.stemI, .term], .v5, "連用形/imperative")
        }

        // --- ichidan
        add("", "る", [.stemI, .stem1], .v1, "stem")
        add("て", "る", .te, .v1, "て-form")
        add("た", "る", .ta, .v1, "past")
        add("ろ", "る", .term, .v1, "imperative")
        add("よ", "る", .term, .v1, "imperative")
        add("れば", "る", .term, .v1, "conditional -ば")
        add("りゃ", "る", .term, [.v1, .v5], "conditional (colloquial)")

        // --- する
        add("し", "する", [.stemI, .stemSA], .vs, "連用形")
        add("せ", "する", .stemSA, .vs, "未然形")
        add("して", "する", .te, .vs, "て-form")
        add("した", "する", .ta, .vs, "past")
        add("しろ", "する", .term, .vs, "imperative")
        add("せよ", "する", .term, .vs, "imperative")
        add("すれば", "する", .term, .vs, "conditional -ば")
        add("しよう", "する", .term, .vs, "volitional")
        add("される", "する", .v1, .vs, "passive")
        add("させる", "する", .v1, .vs, "causative")
        add("できる", "する", .v1, .vs, "potential")

        // --- 来る (kana and kanji)
        for (ki, ko, kuru) in [("き", "こ", "くる"), ("来", "来", "来る")] {
            add(ki, kuru, .stemI, .vk, "連用形")
            add(ko, kuru, .stem1, .vk, "未然形")
            add(ki + "て", kuru, .te, .vk, "て-form")
            add(ki + "た", kuru, .ta, .vk, "past")
            add(ko + "い", kuru, .term, .vk, "imperative")
        }
        add("くれば", "くる", .term, .vk, "conditional -ば"); add("来れば", "来る", .term, .vk, "conditional -ば")

        // --- things that attach to the 未然形
        let neg: WordClass = [.stemA5, .stem1, .stemSA]
        add("ない", "", .adjI, neg, "negative")
        add("ねえ", "", .term, neg, "negative (colloquial ねえ)")
        add("ねー", "", .term, neg, "negative (colloquial ねー)")
        add("ねぇ", "", .term, neg, "negative (colloquial ねぇ)")
        add("ん", "", .term, neg, "negative (colloquial ん)")
        add("ず", "", .term, neg, "negative -ず")
        add("ずに", "", .term, neg, "without doing")
        add("ぬ", "", .term, neg, "negative -ぬ")
        add("なきゃ", "", .term, neg, "must (なきゃ)")
        add("なくちゃ", "", .term, neg, "must (なくちゃ)")
        add("ないで", "", .term, neg, "without doing / don't")
        add("れる", "", .v1, .stemA5, "passive")
        add("せる", "", .v1, .stemA5, "causative")
        add("す", "", .v5, .stemA5, "causative (short)")
        add("される", "", .v1, .stemA5, "causative-passive")
        add("られる", "", .v1, .stem1, "passive/potential")
        add("れる", "", .v1, .stem1, "potential (ら抜き)")
        add("させる", "", .v1, .stem1, "causative")
        add("さす", "", .v5, .stem1, "causative (short)")
        add("よう", "", .term, .stem1, "volitional")

        // --- things that attach to the 連用形
        let ren: WordClass = [.stemI]
        for (s, n) in [("ます", "polite"), ("ました", "polite past"), ("ません", "polite negative"), ("ませんでした", "polite negative past"),
                       ("ましょう", "polite volitional"), ("まして", "polite て-form"), ("ますか", "polite question")] { add(s, "", .term, ren, n) }
        add("たい", "", .adjI, ren, "want to")
        add("たがる", "", .v5, ren, "seems to want to")
        add("そう", "", .term, ren, "looks like")
        add("ながら", "", .term, ren, "while doing")
        add("すぎる", "", .v1, ren, "too much")
        add("やすい", "", .adjI, ren, "easy to")
        add("にくい", "", .adjI, ren, "hard to")
        add("なさい", "", .term, ren, "command")
        add("な", "", .term, ren, "command (short)")
        add("つつ", "", .term, ren, "while")
        add("やがる", "", .v5, ren, "contempt (やがる)")

        // --- things that attach to the て-form (the て/で stays in the base)
        for (te, de) in [("て", "て"), ("で", "で")] {
            add(te + "いる", de, .v1, .te, "progressive ている")
            add(te + "る", de, .v1, .te, "progressive てる")
            add(te + "おる", de, .v5, .te, "progressive ておる")
            add(te + "しまう", de, .v5, .te, "completion てしまう")
            add(te + "おく", de, .v5, .te, "in advance ておく")
            add(te + "ある", de, .v5, .te, "resulting state てある")
            add(te + "いく", de, .v5, .te, "ていく")
            add(te + "く", de, .v5, .te, "てく")
            add(te + "くる", de, .vk, .te, "てくる")
            add(te + "みる", de, .v1, .te, "try てみる")
            add(te + "くれる", de, .v1, .te, "てくれる")
            add(te + "もらう", de, .v5, .te, "てもらう")
            add(te + "あげる", de, .v1, .te, "てあげる")
            add(te + "やる", de, .v5, .te, "てやる")
            add(te + "ほしい", de, .adjI, .te, "want someone to")
            add(te + "ください", de, .term, .te, "please")
            add(te + "下さい", de, .term, .te, "please")
            add(te + "くれ", de, .term, .te, "request てくれ")
            add(te + "は", de, .term, .te, "ては")
            add(te + "も", de, .term, .te, "even if")
            add(te + "から", de, .term, .te, "after")
            add(te + "ん", de, .term, .te, "てる + の contraction")
            add(te + "た", de, .ta, .te, "ていた contraction")
            add(te + "て", de, .te, .te, "ていて contraction")
            add(te + "ない", de, .adjI, .te, "ていない contraction")
            add(te + "ます", de, .term, .te, "ています contraction")
            add(te + "ました", de, .term, .te, "ていました contraction")
            add(te + "ろ", de, .term, .te, "ていろ contraction")
        }
        add("ちゃう", "て", .v5, .te, "completion ちゃう"); add("じゃう", "で", .v5, .te, "completion じゃう")
        add("ちまう", "て", .v5, .te, "completion ちまう"); add("じまう", "で", .v5, .te, "completion じまう")
        add("とく", "て", .v5, .te, "in advance とく"); add("どく", "で", .v5, .te, "in advance どく")
        add("ちゃ", "て", .term, .te, "ては contraction"); add("じゃ", "で", .term, .te, "では contraction")
        add("たって", "た", .term, .ta, "even if (たって)")

        // --- things that attach to た
        add("たら", "た", .term, .ta, "conditional -たら"); add("だら", "だ", .term, .ta, "conditional -たら")
        add("たり", "た", .term, .ta, "-たり"); add("だり", "だ", .term, .ta, "-たり")
        add("たっけ", "た", .term, .ta, "past + っけ")

        // --- i-adjectives
        add("かった", "い", .ta, .adjI, "past")
        add("くて", "い", .te, .adjI, "て-form")
        add("く", "い", .term, .adjI, "adverbial")
        add("くない", "い", .adjI, .adjI, "negative")
        add("ければ", "い", .term, .adjI, "conditional -ば")
        add("けりゃ", "い", .term, .adjI, "conditional (colloquial)")
        add("きゃ", "い", .term, .adjI, "conditional (colloquial)")
        add("さ", "い", .term, .adjI, "noun form -さ")
        add("そう", "い", .term, .adjI, "looks -そう")
        add("すぎる", "い", .v1, .adjI, "too -すぎる")
        add("かろう", "い", .term, .adjI, "presumptive")
        add("がる", "い", .v5, .adjI, "-がる")
        // (a "bare adjective stem" rule was tried and removed: it turned 必要な into 必要ない)
        return r
    }

    static let aRow: [Character: [Character]] = {
        // e-row kana -> a-row and o-row kana (for ai/oi -> ee contractions: いてー = いたい, すげー = すごい)
        let e = Array("えけげせぜてでねへべぺめれ"), a = Array("あかがさざただなはばぱまら"), o = Array("おこごそぞとどのほぼぽもろ")
        var d: [Character: [Character]] = [:]
        for (n, c) in e.enumerated() { d[c] = [a[n], o[n]] }
        return d
    }()

    /// Colloquial spellings: いてー / すげえ -> いたい / すごい, trailing っ/ー dropped.
    public static func colloquialVariants(_ s: String) -> [(String, String)] {
        var out: [(String, String)] = []
        let chars = Array(s)
        if chars.count >= 2, let last = chars.last, "ーえぇ".contains(last), let base = aRow[chars[chars.count - 2]] {
            for b in base { out.append((String(chars.dropLast(2)) + String(b) + "い", "colloquial ee-sound (ai/oi → ee)")) }
        }
        var t = chars
        while let l = t.last, "ッー〜～！!?？…".contains(l), t.count > 1 { t.removeLast() }
        if t.count != chars.count, t.count >= 2 || Kana.isHiragana(t[0]) { out.append((String(t), "trailing ッ/ー dropped")) }
        return out
    }

    public static func deinflect(_ surface: String, maxDepth: Int = 6) -> [Deinflection] {
        var out = [Deinflection(text: surface, need: .all, reasons: [])]
        var seen: Set<String> = ["\(surface)|\(WordClass.all.rawValue)"]
        var frontier = out
        for (v, why) in colloquialVariants(surface) {
            let d = Deinflection(text: v, need: .all, reasons: [why])
            if seen.insert("\(v)|\(WordClass.all.rawValue)").inserted { out.append(d); frontier.append(d) }
        }
        for _ in 0..<maxDepth {
            var next: [Deinflection] = []
            for cand in frontier {
                guard let last = cand.text.last else { continue }
                let candidates = (byLastChar[last] ?? []) + emptyFrom
                for rule in candidates where !cand.need.isDisjoint(with: rule.form) && cand.text.hasSuffix(rule.from) {
                    let stem = String(cand.text.dropLast(rule.from.count))
                    if stem.isEmpty && rule.to.isEmpty { continue }
                    let text = stem + rule.to
                    if text == cand.text { continue }
                    let key = "\(text)|\(rule.base.rawValue)"
                    guard seen.insert(key).inserted else { continue }
                    let d = Deinflection(text: text, need: rule.base, reasons: [rule.name] + cand.reasons)
                    out.append(d); next.append(d)
                }
            }
            if next.isEmpty { break }
            frontier = next
        }
        return out
    }

    /// Word classes of a dictionary entry from its JMdict part-of-speech tags.
    public static func classes(ofPOS pos: Set<String>) -> WordClass {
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

// MARK: - Kana helpers

public enum Kana {
    public static func isKanji(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first?.value else { return false }
        return (0x4E00...0x9FFF).contains(u) || (0x3400...0x4DBF).contains(u) || u == 0x3005 /* 々 */ || (0xF900...0xFAFF).contains(u)
    }
    public static func isHiragana(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0x3041...0x309F).contains($0.value) } ?? false }
    public static func isKatakana(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0x30A0...0x30FF).contains($0.value) } ?? false }
    public static func isKana(_ c: Character) -> Bool { isHiragana(c) || isKatakana(c) }
    public static func isJapanese(_ c: Character) -> Bool { isKanji(c) || isKana(c) }
    public static func hasKanji(_ s: String) -> Bool { s.contains(where: isKanji) }
    public static func toHiragana(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { (0x30A1...0x30F6).contains($0.value) ? Unicode.Scalar($0.value - 0x60)! : $0 }))
    }
    public static func toKatakana(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { (0x3041...0x3096).contains($0.value) ? Unicode.Scalar($0.value + 0x60)! : $0 }))
    }
    /// Number of morae in a kana string (small ゃゅょ etc. attach to the previous kana).
    public static func morae(_ s: String) -> [String] {
        var out: [String] = []
        for c in s {
            if "ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ".contains(c), !out.isEmpty { out[out.count - 1].append(c) } else { out.append(String(c)) }
        }
        return out
    }
}
