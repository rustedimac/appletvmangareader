import Foundation

/// Matches what someone said or typed to Siri against names: profiles and
/// series titles with their other names (docs/SHORTCUTS.md). English Siri
/// hears a Japanese title as rough English words, so matching is forgiving:
/// case, accents, punctuation, spaces and full-width letters don't count,
/// katakana and hiragana are the same, kana also matches its romaji, and
/// small mishearings still match by edit distance.
public enum SpokenNameMatcher {
    /// How well `query` matches the best of `names`, from 0 (no match) to 1
    /// (the same once normalized).
    public static func score(_ query: String, names: [String]) -> Double {
        let queries = Set(Self.forms(of: query))
        guard !queries.isEmpty else { return 0 }
        var best = 0.0
        for name in names {
            for candidate in Self.forms(of: name) {
                for q in queries {
                    best = max(best, score(normalizedQuery: q, normalizedName: candidate))
                    if best == 1 { return 1 }
                }
            }
        }
        return best
    }

    /// The items whose names match, best first, dropping weak matches.
    /// Ties keep the input order (callers pass the most recent first).
    public static func rank<T>(_ items: [T], query: String, minimum: Double = 0.6,
                               names: (T) -> [String]) -> [T] {
        items.enumerated()
            .map { (index: $0.offset, item: $0.element, score: score(query, names: names($0.element))) }
            .filter { $0.score >= minimum }
            .sorted { ($0.score, -$0.index) > ($1.score, -$1.index) }
            .map(\.item)
    }

    /// The comparable spellings of a name: normalized, and for kana its
    /// romaji too.
    static func forms(of name: String) -> [String] {
        let plain = normalize(name)
        guard !plain.isEmpty else { return [] }
        var out = [plain]
        if let romaji = romaji(of: name) {
            let r = normalize(romaji)
            if !r.isEmpty, r != plain { out.append(r) }
        }
        return out
    }

    /// Lowercased, without accents, width differences, punctuation or
    /// spaces; katakana as hiragana.
    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let hiragana = JapaneseText.toHiragana(folded)
        return String(hiragana.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// Romaji for a name written in kana (and Latin letters, digits and
    /// punctuation); nil when it has kanji or other scripts, which the
    /// system would read in Chinese.
    static func romaji(of s: String) -> String? {
        var hasKana = false
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: hasKana = true
            case 0x4E00...0x9FFF, 0x3400...0x4DBF: return nil
            default: continue
            }
        }
        guard hasKana else { return nil }
        let latin = NSMutableString(string: s)
        guard CFStringTransform(latin, nil, kCFStringTransformToLatin, false) else { return nil }
        return latin as String
    }

    static func score(normalizedQuery q: String, normalizedName n: String) -> Double {
        if q == n { return 1 }
        if n.hasPrefix(q) || q.hasPrefix(n) {
            return 0.8 + 0.15 * Double(min(q.count, n.count)) / Double(max(q.count, n.count))
        }
        if q.count >= 3, n.contains(q) { return 0.75 }
        let distance = editDistance(q, n)
        let similarity = 1 - Double(distance) / Double(max(q.count, n.count))
        return similarity * 0.9
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}
