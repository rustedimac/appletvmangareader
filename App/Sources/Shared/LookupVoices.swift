import AVFoundation
import UIKit
import MangaCore

/// The voices Look Up speaks with (docs/LOOKUP.md, "Voices").
///
/// Apps can use the voices `AVSpeechSynthesisVoice.speechVoices()` lists:
/// the compact voice every iPhone has, and the Enhanced and Premium voices a
/// person downloads in Settings > Accessibility > Read & Speak (Spoken
/// Content on older iOS) > Voices. Siri's own voices are not offered to
/// apps, and a Personal Voice needs its own permission, so neither is used.
enum LookupVoices {
    static let japanese = "ja-JP"
    static let korean = "ko-KR"

    /// The voice language for a Word List entry.
    static func language(of entry: WordListEntry) -> String { entry.language == "ko" ? korean : japanese }
    /// The chosen Japanese voice's identifier; empty or missing picks the best installed one.
    static let voiceKey = "lookup.voice.ja"

    /// Where a language's chosen voice is kept: one voice per language for
    /// the whole app, as in Settings > Accessibility > Read & Speak >
    /// Voices. Japanese keeps Look Up's key, so both pick the same voice.
    static func voiceKey(for language: String) -> String {
        let code = LookupLanguage.normalized(language)
        return code == "ja" ? voiceKey : "voice.\(code)"
    }

    /// A Voice row's choices (saved value, key, title): Best, then the
    /// language's installed voices once they're read.
    static func choices(for language: String) -> [(String, String, String)] {
        let voices = installedIfLoaded == nil ? [] : voices(for: language)
        return [("", "best", voices.first.map { "Best: \($0.name)" } ?? "Best Installed")]
            + voices.map { ($0.identifier, $0.identifier, "\($0.name) · \(qualityLabel($0))") }
    }

    /// The Voice row's saved value; Best when the voice is no longer there.
    static func chosen(for language: String) -> String {
        let saved = UserDefaults.standard.string(forKey: voiceKey(for: language)) ?? ""
        return choices(for: language).contains { $0.0 == saved } ? saved : ""
    }

    static let rateKey = "lookup.speechRate"
    /// Speaking speed as a multiple of `baseRate`.
    static let rates: [Double] = [0.7, 0.85, 1.0, 1.15]
    /// A little slower than the system's default rate: clearer for learners.
    static let baseRate = AVSpeechUtteranceDefaultSpeechRate * 0.9

    static var rateMultiplier: Double {
        let stored = UserDefaults.standard.double(forKey: rateKey)
        return rates.contains(stored) ? stored : 1.0
    }

    static var rate: Float {
        min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, baseRate * Float(rateMultiplier)))
    }

    static func rateLabel(_ rate: Double) -> String {
        switch rate {
        case ..<0.75: return "Slower"
        case ..<0.9: return "Slow"
        case ..<1.05: return "Normal"
        default: return "Fast"
        }
    }

    /// `speechVoices()`, read once off the main thread and kept until the
    /// installed voices change. Called from a view's body it could block
    /// the main thread for minutes on a cold simulator (CI spindump on
    /// PR #286: the panel's card hung in `canSpeak`).
    private static let installedLock = NSLock()
    nonisolated(unsafe) private static var installedCache: [AVSpeechSynthesisVoice]?
    nonisolated(unsafe) private static var watching: NSObjectProtocol?

    /// The installed voices: the cached list, or nil while it is being read.
    static var installedIfLoaded: [AVSpeechSynthesisVoice]? {
        installedLock.lock(); defer { installedLock.unlock() }
        return installedCache
    }

    /// Reads the installed voices in the background (Look Up opening calls it).
    static func preload() {
        installedLock.lock()
        let loaded = installedCache != nil
        if watching == nil {
            watching = NotificationCenter.default.addObserver(
                forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification, object: nil, queue: nil) { _ in
                LookupVoices.installedLock.lock(); LookupVoices.installedCache = nil; LookupVoices.installedLock.unlock()
                LookupVoices.preload()
            }
        }
        installedLock.unlock()
        guard !loaded else { return }
        Task.detached(priority: .utility) {
            let all = AVSpeechSynthesisVoice.speechVoices()
            LookupVoices.installedLock.lock(); LookupVoices.installedCache = all; LookupVoices.installedLock.unlock()
        }
    }

    /// Waits until the installed voices are read, off the main thread, so
    /// `voice(for:)` after it doesn't wait for the speech service.
    static func ready() async {
        guard installedIfLoaded == nil, !usesDefaultVoice else { return }
        await Task.detached(priority: .userInitiated) { _ = LookupVoices.installed }.value
    }

    /// `-uiTestingDefaultVoice`: Read Aloud speaks with whatever voice the
    /// system picks and never asks for one, for the tests about its place
    /// in the book. On GitHub's machines the simulator's answer to which
    /// voices there are can take longer than the test.
    private static let usesDefaultVoice = UITestingSeed.isUITesting
        && UITestingSeed.arguments.contains("-uiTestingDefaultVoice")

    private static var installed: [AVSpeechSynthesisVoice] {
        if let cached = installedIfLoaded { return cached }
        let all = AVSpeechSynthesisVoice.speechVoices()
        installedLock.lock(); installedCache = all; installedLock.unlock()
        return all
    }

    /// The installed voices for a language, best quality first.
    static func voices(for language: String) -> [AVSpeechSynthesisVoice] {
        let wanted = LookupLanguage.normalized(language)
        return installed
            .filter { LookupLanguage.normalized($0.language) == wanted && !isSpecial($0) }
            .sorted {
                $0.quality.rawValue != $1.quality.rawValue ? $0.quality.rawValue > $1.quality.rawValue
                    : $0.name.localizedCompare($1.name) == .orderedAscending
            }
    }

    /// Left out: novelty voices (Bells, Bubbles), Personal Voice, and the
    /// Eloquence voices (Eddy, Flo, Grandma, …), robotic screen-reader
    /// voices that sounded bad for Japanese and were picked as "best"
    /// (John, 2026-12-02). They're named by their identifier
    /// (`com.apple.eloquence.<language>.<name>`); the API has no trait for them.
    static func isSpecial(_ voice: AVSpeechSynthesisVoice) -> Bool {
        voice.voiceTraits.contains(.isNoveltyVoice) || voice.voiceTraits.contains(.isPersonalVoice)
            || isEloquence(identifier: voice.identifier)
    }

    static func isEloquence(identifier: String) -> Bool {
        identifier.lowercased().contains(".eloquence.")
    }

    /// The voice to speak a language with: the language's chosen voice, or
    /// the best installed one. Nil when the language has no usable voice
    /// (Speak then offers to get one, `LookupVoiceSettingsView`).
    static func voice(for language: String) -> AVSpeechSynthesisVoice? {
        if usesDefaultVoice { return nil }
        if let id = UserDefaults.standard.string(forKey: voiceKey(for: language)), !id.isEmpty,
           let chosen = AVSpeechSynthesisVoice(identifier: id), !isSpecial(chosen) {
            return chosen
        }
        // The list isn't read on the main thread (it can take minutes on a
        // cold device): the language's default voice until it's in.
        if installedIfLoaded == nil { preload() } else if let best = voices(for: language).first { return best }
        return AVSpeechSynthesisVoice(language: language).flatMap { isSpecial($0) ? nil : $0 }
    }

    static func qualityLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        default: return "Default"
        }
    }

    /// The Settings app's own page for this app: the closest a public
    /// link gets to the voice downloads (Accessibility > Read & Speak >
    /// Voices has no public link).
    static var settingsURL: URL? { URL(string: UIApplication.openSettingsURLString) }

    /// Only the compact voice is installed: worth telling how to get a better one.
    static func onlyDefaultQuality(for language: String) -> Bool {
        !voices(for: language).contains { $0.quality != .default }
    }
}
