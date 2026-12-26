import Foundation

/// The reading style a series starts in from what its server says, below
/// everything the person chose: a series' own settings, then its library's
/// Reading Style, then this, then the PDF and book rule, then Default
/// Reader Settings.
///
/// It goes by what the series is, never the language of its text: an
/// English release of a Japanese manga still reads right to left.
/// - Komga: the series' reading direction (Right to Left, Left to Right,
///   Vertical, Webtoon).
/// - Kavita: the library's type. Comic libraries read left to right;
///   Manga and the rest say nothing.
/// - Stump: the library's default reading direction and mode. Left to
///   Right is what every Stump library starts with, so it says nothing.
/// - Free Library: Western comics, left to right.
/// - Suwayomi, OPDS and folders say nothing: right to left, as manga do.
///
/// It only changes what the person hasn't: the direction while Default
/// Reader Settings still has the app's own direction, and Vertical only
/// while the default mode is still the app's own. PDFs start left to right
/// (`factoryDirection`), so there it's the PDF default that counts.
public enum ServerReadingStyle {
    public static func style(for series: SeriesSummary) -> LibraryReadingStyle? {
        if series.ref.serverID == FreeLibrary.serverID { return .leftToRight }
        return series.serverReadingStyle
    }

    public static func apply(_ style: LibraryReadingStyle, to base: ReaderSettings,
                             factoryDirection: ReadingDirection = ReaderSettings.default.direction) -> ReaderSettings {
        var s = base
        switch style {
        case .rightToLeft:
            if s.direction == factoryDirection { s.direction = .rightToLeft }
        case .leftToRight:
            if s.direction == factoryDirection { s.direction = .leftToRight }
        case .vertical:
            if s.mode == ReaderSettings.default.mode { s.mode = .webtoon }
        }
        return s
    }

    /// Komga's `readingDirection` (LEFT_TO_RIGHT, RIGHT_TO_LEFT, VERTICAL,
    /// WEBTOON).
    public static func komga(_ value: String?) -> LibraryReadingStyle? {
        switch value?.uppercased() {
        case "RIGHT_TO_LEFT": return .rightToLeft
        case "LEFT_TO_RIGHT": return .leftToRight
        case "VERTICAL", "WEBTOON": return .vertical
        default: return nil
        }
    }

    /// A Stump library's `defaultReadingDir` (LTR, RTL) and
    /// `defaultReadingMode` (PAGED, CONTINUOUS_VERTICAL, CONTINUOUS_HORIZONTAL).
    public static func stump(direction: String?, mode: String?) -> LibraryReadingStyle? {
        if mode == "CONTINUOUS_VERTICAL" { return .vertical }
        return direction == "RTL" ? .rightToLeft : nil
    }

    /// A Kavita library type: Manga 0, Comic 1, Book 2, Image 3,
    /// LightNovel 4, ComicVine 5. Only the two comic types say anything;
    /// books already read left to right by their format.
    public static func kavita(libraryType: Int?) -> LibraryReadingStyle? {
        switch libraryType {
        case 1, 5: return .leftToRight
        default: return nil
        }
    }
}
