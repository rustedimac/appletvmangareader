import SwiftUI

/// The app's typefaces on every platform (docs/DESIGN_GUIDE.md
/// "Typefaces"). The fonts are bundled in `App/Fonts/` and registered by
/// each app's Info.plist (`UIAppFonts`):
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
/// monospaced digits. On Apple TV each style takes the system's own size
/// and weight for that style (29 pt Medium body and so on).
///
/// Bold Text: the system thickens only its own font, so the two UI
/// families draw two weights heavier while it is on (`BoldText`).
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

    /// The family for text in a reading language: Zen Kaku Gothic New for
    /// Japanese, Pretendard for Korean (Zen Kaku has no Hangul).
    static func family(forText language: String) -> Family {
        language.hasPrefix("ko") ? .pretendard : .zenKakuGothicNew
    }

    /// UI text in `style`, scaled with Dynamic Type. `weight` defaults to
    /// the style's own (semibold for `.headline`, regular otherwise; on
    /// Apple TV the system's weight for the style).
    /// `family: .zenKakuGothicNew` is for Japanese text in any UI
    /// language (Look Up, Word List): Pretendard has kana but no kanji, so
    /// one word would draw in two fonts.
    static func ui(_ style: Font.TextStyle, weight: Font.Weight? = nil, family: Family = uiFamily) -> Font {
        let weight = weight ?? defaultWeight(style)
        return .custom(faceName(family, weight), size: pointSize(style), relativeTo: style)
    }

    /// `ui(_:weight:)` as a UIFont, for UIKit labels and for measuring text
    /// SwiftUI draws with `ui`. `traits` sets the text size to scale to
    /// (the current one when nil).
    static func uiFont(_ style: Font.TextStyle, weight: Font.Weight? = nil, family: Family = uiFamily,
                       compatibleWith traits: UITraitCollection? = nil) -> UIFont {
        let size = pointSize(style)
        let base = UIFont(name: faceName(family, weight ?? defaultWeight(style)), size: size)
            ?? .systemFont(ofSize: size)
        return UIFontMetrics(forTextStyle: uiTextStyle(style)).scaledFont(for: base, compatibleWith: traits)
    }

    /// A page or section title: DM Serif Display, or the UI font semibold
    /// when `text` has letters DM Serif Display doesn't draw (Korean,
    /// Japanese, Chinese, Cyrillic and the like).
    static func title(_ style: Font.TextStyle, for text: String) -> Font {
        isLatin(text) ? brandTitle(style) : ui(style, weight: .semibold)
    }

    /// DM Serif Display in `style` for a title known to be Latin text.
    static func brandTitle(_ style: Font.TextStyle) -> Font {
        .custom(faceName(.dmSerifDisplay, .regular), size: pointSize(style), relativeTo: style)
    }

    /// Numbers that change in place (counters, percentages, times): the
    /// system font with monospaced digits, so they don't jitter. Zen Kaku
    /// Gothic New has no tabular figures, so these stay SF on purpose.
    static func numbers(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> Font {
        #if targetEnvironment(macCatalyst)
        // The Mac's own styles go down to 10 pt; these match the words beside them.
        Font.system(size: pointSize(style), weight: weight ?? defaultWeight(style)).monospacedDigit()
        #else
        Font.system(style, weight: weight).monospacedDigit()
        #endif
    }

    #if os(iOS)
    /// Text of a picture made to share, which has one size on every device:
    /// the iPhone's sizes on the Mac too. `digits` as in `numbers`.
    static func shared(_ style: Font.TextStyle, weight: Font.Weight = .regular, digits: Bool = false) -> Font {
        digits ? Font.system(size: touchSize(style), weight: weight).monospacedDigit()
            : .custom(faceName(uiFamily, weight), size: touchSize(style), relativeTo: style)
    }
    #endif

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
        let step = weightStep(weight) + (BoldText.shared.isOn ? 200 : 0)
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

    /// Debug builds stop at launch when a bundled face didn't register
    /// (a font file missing from App/Fonts or UIAppFonts), instead of
    /// quietly drawing the system font.
    static func assertRegistered() {
        #if DEBUG
        let missing = bundledFaces.filter { UIFont(name: $0, size: 17) == nil }
        assert(missing.isEmpty, "Fonts not registered (App/Fonts, UIAppFonts): \(missing)")
        #endif
    }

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
        #if os(tvOS)
        tvSystem[style]?.weight ?? .regular
        #else
        style == .headline ? .semibold : .regular
        #endif
    }

    #if os(tvOS)
    /// The system's size and weight for each style (Medium for most),
    /// looked up once: every text on screen asks each time it redraws, and
    /// asking UIKit for a font and its traits is slow on an Apple TV.
    private static let tvSystem: [Font.TextStyle: (size: CGFloat, weight: Font.Weight)] = {
        Dictionary(uniqueKeysWithValues: Font.TextStyle.allCases.map { style in
            // At the default text size: `relativeTo:` scales it from there.
            let font = UIFont.preferredFont(forTextStyle: tvStyle(style),
                                            compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
            let traits = font.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
            let raw = traits?[.weight] as? CGFloat ?? 0
            let weight: Font.Weight = raw >= UIFont.Weight.bold.rawValue ? .bold
                : raw >= UIFont.Weight.semibold.rawValue ? .semibold
                : raw >= UIFont.Weight.medium.rawValue ? .medium : .regular
            return (style, (font.pointSize, weight))
        })
    }()
    #endif

    /// UIKit's style for `style`.
    private static func uiTextStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
        #if os(tvOS)
        tvStyle(style)
        #else
        style == .largeTitle ? .largeTitle : tvStyle(style)
        #endif
    }

    /// UIKit's style for `style`; Apple TV has no large title, so it takes
    /// title 1, the largest.
    private static func tvStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .largeTitle, .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }

    /// The system's point size for `style` at the default (Large) text
    /// size; `relativeTo:` scales it from there. Apple TV's are read from
    /// the system. The Mac's body is its own 13 pt, not the iPhone's 17
    /// (docs/MAC.md "Text sizes").
    static func pointSize(_ style: Font.TextStyle) -> CGFloat {
        #if os(tvOS)
        tvSystem[style]?.size ?? 29
        #elseif targetEnvironment(macCatalyst)
        switch style {
        case .largeTitle: 26
        case .title: 22
        case .title2: 17
        case .title3, .headline: 15
        case .subheadline, .footnote: 12
        case .caption, .caption2: 11
        default: 13
        }
        #else
        touchSize(style)
        #endif
    }

    #if !os(tvOS)
    /// The iPhone's and iPad's sizes.
    private static func touchSize(_ style: Font.TextStyle) -> CGFloat {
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
    #endif
}

/// Settings > Accessibility > Bold Text. Observed, so a view that asks for
/// a font redraws when the switch changes.
@Observable final class BoldText {
    static let shared = BoldText()
    private(set) var isOn = UIAccessibility.isBoldTextEnabled

    private init() {
        NotificationCenter.default.addObserver(forName: UIAccessibility.boldTextStatusDidChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.isOn = UIAccessibility.isBoldTextEnabled
        }
    }
}

extension View {
    /// Apple TV (tvOS 27 has Larger Text): an icon in a place of a fixed
    /// size (a row's icon column) grows with the person's text size up to
    /// `largest`, so it stays inside it.
    /// Nothing on iPhone and iPad.
    @ViewBuilder func tvLargestText(_ largest: DynamicTypeSize) -> some View {
        #if os(tvOS)
        dynamicTypeSize(...largest)
        #else
        self
        #endif
    }
}
