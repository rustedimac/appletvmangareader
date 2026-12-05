import Foundation

// Which meanings fit the sentence, from grammar alone (docs/LOOKUP.md,
// "Meaning in context"): how the word is built (its deinflection steps) and
// the word right after it say whether it is used as a noun, verb, adverb,
// な-adjective or with する. Senses of another kind are folded away on the
// card, never hidden. Cheap, on every device, no language model.

/// How a word is used in its sentence.
public struct WordUsage: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let noun = WordUsage(rawValue: 1 << 0)
    public static let verb = WordUsage(rawValue: 1 << 1)
    public static let adjI = WordUsage(rawValue: 1 << 2)
    public static let adjNa = WordUsage(rawValue: 1 << 3)
    /// Before の: a noun, or a の-adjective.
    public static let adjNo = WordUsage(rawValue: 1 << 4)
    public static let adverb = WordUsage(rawValue: 1 << 5)
    /// A noun used with する (勉強する).
    public static let suru = WordUsage(rawValue: 1 << 6)
}

public enum SenseFit {
    /// Steps that only change the spelling, not the grammar.
    static let spellingSteps: Set<String> = [Deinflector.stretched, Deinflector.katakanaSpelling,
                                             Deinflector.trailingDropped, Deinflector.colloquialSound]
    static let adverbial = "adverbial (く)"
    /// One-kana particles after which the word is a noun.
    static let nounParticles: Set<String> = ["を", "が", "は", "も", "へ"]
    static let copula: Set<String> = ["だ", "です", "でした", "だった", "でしょう", "だろう", "じゃない", "ではない"]

    /// How the word at `index` is used, or nil when the grammar can't tell.
    public static func usage(of tokens: [LookupToken], at index: Int) -> WordUsage? {
        guard tokens.indices.contains(index), let match = tokens[index].match else { return nil }
        let steps = match.steps.filter { !$0.isStem && !spellingSteps.contains($0.name) }
        if steps.contains(where: { $0.name == Deinflector.suruVerb }) { return .suru }
        if let last = steps.last, last.name == adverbial { return .adverb }
        if !steps.isEmpty {
            // Conjugated: the word is the verb or adjective the rules assumed.
            let classes = Deinflector.classes(ofPartsOfSpeech: match.entry.allPartsOfSpeech)
            var usage: WordUsage = []
            if !classes.isDisjoint(with: [.v1, .v5, .vk, .vs]) { usage.insert(.verb) }
            if classes.contains(.adjI) { usage.insert(.adjI) }
            return usage.isEmpty ? nil : usage
        }
        guard tokens.indices.contains(index + 1) else { return nil }
        let next = tokens[index + 1]
        if next.surface == "な" { return .adjNa }
        if next.surface == "の" { return [.noun, .adjNo] }
        if nounParticles.contains(next.surface) { return .noun }
        guard let following = next.match else { return nil }
        if following.lemma == "する" || following.entry.headword == "為る" { return .suru }
        if copula.contains(next.surface) || following.lemma == "だ" || following.lemma == "です" { return [.noun, .adjNa] }
        // Straight before a verb or an adjective, with no particle: an adverb (結構おいしい, だいぶ疲れた).
        let pos = following.entry.allPartsOfSpeech
        let predicate = !Deinflector.classes(ofPartsOfSpeech: pos).isDisjoint(with: .dictionary) || pos.contains("adj-na")
        if predicate, !pos.contains("prt"), !pos.contains("aux"), !pos.contains("cop") { return .adverb }
        return nil
    }

    /// What a sense can be, from its part-of-speech tags; empty when the
    /// tags say nothing about it (an expression, an interjection).
    public static func usages(of sense: LookupSense) -> WordUsage {
        var u: WordUsage = []
        for p in sense.partsOfSpeech {
            switch p {
            case "n", "n-t", "pn", "n-pr", "num": u.insert(.noun)
            case "n-adv": u.formUnion([.noun, .adverb])
            case "adj-no": u.formUnion([.adjNo])
            case "adj-na", "adj-f": u.insert(.adjNa)
            case "adj-i", "adj-ix": u.insert(.adjI)
            case "adv", "adv-to": u.insert(.adverb)
            case "vs", "vs-i", "vs-s": u.insert(.suru)
            default:
                if p.hasPrefix("v5") || p.hasPrefix("v1") || ["vk", "vz", "vs-c", "vn", "vr", "v4", "v2"].contains(where: p.hasPrefix) {
                    u.insert(.verb)
                }
            }
        }
        return u
    }

    /// Every sense that fits the usage (all of them when the usage is unknown).
    public static func fits(_ senses: [LookupSense], usage: WordUsage?) -> [Int] {
        guard let usage else { return Array(senses.indices) }
        return senses.indices.filter { i in
            let u = usages(of: senses[i])
            return u.isEmpty || !u.isDisjoint(with: usage)
        }
    }

    /// The senses that fit how the word is used, in dictionary order, when
    /// the grammar sets them apart: some senses fit and the first one does
    /// not (otherwise the card's usual order already leads with a fitting
    /// one). Senses the tags can't place count as fitting.
    public static func fittingSenses(_ senses: [LookupSense], usage: WordUsage?) -> [Int]? {
        guard usage != nil, senses.count > 1 else { return nil }
        let fits = fits(senses, usage: usage)
        guard let first = fits.first, first != 0, fits.count < senses.count else { return nil }
        return fits
    }

    /// True when some sense of the entry fits the usage.
    public static func entryFits(_ entry: LookupEntry, usage: WordUsage) -> Bool {
        entry.senses.contains { s in
            let u = usages(of: s)
            return !u.isDisjoint(with: usage)
        }
    }
}

/// Entries the sentence can't choose between (John, 2026-12-03: "it can just
/// show all 3"): あつい is 暑い, 熱い or 厚い, all common い-adjectives read
/// the same. The card lists them together, each with its first meaning.
public enum LookupCandidates {
    /// Indices into `candidates` (the first is the best) that are equally
    /// likely: the same reading, a dictionary score close to the best, a
    /// sense of the kind the grammar found, and, with a translation that
    /// matches any of them, the ones it matches best. Empty when the first
    /// stands alone.
    public static func undecided(_ candidates: [WordMatch], usage: WordUsage?, translation: String?) -> [Int] {
        guard let top = candidates.first else { return [] }
        let reading = JapaneseText.toHiragana(top.reading)
        var group = candidates.indices.filter { i in
            let c = candidates[i]
            // A rare word (斬る beside 切る) is left to "Could also be".
            return JapaneseText.toHiragana(c.reading) == reading && c.score >= top.score - 1.0
                && (c.entry.isCommon || !top.entry.isCommon)
                && (usage.map { SenseFit.entryFits(c.entry, usage: $0) } ?? true)
        }
        if let translation {
            let scores = group.map { TranslationMatch.bestScore(candidates[$0].entry.senses, translation: translation) }
            if let best = scores.max(), best >= 0.5 {
                group = zip(group, scores).filter { $0.1 == best }.map(\.0)
            }
        }
        return group.count >= 2 ? Array(group.prefix(4)) : []
    }
}
