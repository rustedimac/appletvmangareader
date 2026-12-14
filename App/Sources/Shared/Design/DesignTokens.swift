import SwiftUI
import MangaCore

// Design tokens. See docs/DESIGN_GUIDE.md for when to use each one.
// tvOS values are points on the 1920 × 1080 tvOS canvas; iPhone and iPad
// values (docs/IOS.md §1) are the same names scaled for a hand-held screen.
// The tvOS numbers must not change when iOS values do.

#if os(tvOS)

/// Screen margins. SwiftUI already applies the safe area; use these only in
/// views that call `.ignoresSafeArea()`.
enum Layout {
    /// HIG: inset primary content 60 pt from the top and bottom.
    static let safeTop: CGFloat = 60
    static let safeBottom: CGFloat = 60
    /// HIG: inset primary content 80 pt from the sides.
    static let safeSide: CGFloat = 80
    /// The width left for content inside the side margins.
    static let safeWidth: CGFloat = 1920 - 2 * safeSide
}

/// Spacing scale on an 8 pt grid.
enum Space {
    /// Title to its subtitle inside one row.
    static let xxs: CGFloat = 4
    /// Icon to badge, tight label pairs.
    static let xs: CGFloat = 8
    /// Items inside one control.
    static let s: CGFloat = 16
    /// Rows in a custom list; a label and its control.
    static let m: CGFloat = 24
    /// Focusable items side by side (HIG grid spacing); buttons in a row.
    static let l: CGFloat = 40
    /// Sections of a page.
    static let xl: CGFloat = 60
    /// Major regions, e.g. the hero column and the form column.
    static let xxl: CGFloat = 80
}

/// Corner radii for custom shapes. System controls keep their own shape.
enum Radius {
    /// Small highlights inside a control: a focused jump-bar letter, a
    /// format badge on a poster.
    static let small: CGFloat = 8
    static let poster: CGFloat = 12
    static let card: CGFloat = 20
    static let panel: CGFloat = 32
}

enum Size {
    /// Minimum height of anything focusable.
    static let minTarget: CGFloat = 66
    /// Text buttons stay at least this wide so short labels aren't stubby.
    static let buttonMinWidth: CGFloat = 240
    /// …and no wider than this, so long labels don't turn into bars.
    static let buttonMaxWidth: CGFloat = 760
    /// Max width of a settings form column.
    static let formColumn: CGFloat = 1000
    /// Width of the icon column beside a settings form.
    static let heroColumn: CGFloat = 600
    /// Hero symbol size in that column.
    static let heroSymbol: CGFloat = 240
    /// Max width of a free-standing text field.
    static let textField: CGFloat = 800
    /// Max line length for long text (about 80 characters of body text).
    static let readableText: CGFloat = 1100
    /// Max width of empty-state and error messages.
    static let messageText: CGFloat = 900
    /// Width reserved for a leading row icon so labels line up.
    static let icon: CGFloat = 50
    /// Profile avatar and icon column inside a row. Small enough that a row
    /// with an avatar is no taller than a two-line text row.
    static let avatarRow: CGFloat = 52
    /// Unused on tvOS (browse bars are iPhone/iPad only).
    static let barAvatar: CGFloat = 52
}

/// The HIG seven-column grid: 217 pt items, 40 pt apart, across the
/// 1,760 pt safe width.
enum Grid {
    static let posterWidth: CGFloat = 217
    static var posterHeight: CGFloat { posterWidth * 1.5 }
    static let columnSpacing: CGFloat = 40
    /// Poster bottom to the next poster's top, caption included (HIG: ≥ 100).
    static let rowSpacing: CGFloat = 100
}

#else

/// Screen margins for views that call `.ignoresSafeArea()`.
enum Layout {
    static let safeTop: CGFloat = 16
    static let safeBottom: CGFloat = 16
    static let safeSide: CGFloat = 16
    /// iOS windows resize (Split View, Stage Manager); measure instead.
    static var safeWidth: CGFloat { 375 - 2 * safeSide }
}

/// Spacing scale on a 4 pt grid.
enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum Radius {
    static let small: CGFloat = 4
    static let poster: CGFloat = 8
    static let card: CGFloat = 12
    static let panel: CGFloat = 20
    /// Cards and floating panels in the Look (docs/DESIGN_GUIDE.md §5
    /// "Shapes and corner radii"): the reader's Pages panel and its
    /// chapter-finished card.
    static let group: CGFloat = 22
}

enum Size {
    /// HIG: 44 pt minimum touch target.
    static let minTarget: CGFloat = 44
    static let buttonMinWidth: CGFloat = 120
    static let buttonMaxWidth: CGFloat = 400
    static let formColumn: CGFloat = 700
    static let heroColumn: CGFloat = 0
    static let heroSymbol: CGFloat = 96
    static let textField: CGFloat = 500
    static let readableText: CGFloat = 640
    static let messageText: CGFloat = 480
    static let icon: CGFloat = 28
    static let avatarRow: CGFloat = 32
    /// The profile avatar in a browse bar (`browseBar`), the size of a bar
    /// icon button's glyph area.
    static let barAvatar: CGFloat = 28
}

/// Adaptive poster grid: `posterWidth` is the minimum column width
/// (wider on iPad), columns fill the window.
enum Grid {
    static var posterWidth: CGFloat { GridDensity.standard.points }
    static var posterHeight: CGFloat { posterWidth * 1.5 }
    static let columnSpacing: CGFloat = 12
    static let rowSpacing: CGFloat = 20
}

#endif

/// Slide-up sheets with a header of their own (iPhone/iPad).
enum SheetMetrics {
    /// From the sheet's top edge to its header's controls: the grabber
    /// (5 pt tall, 5 pt down) plus clear headroom under it. 20 pt left the
    /// Sort & View tabs touching the grabber (John, 2026-11-30).
    static let headerTop: CGFloat = 32
}

/// Text styles below body (docs/DESIGN_GUIDE.md §4 "Text sizes on Apple TV").
/// Apple TV is read from across the room, so every line a person reads in a
/// settings page, form, drawer, sheet or hint is at least body size (29 pt):
/// row subtitles and values, status lines, footers, help lines, counters.
/// Only captions under posters, the reader's info pills and badges go
/// smaller, and never below caption2 (23 pt, the HIG minimum). iPhone and
/// iPad keep their usual small styles. tools/check_tv_text_size.py (CI)
/// rejects a raw `.caption`/`.caption2`/`.footnote` in Apple TV code.
enum TextStyle {
    /// A secondary line a person reads: a row's subtitle, value or status,
    /// a footer, a hint, a counter. Apple TV 29 pt (body); iPhone and iPad
    /// subheadline (15 pt at the default size). John (2026-12-01): caption
    /// (12 pt) read too small under server names and in footers on iPad
    /// and iPhone.
    static var detail: Font {
        #if os(tvOS)
        .body
        #else
        AppFont.ui(.subheadline)
        #endif
    }

    /// `detail` in a heavier weight. Use this, not `detail.weight(_:)`:
    /// the UI font is a bundled face per weight (`AppFont`).
    static func detail(weight: Font.Weight) -> Font {
        #if os(tvOS)
        .body.weight(weight)
        #else
        AppFont.ui(.subheadline, weight: weight)
        #endif
    }

    /// Like `detail` where iPhone and iPad need a slightly smaller line
    /// (a long hint under a big title). Apple TV 29 pt (body); touch
    /// footnote (13 pt). Nothing a person reads goes below this on touch.
    static var fineDetail: Font {
        #if os(tvOS)
        .body
        #else
        AppFont.ui(.footnote)
        #endif
    }

    /// `fineDetail` in a heavier weight (see `detail(weight:)`).
    static func fineDetail(weight: Font.Weight) -> Font {
        #if os(tvOS)
        .body.weight(weight)
        #else
        AppFont.ui(.footnote, weight: weight)
        #endif
    }

    /// A row's trailing value or status, on the same line as its label
    /// ("john", "2 GB", "Can't connect"): body, like the system's trailing
    /// values in a Form. Apple TV 29 pt.
    static var value: Font {
        #if os(tvOS)
        .body
        #else
        AppFont.ui(.body)
        #endif
    }

    /// Text that labels artwork or floats on the reader: a poster's title,
    /// page numbers, the reader's info pills. Apple TV 25 pt.
    static var caption: Font {
        #if os(tvOS)
        .caption
        #else
        AppFont.ui(.caption)
        #endif
    }

    /// The smallest text: badges and the lines under a poster title.
    /// Apple TV 23 pt, the HIG minimum. Never go below it.
    static var badge: Font {
        #if os(tvOS)
        .caption2
        #else
        AppFont.ui(.caption2)
        #endif
    }

    /// `detail` for a number that changes in place (a character counter):
    /// the system font with monospaced digits (`AppFont.numbers`).
    static var detailNumbers: Font {
        #if os(tvOS)
        Font.body.monospacedDigit()
        #else
        AppFont.numbers(.subheadline)
        #endif
    }

    /// The letters of the A-Z index beside a sorted grid: the system font
    /// at caption2 (11 pt on iPhone and iPad, never smaller; 23 pt on Apple
    /// TV), so the column keeps SF's even letter widths.
    static func indexLetter(weight: Font.Weight) -> Font {
        Font.caption2.weight(weight)
    }

    /// A page's title (Settings, Collection and the other pushed pages):
    /// DM Serif Display at large-title size on iPhone and iPad. For a title
    /// that may be Korean, Japanese or Chinese, use
    /// `AppFont.title(.largeTitle, for:)`, which falls back to the UI font.
    static var pageTitle: Font {
        #if os(tvOS)
        .largeTitle
        #else
        AppFont.brandTitle(.largeTitle)
        #endif
    }
}

/// The large-canvas text step (docs/DESIGN_GUIDE.md "Text on large iPads").
/// A window at least `minWidth` wide (a 13-inch iPad either way up, an iPad
/// mini in landscape) is read at arm's length, so the small text that labels
/// artwork and the reader's chrome goes one step up there: poster titles,
/// the lines and badges under them, the reader's info pills, title and
/// page counter (John, 2026-12-02: iPhone-sized on the 13-inch). Rows,
/// values and footers use `TextStyle.detail` and friends instead, which are
/// already larger on every iPhone and iPad. Apple TV, iPhones and an iPad
/// mini in portrait don't change.
enum LargeCanvas {
    static let minWidth: CGFloat = 1000
    /// The default Grid's poster width there (150 pt elsewhere on iPad).
    static let gridPosterWidth: CGFloat = 180

    /// What a large-canvas step applies to.
    enum Role {
        /// `TextStyle.caption`: poster titles, info pills (caption → footnote).
        case caption
        /// `TextStyle.badge`: lines under a title, badges (caption2 → caption).
        case badge
        /// The reader chrome's title (subheadline → headline).
        case readerTitle
        /// The reader chrome's chapter line (caption2 → caption).
        case readerSubtitle
        /// The reader's page counter (footnote → subheadline).
        case readerCounter
    }

    static func font(_ role: Role, large: Bool) -> Font {
        #if os(tvOS)
        switch role {
        case .caption: TextStyle.caption
        case .badge: TextStyle.badge
        case .readerTitle: .subheadline
        case .readerSubtitle: .caption2
        case .readerCounter: .footnote
        }
        #else
        AppFont.ui(Self.style(role, large: large))
        #endif
    }

    /// The text style `role` uses on iPhone and iPad.
    static func style(_ role: Role, large: Bool) -> Font.TextStyle {
        switch role {
        case .caption: large ? .footnote : .caption
        case .badge: large ? .caption : .caption2
        case .readerTitle: large ? .headline : .subheadline
        case .readerSubtitle: large ? .caption : .caption2
        case .readerCounter: large ? .subheadline : .footnote
        }
    }

    /// `font(_:large:)` in `weight`, or in the system font with monospaced
    /// digits when `digits` is set (numbers that change in place).
    static func font(_ role: Role, large: Bool, weight: Font.Weight?, digits: Bool) -> Font {
        #if os(tvOS)
        var result = Self.font(role, large: large)
        if let weight { result = result.weight(weight) }
        return digits ? result.monospacedDigit() : result
        #else
        let textStyle = Self.style(role, large: large)
        return digits ? AppFont.numbers(textStyle, weight: weight) : AppFont.ui(textStyle, weight: weight)
        #endif
    }
}

extension EnvironmentValues {
    /// The window is a large canvas (`LargeCanvas.minWidth`), set by the iOS
    /// tab view from the window's width.
    @Entry var isLargeCanvas = false
    /// The vertical reader's page column as a share of the window's width
    /// (`ReaderSettings.webtoonWidth`, full width in portrait), so the
    /// reader's bars can fit inside it; nil in the other readers.
    @Entry var readerColumnFraction: CGFloat? = nil
}

extension View {
    /// The font for `role`, one step up on a large canvas
    /// (`LargeCanvas`), in `weight`. `digits` draws it in the system font
    /// with monospaced digits, for numbers that change in place.
    func textStyle(_ role: LargeCanvas.Role, weight: Font.Weight? = nil, digits: Bool = false) -> some View {
        modifier(LargeCanvasFont(role: role, weight: weight, digits: digits))
    }
}

private struct LargeCanvasFont: ViewModifier {
    @Environment(\.isLargeCanvas) private var isLargeCanvas
    let role: LargeCanvas.Role
    let weight: Font.Weight?
    let digits: Bool

    func body(content: Content) -> some View {
        content.font(LargeCanvas.font(role, large: isLargeCanvas, weight: weight, digits: digits))
    }
}
