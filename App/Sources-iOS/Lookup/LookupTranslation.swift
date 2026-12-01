import Foundation
import SwiftUI
#if !targetEnvironment(macCatalyst)
import Translation
#endif
import MangaCore

// Apple's Translation framework isn't available to Mac Catalyst apps, so the
// Mac app has no Translate button (`isSupported()` is false) and
// `LookupTranslationTask` does nothing there (docs/MAC.md §1).

#if targetEnvironment(macCatalyst)
enum LookupTranslation {
    static func isSupported() async -> Bool { false }
}

struct LookupTranslationTask: ViewModifier {
    let lookup: LookupSession

    func body(content: Content) -> some View { content }
}
#else

/// Translating one bubble with Apple's on-device translation (docs/LOOKUP.md).
/// No page is repainted and nothing leaves the device.
enum LookupTranslation {
    static let japanese = Locale.Language(identifier: "ja")

    /// The device's preferred language, English when that can't be told; nil
    /// when it is Japanese (nothing to translate to).
    static var target: Locale.Language? {
        let preferred = Locale.preferredLanguages.first.map { Locale.Language(identifier: $0) } ?? Locale.Language(identifier: "en")
        guard let code = preferred.languageCode else { return Locale.Language(identifier: "en") }
        return code == japanese.languageCode ? nil : preferred
    }

    /// Whether the Translate button shows: the system can translate Japanese
    /// to the target language on this device (not in the simulator).
    static func isSupported() async -> Bool {
        guard let target else { return false }
        if await highFidelityIsInstalled(target) { return true }
        return await LanguageAvailability().status(from: japanese, to: target) != .unsupported
    }

    /// iOS 26.4 on a device with Apple Intelligence: the better model, with
    /// nothing to download. Compiled only by an Xcode whose SDK has it.
    static func highFidelityIsInstalled(_ target: Locale.Language) async -> Bool {
        #if compiler(>=6.4)
        if #available(iOS 26.4, *) {
            return await LanguageAvailability(preferredStrategy: .highFidelity).status(from: japanese, to: target) == .installed
        }
        #endif
        return false
    }

    /// Translates with the high-fidelity model when it is installed; nil
    /// otherwise, and the caller falls back to `translationTask`.
    static func translateHighFidelity(_ text: String) async -> String? {
        #if compiler(>=6.4)
        if #available(iOS 26.4, *), let target, await highFidelityIsInstalled(target) {
            let session = TranslationSession(installedSource: japanese, target: target, preferredStrategy: .highFidelity)
            return try? await session.translate(text).targetText
        }
        #endif
        return nil
    }
}

/// Runs the panel's translation requests. The iOS 18 route needs a view:
/// `translationTask` lets the system show its own language download sheet.
struct LookupTranslationTask: ViewModifier {
    let lookup: LookupSession
    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .onChange(of: lookup.translationRequest) { _, _ in start() }
            .translationTask(configuration) { session in
                guard let text = lookup.selection?.bubble.text else { return }
                do {
                    let response = try await session.translate(text)
                    if lookup.selection?.bubble.text == text { lookup.translation = .done(response.targetText) }
                } catch {
                    if lookup.selection?.bubble.text == text { lookup.translation = .failed }
                }
            }
    }

    private func start() {
        guard let text = lookup.selection?.bubble.text else { return }
        Task {
            if let translated = await LookupTranslation.translateHighFidelity(text) {
                if lookup.selection?.bubble.text == text { lookup.translation = .done(translated) }
                return
            }
            if configuration == nil {
                configuration = TranslationSession.Configuration(source: LookupTranslation.japanese, target: LookupTranslation.target)
            } else {
                configuration?.invalidate()
            }
        }
    }
}
#endif
