import Foundation

/// Character classes and kana conversion for Japanese Look Up (docs/LOOKUP.md).
public enum JapaneseText {
    public static func isKanji(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first?.value else { return false }
        return (0x4E00...0x9FFF).contains(u) || (0x3400...0x4DBF).contains(u)
            || u == 0x3005 /* 々 */ || (0xF900...0xFAFF).contains(u)
    }

    public static func isHiragana(_ c: Character) -> Bool {
        c.unicodeScalars.first.map { (0x3041...0x309F).contains($0.value) } ?? false
    }

    public static func isKatakana(_ c: Character) -> Bool {
        c.unicodeScalars.first.map { (0x30A0...0x30FF).contains($0.value) } ?? false
    }

    public static func isKana(_ c: Character) -> Bool { isHiragana(c) || isKatakana(c) }
    public static func isJapanese(_ c: Character) -> Bool { isKanji(c) || isKana(c) }
    public static func hasKanji(_ s: String) -> Bool { s.contains(where: isKanji) }
    public static func hasJapanese(_ s: String) -> Bool { s.contains(where: isJapanese) }

    public static func toHiragana(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map {
            (0x30A1...0x30F6).contains($0.value) ? Unicode.Scalar($0.value - 0x60)! : $0
        }))
    }

    public static func toKatakana(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map {
            (0x3041...0x3096).contains($0.value) ? Unicode.Scalar($0.value + 0x60)! : $0
        }))
    }

    /// The morae of a kana string: small ゃゅょ and friends join the kana before them.
    public static func morae(_ s: String) -> [String] {
        var out: [String] = []
        for c in s {
            if "ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ".contains(c), !out.isEmpty {
                out[out.count - 1].append(c)
            } else {
                out.append(String(c))
            }
        }
        return out
    }
}

/// Tokyo pitch accent from a downstep position (Kanjium data): 0 is flat
/// (heiban), n means the pitch drops after the n-th mora.
public enum PitchAccent {
    /// High (true) or low (false) for each mora.
    public static func pattern(moraCount n: Int, accent: Int) -> [Bool] {
        (0..<n).map { i in
            if accent == 0 { return i > 0 }
            if accent == 1 { return i == 0 }
            return i > 0 && i < accent
        }
    }

    /// True when the pitch drops after the last mora shown (odaka), so a
    /// following particle is low.
    public static func dropsAfterWord(moraCount n: Int, accent: Int) -> Bool {
        accent > 0 && accent == n
    }

    /// The Japanese name of the pattern, as dictionaries print it.
    public static func name(moraCount n: Int, accent: Int) -> String {
        if accent == 0 { return "平板" }
        if accent == 1 { return "頭高" }
        return accent == n ? "尾高" : "中高"
    }
}
