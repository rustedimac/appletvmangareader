import Foundation
import MangaCore

/// How long a finger stays on Japanese text before Look Up opens. One
/// setting for the whole app (Settings > Default Reader Settings >
/// Japanese Look Up > Hold Time). 0.5 s by default, like the system's own
/// long press (John, 2026-12-05: the 0.8 s hold "takes too long"). Never
/// shorter than the page hold (`ReaderTouch.holdDuration`, 0.4 s), whose
/// release is swallowed so a hold never turns the page.
enum LookupHold {
    static let key = "lookup.holdDuration"
    static let standard = 0.5
    static let options: [Double] = [0.4, 0.5, 0.6, 0.8, 1.0]

    static var duration: Double { nearest(UserDefaults.standard.double(forKey: key)) }

    /// A saved value as one of `options`: unset is `standard`, and a value
    /// from before 2026-12-05 (1.2 or 1.6 s) becomes the closest choice.
    static func nearest(_ stored: Double) -> Double {
        guard stored > 0 else { return standard }
        return options.min { abs($0 - stored) < abs($1 - stored) } ?? standard
    }

    /// "0.8 seconds".
    static func label(_ seconds: Double) -> String {
        let text = seconds == seconds.rounded() ? String(Int(seconds)) : String(format: "%.1f", seconds)
        return seconds == 1 ? "1 second" : "\(text) seconds"
    }
}

/// What colours Look Up's word chips (John, 2026-12-07): the JLPT level,
/// the part of speech, or nothing. One setting for the whole app: it styles
/// a reading aid, not a book. The legend behind the ⓘ follows it, and the
/// chip's VoiceOver value says what its colour means.
enum LookupChipColors: String, CaseIterable, Identifiable {
    case jlpt, partOfSpeech, none

    static let key = "lookup.chipColors"
    /// Part of speech (John, 2026-12-07): not everyone cares about JLPT, but
    /// anyone looking up a word may want to know if it is a noun or a verb.
    static let standard = LookupChipColors.partOfSpeech

    var id: String { rawValue }

    var title: String {
        switch self {
        case .jlpt: "JLPT Level"
        case .partOfSpeech: "Part of Speech"
        case .none: "None"
        }
    }

    /// The line under each choice on Settings > Word Chip Colors.
    var subtitle: String {
        switch self {
        case .partOfSpeech: "Default: nouns, verbs, adjectives and adverbs; the rest stay grey"
        case .jlpt: "Each word takes its level's color (Korean: KRDict level)"
        case .none: "All words look the same"
        }
    }
}

/// The part of speech a word chip is coloured by (`LookupChipColors.partOfSpeech`),
/// from its entry's first meaning. Particles, expressions and the rest stay grey.
enum LookupWordKind: CaseIterable {
    case noun, verb, adjective, adverb

    /// JMdict tags: v1, v5k, vk, vs-i … are verbs (a bare "vs", a noun that
    /// takes する, isn't); adj-i, adj-na …; adv, adv-to; n, pn, num, ctr.
    static func of(_ tags: [String]) -> LookupWordKind? {
        if tags.contains(where: { $0.hasPrefix("v") && $0 != "vs" && !$0.hasPrefix("vs-c") }) { return .verb }
        if tags.contains(where: { $0.hasPrefix("adj") }) { return .adjective }
        if tags.contains(where: { $0.hasPrefix("adv") }) { return .adverb }
        if tags.contains(where: { $0 == "n" || $0.hasPrefix("n-") || $0 == "pn" || $0 == "num" || $0 == "ctr" }) { return .noun }
        return nil
    }

    /// KRDict's part of speech (동사, 형용사 …).
    static func of(korean partOfSpeech: String?) -> LookupWordKind? {
        switch partOfSpeech {
        case "동사", "보조 동사": .verb
        case "형용사", "보조 형용사": .adjective
        case "부사": .adverb
        case "명사", "대명사", "수사", "의존 명사": .noun
        default: nil
        }
    }

    var label: LookupText.Key {
        switch self {
        case .noun: .posNoun
        case .verb: .posVerb
        case .adjective: .posAdjective
        case .adverb: .posAdverb
        }
    }
}

/// Apple Intelligence picks the meaning that fits the sentence (docs/LOOKUP.md,
/// "Meaning in context"). One setting for the whole app, off by default
/// (John, 2026-12-07: an Apple Intelligence extra, not something everyone
/// needs; the grammar and translation layers work without it); only
/// shown and used on a device with Apple Intelligence (iOS 26). Nothing
/// leaves the device.
enum LookupModelPick {
    static let key = "lookup.modelPick"
    static let standard = false

    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? standard }

    /// The device has Apple Intelligence (it may be off in Settings or still downloading).
    static var isEligibleDevice: Bool { OnDeviceSensePicker.isEligibleDevice }
}

/// Whether words looked up on a page go into Recently Looked Up
/// (Collection > Word List > Recent). One setting for the device, on by
/// default; turning it off keeps what is there until it's cleared.
enum LookupRecents {
    static let key = "lookup.keepRecent"
    static let standard = true

    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? standard }
}
