import Foundation

/// What the Look Up panel shows for one word.
public struct LookupCard: Sendable, Equatable {
    public struct Sense: Sendable, Equatable {
        /// Readable part-of-speech names ("Godan verb", "transitive").
        public var partsOfSpeech: [String]
        public var glosses: [String]
        /// Usage notes ("usually written in kana", "colloquial").
        public var notes: [String]
        /// The dictionary's explanation, shown under the meaning.
        public var explanations: [String] = []
        /// The Korean word the meaning came through, for "via Korean".
        public var via: String?
        /// A Korean word's definition in Korean (KRDict).
        public var definition: String? = nil
        /// A Korean word's example phrases (KRDict).
        public var examples: [String] = []
    }

    public struct Pitch: Codable, Hashable, Sendable {
        public var morae: [String]
        /// High (true) / low per mora.
        public var pattern: [Bool]
        public var accent: Int
        /// 平板, 頭高, 中高 or 尾高.
        public var name: String
    }

    /// Dictionary form.
    public var word: String
    /// As printed in the bubble.
    public var surface: String
    /// Hiragana reading of the dictionary form; nil when the word is all kana.
    public var reading: String?
    /// "集めてる = 集める + て-form + progressive (てる)"; nil for a dictionary form.
    public var formDescription: String?
    public var senses: [Sense]
    public var isCommon: Bool
    /// Unofficial JLPT level, 5 (easiest) to 1.
    public var jlpt: Int?
    public var pitch: [Pitch]
    public var kanji: [KanjiInfo]
    /// Which language the meanings are in, and why (docs/LOOKUP.md, "Target language").
    public var meaningSource: MeaningSource = .english
    /// The meanings that likely fit the sentence, shown first under "In
    /// this sentence" with the others folded below (never hidden).
    public var pick: SensePick? = nil
    /// A word on a Korean page (`init(korean:)`).
    public var isKorean = false
    /// A Korean word's hanja (學校) or a loanword's source.
    public var origin: String? = nil
    /// A Korean word's KRDict level.
    public var koreanLevel: KoreanLevel? = nil

    public struct SensePick: Sendable, Equatable {
        public enum Source: Sendable, Equatable {
            /// How the word is used (noun, adverb, with する…): SenseFit.
            case grammar
            /// Its meanings show up in the bubble's English translation: TranslationMatch.
            case translation
            /// Apple's on-device language model read the sentence: ModelPick.
            case model
        }
        /// Indices into `senses`, best first.
        public var senses: [Int]
        public var source: Source
        public init(senses: [Int], source: Source) { self.senses = senses; self.source = source }
    }

    public enum MeaningSource: Sendable, Equatable {
        /// English was asked for.
        case english
        /// In the target language, from JMdict's meanings in it.
        case target
        /// English: JMdict has no meanings in the target language.
        case englishNoLanguage
        /// English: the target language's meanings aren't downloaded.
        case englishNotDownloaded
        /// English: JMdict has no target-language meaning for this word.
        case englishMissingForWord

        /// The meanings shown are English though another language was asked for.
        public var isFallback: Bool { self != .english && self != .target }
    }
}

public extension LookupCard {
    /// How the printed form is built from the dictionary form. Bare stem
    /// steps (連用形, 未然形) only link other steps and are left out. A
    /// stretched spelling comes first, in its own words:
    /// "あっっつかった = あつかった, stretched for emphasis; あつかった = 暑い + past".
    static func formDescription(surface: String, word: String, steps: [DeinflectionStep]) -> String? {
        if let last = steps.last, last.name == Deinflector.stretched, let plain = last.spelling {
            let stretch = "\(surface) = \(plain), \(Deinflector.stretched)"
            return formDescription(surface: plain, word: word, steps: Array(steps.dropLast())).map { "\(stretch); \($0)" } ?? stretch
        }
        guard !steps.isEmpty else { return nil }
        var names = steps.filter { !$0.isStem }.map(\.name)
        if names.isEmpty { names = ["stem"] }
        return "\(surface) = \(word) + " + names.joined(separator: " + ")
    }

    /// - Parameters:
    ///   - meaningLanguage: the target's JMdict code ("ger"); "eng" for
    ///     English; empty when JMdict has no meanings in the target language.
    ///   - glosses: that language's meanings, when downloaded.
    ///   - script: for Chinese, the reader's script (`LookupChineseScript`).
    ///   - usage: how the word is used in its sentence (LookupToken.usage).
    ///   - translation: the bubble translated into English on the device, when there is one.
    ///   - modelSense: the sense Apple's on-device model picked for this entry (ModelPick).
    init(match: WordMatch, dictionary: LookupDictionary, meaningLanguage: String = "eng", glosses: LookupGlossDictionary? = nil,
         script: LookupChineseScript? = nil, usage: WordUsage? = nil, translation: String? = nil, modelSense: Int? = nil) {
        let entry = match.entry
        let word: String
        if entry.kanji.contains(where: { $0.text == match.lemma }) { word = match.lemma }
        else if entry.usuallyKana || entry.kanji.isEmpty { word = entry.readings.contains(where: { $0.text == match.lemma }) ? match.lemma : (entry.readings.first?.text ?? match.lemma) }
        else { word = entry.headword }
        let reading = JapaneseText.toHiragana(JapaneseText.hasKanji(word) ? entry.reading(for: word) : match.reading)
        var accents = dictionary.pitch(word, reading: reading)
        if accents.isEmpty { accents = dictionary.pitch(entry.headword, reading: entry.readings.first?.text ?? reading) }
        let morae = JapaneseText.morae(reading)
        self.init(
            word: word,
            surface: match.surface,
            reading: JapaneseText.hasKanji(word) ? reading : nil,
            formDescription: Self.formDescription(surface: match.surface, word: word, steps: match.steps),
            senses: Self.senses(entry.senses),
            isCommon: entry.isCommon,
            jlpt: dictionary.jlpt(entry.id),
            pitch: accents.filter { $0 <= morae.count }.map {
                Pitch(morae: morae, pattern: PitchAccent.pattern(moraCount: morae.count, accent: $0), accent: $0,
                      name: PitchAccent.name(moraCount: morae.count, accent: $0))
            },
            kanji: word.filter(JapaneseText.isKanji).compactMap { dictionary.kanji($0) }
        )
        var shownSenses = entry.senses
        defer {
            pick = Self.pick(shownSenses, english: meaningSource != .target, usage: usage, translation: translation,
                             modelSense: modelSense)
        }
        switch meaningLanguage {
        case "eng":
            meaningSource = .english
        case "":
            meaningSource = .englishNoLanguage
        default:
            if let glosses {
                if var own = glosses.senses(entry.id), !own.isEmpty {
                    if let script { own = Self.converted(own, to: script) }
                    senses = Self.senses(own)
                    shownSenses = own
                    meaningSource = .target
                } else {
                    meaningSource = .englishMissingForWord
                }
            } else {
                meaningSource = .englishNotDownloaded
            }
        }
    }

    /// The layers, strongest first: Apple's on-device model; the
    /// translation, among the senses the grammar allows (English meanings
    /// only: the translation is English); else the grammar alone.
    static func pick(_ senses: [LookupSense], english: Bool, usage: WordUsage?, translation: String?,
                     modelSense: Int? = nil) -> SensePick? {
        // The model's pick is by English sense number: only valid on English meanings.
        if english, let modelSense, senses.count > 1, senses.indices.contains(modelSense) {
            return SensePick(senses: [modelSense], source: .model)
        }
        if english, let translation, senses.count > 1,
           let matched = TranslationMatch.pick(senses, translation: translation, among: SenseFit.fits(senses, usage: usage)) {
            return SensePick(senses: matched, source: .translation)
        }
        return SenseFit.fittingSenses(senses, usage: usage).map { SensePick(senses: $0, source: .grammar) }
    }

    /// Chinese meanings in one script; "貓" and "猫" were two ways of
    /// writing one meaning, so the second is left out once they match.
    static func converted(_ senses: [LookupSense], to script: LookupChineseScript) -> [LookupSense] {
        var seen = Set<[String]>()
        return senses.compactMap { sense in
            var sense = sense
            var glosses: [String] = []
            for gloss in sense.glosses.map(script.convert) where !glosses.contains(gloss) { glosses.append(gloss) }
            sense.glosses = glosses
            return seen.insert(glosses).inserted ? sense : nil
        }
    }

    private static func senses(_ senses: [LookupSense]) -> [Sense] {
        senses.map {
            Sense(partsOfSpeech: PartOfSpeechNames.names(for: $0.partsOfSpeech), glosses: $0.glosses,
                  notes: PartOfSpeechNames.notes(misc: $0.misc ?? [], fields: $0.fields ?? []) + ($0.info ?? []),
                  explanations: $0.explanations ?? [], via: $0.via)
        }
    }
}

/// Plain-English names for the JMdict tags the card shows. Tags without a
/// name here are left out rather than shown as codes.
public enum PartOfSpeechNames {
    static let names: [String: String] = [
        "n": "noun", "pn": "pronoun", "n-adv": "adverbial noun", "n-pref": "prefix", "n-suf": "suffix",
        "pref": "prefix", "suf": "suffix", "ctr": "counter", "num": "numeral",
        "adj-i": "い-adjective", "adj-ix": "い-adjective (いい)", "adj-na": "な-adjective", "adj-no": "の-adjective",
        "adj-pn": "pre-noun adjective", "adj-t": "たる-adjective", "adj-f": "noun used as adjective",
        "adv": "adverb", "adv-to": "と-adverb", "aux": "auxiliary", "aux-v": "auxiliary verb", "aux-adj": "auxiliary adjective",
        "conj": "conjunction", "cop": "copula", "exp": "expression", "int": "interjection", "prt": "particle",
        "v1": "ichidan verb", "v1-s": "ichidan verb (くれる)", "vk": "来る verb", "vz": "ichidan verb (ずる)",
        "vs": "する verb", "vs-i": "する verb", "vs-s": "する verb", "vs-c": "す verb",
        "vi": "intransitive", "vt": "transitive", "vn": "irregular ぬ verb", "vr": "irregular る verb",
        "v5u": "godan verb", "v5u-s": "godan verb", "v5k": "godan verb", "v5k-s": "godan verb (行く)", "v5g": "godan verb",
        "v5s": "godan verb", "v5t": "godan verb", "v5n": "godan verb", "v5b": "godan verb", "v5m": "godan verb",
        "v5r": "godan verb", "v5r-i": "godan verb (irregular)", "v5aru": "godan verb (honorific)",
    ]

    static let miscNotes: [String: String] = [
        "uk": "usually written in kana", "col": "colloquial", "sl": "slang", "hon": "honorific", "hum": "humble",
        "pol": "polite", "fam": "familiar", "male": "male speech", "fem": "female speech", "vulg": "vulgar",
        "derog": "derogatory", "arch": "archaic", "obs": "obsolete", "dated": "dated", "rare": "rare",
        "abbr": "abbreviation", "on-mim": "sound or mimetic word", "id": "idiom", "chn": "children's language",
        "joc": "humorous", "form": "formal", "yoji": "four-character idiom", "proverb": "proverb", "poet": "poetic",
    ]

    static let fieldNotes: [String: String] = [
        "med": "medicine", "comp": "computing", "math": "mathematics", "law": "law", "food": "food", "sports": "sports",
        "music": "music", "Buddh": "Buddhism", "physics": "physics", "chem": "chemistry", "biol": "biology",
        "ling": "linguistics", "mil": "military", "baseb": "baseball", "MA": "martial arts", "sumo": "sumo",
        "gramm": "grammar", "econ": "economics", "finc": "finance", "bus": "business", "anat": "anatomy",
    ]

    public static func names(for tags: [String]) -> [String] {
        var seen: Set<String> = []
        return tags.compactMap { names[$0] }.filter { seen.insert($0).inserted }
    }

    public static func notes(misc: [String], fields: [String]) -> [String] {
        fields.compactMap { fieldNotes[$0] } + misc.compactMap { miscNotes[$0] }
    }
}
