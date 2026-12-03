import Foundation
#if canImport(FoundationModels) && (os(iOS) || os(macOS))
import FoundationModels
#endif

// Meaning in context, model layer (docs/LOOKUP.md): Apple's on-device
// language model reads the bubble and picks the numbered meaning that fits
// the word. Apple Intelligence devices only, optional (Settings), nothing
// leaves the device. The prompt and the answer's meaning are plain code
// here; only `OnDeviceSensePicker` talks to the model.

public enum ModelPick {
    /// One numbered meaning offered to the model.
    public struct Option: Sendable, Equatable {
        /// Index into the word's candidate entries.
        public var candidate: Int
        /// Index into that entry's senses.
        public var sense: Int
        /// How the entry is written (暑い), so same-sounding words are told apart.
        public var word: String
        public var glosses: [String]
    }

    /// At most this many meanings go in the prompt (Japanese costs about
    /// 0.83 tokens a character, the model's context is 4,096 tokens).
    public static let maxOptions = 16

    /// The meanings to choose from: every sense of the candidate entries
    /// (`candidates` indices, the shown one first) that fits the grammar,
    /// three glosses each.
    public static func options(_ matches: [WordMatch], candidates: [Int], usage: WordUsage?) -> [Option] {
        var out: [Option] = []
        for c in candidates where matches.indices.contains(c) {
            let entry = matches[c].entry
            let word = entry.kanji.contains(where: { $0.text == matches[c].lemma }) ? matches[c].lemma : entry.headword
            for s in SenseFit.fits(entry.senses, usage: usage) {
                out.append(Option(candidate: c, sense: s, word: word, glosses: Array(entry.senses[s].glosses.prefix(3))))
            }
        }
        return Array(out.prefix(maxOptions))
    }

    public static let instructions = """
        You help someone who is learning Japanese read a comic. You get one sentence, one word from it, \
        and numbered dictionary meanings. Answer with the number of the meaning the word has in this sentence.
        """

    public static func prompt(sentence: String, surface: String, options: [Option]) -> String {
        var lines = ["Sentence: \(sentence)", "Word: \(surface)", "Meanings:"]
        for (n, o) in options.enumerated() {
            lines.append("\(n + 1). \(o.word): \(o.glosses.joined(separator: "; "))")
        }
        return lines.joined(separator: "\n")
    }

    /// The option whose glosses best match what the model said the word
    /// means here (`TranslationMatch`), when one stands out.
    public static func option(meaning: String, in options: [Option]) -> Option? {
        let senses = options.map { LookupSense(partsOfSpeech: [], glosses: $0.glosses) }
        guard let best = TranslationMatch.pick(senses, translation: meaning), best.count == 1 else { return nil }
        return options[best[0]]
    }

    /// The option an answer names, or nil for a number out of range.
    public static func option(answer: Int, in options: [Option]) -> Option? {
        options.indices.contains(answer - 1) ? options[answer - 1] : nil
    }
}

#if canImport(FoundationModels) && (os(iOS) || os(macOS))
@available(iOS 26, macOS 26, *)
@Generable
struct ModelPickAnswer {
    @Guide(description: "The number of the meaning that fits the word in this sentence", .range(1...16))
    var number: Int
}

/// The same answer, after the model first says the sentence and the word in
/// English: writing them out before the number makes it read the sentence.
@available(iOS 26, macOS 26, *)
@Generable
struct ModelPickReasonedAnswer {
    @Guide(description: "The whole sentence in natural English")
    var translation: String
    @Guide(description: "What the word means in this sentence, in two to five English words")
    var meaning: String
    @Guide(description: "The number of the meaning that fits the word in this sentence", .range(1...16))
    var number: Int
}

/// Asks Apple's on-device model which meaning fits (`ModelPick`).
@available(iOS 26, macOS 26, *)
public enum OnDeviceSensePicker {
    /// Comic text is often violent or medical; the permissive guardrails
    /// stopped refusals of plain sentences in the on-device AI study.
    static var model: SystemLanguageModel { SystemLanguageModel(guardrails: .permissiveContentTransformations) }

    /// Ready to answer now.
    public static var isAvailable: Bool { SystemLanguageModel.default.availability == .available }

    /// A device that has Apple Intelligence (it may still be off or downloading).
    public static var isEligibleDevice: Bool {
        if case .unavailable(.deviceNotEligible) = SystemLanguageModel.default.availability { return false }
        return true
    }

    /// Loads the model ahead of a pick (when the panel opens).
    public static func prewarm() {
        guard isAvailable else { return }
        LanguageModelSession(model: model, instructions: ModelPick.instructions).prewarm()
    }

    public struct Result: Sendable {
        public var option: ModelPick.Option
        /// From the request to the answer.
        public var seconds: Double
        /// What the model wrote before its number (`.reasoned`), for the benchmark.
        public var translation: String?
        public var meaning: String?
    }

    public enum Style: Sendable, CaseIterable {
        /// Just the number.
        case direct
        /// The sentence and the word's meaning in English first, then the number.
        case reasoned
        /// As `.reasoned`, but the option whose glosses match the stated
        /// meaning wins over the number when one stands out.
        case reasonedMatched
    }

    /// The style the app uses (chosen from `ModelPickBenchmarkTests`).
    public static let standard: Style = .reasonedMatched

    /// The model's pick, or nil when it isn't available, refuses, or
    /// answers a number out of range.
    public static func pick(sentence: String, surface: String, options: [ModelPick.Option],
                            style: Style = standard) async -> Result? {
        guard isAvailable, options.count > 1 else { return nil }
        let start = Date()
        let session = LanguageModelSession(model: model, instructions: ModelPick.instructions)
        let prompt = ModelPick.prompt(sentence: sentence, surface: surface, options: options)
        let sampling = GenerationOptions(sampling: .greedy)
        switch style {
        case .direct:
            guard let answer = try? await session.respond(to: prompt, generating: ModelPickAnswer.self, options: sampling).content,
                  let option = ModelPick.option(answer: answer.number, in: options) else { return nil }
            return Result(option: option, seconds: Date().timeIntervalSince(start))
        case .reasoned, .reasonedMatched:
            guard let answer = try? await session.respond(to: prompt, generating: ModelPickReasonedAnswer.self,
                                                          options: sampling).content else { return nil }
            let byMeaning = style == .reasonedMatched ? ModelPick.option(meaning: answer.meaning, in: options) : nil
            guard let option = byMeaning ?? ModelPick.option(answer: answer.number, in: options) else { return nil }
            return Result(option: option, seconds: Date().timeIntervalSince(start),
                          translation: answer.translation, meaning: answer.meaning)
        }
    }
}
#endif
