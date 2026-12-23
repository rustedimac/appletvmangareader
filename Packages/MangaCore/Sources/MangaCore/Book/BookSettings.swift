import Foundation

public enum BookTheme: String, Codable, CaseIterable, Sendable, Identifiable {
    case dark
    case sepia
    case light

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }

    /// The themes Automatic can use while the app is light.
    public static let lightThemes: [BookTheme] = [.light, .sepia]
}

public enum BookFont: String, Codable, CaseIterable, Sendable, Identifiable {
    case serif
    case sans

    public var id: String { rawValue }
    public var title: String { self == .serif ? "Serif" : "Sans Serif" }
}

public enum BookLineSpacing: String, Codable, CaseIterable, Sendable, Identifiable {
    case compact
    case normal
    case relaxed

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    /// Line height as a multiple of the font size.
    public var multiple: Double {
        switch self {
        case .compact: return 1.15
        case .normal: return 1.35
        case .relaxed: return 1.6
        }
    }
}

/// Extra room between letters (Character Spacing) or between words (Word
/// Spacing), added to the book's own.
/// Normal leaves the book's spacing as it is.
public enum BookTextSpacing: String, Codable, CaseIterable, Sendable, Identifiable {
    case normal
    case wide
    case wider

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }

    /// Added between letters, in ems. Wider is close to the 0.12 em that
    /// WCAG 1.4.12 (Text Spacing) asks a page to stand.
    public var letterEm: Double {
        switch self {
        case .normal: return 0
        case .wide: return 0.05
        case .wider: return 0.1
        }
    }

    /// Added between words, in ems. Wider is past WCAG 1.4.12's 0.16 em.
    public var wordEm: Double {
        switch self {
        case .normal: return 0
        case .wide: return 0.1
        case .wider: return 0.2
        }
    }
}

/// Which way a book's pages turn. Left to Right is the default (PR #247);
/// Automatic follows the book's own `page-progression-direction` only when
/// the book reads as Japanese (John, 2026-12-04, plan decision 3).
public enum BookDirection: String, Codable, CaseIterable, Sendable, Identifiable {
    case leftToRight
    case rightToLeft
    case automatic

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .leftToRight: return "Left to Right"
        case .rightToLeft: return "Right to Left"
        case .automatic: return "Automatic"
        }
    }

    /// The direction pages turn for a book that declares `progression`
    /// (nil when it says nothing, as on Kavita) in `script`. A fixed-layout
    /// book (comics, manga, picture books) follows its own direction in
    /// any language: its pages are drawn to be turned that way.
    public func resolved(progression: ReadingDirection?, script: BookScript, fixedLayout: Bool = false) -> ReadingDirection {
        switch self {
        case .leftToRight: return .leftToRight
        case .rightToLeft: return .rightToLeft
        case .automatic:
            return (script == .japanese || fixedLayout) && progression == .rightToLeft ? .rightToLeft : .leftToRight
        }
    }
}

/// Which way a book's lines run on iPhone and iPad: across (horizontal) or
/// down the page in columns read right to left (vertical, `vertical-rl`).
/// Automatic sets a section vertically when the book reads as Japanese and
/// the section's own style says vertical. Apple TV draws books across.
public enum BookWriting: String, Codable, CaseIterable, Sendable, Identifiable {
    case automatic
    case horizontal
    case vertical

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .horizontal: return "Horizontal"
        case .vertical: return "Vertical"
        }
    }

    /// Whether a section is set vertically when its style `declared` it.
    public func isVertical(declared: Bool, script: BookScript) -> Bool {
        switch self {
        case .automatic: return script == .japanese && declared
        case .horizontal: return false
        case .vertical: return true
        }
    }
}

/// Book reader settings. Saved per profile, not per book, the way Kindle
/// and Apple Books work: people pick a comfortable size and theme once.
public struct BookSettings: Codable, Hashable, Sendable {
    /// Body text size in points. One of `fontSizes`.
    public var fontSize: Double
    public var font: BookFont
    public var lineSpacing: BookLineSpacing
    /// The page's theme. With `automaticTheme` it's the one in use now
    /// (`resolvingTheme(appIsDark:)` sets it), else the one picked.
    public var theme: BookTheme
    /// Automatic: the page follows the app's look, `lightTheme` while it's
    /// light and Dark while it's dark. The default; settings saved before
    /// it keep the theme they picked.
    public var automaticTheme: Bool
    /// Automatic's theme while the app is light (Light or Sepia).
    public var lightTheme: BookTheme
    /// One column, two side by side like an open book, or 0 for Automatic:
    /// one on an upright screen, two on a wide one (the manga reader's
    /// Page Layout rule; an Apple TV is always wide).
    public var columns: Int
    public var justified: Bool
    /// Extra room between letters, on top of the book's own.
    public var characterSpacing: BookTextSpacing
    /// Extra room between words. Japanese and Chinese have no spaces
    /// between words, so it changes nothing there (`BookScript.spacesWords`).
    public var wordSpacing: BookTextSpacing
    /// The font picked for each script (`BookScript.rawValue` →
    /// `BookTypeface.id`). A script with nothing picked uses its first
    /// choice the device has; Latin falls back to `font`.
    public var fonts: [String: String]
    /// The text color picked for each theme (`BookTheme.rawValue` →
    /// `BookTextColor.id`). Kept per theme, so a dark ink picked for Sepia
    /// never ends up on the Dark page.
    public var textColors: [String: String]
    /// A series' language when the reader set it by hand
    /// (`BookSettings.seriesKey` → `BookScript.rawValue`). Without one the
    /// book's declared language, or its text, decides.
    public var seriesLanguages: [String: String]
    /// Pictures a little darker on the Dark theme, so a bright
    /// illustration doesn't glare out of a dark page. Off by default
    /// (John 2026-12-15: pictures looked dimmed next to the zoomed one);
    /// saved under a new key so the old default-on value doesn't carry.
    public var dimsPictures: Bool
    /// The profile's default direction for books.
    public var direction: BookDirection
    /// A series' own direction (`seriesKey` → `BookDirection.rawValue`);
    /// none means the default above.
    public var seriesDirections: [String: String]
    /// Word by Word's speed in words a minute (`WordByWord.speeds`).
    public var wordsPerMinute: Int
    /// A series' own Word by Word speed (`seriesKey` → words a minute);
    /// none means the default above.
    public var seriesWordsPerMinute: [String: Int]
    /// Timing by Word Length: long words stay up longer, short ones less.
    public var timesWordLength: Bool
    /// The profile's default writing (iPhone and iPad).
    public var writing: BookWriting
    /// A series' own writing (`seriesKey` → `BookWriting.rawValue`).
    public var seriesWritings: [String: String]

    /// Sizes the menu steps through. TV text is read from across a room,
    /// so the smallest is still large.
    public static let fontSizes: [Double] = [26, 30, 34, 38, 44, 50, 58]

    public init(fontSize: Double = 34, font: BookFont = .serif, lineSpacing: BookLineSpacing = .normal,
                theme: BookTheme = .dark, columns: Int = BookSettings.automaticColumns, justified: Bool = true,
                fonts: [String: String] = [:], textColors: [String: String] = [:],
                seriesLanguages: [String: String] = [:], direction: BookDirection = .leftToRight,
                seriesDirections: [String: String] = [:], dimsPictures: Bool = false,
                automaticTheme: Bool = true, lightTheme: BookTheme = .light,
                characterSpacing: BookTextSpacing = .normal, wordSpacing: BookTextSpacing = .normal,
                wordsPerMinute: Int = WordByWord.defaultSpeed, seriesWordsPerMinute: [String: Int] = [:],
                timesWordLength: Bool = true,
                writing: BookWriting = .automatic, seriesWritings: [String: String] = [:]) {
        self.fontSize = fontSize
        self.font = font
        self.lineSpacing = lineSpacing
        self.theme = theme
        self.columns = columns
        self.justified = justified
        self.characterSpacing = characterSpacing
        self.wordSpacing = wordSpacing
        self.fonts = fonts
        self.textColors = textColors
        self.seriesLanguages = seriesLanguages
        self.direction = direction
        self.seriesDirections = seriesDirections
        self.writing = writing
        self.seriesWritings = seriesWritings
        self.dimsPictures = dimsPictures
        self.wordsPerMinute = wordsPerMinute
        self.seriesWordsPerMinute = seriesWordsPerMinute
        self.timesWordLength = timesWordLength
        self.automaticTheme = automaticTheme
        self.lightTheme = BookTheme.lightThemes.contains(lightTheme) ? lightTheme : .light
    }

    // MARK: Theme

    /// The theme for the app's look: Automatic's pick, or the fixed theme.
    public func theme(appIsDark: Bool) -> BookTheme {
        automaticTheme ? (appIsDark ? .dark : lightTheme) : theme
    }

    /// These settings with `theme` set for the app's look.
    public func resolvingTheme(appIsDark: Bool) -> BookSettings {
        var s = self
        s.theme = theme(appIsDark: appIsDark)
        return s
    }

    /// Picks a fixed theme (Automatic off).
    public func withTheme(_ theme: BookTheme) -> BookSettings {
        var s = self
        s.automaticTheme = false
        s.theme = theme
        return s
    }

    /// Turns Automatic on, drawing the page for the app's look.
    public func withAutomaticTheme(appIsDark: Bool) -> BookSettings {
        var s = self
        s.automaticTheme = true
        return s.resolvingTheme(appIsDark: appIsDark)
    }

    /// Automatic's light theme; Light or Sepia only.
    public func withLightTheme(_ theme: BookTheme, appIsDark: Bool) -> BookSettings {
        guard BookTheme.lightThemes.contains(theme) else { return self }
        var s = self
        s.lightTheme = theme
        return s.resolvingTheme(appIsDark: appIsDark)
    }

    /// How bright pictures are drawn: 0.8 on Dark with Dim Pictures on.
    public var pictureBrightness: Double { dimsPictures && theme == .dark ? 0.8 : 1 }

    public static let `default` = BookSettings()

    public static let automaticColumns = 0

    /// The Columns choice: 0 (Automatic), 1 or 2.
    public var columnsChoice: Int { columns == Self.automaticColumns ? columns : (columns >= 2 ? 2 : 1) }

    /// Columns for a screen this shape: Automatic is two when it's wider
    /// than tall. `BookPageGeometry` still drops to one when two would be
    /// too narrow.
    public func columns(width: Double, height: Double) -> Int {
        columnsChoice == Self.automaticColumns ? (width > height ? 2 : 1) : columnsChoice
    }

    /// Index of the current size in `fontSizes` (nearest).
    public var fontSizeIndex: Int {
        Self.fontSizes.indices.min { abs(Self.fontSizes[$0] - fontSize) < abs(Self.fontSizes[$1] - fontSize) } ?? 2
    }

    public var canGrow: Bool { fontSizeIndex < Self.fontSizes.count - 1 }
    public var canShrink: Bool { fontSizeIndex > 0 }

    public func larger() -> BookSettings {
        var s = self
        s.fontSize = Self.fontSizes[min(Self.fontSizes.count - 1, fontSizeIndex + 1)]
        return s
    }

    public func smaller() -> BookSettings {
        var s = self
        s.fontSize = Self.fontSizes[max(0, fontSizeIndex - 1)]
        return s
    }

    // MARK: Fonts per script

    /// The font id picked for a script, if any (Latin: the old Serif / Sans
    /// Serif setting when nothing newer was picked).
    public func typefaceID(for script: BookScript) -> String? {
        if let id = fonts[script.rawValue], BookTypeface.choice(id: id, for: script) != nil { return id }
        return script == .latin ? font.rawValue : nil
    }

    public func withTypeface(_ id: String, for script: BookScript) -> BookSettings {
        var s = self
        s.fonts[script.rawValue] = id
        if script == .latin, let legacy = BookFont(rawValue: id) { s.font = legacy }
        return s
    }

    // MARK: Text color

    /// The color picked for a theme, nil for the theme's own. A saved color
    /// that no longer reads well on that theme counts as none.
    public func textColor(for theme: BookTheme) -> BookTextColor? {
        guard let id = textColors[theme.rawValue] else { return nil }
        return BookTextColor.choices(for: theme).first { $0.id == id }
    }

    /// `BookTextColor.themeID` (or an unknown id) goes back to the theme's.
    public func withTextColor(_ id: String, for theme: BookTheme) -> BookSettings {
        var s = self
        if BookTextColor.choices(for: theme).contains(where: { $0.id == id }) {
            s.textColors[theme.rawValue] = id
        } else {
            s.textColors.removeValue(forKey: theme.rawValue)
        }
        return s
    }

    /// The text color in use (sRGB): the picked one or the theme's.
    public var resolvedTextRGB: (Double, Double, Double) {
        textColor(for: theme)?.rgb ?? theme.textRGB
    }

    // MARK: Language per series

    public static func seriesKey(_ ref: SeriesRef) -> String { "\(ref.serverID.uuidString)/\(ref.seriesID)" }

    /// Removes the choices for a server's series.
    public mutating func removeServer(_ id: UUID) {
        let prefix = id.uuidString + "/"
        seriesLanguages = seriesLanguages.filter { !$0.key.hasPrefix(prefix) }
        seriesDirections = seriesDirections.filter { !$0.key.hasPrefix(prefix) }
        seriesWritings = seriesWritings.filter { !$0.key.hasPrefix(prefix) }
        seriesWordsPerMinute = seriesWordsPerMinute.filter { !$0.key.hasPrefix(prefix) }
    }

    /// The language set by hand for a series, nil for Automatic.
    public func language(for series: SeriesRef) -> BookScript? {
        seriesLanguages[Self.seriesKey(series)].flatMap(BookScript.init(rawValue:))
    }

    /// nil resets the series to Automatic.
    public func withLanguage(_ script: BookScript?, for series: SeriesRef) -> BookSettings {
        var s = self
        s.seriesLanguages[Self.seriesKey(series)] = script?.rawValue
        return s
    }

    // MARK: Direction per series

    /// The series' own direction, nil when it follows the default.
    public func seriesDirection(for series: SeriesRef) -> BookDirection? {
        seriesDirections[Self.seriesKey(series)].flatMap(BookDirection.init(rawValue:))
    }

    public func direction(for series: SeriesRef) -> BookDirection {
        seriesDirection(for: series) ?? direction
    }

    /// nil resets the series to the default.
    public func withDirection(_ direction: BookDirection?, for series: SeriesRef) -> BookSettings {
        var s = self
        s.seriesDirections[Self.seriesKey(series)] = direction?.rawValue
        return s
    }

    // MARK: Word by Word speed per series

    /// The series' own speed, nil when it follows the default.
    public func seriesWordsPerMinute(for series: SeriesRef) -> Int? {
        seriesWordsPerMinute[Self.seriesKey(series)]
    }

    public func wordsPerMinute(for series: SeriesRef) -> Int {
        seriesWordsPerMinute(for: series) ?? wordsPerMinute
    }

    /// nil resets the series to the default.
    public func withWordsPerMinute(_ speed: Int?, for series: SeriesRef) -> BookSettings {
        var s = self
        s.seriesWordsPerMinute[Self.seriesKey(series)] = speed
        return s
    }

    // MARK: Writing per series

    /// The series' own writing, nil when it follows the default.
    public func seriesWriting(for series: SeriesRef) -> BookWriting? {
        seriesWritings[Self.seriesKey(series)].flatMap(BookWriting.init(rawValue:))
    }

    public func writing(for series: SeriesRef) -> BookWriting {
        seriesWriting(for: series) ?? writing
    }

    /// nil resets the series to the default.
    public func withWriting(_ writing: BookWriting?, for series: SeriesRef) -> BookSettings {
        var s = self
        s.seriesWritings[Self.seriesKey(series)] = writing?.rawValue
        return s
    }

    enum CodingKeys: String, CodingKey {
        case fontSize, font, lineSpacing, theme, columns, justified, fonts, textColors, seriesLanguages
        case direction, seriesDirections
        case dimsPictures = "dimsPicturesOnDark"
        case writing, seriesWritings
        case automaticTheme, lightTheme
        case characterSpacing, wordSpacing
        case wordsPerMinute, seriesWordsPerMinute, timesWordLength
    }

    /// Missing or unknown values fall back to defaults, so adding a setting
    /// never loses the others.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BookSettings.default
        fontSize = (try? c.decodeIfPresent(Double.self, forKey: .fontSize)) ?? d.fontSize
        font = (try? c.decodeIfPresent(BookFont.self, forKey: .font)) ?? d.font
        lineSpacing = (try? c.decodeIfPresent(BookLineSpacing.self, forKey: .lineSpacing)) ?? d.lineSpacing
        theme = (try? c.decodeIfPresent(BookTheme.self, forKey: .theme)) ?? d.theme
        columns = (try? c.decodeIfPresent(Int.self, forKey: .columns)) ?? d.columns
        justified = (try? c.decodeIfPresent(Bool.self, forKey: .justified)) ?? d.justified
        characterSpacing = (try? c.decodeIfPresent(BookTextSpacing.self, forKey: .characterSpacing)) ?? d.characterSpacing
        wordSpacing = (try? c.decodeIfPresent(BookTextSpacing.self, forKey: .wordSpacing)) ?? d.wordSpacing
        fonts = (try? c.decodeIfPresent([String: String].self, forKey: .fonts)) ?? d.fonts
        textColors = (try? c.decodeIfPresent([String: String].self, forKey: .textColors)) ?? d.textColors
        seriesLanguages = (try? c.decodeIfPresent([String: String].self, forKey: .seriesLanguages)) ?? d.seriesLanguages
        direction = (try? c.decodeIfPresent(BookDirection.self, forKey: .direction)) ?? d.direction
        seriesDirections = (try? c.decodeIfPresent([String: String].self, forKey: .seriesDirections)) ?? d.seriesDirections
        dimsPictures = (try? c.decodeIfPresent(Bool.self, forKey: .dimsPictures)) ?? d.dimsPictures
        wordsPerMinute = (try? c.decodeIfPresent(Int.self, forKey: .wordsPerMinute)) ?? d.wordsPerMinute
        seriesWordsPerMinute = (try? c.decodeIfPresent([String: Int].self, forKey: .seriesWordsPerMinute)) ?? d.seriesWordsPerMinute
        timesWordLength = (try? c.decodeIfPresent(Bool.self, forKey: .timesWordLength)) ?? d.timesWordLength
        writing = (try? c.decodeIfPresent(BookWriting.self, forKey: .writing)) ?? d.writing
        seriesWritings = (try? c.decodeIfPresent([String: String].self, forKey: .seriesWritings)) ?? d.seriesWritings
        // Saved before Automatic: keep the theme that was picked.
        automaticTheme = (try? c.decodeIfPresent(Bool.self, forKey: .automaticTheme)) ?? false
        let light = (try? c.decodeIfPresent(BookTheme.self, forKey: .lightTheme)) ?? d.lightTheme
        lightTheme = BookTheme.lightThemes.contains(light) ? light : d.lightTheme
    }
}
