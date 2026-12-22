import Foundation

// Look Up on Korean pages (docs/LOOKUP.md, "Korean pages"): a Korean
// bubble's words as Look Up tokens, and a Korean word's card.

public extension KoreanWordFinder {
    /// A Korean bubble's words as Look Up tokens (`segment`): each word's
    /// matches stand in a `WordMatch` whose `korean` holds the KRDict match,
    /// so the panel's chips and Could Also Be work as for Japanese.
    func tokens(_ text: String) -> [LookupToken] {
        let chars = Array(text)
        var out: [LookupToken] = []
        var at = 0
        func gap(to end: Int) {
            guard end > at else { return }
            out.append(LookupToken(range: at..<end, surface: String(chars[at..<end]), match: nil, alternatives: []))
        }
        for (range, matches) in segment(text) {
            gap(to: range.lowerBound)
            let surface = String(chars[range])
            let words = matches.map(Self.wordMatch)
            out.append(LookupToken(range: range, surface: surface, match: words.first,
                                   alternatives: Array(words.dropFirst())))
            at = range.upperBound
        }
        gap(to: chars.count)
        return out
    }

    static func wordMatch(_ match: KoreanMatch) -> WordMatch {
        let entry = LookupEntry(id: -match.entry.id, kanji: [], readings: [LookupForm(text: match.entry.word)], senses: [])
        return WordMatch(surface: match.surface, lemma: match.lemma, entry: entry, reading: match.entry.word,
                         steps: [], score: 0, korean: match)
    }
}

public extension KoreanDictionaryRelease {
    /// The meanings file's code for a Look Up language ("fr" → "fre"); nil
    /// for Korean (the definitions are Korean already) and for languages
    /// KRDict has no meanings in.
    static func code(for language: String) -> String? {
        let codes = ["en": "eng", "ja": "jpn", "zh-Hans": "zho", "zh-Hant": "zho", "fr": "fre", "es": "spa", "ru": "rus",
                     "mn": "mon", "vi": "vie", "th": "tha", "id": "ind", "ar": "ara"]
        return codes[LookupLanguage.normalized(language)]
    }

    /// The meanings file a Korean card uses for a language: its own, or
    /// English when KRDict has none in it; nil for Korean.
    static func packCode(for language: String) -> String? {
        if LookupLanguage.normalized(language) == "ko" { return nil }
        return code(for: language) ?? "eng"
    }
}

public extension LookupCard {
    /// KRDict's parts of speech, by the English names `LookupText.term` translates.
    static let koreanPartsOfSpeech: [String: String] = [
        "명사": "noun", "대명사": "pronoun", "수사": "numeral", "동사": "verb", "형용사": "adjective",
        "관형사": "pre-noun adjective", "부사": "adverb", "감탄사": "interjection", "조사": "particle",
        "의존 명사": "bound noun", "보조 동사": "auxiliary verb", "보조 형용사": "auxiliary adjective",
        "어미": "ending", "접사": "affix",
    ]

    /// A Korean word's card: the word, how it sounds, its hanja and level,
    /// KRDict's Korean definitions and examples, and its meanings from one
    /// language's file (`glosses`) when that is on the device.
    /// - Parameters:
    ///   - language: the Look Up language ("fr", "ko").
    ///   - glosses: the file `KoreanDictionaryRelease.packCode(for:)` names, when downloaded.
    init(korean match: KoreanMatch, language: String, glosses: KoreanGlossDictionary?) {
        let entry = match.entry
        let word = entry.word
        var senses = entry.senses.enumerated().map { index, sense in
            Sense(partsOfSpeech: index == 0 ? (entry.partOfSpeech.flatMap { Self.koreanPartsOfSpeech[$0] }).map { [$0] } ?? [] : [],
                  glosses: [], notes: [], definition: sense.definition, examples: sense.examples ?? [])
        }
        var source = MeaningSource.target
        if KoreanDictionaryRelease.packCode(for: language) != nil {
            let ownLanguage = KoreanDictionaryRelease.code(for: language) != nil
            if let glosses {
                let own = glosses.senses(entry.id) ?? []
                if own.contains(where: { $0 != nil }) {
                    for (index, gloss) in own.enumerated() where senses.indices.contains(index) {
                        guard let gloss else { continue }
                        senses[index].glosses = gloss.glosses
                        senses[index].explanations = gloss.explanation.map { [$0] } ?? []
                    }
                    source = ownLanguage ? .target : .englishNoLanguage
                } else {
                    source = .englishMissingForWord
                }
            } else {
                source = .englishNotDownloaded
            }
        }
        var form: String?
        if match.surface != word {
            form = match.steps.isEmpty ? "\(match.surface) = \(word)" : "\(match.surface) = \(word) + " + match.steps.joined(separator: " + ")
        }
        if let whole = match.partOf {
            form = [form, "\(match.surface): part of \(whole)"].compactMap { $0 }.joined(separator: "; ")
        }
        self.init(word: word, surface: match.surface,
                  reading: entry.pronunciation.flatMap { $0 == word ? nil : $0 },
                  formDescription: form, senses: senses, isCommon: false, jlpt: nil, pitch: [], kanji: [],
                  meaningSource: source, pick: nil, isKorean: true, origin: entry.origin, koreanLevel: entry.level)
    }
}

/// The language Look Up reads a page in (`ReaderSettings.lookUpPageLanguage`).
public enum LookUpPageLanguage: String, Codable, CaseIterable, Sendable {
    /// Japanese, and Korean when the page has no Japanese.
    case automatic
    case japanese
    case korean

    /// What Japanese recognition read is Japanese: a quarter or more of its
    /// Japanese characters are kana. Japanese speech is mostly kana; Hangul
    /// read as Japanese comes out as stray kanji with the odd kana.
    public static func looksJapanese(_ text: String) -> Bool {
        let japanese = text.filter(JapaneseText.isJapanese)
        return !japanese.isEmpty && japanese.filter(JapaneseText.isKana).count * 4 >= japanese.count
    }

    /// Automatic's first read (Japanese) settles it alone: it is mostly kana
    /// (`looksJapanese`) and recognition is sure of it (mean confidence 0.5
    /// or more). Otherwise the page is read as Korean too and the reads
    /// compared (`prefersKorean`).
    public static func japaneseIsSure(_ lines: [PageTextLine]) -> Bool {
        guard !lines.isEmpty, looksJapanese(lines.map(\.text).joined()) else { return false }
        return lines.map(\.confidence).reduce(0, +) / Double(lines.count) >= 0.5
    }

    /// How much of a read is its language: Japanese (kana and kanji) or
    /// Hangul characters, line by line, times the line's confidence.
    public static func score(_ lines: [PageTextLine], korean: Bool) -> Double {
        lines.reduce(0) { total, line in
            let count = line.text.filter { korean ? KoreanText.isHangul($0) : JapaneseText.isJapanese($0) }.count
            return total + Double(count) * line.confidence
        }
    }

    /// Automatic keeps the Korean read only when it scores higher than the
    /// Japanese one; Japanese wins ties, so a kanji-only bubble Korean
    /// recognition turns into stray Hangul stays Japanese.
    public static func prefersKorean(japanese: [PageTextLine], korean: [PageTextLine]) -> Bool {
        score(korean, korean: true) > score(japanese, korean: false)
    }

    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        }
    }
}
