import Foundation

/// The app's name, as people read it and as they hear it (John, 2026-12-07).
///
/// Written, the name is always lowercase "ato" with the Japanese full stop,
/// and with "Reader" it takes no space: "ato。Reader". Spoken (VoiceOver,
/// Siri answers) it is "Ato Reader", so the full stop is never read out.
/// The Home Screen name and the Siri synonyms live in project.yml
/// (`CFBundleDisplayName`, `CFBundleName`, `CFBundleSpokenName`,
/// `INAlternativeAppNames`).
public enum AppName {
    /// "ato。Reader": every place the app shows its name in text.
    public static let written = "ato。Reader"
    /// "ato。": the short mark, on its own.
    public static let mark = "ato。"
    /// "Ato Reader": what VoiceOver and Siri say.
    public static let spoken = "Ato Reader"

    /// `text` with the written name, or the mark on its own, swapped for
    /// "Ato Reader", for an accessibility label (John: wherever "ato。" or
    /// "ato。Reader" shows, VoiceOver says "Ato Reader"). Text without the
    /// name comes back unchanged.
    public static func spoken(_ text: String) -> String {
        text.replacingOccurrences(of: written, with: spoken)
            .replacingOccurrences(of: mark, with: spoken)
    }
}
