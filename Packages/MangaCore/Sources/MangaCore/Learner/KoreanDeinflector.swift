import Foundation

// Korean deinflection: a word as printed (먹었어요, 추워서, 학교에서는) -> the
// dictionary forms it could come from (먹다, 춥다, 학교), with the endings
// taken off. Written for this app from Korean grammar tables: sentence
// endings (다, 요, ㅂ니다/습니다, 해 form), connectives (고, 서, 면, 니까, 지만,
// ...), modifiers (는, ㄴ/은, ㄹ/을), tense and honorific infixes (었, 겠, 시),
// the 이다 copula, noun particles, and the irregular stems (ㄷ, ㅂ, ㅅ, ㅎ, 르,
// 으 dropping, ㄹ dropping). It is not derived from any other project's rules.
//
// The rules overgenerate on purpose: every candidate is checked against the
// dictionary's form table, which also lists KRDict's own conjugated forms.

/// Hangul syllables as lead, vowel and tail jamo (Unicode's arithmetic).
enum Hangul {
    static let base: UInt32 = 0xAC00
    static let leads: [Character] = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    static let vowels: [Character] = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    /// Index 0 is no tail.
    static let tails: [Character?] = [nil] + Array("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ").map { Optional($0) }

    struct Syllable: Equatable {
        var lead: Character
        var vowel: Character
        var tail: Character?
    }

    static func split(_ c: Character) -> Syllable? {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1,
              scalar.value >= base, scalar.value <= 0xD7A3 else { return nil }
        let index = Int(scalar.value - base)
        return Syllable(lead: leads[index / (21 * 28)], vowel: vowels[(index % (21 * 28)) / 28], tail: tails[index % 28])
    }

    static func join(_ s: Syllable) -> Character? {
        guard let l = leads.firstIndex(of: s.lead), let v = vowels.firstIndex(of: s.vowel),
              let t = tails.firstIndex(of: s.tail) else { return nil }
        return Character(Unicode.Scalar(base + UInt32((l * 21 + v) * 28 + t))!)
    }

    static func isHangul(_ text: String) -> Bool { !text.isEmpty && text.allSatisfy { split($0) != nil } }
}

/// One dictionary form a printed Korean word could come from.
public struct KoreanDeinflection: Sendable, Equatable {
    /// The form to look up (먹다, 학교).
    public var text: String
    /// What came off, from the dictionary form outwards ("past (었)", "polite (요)").
    public var steps: [String]
    public init(text: String, steps: [String]) { self.text = text; self.steps = steps }
}

public enum KoreanDeinflector {
    private enum Slot { case any, stem, stemEu, inf, noun }

    /// An ending: `rest` is its written tail; `tail` a jamo it puts under the
    /// syllable before (ㅂ of 갑니다, ㄴ of 간); `before` what comes before it.
    private struct Rule {
        let rest: String
        let tail: Character?
        let before: Slot
        let name: String
    }

    private static func r(_ rest: String, _ tail: Character? = nil, _ before: Slot, _ name: String) -> Rule {
        Rule(rest: rest, tail: tail, before: before, name: name)
    }

    /// Endings that close a word.
    private static let endings: [Rule] = [
        r("다", nil, .stem, ""),
        r("는다", nil, .stem, "plain present (는다)"),
        r("다", "ㄴ", .stem, "plain present (ㄴ다)"),
        r("습니다", nil, .stem, "formal (습니다)"),
        r("니다", "ㅂ", .stem, "formal (ㅂ니다)"),
        r("습니까", nil, .stem, "formal question (습니까)"),
        r("니까", "ㅂ", .stem, "formal question (ㅂ니까)"),
        r("요", nil, .any, "polite (요)"),
        r("지", nil, .stem, "isn't it (지)"),
        r("네", nil, .stem, "exclamation (네)"),
        r("고", nil, .stem, "and (고)"),
        r("지만", nil, .stem, "but (지만)"),
        r("면", nil, .stemEu, "if (면)"),
        r("니까", nil, .stemEu, "because (니까)"),
        r("니", nil, .stemEu, "because (니)"),
        r("는데", nil, .stem, "and / but (는데)"),
        r("데", "ㄴ", .stemEu, "and / but (ㄴ데)"),
        r("서", nil, .inf, "so / and then (어서)"),
        r("도", nil, .inf, "even if (어도)"),
        r("야", nil, .inf, "must (어야)"),
        r("기", nil, .stem, "-ing (기)"),
        r("", "ㅁ", .stemEu, "-ing (ㅁ)"),
        r("는", nil, .stem, "modifier, now (는)"),
        r("", "ㄴ", .stemEu, "modifier (ㄴ)"),
        r("", "ㄹ", .stemEu, "modifier, will (ㄹ)"),
        r("던", nil, .stem, "modifier, used to (던)"),
        r("게", nil, .stem, "so that (게)"),
        r("려고", nil, .stemEu, "in order to (려고)"),
        r("러", nil, .stemEu, "to go and (러)"),
        r("자", nil, .stem, "let's (자)"),
        r("세요", nil, .stemEu, "please (세요)"),
        r("십시오", nil, .stemEu, "please (십시오)"),
        r("까", "ㄹ", .stemEu, "shall I (ㄹ까)"),
        r("라", nil, .inf, "command (어라)"),
        r("너라", nil, .stem, "command (너라)"),
        r("거라", nil, .stem, "command (거라)"),
        r("게요", "ㄹ", .stemEu, "I will (ㄹ게요)"),
    ]

    /// Infixes between a stem and its ending.
    private static let infixes: [Rule] = [
        r("", "ㅆ", .inf, "past (었)"),
        r("겠", nil, .stem, "will / must be (겠)"),
        r("시", nil, .stemEu, "honorific (시)"),
    ]

    /// The 이다 copula after a noun.
    private static let copula: [Rule] = [
        r("이에요", nil, .noun, "is (이에요)"),
        r("예요", nil, .noun, "is (예요)"),
        r("입니다", nil, .noun, "is (입니다)"),
        r("이다", nil, .noun, "is (이다)"),
        r("이야", nil, .noun, "is (이야)"),
        r("야", nil, .noun, "is (야)"),
        r("이었다", nil, .noun, "was (이었다)"),
        r("였다", nil, .noun, "was (였다)"),
        r("이었어요", nil, .noun, "was (이었어요)"),
        r("였어요", nil, .noun, "was (였어요)"),
    ]

    /// Noun particles, longest first so 에서 wins over 서.
    private static let particles: [String] = [
        "으로부터", "에게서", "한테서", "이랑", "에서", "에게", "한테", "으로", "하고", "까지", "부터", "보다",
        "처럼", "마다", "이나", "께서", "은", "는", "이", "가", "을", "를", "의", "에", "께", "로", "와", "과",
        "도", "만", "나", "랑",
    ]

    /// The dictionary forms `text` could come from, fewest steps first; the
    /// text itself is first (a noun, or a form KRDict lists).
    public static func candidates(_ text: String) -> [KoreanDeinflection] {
        guard Hangul.isHangul(text) else { return [] }
        var out: [String: [String]] = [:]
        var order: [String] = []
        func add(_ form: String, _ steps: [String]) {
            guard !form.isEmpty else { return }
            if let old = out[form] {
                if steps.count < old.count { out[form] = steps }
                return
            }
            out[form] = steps
            order.append(form)
        }
        add(text, [])
        // Noun + particles (학교에서는) and noun + 이다.
        for (noun, steps) in nounStems(text) { add(noun, steps) }
        var seen = Set<String>()
        walk(Array(text), .any, [], depth: 0, seen: &seen, add: add)
        return order.map { KoreanDeinflection(text: $0, steps: out[$0]!) }
            .enumerated()
            .sorted { ($0.element.steps.count, $0.offset) < ($1.element.steps.count, $1.offset) }
            .map(\.element)
    }

    private static func nounStems(_ text: String) -> [(String, [String])] {
        var out: [(String, [String])] = []
        var queue: [(String, [String])] = [(text, [])]
        while let item = queue.popLast() {
            let (word, steps) = item
            guard steps.count < 2 else { continue }
            for p in particles where word.hasSuffix(p) && word.count > p.count {
                let noun = String(word.dropLast(p.count))
                let next = steps + ["particle \(p)"]
                out.append((noun, next)); queue.append((noun, next))
            }
            for rule in copula where steps.isEmpty && word.hasSuffix(rule.rest) && word.count > rule.rest.count {
                out.append((String(word.dropLast(rule.rest.count)), [rule.name]))
            }
        }
        return out
    }

    private static func walk(_ chars: [Character], _ slot: Slot, _ steps: [String], depth: Int,
                             seen: inout Set<String>, add: (String, [String]) -> Void) {
        let key = "\(slot)|\(String(chars))"
        guard !chars.isEmpty, depth <= 8, seen.insert(key).inserted else { return }
        switch slot {
        case .noun:
            return
        case .any:
            for rule in endings { apply(rule, chars, steps, depth, &seen, add) }
            // The 해 form on its own (먹어, 추워): the informal ending.
            walk(chars, .inf, ["informal (어)"] + steps, depth: depth + 1, seen: &seen, add: add)
        case .stem:
            for (base, irregular) in bases(chars) { add(base, (irregular.map { [$0] } ?? []) + steps) }
            for rule in infixes { apply(rule, chars, steps, depth, &seen, add) }
        case .stemEu:
            walk(chars, .stem, steps, depth: depth + 1, seen: &seen, add: add)
            // 으 joins an ending to a stem that ends in a consonant (먹으면).
            if chars.count > 1, chars.last == "으", Hangul.split(chars[chars.count - 2])?.tail != nil {
                walk(Array(chars.dropLast()), .stem, steps, depth: depth + 1, seen: &seen, add: add)
            }
        case .inf:
            for (stem, irregular) in infinitiveStems(chars) {
                walk(stem, .stem, (irregular.map { [$0] } ?? []) + steps, depth: depth + 1, seen: &seen, add: add)
            }
        }
    }

    private static func apply(_ rule: Rule, _ chars: [Character], _ steps: [String], _ depth: Int,
                              _ seen: inout Set<String>, _ add: (String, [String]) -> Void) {
        let rest = Array(rule.rest)
        guard chars.count > rest.count, Array(chars.suffix(rest.count)) == rest else { return }
        var stem = Array(chars.dropLast(rest.count))
        if let tail = rule.tail {
            guard var last = stem.last.flatMap(Hangul.split), last.tail == tail else { return }
            last.tail = nil
            stem[stem.count - 1] = Hangul.join(last)!
        }
        guard !stem.isEmpty else { return }
        let next = rule.name.isEmpty ? steps : [rule.name] + steps
        walk(stem, rule.before, next, depth: depth + 1, seen: &seen, add: add)
    }

    /// A stem as printed -> dictionary forms, with the irregular class when
    /// the stem changed (들 -> 듣다, 추우 -> 춥다, 사 -> 살다).
    private static func bases(_ stem: [Character]) -> [(String, String?)] {
        var out: [(String, String?)] = [(String(stem) + "다", nil)]
        guard let last = stem.last.flatMap(Hangul.split) else { return out }
        let head = Array(stem.dropLast())
        func with(_ s: Hangul.Syllable, _ chars: [Character] = head) -> String? {
            Hangul.join(s).map { String(chars + [$0]) + "다" }
        }
        // ㄷ irregular: 듣 is written 들 before a vowel (들어, 들으면).
        if last.tail == "ㄹ", let f = with(.init(lead: last.lead, vowel: last.vowel, tail: "ㄷ")) {
            out.append((f, "ㄷ irregular"))
        }
        if last.tail == nil {
            // ㄹ drops before ㄴ, ㅂ, ㅅ (사는, 압니다, 사세요).
            if let f = with(.init(lead: last.lead, vowel: last.vowel, tail: "ㄹ")) { out.append((f, "ㄹ drops")) }
            // ㅎ irregular: 그렇 is 그러 before ㄴ, ㅁ (그런, 하얀).
            if ["ㅏ", "ㅓ", "ㅑ", "ㅕ"].contains(last.vowel), let f = with(.init(lead: last.lead, vowel: last.vowel, tail: "ㅎ")) {
                out.append((f, "ㅎ irregular"))
            }
            // ㅂ irregular: 춥 is 추우 before a vowel (추우면, 추운).
            if (stem.last == "우" || stem.last == "오"), var prev = head.last.flatMap(Hangul.split), prev.tail == nil {
                prev.tail = "ㅂ"
                if let p = Hangul.join(prev) { out.append((String(head.dropLast() + [p]) + "다", "ㅂ irregular")) }
            }
            // ㅅ irregular: 낫 is 나 before 으 (나으면, 나은).
            if stem.last == "으", var prev = head.last.flatMap(Hangul.split), prev.tail == nil {
                prev.tail = "ㅅ"
                if let p = Hangul.join(prev) { out.append((String(head.dropLast() + [p]) + "다", "ㅅ irregular")) }
            }
        }
        return out
    }

    /// The 해 form (먹어, 가, 해, 추워, 몰라, 써) -> the stems it could come from.
    private static func infinitiveStems(_ chars: [Character]) -> [([Character], String?)] {
        guard let s = chars.last.flatMap(Hangul.split), s.tail == nil else { return [] }
        let head = Array(chars.dropLast())
        let prev = head.last.flatMap(Hangul.split)
        var out: [([Character], String?)] = []
        func syllable(_ lead: Character, _ vowel: Character, _ tail: Character? = nil) -> Character? {
            Hangul.join(.init(lead: lead, vowel: vowel, tail: tail))
        }
        func replacingPrev(tail: Character?) -> [Character]? {
            guard var p = prev else { return nil }
            p.tail = tail
            return Hangul.join(p).map { Array(head.dropLast()) + [$0] }
        }
        switch s.vowel {
        case "ㅏ", "ㅓ":
            if s.lead == "ㅇ", let p = prev {
                if p.tail != nil {
                    out.append((head, nil))                                     // 먹어, 앉아
                    if p.tail == "ㄹ", let h = replacingPrev(tail: "ㄷ") { out.append((h, "ㄷ irregular")) } // 들어
                } else {
                    out.append((head, nil))                                     // 가꾸어, 되어 (not run together)
                    if let h = replacingPrev(tail: "ㅅ") { out.append((h, "ㅅ irregular")) } // 나아
                }
            }
            out.append((chars, nil))                                             // 가, 서
            if let c = syllable(s.lead, "ㅡ") { out.append((head + [c], "으 drops")) } // 써, 바빠
            // 르 irregular: 모르 + 아 -> 몰라.
            if s.lead == "ㄹ", prev?.tail == "ㄹ", let h = replacingPrev(tail: nil) {
                out.append((h + ["르"], "르 irregular"))
            }
        case "ㅘ":
            if let c = syllable(s.lead, "ㅗ") { out.append((head + [c], nil)) } // 봐, 와
            if s.lead == "ㅇ", let h = replacingPrev(tail: "ㅂ") { out.append((h, "ㅂ irregular")) } // 도와
        case "ㅝ":
            if let c = syllable(s.lead, "ㅜ") { out.append((head + [c], nil)) } // 줘, 배워
            if s.lead == "ㅇ", let h = replacingPrev(tail: "ㅂ") { out.append((h, "ㅂ irregular")) } // 추워
        case "ㅕ":
            if s.lead == "ㅇ", prev.map({ $0.lead == "ㅎ" && $0.vowel == "ㅏ" && $0.tail == nil }) == true {
                out.append((head, nil))                                         // 하여
            }
            if let c = syllable(s.lead, "ㅣ") { out.append((head + [c], nil)) } // 려, 셔, 져
            out.append((chars, nil))                                             // 펴, 켜
        case "ㅙ":
            if let c = syllable(s.lead, "ㅚ") { out.append((head + [c], nil)) } // 돼
        case "ㅐ":
            if s.lead == "ㅎ" { out.append((head + ["하"], nil)) }              // 해
            out.append((chars, nil))                                             // 내, 보내
            for v: Character in ["ㅏ", "ㅓ"] {
                if let c = syllable(s.lead, v) { out.append((head + [c], nil)) }                // 이래, 어째
                if let c = syllable(s.lead, v, "ㅎ") { out.append((head + [c], "ㅎ irregular")) } // 그래, 빨개
            }
        case "ㅒ":
            if let c = syllable(s.lead, "ㅑ", "ㅎ") { out.append((head + [c], "ㅎ irregular")) } // 하얘
        case "ㅔ":
            out.append((chars, nil))                                             // 세
            if let c = syllable(s.lead, "ㅓ", "ㅎ") { out.append((head + [c], "ㅎ irregular")) } // 퍼레, 누레
        case "ㅖ":
            if let c = syllable(s.lead, "ㅕ", "ㅎ") { out.append((head + [c], "ㅎ irregular")) } // 부예
        case "ㅚ", "ㅟ":
            out.append((chars, nil))                                             // 되
        default:
            break
        }
        return out
    }
}
