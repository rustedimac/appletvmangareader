import Foundation
import Vision
import VisionKit
import Translation
import FoundationModels
import NaturalLanguage
import AVFAudio

// Prints what the on-device frameworks report on this machine. Read-only: never triggers downloads.
func line(_ s: String) { print(s) }

setvbuf(stdout, nil, _IONBF, 0)
Task {
    line("## FoundationModels")
    let model = SystemLanguageModel.default
    line("- SystemLanguageModel.default.availability: \(model.availability)")
    line("- isAvailable: \(model.isAvailable)")
    line("- contextSize: \(model.contextSize)")
    let langs = model.supportedLanguages.map { $0.maximalIdentifier }.sorted()
    line("- supportedLanguages (\(langs.count)): \(langs.joined(separator: ", "))")
    for id in ["en_US", "ja_JP", "ko_KR"] {
        line("- supportsLocale(\(id)): \(model.supportsLocale(Locale(identifier: id)))")
    }
    let tagging = SystemLanguageModel(useCase: .contentTagging)
    line("- contentTagging model availability: \(tagging.availability)")

    line("\n## Translation")
    let avail = LanguageAvailability()
    let supported = await avail.supportedLanguages.map { $0.maximalIdentifier }.sorted()
    line("- supportedLanguages (\(supported.count)): \(supported.joined(separator: ", "))")
    let pairs = [("ja", "en"), ("ko", "en"), ("ja", "ko"), ("ko", "ja"), ("en", "ko"), ("en", "ja")]
    for (s, t) in pairs {
        let st = await avail.status(from: Locale.Language(identifier: s), to: Locale.Language(identifier: t))
        line("- status \(s)→\(t): \(st)")
    }
    if #available(macOS 26.4, *) {
        line("- preferredStrategy default: \(avail.preferredStrategy == .highFidelity ? "highFidelity" : "lowLatency")")
        for (name, strat) in [("highFidelity", TranslationSession.Strategy.highFidelity), ("lowLatency", .lowLatency)] {
            let a = LanguageAvailability(preferredStrategy: strat)
            for (s, t) in pairs.prefix(4) {
                let st = await a.status(from: Locale.Language(identifier: s), to: Locale.Language(identifier: t))
                line("- [\(name)] status \(s)→\(t): \(st)")
            }
        }
    }

    line("\n## Vision text recognition languages")
    for rev in VNRecognizeTextRequest.supportedRevisions.sorted() {
        for (lvlName, lvl) in [("accurate", VNRequestTextRecognitionLevel.accurate), ("fast", .fast)] {
            let r = VNRecognizeTextRequest()
            r.revision = rev
            r.recognitionLevel = lvl
            let l = (try? r.supportedRecognitionLanguages()) ?? []
            line("- VNRecognizeTextRequest revision \(rev) \(lvlName) (\(l.count)): \(l.joined(separator: ", ")) | ja-JP: \(l.contains("ja-JP")) ko-KR: \(l.contains("ko-KR"))")
        }
    }
    var sw = RecognizeTextRequest()
    line("- RecognizeTextRequest revisions: \(RecognizeTextRequest.supportedRevisions) default \(sw.revision)")
    for (n, l) in [("accurate", RecognizeTextRequest.RecognitionLevel.accurate), ("fast", .fast)] {
        sw.recognitionLevel = l
        line("- RecognizeTextRequest \(n): \(sw.supportedRecognitionLanguages.map { $0.maximalIdentifier }.joined(separator: ", "))")
    }
    let doc = RecognizeDocumentsRequest()
    line("- RecognizeDocumentsRequest revisions: \(RecognizeDocumentsRequest.supportedRevisions); languages: \(doc.supportedRecognitionLanguages.map { $0.maximalIdentifier }.joined(separator: ", "))")

    line("\n## VisionKit")
    line("- ImageAnalyzer.isSupported: \(ImageAnalyzer.isSupported)")
    line("- ImageAnalyzer.supportedTextRecognitionLanguages: \(ImageAnalyzer.supportedTextRecognitionLanguages.joined(separator: ", "))")

    line("\n## NaturalLanguage")
    for lang in [NLLanguage.japanese, .korean, .english] {
        let schemes = NLTagger.availableTagSchemes(for: .word, language: lang).map(\.rawValue)
        line("- NLTagger word schemes \(lang.rawValue): \(schemes.joined(separator: ", "))")
        line("- NLEmbedding.wordEmbedding(\(lang.rawValue)): \(NLEmbedding.wordEmbedding(for: lang) != nil); sentenceEmbedding: \(NLEmbedding.sentenceEmbedding(for: lang) != nil)")
        if let ce = NLContextualEmbedding(language: lang) {
            line("- NLContextualEmbedding(\(lang.rawValue)): id \(ce.modelIdentifier) dim \(ce.dimension) maxSeq \(ce.maximumSequenceLength) hasAvailableAssets \(ce.hasAvailableAssets)")
        } else { line("- NLContextualEmbedding(\(lang.rawValue)): nil") }
    }

    line("\n## Speech synthesis voices (ja / ko)")
    for v in AVSpeechSynthesisVoice.speechVoices() where v.language.hasPrefix("ja") || v.language.hasPrefix("ko") {
        line("- \(v.language) \(v.name) quality=\(v.quality.rawValue) id=\(v.identifier)")
    }
    exit(0)
}
dispatchMain()
