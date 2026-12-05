import Foundation

// Meaning in context, translation layer (docs/LOOKUP.md): the bubble is
// translated into English on the device, and the sense whose meanings show
// up in that translation is the likely one. Plain word matching, no model.

public enum TranslationMatch {
    /// Words that say nothing about which sense it is.
    static let stopWords: Set<String> = [
        "a", "an", "the", "to", "be", "of", "in", "on", "at", "for", "with", "by", "from", "as", "or", "and",
        "is", "am", "are", "was", "were", "it", "its", "this", "that", "one", "one's", "someone", "something",
        "e", "g", "i", "etc", "esp", "very", "so", "not", "do", "does", "did", "have", "has", "had", "up", "out",
    ]

    /// The comparable words of a text: lower case, letters only, a plain
    /// English stem (hotter, hottest -> hot; tasted, tasting -> tast).
    public static func words(_ text: String) -> [String] {
        var t = text.lowercased()
        // Gloss notes in brackets ("hot (of weather)") are context, not the meaning.
        while let open = t.firstIndex(of: "("), let close = t[open...].firstIndex(of: ")") { t.removeSubrange(open...close) }
        return t.split { !$0.isLetter && $0 != "'" }.map { stem(String($0)) }.filter { !$0.isEmpty && !stopWords.contains($0) }
    }

    static func stem(_ w: String) -> String {
        var w = w.hasSuffix("'s") ? String(w.dropLast(2)) : w
        for suffix in ["iest", "ier", "est", "ing", "ed", "er", "ly", "es", "s"] where w.count > suffix.count + 2 && w.hasSuffix(suffix) {
            w = String(w.dropLast(suffix.count))
            if suffix == "iest" || suffix == "ier" { w += "y" }
            break
        }
        // hott(er) -> hot, bigg(est) -> big
        if let last = w.last, w.count > 3, w.dropLast().last == last, !"aeiouls".contains(last) { w.removeLast() }
        return w
    }

    /// How well each sense shows up in the translation, 0 to 1: the best of
    /// its glosses, by the share of the gloss's words the translation has.
    public static func scores(_ senses: [LookupSense], translation: String) -> [Double] {
        let have = Set(words(translation))
        return senses.map { sense in
            sense.glosses.map { gloss -> Double in
                let w = words(gloss)
                guard !w.isEmpty else { return 0 }
                return Double(w.filter(have.contains).count) / Double(w.count)
            }.max() ?? 0
        }
    }

    /// The senses that best match the translation, among `candidates` (the
    /// senses the grammar allows), best first; nil when none match at least
    /// half a gloss or every candidate matches the same.
    public static func pick(_ senses: [LookupSense], translation: String, among candidates: [Int]? = nil) -> [Int]? {
        let scores = scores(senses, translation: translation)
        let pool = (candidates ?? Array(senses.indices)).filter { senses.indices.contains($0) }
        guard let best = pool.map({ scores[$0] }).max(), best >= 0.5 else { return nil }
        let top = pool.filter { scores[$0] == best }
        return top.count < senses.count ? top : nil
    }

    /// The best score of any sense of an entry (to compare candidate entries).
    public static func bestScore(_ senses: [LookupSense], translation: String) -> Double {
        scores(senses, translation: translation).max() ?? 0
    }

    /// Which candidate entry the translation points to, when it isn't the
    /// first: the first has no sense in the translation and another has
    /// (厚い "thick" first, but the bubble says "hot": 暑い).
    public static func betterCandidate(_ candidates: [WordMatch], translation: String) -> Int? {
        guard candidates.count > 1, bestScore(candidates[0].entry.senses, translation: translation) < 0.5 else { return nil }
        let scores = candidates.map { bestScore($0.entry.senses, translation: translation) }
        guard let best = scores.max(), best >= 0.5 else { return nil }
        return scores.firstIndex(of: best)
    }
}
