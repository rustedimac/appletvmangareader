import SwiftUI

/// The app's typefaces on iPhone and iPad (docs/DESIGN_GUIDE.md
/// "Typefaces"). The fonts are bundled in `App/Fonts/` and registered by
/// the iOS Info.plist (`UIAppFonts`):
///
/// - **Pretendard**: the whole UI, Latin and Korean.
/// - **Zen Kaku Gothic New**: the UI when the app runs in Japanese, so
///   kanji get Japanese forms. It has no 600 weight (semibold draws Bold,
///   as a browser would), no tabular figures and no macron vowels.
/// - **DM Serif Display**: page and section titles, Latin only. A title
///   with Korean, Japanese or Chinese letters draws in the UI font,
///   semibold, instead (`title(_:for:)`).
///
/// Every font keeps Dynamic Type: it is `Font.custom(_:size:relativeTo:)`
/// at the system's size for that text style. Don't add `.weight()` or
/// `.bold()` to these fonts: a custom font needs its own face for each
/// weight, so pass `weight:` instead. Numbers that change while you watch
/// (counters, percentages, times), the tab bar's labels and the A-Z index
/// stay in the system font: `numbers(_:weight:)` gives SF with
/// monospaced digits.
///
/// Apple TV keeps the system font for now (its own look job wires these
/// in), so every function here returns the system style on tvOS.
enum AppFont {
    /// A bundled family.
    enum Family {
        case pretendard
        case zenKakuGothicNew
        case dmSerifDisplay
    }

    /// The UI family: Zen Kaku Gothic New when the app runs in Japanese,
    /// Pretendard otherwise.
    static let uiFamily: Family = {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        return language.hasPrefix("ja") ? .zenKakuGothicNew : .pretendard
    }()

    /// UI text in `style`, scaled with Dynamic Type. `weight` defaults to
    /// the style's own (semibold for `.headline`, regular otherwise).
    static func ui(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> Font {
        #if os(iOS)
        let weight = weight ?? defaultWeight(style)
        return .custom(faceName(uiFamily, weight), size: pointSize(style), relativeTo: style)
        #else
        return .system(style, weight: weight)
        #endif
    }

    /// A page or section title: DM Serif Display, or the UI font semibold
    /// when `text` has letters DM Serif Display doesn't draw (Korean,
    /// Japanese, Chinese, Cyrillic and the like).
    static func title(_ style: Font.TextStyle, for text: String) -> Font {
        isLatin(text) ? brandTitle(style) : ui(style, weight: .semibold)
    }

    /// DM Serif Display in `style` for a title known to be Latin text.
    static func brandTitle(_ style: Font.TextStyle) -> Font {
        #if os(iOS)
        return .custom(faceName(.dmSerifDisplay, .regular), size: pointSize(style), relativeTo: style)
        #else
        return .system(style, weight: .bold)
        #endif
    }

    /// Numbers that change in place (counters, percentages, times): the
    /// system font with monospaced digits, so they don't jitter. Zen Kaku
    /// Gothic New has no tabular figures, so these stay SF on purpose.
    static func numbers(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> Font {
        Font.system(style, weight: weight).monospacedDigit()
    }

    /// True when every letter in `text` is one DM Serif Display draws
    /// (Basic Latin through Latin Extended-B, and Latin Extended
    /// Additional). Punctuation such as the ato。 full stop doesn't count.
    static func isLatin(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            guard scalar.properties.isAlphabetic else { return true }
            switch scalar.value {
            case 0x0000...0x024F, 0x1E00...0x1EFF: return true
            default: return false
            }
        }
    }

    // MARK: - Faces

    /// The PostScript name of `family`'s face for `weight`. Weights a
    /// family doesn't bundle draw the nearest heavier face (CSS's rule for
    /// weights above 500), and nothing lighter than Regular is bundled.
    static func faceName(_ family: Family, _ weight: Font.Weight) -> String {
        let step = weightStep(weight)
        switch family {
        case .pretendard:
            switch step {
            case ...400: return "Pretendard-Regular"
            case 500: return "Pretendard-Medium"
            case 600: return "Pretendard-SemiBold"
            default: return "Pretendard-Bold"
            }
        case .zenKakuGothicNew:
            switch step {
            case ...400: return "ZenKakuGothicNew-Regular"
            case 500: return "ZenKakuGothicNew-Medium"
            default: return "ZenKakuGothicNew-Bold"
            }
        case .dmSerifDisplay:
            return "DMSerifDisplay-Regular"
        }
    }

    /// Every face the app bundles, for the registration test.
    static let bundledFaces = [
        "Pretendard-Regular", "Pretendard-Medium", "Pretendard-SemiBold", "Pretendard-Bold",
        "ZenKakuGothicNew-Regular", "ZenKakuGothicNew-Medium", "ZenKakuGothicNew-Bold",
        "DMSerifDisplay-Regular",
    ]

    #if os(iOS)
    /// Debug builds stop at launch when a bundled face didn't register
    /// (a font file missing from App/Fonts or UIAppFonts), instead of
    /// quietly drawing the system font.
    static func assertRegistered() {
        #if DEBUG
        let missing = bundledFaces.filter { UIFont(name: $0, size: 17) == nil }
        assert(missing.isEmpty, "Fonts not registered (App/Fonts, UIAppFonts): \(missing)")
        #endif
    }
    #endif

    private static func weightStep(_ weight: Font.Weight) -> Int {
        switch weight {
        case .ultraLight: 200
        case .thin: 100
        case .light: 300
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy: 800
        case .black: 900
        default: 400
        }
    }

    private static func defaultWeight(_ style: Font.TextStyle) -> Font.Weight {
        style == .headline ? .semibold : .regular
    }

    /// The system's point size for `style` at the default (Large) text
    /// size on iPhone and iPad; `relativeTo:` scales it from there.
    static func pointSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }
}
