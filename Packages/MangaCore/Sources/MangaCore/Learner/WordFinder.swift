import Foundation
import NaturalLanguage

// Finding the words of a speech bubble: longest dictionary match with
// deinflection, kept honest by the system tokenizer's word boundaries, plus
// furigana. No network, no language model.

public struct WordMatch: Sendable, Equatable {
    /// The text as printed.
    public var surface: String
    /// The dictionary form that matched.
    public var lemma: String
    public var entry: LookupEntry
    /// The reading of the lemma.
    public var reading: String
    /// Dictionary form outwards (Deinflection.steps).
    public var steps: [DeinflectionStep]
    public var score: Double
    /// A word on a Korean page (`KoreanWordFinder.tokens`): its KRDict match.
    /// The rest stands in for it so Look Up's chips work the same; `entry`
    /// carries no JMdict data and its id is the KRDict number, negated.
    public var korean: KoreanMatch? = nil
}

public struct LookupToken: Sendable, Equatable, Identifiable {
    /// Character offsets in the bubble's text.
    public var range: Range<Int>
    public var surface: String
    /// nil for punctuation, sound effects and anything the dictionary lacks.
    public var match: WordMatch?
    /// Other entries the same printed form could be (分かって: 分かる, 分かつ), best first.
    public var alternatives: [WordMatch]
    /// Reading of the printed (inflected) form, in hiragana.
    public var surfaceReading: String?
    /// How the word is used in the sentence (SenseFit), when the grammar tells.
    public var usage: WordUsage? = nil

    /// What recognition read here when the page's furigana showed it was
    /// misread and `surface` is the mended text (卑潤 for 卑猥); nil otherwise.
    public var misread: String?

    public var id: Int { range.lowerBound }
    /// A word the reader can look up (not punctuation or an unknown run).
    public var isWord: Bool { match != nil }
    /// Japanese the dictionary doesn't know (a name, a rare word, a
    /// misread): still a badge in the panel, with its kanji.
    public var isUnknownJapanese: Bool { match == nil && (JapaneseText.hasJapanese(surface) || KoreanText.hasHangul(surface)) }
}

public struct RubySpan: Sendable, Equatable {
    public var text: String
    public var ruby: String?
    public init(text: String, ruby: String? = nil) { self.text = text; self.ruby = ruby }
}

/// What the system tokenizers say about a sentence. Injected so tests don't
/// depend on the OS version's tokenizer.
public struct TokenizerHints: Sendable {
    /// Character offsets where a word ends (nil = no constraint).
    public var boundaries: Set<Int>?
    /// Context-aware readings, hiragana, by character range.
    public var readings: [(range: Range<Int>, reading: String)]

    public init(boundaries: Set<Int>? = nil, readings: [(range: Range<Int>, reading: String)] = []) {
        self.boundaries = boundaries; self.readings = readings
    }

    public static let none = TokenizerHints()

    public static func system(for text: String) -> TokenizerHints {
        TokenizerHints(boundaries: Set(JapaneseTokenizer.words(text).map(\.upperBound)),
                       readings: JapaneseTokenizer.readings(text))
    }

    /// The tokenizer's reading for exactly this range, when its tokens tile it.
    func reading(_ r: Range<Int>) -> String? {
        var position = r.lowerBound
        var out = ""
        for (range, reading) in readings where range.lowerBound >= r.lowerBound && range.upperBound <= r.upperBound {
            guard range.lowerBound == position else { return nil }
            out += reading; position = range.upperBound
        }
        return position == r.upperBound && !out.isEmpty ? JapaneseText.toHiragana(out) : nil
    }
}

public struct WordFinder: Sendable {
    public let dictionary: LookupDictionary
    public var maxWordLength = 14

    public init(dictionary: LookupDictionary) { self.dictionary = dictionary }

    static let caseParticles: Set<String> = ["は", "が", "を", "に", "で", "と", "も", "へ", "の"]
    static let particles: Set<String> = ["は", "が", "を", "に", "で", "と", "も", "の", "へ", "や", "か", "ね", "よ",
                                         "な", "わ", "ぞ", "ぜ", "さ", "て", "し"]
    static let irregularFormTags: Set<String> = ["sK", "sk", "rK", "rk", "oK", "ok", "iK", "ik", "io"]
    static let datedMisc: Set<String> = ["arch", "obs", "rare", "dated"]
    static let affixTags: Set<String> = ["suf", "pref", "ctr", "n-suf", "n-pref"]

    /// A sound effect, not a word: one katakana, or the same kana three times running (プルルル).
    public static func looksLikeSoundEffect(_ surface: String) -> Bool {
        let c = Array(surface)
        if c.count == 1, JapaneseText.isKatakana(c[0]) { return true }
        guard c.count >= 3 else { return false }
        let longMark: Character = "ー"
        for i in 2..<c.count {
            let ch: Character = c[i]
            guard ch != longMark, ch == c[i - 1], ch == c[i - 2] else { continue }
            if JapaneseText.isKana(ch) { return true }
        }
        return false
    }

    /// Parts of speech a word stretched with an extra っ can have: the
    /// emphasis goes on adjectives, adverbs and exclamations (あっつい,
    /// すっごく, ほんっと), never on verbs, where っ is grammar (勝った).
    static let emphasisPartsOfSpeech: Set<String> = ["adj-i", "adj-ix", "adj-na", "adv", "adv-to", "int"]
    /// Entries that are only grammar pieces; a stretched spelling is never one of them.
    static let grammarOnly: Set<String> = ["prt", "suf", "pref", "ctr", "n-suf", "n-pref", "aux", "aux-v", "cop"]

    /// Every dictionary match for exactly this printed string, best first.
    /// When there is none, the string is tried as a word stretched for
    /// emphasis (Deinflector.stretchedSpellings): あっっつい is あつい.
    public func lookup(_ surface: String, afterDigit: Bool = false) -> [WordMatch] {
        let soundEffect = Self.looksLikeSoundEffect(surface)
        let plain = soundEffect ? [] : lookup(surface, afterDigit: afterDigit, stretched: false)
        if !plain.isEmpty { return plain }
        // すごいいい looks like a sound effect (three kana running) but is a stretched word; ドドド stays one.
        if soundEffect, !surface.contains(where: JapaneseText.isHiragana) { return [] }
        if Deinflector.stretchedSpellings(surface).isEmpty { return [] }
        return lookup(surface, afterDigit: afterDigit, stretched: true)
    }

    private func lookup(_ surface: String, afterDigit: Bool, stretched: Bool) -> [WordMatch] {
        let chars = Array(surface)
        let katakanaOnly = !chars.contains(where: { !JapaneseText.isKatakana($0) })
        var out: [WordMatch] = []
        var seenEntries: Set<Int> = []
        var variants: [(String, [DeinflectionStep])] = [(surface, [])]
        let hiragana = JapaneseText.toHiragana(surface)
        if hiragana != surface, !stretched { variants.append((hiragana, [DeinflectionStep(Deinflector.katakanaSpelling)])) }
        let sokuonCount = surface.filter { "っッ".contains($0) }.count

        for (variant, prefix) in variants {
            for d in Deinflector.deinflect(variant, stretched: stretched) {
                // The second pass only adds stretched readings; the plain ones were already tried.
                let stretch = d.steps.first { $0.name == Deinflector.stretched }
                if stretched, stretch == nil { continue }
                if d.need != .all && d.need.isDisjoint(with: .dictionary) { continue }
                // A katakana spelling of a native word (オレ, メシ) is looked up as it is, never deinflected.
                if !prefix.isEmpty, !d.steps.isEmpty, !surface.contains(where: JapaneseText.isHiragana) { continue }
                // A bare 未然形 (書か, あら) is not a word by itself.
                if d.steps.last?.name == Deinflector.irrealisStem { continue }
                // 勉強しなければ: a noun that takes する. The noun is the dictionary entry.
                if !stretched, d.need.contains(.vs), d.text.hasSuffix("する"), d.text.count > 2 {
                    let noun = String(d.text.dropLast(2))
                    for hit in dictionary.hits(noun) where !hit.isKana || !JapaneseText.hasKanji(noun) {
                        guard let entry = dictionary.entry(hit.entry), entry.allPartsOfSpeech.contains("vs"),
                              seenEntries.insert(entry.id).inserted else { continue }
                        var asNoun = d
                        asNoun.steps.insert(DeinflectionStep(Deinflector.suruVerb), at: 0)
                        let score = self.score(entry: entry, hit: hit, deinflection: asNoun, prefixSteps: prefix.count,
                                               surface: surface, afterDigit: afterDigit)
                        out.append(WordMatch(surface: surface, lemma: noun, entry: entry,
                                             reading: hit.isKana ? noun : entry.reading(for: noun),
                                             steps: prefix + asNoun.steps, score: score))
                    }
                }
                for hit in dictionary.hits(d.text) {
                    guard let entry = dictionary.entry(hit.entry) else { continue }
                    let classes = Deinflector.classes(ofPartsOfSpeech: entry.allPartsOfSpeech)
                    // The entry must conjugate the way the rule chain assumed.
                    if d.need != .all, classes.isDisjoint(with: d.need) { continue }
                    // A katakana word read as a hiragana word must be a solid common word of 2+ kana (メシ yes, コン no).
                    if !prefix.isEmpty, katakanaOnly, !(entry.isCommon && chars.count >= 2 && hit.common) { continue }
                    // The ee sound change only makes sense for i-adjectives and ない / たい forms.
                    if d.steps.contains(where: { $0.name == Deinflector.colloquialSound }),
                       classes.isDisjoint(with: .adjI), !entry.allPartsOfSpeech.contains("aux") { continue }
                    if let stretch {
                        let pos = entry.allPartsOfSpeech
                        if d.text.count < 2 || pos.isSubset(of: Self.grammarOnly) { continue }
                        let droppedSokuon = (stretch.spelling ?? "").filter { "っッ".contains($0) }.count < sokuonCount
                        if droppedSokuon, pos.isDisjoint(with: Self.emphasisPartsOfSpeech) { continue }
                    }
                    guard seenEntries.insert(entry.id).inserted else { continue }
                    let score = self.score(entry: entry, hit: hit, deinflection: d, prefixSteps: prefix.count,
                                           surface: surface, afterDigit: afterDigit)
                    let reading = hit.isKana ? d.text : entry.reading(for: d.text)
                    out.append(WordMatch(surface: surface, lemma: d.text, entry: entry, reading: reading,
                                         steps: prefix + d.steps, score: score))
                }
            }
        }
        // Stable for equal scores: lower JMdict sequence numbers are the older, more basic entries.
        return out.sorted { $0.score != $1.score ? $0.score > $1.score : $0.entry.id < $1.entry.id }
    }

    private func score(entry: LookupEntry, hit: LookupDictionary.FormHit, deinflection d: Deinflection,
                       prefixSteps: Int, surface: String, afterDigit: Bool) -> Double {
        var score = 0.0
        if entry.isCommon { score += 3 }
        if hit.common { score += 1.5 }
        if hit.isKana {
            // A kana spelling: prefer words normally written in kana, or with no kanji at all.
            if entry.kanji.isEmpty || entry.usuallyKana { score += 2 } else { score -= entry.isCommon ? 0.5 : 1.5 }
        } else {
            score += 1
        }
        if !Self.irregularFormTags.isDisjoint(with: hit.tags) { score -= 2 }
        if let misc = entry.senses.first?.misc, !Self.datedMisc.isDisjoint(with: misc) { score -= 2 }
        score -= Double(d.steps.count) * 0.4
        score -= Double(prefixSteps) * 0.5
        // "Drawn-out ending dropped" followed by more deinflection is weaker than the sound change (いてー is 痛い, not 居て).
        if d.steps.count > 1, d.steps.contains(where: { $0.name == Deinflector.trailingDropped }) { score -= 2.5 }
        let pos = entry.allPartsOfSpeech
        if afterDigit, pos.contains(where: { ["ctr", "suf", "n-suf"].contains($0) }) { score += 4 }
        if surface.count == 1, Self.particles.contains(surface), pos.contains("prt") { score += 4 }
        // A bare word is more likely the noun than the suffix, prefix or counter (人: ひと before じん).
        if let first = entry.senses.first?.partsOfSpeech, !Self.affixTags.isDisjoint(with: first), !first.contains("n") { score -= 1.5 }
        // Words on the JLPT lists are the frequent ones; breaks ties such as 分かって: 分かる (N5) before 分かつ.
        if let level = dictionary.jlpt(entry.id) { score += 0.3 * Double(level) }
        return score
    }

    /// The longest match starting at a character offset.
    public func longestMatch(in chars: [Character], at start: Int) -> (length: Int, matches: [WordMatch])? {
        func wordCharacter(_ c: Character) -> Bool { JapaneseText.isJapanese(c) || c.isLetter || c.isNumber }
        guard start < chars.count, wordCharacter(chars[start]) else { return nil }
        var end = start
        // A word runs on through long marks, and through a wave dash inside it (すご〜い).
        func stretchMark(_ i: Int) -> Bool {
            chars[i] == "ー" || ("〜～".contains(chars[i]) && i + 1 < chars.count && JapaneseText.isJapanese(chars[i + 1]))
        }
        while end < chars.count, end - start < maxWordLength, wordCharacter(chars[end]) || stretchMark(end) { end += 1 }
        var best: (length: Int, matches: [WordMatch], quality: Double)?
        var length = end - start
        while length >= 1 {
            let matches = lookup(String(chars[start..<(start + length)]), afterDigit: start > 0 && chars[start - 1].isNumber)
            if let top = matches.first {
                // Longest wins, but a long match through a weak chain loses to a slightly shorter solid one
                // (guards against a particle swallowing the start of the next word).
                let quality = Double(length) * 2 + min(max(top.score, 0), 6) * 0.3
                if best == nil || quality > best!.quality { best = (length, matches, quality) }
                if best!.length - length >= 2 { break }
            }
            length -= 1
        }
        return best.map { ($0.length, $0.matches) }
    }

    /// The words of a bubble, in order. Everything between words (punctuation,
    /// sound effects, unknown runs) comes back as tokens without a match.
    public func segment(_ text: String, hints: TokenizerHints? = nil, furigana: [PageTextRuby] = []) -> [LookupToken] {
        let mended = mend(text, furigana: furigana)
        guard mended.fixes.isEmpty else {
            // Same length, so every offset (and the page's character boxes) still holds.
            let original = Array(text)
            return segment(mended.text, hints: hints).map { token in
                var token = token
                let printed = String(original[token.range])
                if printed != token.surface { token.misread = printed }
                return token
            }
        }
        let hints = hints ?? .system(for: text)
        let chars = Array(text)
        var out: [LookupToken] = []
        var i = 0
        while i < chars.count {
            guard let (length, matches) = longestMatch(in: chars, at: i), let top = matches.first else {
                // Unknown: group a run of the same kind.
                var j = i + 1
                if JapaneseText.isJapanese(chars[i]) {
                    while j < chars.count, JapaneseText.isJapanese(chars[j]), longestMatch(in: chars, at: j) == nil { j += 1 }
                } else {
                    while j < chars.count, !JapaneseText.isJapanese(chars[j]), !chars[j].isLetter, !chars[j].isNumber { j += 1 }
                }
                out.append(LookupToken(range: i..<j, surface: String(chars[i..<j]), match: nil, alternatives: [], surfaceReading: nil))
                i = j
                continue
            }
            var l = length
            var chosen = matches
            if let boundaries = hints.boundaries {
                // The tokenizer ends a one-kana particle here: only a common kana word (には, ので) may cross it.
                if l > 1, boundaries.contains(i + 1), Self.caseParticles.contains(String(chars[i])),
                   !(top.entry.isCommon && top.steps.isEmpty && (top.entry.kanji.isEmpty || top.entry.usuallyKana)) {
                    let particle = lookup(String(chars[i]))
                    if !particle.isEmpty { l = 1; chosen = particle }
                }
                // A word may only end where the tokenizer ends one.
                if l > 1, !boundaries.contains(i + l) {
                    var shorter = l - 1
                    while shorter >= 1 {
                        if boundaries.contains(i + shorter) {
                            let m = lookup(String(chars[i..<(i + shorter)]), afterDigit: i > 0 && chars[i - 1].isNumber)
                            if !m.isEmpty { l = shorter; chosen = m; break }
                        }
                        shorter -= 1
                    }
                }
            }
            out.append(makeToken(chars, i, l, chosen, hints))
            i += l
        }
        return Self.applyUsage(out)
    }

    /// Notes how each word is used (SenseFit.usage) and, when the best entry
    /// has no sense of that kind but another candidate has, puts that one
    /// first: 大分 before a verb is だいぶ (an adverb), not the place name.
    static func applyUsage(_ tokens: [LookupToken]) -> [LookupToken] {
        var out = tokens
        for i in out.indices {
            guard let usage = SenseFit.usage(of: out, at: i), let top = out[i].match else { continue }
            out[i].usage = usage
            guard !SenseFit.entryFits(top.entry, usage: usage),
                  let n = out[i].alternatives.firstIndex(where: { SenseFit.entryFits($0.entry, usage: usage) }) else { continue }
            let better = out[i].alternatives.remove(at: n)
            out[i].alternatives.insert(top, at: 0)
            out[i].match = better
            if let reading = surfaceReading(surface: out[i].surface, lemma: better.lemma, lemmaReading: better.reading) {
                out[i].surfaceReading = reading
            }
        }
        return out
    }

    /// The text with kanji that the page's furigana shows were misread put
    /// right: where the printed reading isn't a reading of what recognition
    /// read, but is the reading of a word of the same length that shares
    /// the other kanji (卑潤 beside ひわい is 卑猥). Nothing changes where the
    /// reading fits, or where no single word fits it.
    public func mend(_ text: String, furigana: [PageTextRuby]) -> (text: String, fixes: [Range<Int>]) {
        var chars = Array(text)
        var fixes: [Range<Int>] = []
        var index = 0
        let notes = furigana.filter { $0.range.lowerBound >= 0 && $0.range.upperBound <= chars.count && !$0.reading.isEmpty }
            .sorted { $0.range.lowerBound < $1.range.lowerBound }
        while index < notes.count {
            // Notes side by side (one per kanji, or split by recognition) read as one.
            var range = notes[index].range
            var reading = notes[index].reading
            var next = index + 1
            while next < notes.count, notes[next].range.lowerBound == range.upperBound {
                range = range.lowerBound..<notes[next].range.upperBound
                reading += notes[next].reading
                next += 1
            }
            index = next
            let span = Array(chars[range])
            guard span.count >= 2, span.allSatisfy(JapaneseText.isKanji) else { continue }
            let printed = String(span)
            // The reading fits what was read: nothing to mend.
            if lookup(printed).contains(where: { m in m.entry.readings.contains { JapaneseText.toHiragana($0.text) == reading } }) {
                continue
            }
            var best: (form: [Character], shared: Int, common: Bool)?
            for hit in dictionary.hits(reading) where hit.isKana {
                guard let entry = dictionary.entry(hit.entry) else { continue }
                for form in entry.kanji {
                    let candidate = Array(form.text)
                    guard candidate.count == span.count, candidate.allSatisfy(JapaneseText.isKanji) else { continue }
                    let shared = zip(candidate, span).filter { $0 == $1 }.count
                    // At most one kanji in two misread.
                    guard shared >= 1, shared * 2 >= span.count, shared < span.count else { continue }
                    let common = entry.isCommon || form.common
                    if best == nil || (shared, common ? 1 : 0) > (best!.shared, best!.common ? 1 : 0) {
                        best = (candidate, shared, common)
                    }
                }
            }
            guard let best else { continue }
            chars.replaceSubrange(range, with: best.form)
            fixes.append(range)
        }
        return (String(chars), fixes)
    }

    private func makeToken(_ chars: [Character], _ i: Int, _ l: Int, _ matches: [WordMatch], _ hints: TokenizerHints) -> LookupToken {
        let surface = String(chars[i..<(i + l)])
        var ordered = matches.map { m -> WordMatch in var m = m; m.surface = surface; return m }
        var top = ordered[0]
        var reading = Self.surfaceReading(surface: surface, lemma: top.lemma, lemmaReading: top.reading)
        if JapaneseText.hasKanji(surface), let hint = hints.reading(i..<(i + l)), hint != reading {
            // Another entry, or another reading of this entry, that agrees with the tokenizer?
            if let n = ordered.firstIndex(where: { Self.surfaceReading(surface: surface, lemma: $0.lemma, lemmaReading: $0.reading) == hint }) {
                top = ordered.remove(at: n); ordered.insert(top, at: 0); reading = hint
            } else if let n = ordered.firstIndex(where: { m in
                m.entry.readings.contains { Self.surfaceReading(surface: surface, lemma: m.lemma, lemmaReading: $0.text) == hint }
            }), let r = ordered[n].entry.readings.first(where: {
                Self.surfaceReading(surface: surface, lemma: ordered[n].lemma, lemmaReading: $0.text) == hint
            }) {
                top = ordered.remove(at: n); top.reading = r.text; ordered.insert(top, at: 0); reading = hint
            } else if reading == nil {
                reading = hint
            }
        }
        return LookupToken(range: i..<(i + l), surface: surface, match: top,
                           alternatives: Array(ordered.dropFirst().prefix(4)), surfaceReading: reading)
    }

    /// The reading of an inflected form from the lemma's reading: the kanji
    /// stem keeps its reading and the printed okurigana follows.
    /// 食べられなかった + (食べる, たべる) -> たべられなかった
    public static func surfaceReading(surface: String, lemma: String, lemmaReading: String) -> String? {
        if !JapaneseText.hasKanji(surface) { return JapaneseText.toHiragana(surface) }
        let s = Array(surface), l = Array(lemma), r = Array(lemmaReading)
        if lemma.hasSuffix("来る"), let k = s.firstIndex(of: "来"), k + 1 < s.count, r.count >= 2 {
            // 来る changes the reading of the kanji itself: 来(き)ます, 来(こ)ない, 来(く)る.
            let next = s[k + 1]
            let conditional = next == "れ" && k + 2 < s.count && s[k + 2] == "ば"       // 来れば is くれば, 来れる is これる
            let stem = next == "る" || conditional ? "く" : ("なられさよい".contains(next) ? "こ" : "き")
            return String(r.dropLast(2)) + stem + JapaneseText.toHiragana(String(s[(k + 1)...]))
        }
        var shared = 0
        while shared < s.count, shared < l.count, s[shared] == l[shared] { shared += 1 }
        // The lemma's tail after the shared part is kana and equals the reading's tail.
        let lemmaTail = l.count - shared
        guard lemmaTail <= r.count, !l[shared...].contains(where: JapaneseText.isKanji),
              !s[shared...].contains(where: JapaneseText.isKanji) else { return nil }
        return String(r[0..<(r.count - lemmaTail)]) + JapaneseText.toHiragana(String(s[shared...]))
    }

    /// Splits a word into ruby spans: kana stays bare, each kanji run gets its share of the reading.
    public static func ruby(word: String, reading: String) -> [RubySpan] {
        let w = Array(word), r = Array(JapaneseText.toHiragana(reading))
        if !w.contains(where: JapaneseText.isKanji) { return [RubySpan(text: word)] }
        var runs: [(text: String, isKanji: Bool)] = []
        for c in w {
            let k = JapaneseText.isKanji(c)
            if let last = runs.last, last.isKanji == k { runs[runs.count - 1].text.append(c) } else { runs.append((String(c), k)) }
        }
        // Kana runs are found in the reading left to right; a kanji run takes what lies between (at least one kana).
        func solve(_ run: Int, _ position: Int) -> [RubySpan]? {
            if run == runs.count { return position == r.count ? [] : nil }
            let (text, isKanji) = runs[run]
            if !isKanji {
                let h = Array(JapaneseText.toHiragana(text))
                guard position + h.count <= r.count, Array(r[position..<(position + h.count)]) == h,
                      let rest = solve(run + 1, position + h.count) else { return nil }
                return [RubySpan(text: text)] + rest
            }
            if run == runs.count - 1 { return position < r.count ? [RubySpan(text: text, ruby: String(r[position...]))] : nil }
            var end = position + 1
            while end <= r.count {
                if let rest = solve(run + 1, end) { return [RubySpan(text: text, ruby: String(r[position..<end]))] + rest }
                end += 1
            }
            return nil
        }
        return solve(0, 0) ?? [RubySpan(text: word, ruby: String(r))]
    }

    /// Furigana for tokens from `segment`.
    public static func furigana(_ tokens: [LookupToken]) -> [RubySpan] {
        tokens.flatMap { token -> [RubySpan] in
            if let reading = token.surfaceReading, JapaneseText.hasKanji(token.surface) {
                return ruby(word: token.surface, reading: reading)
            }
            return [RubySpan(text: token.surface)]
        }
    }

    /// What Speak reads aloud: the sentence with each kanji part replaced by
    /// the reading shown over it. A voice given bare kanji guesses on its
    /// own, and read 三次元 (さんじげん) as a name, みよしもと (John,
    /// 2026-12-03); with the readings it says what the panel shows.
    public static func spokenText(_ spans: [RubySpan]) -> String {
        spans.map { $0.ruby ?? $0.text }.joined()
    }
}

/// The system's Japanese tokenizers.
public enum JapaneseTokenizer {
    /// NLTokenizer words as character ranges.
    public static func words(_ text: String) -> [Range<Int>] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(.japanese)
        var out: [Range<Int>] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let a = text.distance(from: text.startIndex, to: range.lowerBound)
            out.append(a..<(a + text.distance(from: range.lowerBound, to: range.upperBound)))
            return true
        }
        return out
    }

    /// CFStringTokenizer's context-aware readings, in hiragana, by character range.
    public static func readings(_ text: String) -> [(range: Range<Int>, reading: String)] {
        let cf = text as CFString
        let tokenizer = CFStringTokenizerCreate(nil, cf, CFRangeMake(0, CFStringGetLength(cf)),
                                                kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja_JP") as CFLocale)
        let ns = text as NSString
        var out: [(Range<Int>, String)] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let r = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            guard let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
            else { continue }
            let hiragana = NSMutableString(string: latin)
            CFStringTransform(hiragana, nil, kCFStringTransformLatinHiragana, false)
            let start = ns.substring(to: r.location).count
            let length = ns.substring(with: NSRange(location: r.location, length: r.length)).count
            out.append((start..<(start + length), hiragana as String))
        }
        return out
    }
}
