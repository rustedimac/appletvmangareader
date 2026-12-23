import Foundation
import SwiftUI
import Translation
import MangaCore

/// Translating with Apple's on-device translation (docs/LOOKUP.md): the
/// tapped bubble from Japanese, or a card's English meanings when JMdict has
/// none in the target language. No page is repainted and nothing leaves the
/// device; a language the device hasn't downloaded yet is offered by the
/// system's own download sheet.
enum LookupTranslation {
    static let japanese = Locale.Language(identifier: "ja")
    static let english = Locale.Language(identifier: "en")

    /// Whether translating `source` into `target` can work here.
    enum Availability: Equatable {
        /// Ready, nothing to download.
        case installed
        /// The system offers a download sheet the first time (needs the internet once).
        case needsDownload
        /// This device can't translate between the two.
        case unsupported
    }

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    static func availability(from source: Locale.Language = japanese, to target: String) async -> Availability {
        let target = Locale.Language(identifier: target)
        if source.languageCode == target.languageCode { return .unsupported }
        if await highFidelityIsInstalled(from: source, to: target) { return .installed }
        switch await LanguageAvailability().status(from: source, to: target) {
        case .installed: return .installed
        case .supported: return .needsDownload
        default: return .unsupported
        }
    }

    /// The system's own list of languages it translates into, normalized
    /// ("de", "zh-Hans"), for the language menu. Empty when it can't be told.
    static func supportedTargets() async -> [String] {
        await LanguageAvailability().supportedLanguages.map { LookupLanguage.normalized($0.maximalIdentifier) }
    }

    /// iOS 26.4 on a device with Apple Intelligence: the better model, with
    /// nothing to download. Compiled only by an Xcode whose SDK has it.
    static func highFidelityIsInstalled(from source: Locale.Language, to target: Locale.Language) async -> Bool {
        #if compiler(>=6.4)
        if #available(iOS 26.4, *) {
            return await LanguageAvailability(preferredStrategy: .highFidelity).status(from: source, to: target) == .installed
        }
        #endif
        return false
    }

    /// The bubble in English for `TranslationMatch`, only when both
    /// languages are already on the device (iOS 26: no view, never a
    /// download sheet). Nil in the simulator, which has no models.
    static func translateInstalled(_ text: String) async -> String? {
        guard !isSimulator else { return nil }
        if let high = await translateHighFidelity(text, from: japanese, to: english) { return high }
        guard await LanguageAvailability().status(from: japanese, to: english) == .installed else { return nil }
        return try? await TranslationSession(installedSource: japanese, target: english).translate(text).targetText
    }

    /// Translates with the high-fidelity model when it is installed; nil
    /// otherwise, and the caller falls back to `translationTask`.
    static func translateHighFidelity(_ text: String, from source: Locale.Language, to target: Locale.Language) async -> String? {
        #if compiler(>=6.4)
        if #available(iOS 26.4, *), await highFidelityIsInstalled(from: source, to: target) {
            let session = TranslationSession(installedSource: source, target: target, preferredStrategy: .highFidelity)
            return try? await session.translate(text).targetText
        }
        #endif
        return nil
    }
}

/// Runs the panel's translation requests: the sentence (Japanese to the
/// target) or the card's meanings (English to the target). This route
/// needs a view: `translationTask` lets the system show its own language
/// download sheet.
struct LookupTranslationTask: ViewModifier {
    enum Kind { case sentence, meanings }

    let lookup: LookupSession
    let kind: Kind
    @State private var configuration: TranslationSession.Configuration?
    /// The source and target the configuration was made for.
    @State private var configuredTarget: String?

    /// The bubble's language (Japanese or Korean) for a sentence; English for meanings.
    private var source: Locale.Language { kind == .sentence ? lookup.sourceLanguage : LookupTranslation.english }
    private var request: Int { kind == .sentence ? lookup.translationRequest : lookup.meaningTranslationRequest }
    /// What to translate now: the bubble's sentence, or the card's numbered meanings.
    private var text: String? { kind == .sentence ? lookup.selection?.bubble.text : lookup.meaningsToTranslate }

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, _ in start() }
            .translationTask(configuration) { session in
                guard let text else { return }
                let result: LookupSession.Translation
                do {
                    result = .done(try await session.translate(text).targetText)
                } catch {
                    // Offline before the language was downloaded, or the download sheet was dismissed.
                    let availability = await LookupTranslation.availability(from: source, to: lookup.target)
                    result = availability == .needsDownload ? .offline : .failed
                }
                if self.text == text { set(result) }
            }
    }

    private func set(_ result: LookupSession.Translation) {
        switch kind {
        case .sentence: lookup.translation = result
        case .meanings: lookup.meaningTranslation = result
        }
    }

    private func start() {
        guard let text else { return }
        let target = lookup.target
        Task {
            if let translated = await LookupTranslation.translateHighFidelity(text, from: source, to: Locale.Language(identifier: target)) {
                if self.text == text { set(.done(translated)) }
                return
            }
            let key = "\(source.minimalIdentifier)|\(target)"
            if configuration == nil || configuredTarget != key {
                configuredTarget = key
                configuration = TranslationSession.Configuration(source: source, target: Locale.Language(identifier: target))
            } else {
                configuration?.invalidate()
            }
        }
    }
}
