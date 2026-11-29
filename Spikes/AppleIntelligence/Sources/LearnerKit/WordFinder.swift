import Foundation
import NaturalLanguage

// Word finding for the learner mode: longest dictionary match with deinflection,
// bubble segmentation, furigana. Written from scratch for this spike.

public struct WordMatch: Sendable {
    public var surface: String           // text as it appears on the page
    public var lemma: String             // dictionary form that matched
    public var entry: DictEntry
    public var reading: String           // reading of the lemma
    public var reasons: [String]         // deinflection chain, outermost last
    public var score: Double
    public var isName = false
    public var glossSummary: String { entry.s.prefix(3).map { $0.g.prefix(3).joined(separator: "; ") }.joined(separator: " / ") }
}

public struct Token: Sendable {
    public var range: Range<Int>         // character offsets in the bubble text
    public var surface: String
    public var match: WordMatch?         // nil = punctuation / unknown
    public var surfaceReading: String?   // reading of the surface form (inflected), hiragana
}

public struct RubySpan: Sendable { public var text: String; public var ruby: String? }

public final class WordFinder {
    public let dict: JapaneseDictionary
    public var maxWordLength = 14
    public init(dict: JapaneseDictionary) { self.dict = dict }

    static let caseParticles: Set<String> = ["は", "が", "を", "に", "で", "と", "も", "へ", "の"]
    static let particles: Set<String> = ["は", "が", "を", "に", "で", "と", "も", "の", "へ", "や", "か", "ね", "よ", "な", "わ", "ぞ", "ぜ", "さ", "て", "し"]

    /// All dictionary matches for exactly this surface string, best first.
    public func lookup(_ surface: String, afterDigit: Bool = false) -> [WordMatch] {
        var out: [WordMatch] = []
        // sound effects: one katakana, or the same kana three times in a row (プルルル), are not words
        let sc = Array(surface)
        if sc.count == 1, Kana.isKatakana(sc[0]) { return [] }
        if sc.count >= 3, (2..<sc.count).contains(where: { sc[$0] == sc[$0 - 1] && sc[$0] == sc[$0 - 2] && Kana.isKana(sc[$0]) && sc[$0] != "ー" }) { return [] }
        let katakanaOnly = !sc.contains(where: { !Kana.isKatakana($0) })
        var seenEntries: Set<Int> = []
        var variants = [(surface, [String]())]
        let hira = Kana.toHiragana(surface)
        if hira != surface { variants.append((hira, ["katakana spelling"])) }
        for (variant, pre) in variants {
            for d in Deinflector.deinflect(variant) {
                if d.need != .all && d.need.isDisjoint(with: .dictionary) { continue }
                // a katakana spelling of a native word (オレ, メシ, スゴイ) is only looked up as is, never deinflected
                if !pre.isEmpty && !d.reasons.isEmpty && Kana.toHiragana(surface) == variant && !surface.contains(where: Kana.isHiragana) { continue }
                for hit in dict.hits(d.text) {
                    guard let e = dict.entry(hit.entry) else { continue }
                    if d.need != .all {
                        // the entry must be able to conjugate the way the rule chain assumed
                        if Deinflector.classes(ofPOS: e.allPOS).isDisjoint(with: d.need) { continue }
                    }
                    guard seenEntries.insert(e.id).inserted else { continue }
                    var score = 0.0
                    if e.isCommon { score += 3 }
                    if hit.common { score += 1.5 }
                    if hit.isKana {
                        // kana spelling: prefer words normally written in kana, or with no kanji at all
                        if e.k.isEmpty { score += 2 } else if e.usuallyKana { score += 2 } else { score -= e.isCommon ? 0.5 : 1.5 }
                    } else { score += 1 }
                    if hit.tags.contains(where: { ["sK", "sk", "rK", "rk", "oK", "ok", "iK", "ik", "io"].contains($0) }) { score -= 2 }
                    if e.s.first?.m?.contains(where: { ["arch", "obs", "rare", "dated"].contains($0) }) ?? false { score -= 2 }
                    score -= Double(d.reasons.count) * 0.4
                    score -= Double(pre.count) * 0.5
                    if d.reasons.contains("bare stem") { score -= 3 }
                    // "trailing ー dropped" followed by more deinflection is weaker than the ee-sound reading (いてー = 痛い, not 居て)
                    if d.reasons.count > 1, d.reasons.contains(where: { $0.hasPrefix("trailing") }) { score -= 2.5 }
                    // a katakana word read as a hiragana word must be a solid common word of 2+ kana (メシ yes, コン no)
                    if !pre.isEmpty, katakanaOnly, !(e.isCommon && sc.count >= 2 && hit.common) { continue }
                    if afterDigit, e.allPOS.contains(where: { ["ctr", "suf", "n-suf"].contains($0) }) { score += 4 }
                    // ee-sound contraction only makes sense for i-adjectives and ない/たい forms
                    if d.reasons.contains(where: { $0.hasPrefix("colloquial ee") }), Deinflector.classes(ofPOS: e.allPOS).isDisjoint(with: .adjI), !e.allPOS.contains("aux") { continue }
                    if surface.count == 1, Self.particles.contains(surface), e.allPOS.contains("prt") { score += 4 }
                    // a bare word is more likely the noun than the suffix / prefix / counter reading (人: ひと before じん)
                    if let p0 = e.s.first?.p, p0.contains(where: { ["suf", "pref", "ctr", "n-suf", "n-pref"].contains($0) }), !p0.contains("n") { score -= 1.5 }
                    let reading = hit.isKana ? d.text : e.reading(for: d.text)
                    out.append(WordMatch(surface: surface, lemma: d.text, entry: e, reading: reading, reasons: pre + d.reasons, score: score))
                }
            }
        }
        return out.sorted { $0.score > $1.score }
    }

    /// Longest match starting at character offset `start`. Tap-to-look-up uses this.
    public func longestMatch(in chars: [Character], at start: Int) -> (length: Int, matches: [WordMatch])? {
        guard start < chars.count, Kana.isJapanese(chars[start]) || chars[start].isLetter || chars[start].isNumber else { return nil }
        var end = start
        while end < chars.count, end - start < maxWordLength, Kana.isJapanese(chars[end]) || chars[end] == "ー" || chars[end].isLetter || chars[end].isNumber { end += 1 }
        var best: (Int, [WordMatch], Double)? = nil
        var len = end - start
        while len >= 1 {
            let s = String(chars[start..<(start + len)])
            let m = lookup(s, afterDigit: start > 0 && chars[start - 1].isNumber)
            if let top = m.first {
                // Longest wins, but a long match that only exists through a weak chain loses to a slightly
                // shorter solid one (guards against greedy over-reach such as particle + next word).
                let quality = Double(len) * 2 + min(max(top.score, 0), 6) * 0.3
                if best == nil || quality > best!.2 { best = (len, m, quality) }
                if best!.0 - len >= 2 { break }
            }
            len -= 1
        }
        if let b = best { return (b.0, b.1) }
        // names: only when nothing else matched
        if dict.hasNames {
            var l = min(end - start, 6)
            while l >= 2 {
                let s = String(chars[start..<(start + l)])
                if Kana.hasKanji(s), let n = dict.names(s).first { return (l, [nameMatch(s, n)]) }
                l -= 1
            }
        }
        return nil
    }

    /// Greedy left-to-right segmentation of a bubble into dictionary words.
    /// Segmentation of a bubble into dictionary words. Default route ("hybrid"): longest dictionary match with
    /// deinflection, where a word may only end on an NLTokenizer boundary. `useTokenizer: false` = pure greedy.
    public func segment(_ text: String, boundaries: Set<Int>? = nil, useTokenizer: Bool = true) -> [Token] {
        let chars = Array(text)
        let boundaries = boundaries ?? (useTokenizer ? Set(AppleTokenizer.nlTokens(text).map { $0.0.upperBound }) : nil)
        // Reading hints from CFStringTokenizer (context-aware: 3人 = にん, 田舎の方 = ほう). Used to pick between
        // homograph entries and for furigana; the dictionary stays the source of the entry itself.
        cfHints = useTokenizer && useReadingHints ? AppleTokenizer.cfTokens(text).compactMap { t in t.2.map { (t.0, $0) } } : []
        var out: [Token] = []
        var i = 0
        while i < chars.count {
            if let (len, matches) = longestMatch(in: chars, at: i), let top = matches.first {
                var l = len
                // tokenizer says a one-kana particle ends here: only cross that boundary for a common word (には, ので), not for にやっ
                if let b = boundaries, l > 1, b.contains(i + 1), Self.caseParticles.contains(String(chars[i])), !(top.entry.isCommon && top.reasons.isEmpty && (top.entry.k.isEmpty || top.entry.usuallyKana)),
                   let pm = lookup(String(chars[i])).first {
                    out.append(makeToken(chars, i, 1, pm)); i += 1; continue
                }
                // optional constraint: a word may only end on a tokenizer boundary (hybrid route)
                if let b = boundaries, !b.contains(i + l) {
                    var alt: (Int, WordMatch)? = nil
                    var ll = l - 1
                    while ll >= 1 { if b.contains(i + ll), let m = lookup(String(chars[i..<(i + ll)])).first { alt = (ll, m); break }; ll -= 1 }
                    if let alt { l = alt.0; out.append(makeToken(chars, i, l, alt.1)); i += l; continue }
                }
                // a tokenizer token with kanji that the dictionary can only split, but the name list knows whole: a name
                if let b = boundaries, dict.hasNames, let end = b.filter({ $0 > i + l }).min(), end - i <= 5 {
                    let s = String(chars[i..<end])
                    if Kana.hasKanji(s), !s.contains(where: Kana.isKana), let n = dict.names(s).first {
                        out.append(Token(range: i..<end, surface: s, match: nameMatch(s, n), surfaceReading: hint(i..<end) ?? n.r.first)); i = end; continue
                    }
                }
                out.append(makeToken(chars, i, l, top)); i += l
            } else {
                // unknown: group a run of non-matching characters of the same kind
                var j = i + 1
                if Kana.isJapanese(chars[i]) {
                    while j < chars.count, Kana.isJapanese(chars[j]), longestMatch(in: chars, at: j) == nil { j += 1 }
                } else {
                    while j < chars.count, !Kana.isJapanese(chars[j]), !chars[j].isLetter, !chars[j].isNumber { j += 1 }
                }
                out.append(Token(range: i..<j, surface: String(chars[i..<j]), match: nil, surfaceReading: nil)); i = j
            }
        }
        return out
    }

    func nameMatch(_ s: String, _ n: NameEntry) -> WordMatch {
        let e = DictEntry(id: -1, k: [DictForm(t: s, c: false, g: nil, a: nil)], r: n.r.map { DictForm(t: $0, c: false, g: nil, a: nil) },
                          s: [DictSense(p: n.type, g: n.g, m: nil, f: nil, i: nil)])
        var w = WordMatch(surface: s, lemma: s, entry: e, reading: n.r.first ?? s, reasons: ["name (JMnedict)"], score: 0); w.isName = true
        return w
    }

    public var useReadingHints = true
    var cfHints: [(Range<Int>, String)] = []

    /// CF reading for exactly this character range, if CF tokens tile it.
    func hint(_ r: Range<Int>) -> String? {
        var pos = r.lowerBound; var out = ""
        for (tr, reading) in cfHints where tr.lowerBound >= r.lowerBound && tr.upperBound <= r.upperBound {
            guard tr.lowerBound == pos else { return nil }
            out += reading; pos = tr.upperBound
        }
        return pos == r.upperBound && !out.isEmpty ? Kana.toHiragana(out) : nil
    }

    func makeToken(_ chars: [Character], _ i: Int, _ l: Int, _ m: WordMatch) -> Token {
        let surface = String(chars[i..<(i + l)])
        var m = m; m.surface = surface
        var reading = Self.surfaceReading(surface: surface, lemma: m.lemma, lemmaReading: m.reading)
        if Kana.hasKanji(surface), let h = hint(i..<(i + l)), h != reading {
            // another entry for the same surface whose reading agrees with the tokenizer?
            let alts = lookup(surface, afterDigit: i > 0 && chars[i - 1].isNumber)
            if let better = alts.first(where: { Self.surfaceReading(surface: surface, lemma: $0.lemma, lemmaReading: $0.reading) == h }) {
                m = better; m.surface = surface; reading = h
            } else if let e = alts.first(where: { a in a.entry.r.contains { Self.surfaceReading(surface: surface, lemma: a.lemma, lemmaReading: $0.t) == h } }),
                      let r = e.entry.r.first(where: { Self.surfaceReading(surface: surface, lemma: e.lemma, lemmaReading: $0.t) == h }) {
                m = e; m.surface = surface; m.reading = r.t; reading = h
            } else if reading == nil || m.isName { reading = h }
        }
        return Token(range: i..<(i + l), surface: surface, match: m, surfaceReading: reading)
    }

    /// Reading of an inflected surface form from the lemma's reading: keep the reading of the kanji part
    /// and append the surface okurigana. 食べられなかった + (食べる, たべる) -> たべられなかった
    public static func surfaceReading(surface: String, lemma: String, lemmaReading: String) -> String? {
        if !Kana.hasKanji(surface) { return Kana.toHiragana(surface) }
        let s = Array(surface), l = Array(lemma), r = Array(lemmaReading)
        if lemma.hasSuffix("来る"), let k = s.firstIndex(of: "来"), k + 1 < s.count {
            // 来る changes the reading of the kanji itself: 来(き)ます, 来(こ)ない, 来(く)る
            let next = s[k + 1]
            let stem = "なられさよい".contains(next) ? "こ" : ("るれ".contains(next) ? "く" : "き")
            return String(r.dropLast(2)) + stem + Kana.toHiragana(String(s[(k + 1)...]))
        }
        // common prefix of surface and lemma (covers the kanji stem)
        var p = 0
        while p < s.count, p < l.count, s[p] == l[p] { p += 1 }
        // the lemma tail after the shared prefix is kana and equals the reading tail
        let lemmaTail = l.count - p
        guard lemmaTail <= r.count, !l[p...].contains(where: Kana.isKanji), !s[p...].contains(where: Kana.isKanji) else { return nil }
        let stemReading = String(r[0..<(r.count - lemmaTail)])
        return stemReading + Kana.toHiragana(String(s[p...]))
    }

    /// Splits a word into ruby spans: kana stays bare, each kanji run gets its part of the reading.
    public static func ruby(word: String, reading: String) -> [RubySpan] {
        let w = Array(word), r = Array(Kana.toHiragana(reading))
        if !w.contains(where: Kana.isKanji) { return [RubySpan(text: word, ruby: nil)] }
        // split the word into runs of kanji / kana
        var runs: [(String, Bool)] = []
        for c in w {
            let k = Kana.isKanji(c)
            if let last = runs.last, last.1 == k { runs[runs.count - 1].0.append(c) } else { runs.append((String(c), k)) }
        }
        // match kana runs inside the reading, left to right, kanji runs take what lies between (needs >= 1 kana each)
        func solve(_ ri: Int, _ pos: Int) -> [RubySpan]? {
            if ri == runs.count { return pos == r.count ? [] : nil }
            let (text, isKanji) = runs[ri]
            if !isKanji {
                let h = Array(Kana.toHiragana(text))
                guard pos + h.count <= r.count, Array(r[pos..<(pos + h.count)]) == h, let rest = solve(ri + 1, pos + h.count) else { return nil }
                return [RubySpan(text: text, ruby: nil)] + rest
            }
            if ri == runs.count - 1 { return pos < r.count ? [RubySpan(text: text, ruby: String(r[pos...]))] : nil }
            var end = pos + 1
            while end <= r.count {
                if let rest = solve(ri + 1, end) { return [RubySpan(text: text, ruby: String(r[pos..<end]))] + rest }
                end += 1
            }
            return nil
        }
        return solve(0, 0) ?? [RubySpan(text: word, ruby: String(r))]
    }

    /// Furigana for a whole bubble through the dictionary route.
    public func furigana(_ text: String) -> [RubySpan] {
        var out: [RubySpan] = []
        for t in segment(text) {
            if let r = t.surfaceReading, Kana.hasKanji(t.surface) { out += Self.ruby(word: t.surface, reading: r) }
            else { out.append(RubySpan(text: t.surface, ruby: nil)) }
        }
        return out
    }
}

// MARK: - Apple tokenizer routes (for comparison)

public enum AppleTokenizer {
    /// NLTokenizer word boundaries (character offsets where a token ends) and the tokens.
    public static func nlTokens(_ text: String) -> [(Range<Int>, String)] {
        let tk = NLTokenizer(unit: .word); tk.string = text; tk.setLanguage(.japanese)
        var out: [(Range<Int>, String)] = []
        tk.enumerateTokens(in: text.startIndex..<text.endIndex) { r, _ in
            let a = text.distance(from: text.startIndex, to: r.lowerBound), b = text.distance(from: text.startIndex, to: r.upperBound)
            out.append((a..<b, String(text[r]))); return true
        }
        return out
    }

    /// CFStringTokenizer tokens with their Latin transcription converted to hiragana (the classic furigana trick).
    public static func cfTokens(_ text: String) -> [(Range<Int>, String, String?)] {
        let cf = text as CFString
        let tk = CFStringTokenizerCreate(nil, cf, CFRangeMake(0, CFStringGetLength(cf)), kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja_JP") as CFLocale)
        var out: [(Range<Int>, String, String?)] = []
        let ns = text as NSString
        while CFStringTokenizerAdvanceToNextToken(tk) != [] {
            let r = CFStringTokenizerGetCurrentTokenRange(tk)
            let sub = ns.substring(with: NSRange(location: r.location, length: r.length))
            var reading: String? = nil
            if let latin = CFStringTokenizerCopyCurrentTokenAttribute(tk, kCFStringTokenizerAttributeLatinTranscription) as? String {
                let m = NSMutableString(string: latin)
                CFStringTransform(m, nil, kCFStringTransformLatinHiragana, false)
                reading = m as String
            }
            let start = String(ns.substring(to: r.location)).count
            out.append((start..<(start + sub.count), sub, reading))
        }
        return out
    }
}

// MARK: - Pitch accent display

public enum Pitch {
    /// "たべ＼る" style string: downstep mark after the accented mora; ￣ at the end for heiban (0).
    public static func notation(reading: String, accent: Int) -> String {
        let m = Kana.morae(reading)
        if accent == 0 { return m.joined() + "￣" }
        guard accent <= m.count else { return reading }
        return m[0..<accent].joined() + "＼" + m[accent...].joined()
    }
    /// High/low per mora (true = high) following the standard Tokyo pattern for a downstep position.
    public static func pattern(moraCount n: Int, accent: Int) -> [Bool] {
        (0..<n).map { i in
            if accent == 0 { return i > 0 }
            if accent == 1 { return i == 0 }
            return i > 0 && i < accent
        }
    }
}
