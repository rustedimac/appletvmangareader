import Foundation

public enum ReadingMode: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Page turner. Shows one or two pages depending on `PageLayout`.
    case paged
    /// Continuous vertical scroll with pages joined edge to edge.
    case webtoon

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .paged: return "Paged"
        case .webtoon: return "Vertical Scroll"
        }
    }
}

public enum ReadingDirection: String, Codable, CaseIterable, Sendable, Identifiable {
    case leftToRight
    case rightToLeft

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .leftToRight: return "Left to Right"
        case .rightToLeft: return "Right to Left"
        }
    }
}

public enum PageLayout: String, Codable, CaseIterable, Sendable, Identifiable {
    case single
    case double
    /// Follows the screen's shape: one page when it's upright, two side by
    /// side when it's wide. Offered on iPhone and iPad; an Apple TV is
    /// always wide, so there it reads as `double`.
    case automatic

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .single: return "Single Page"
        case .double: return "Two Pages"
        case .automatic: return "Automatic"
        }
    }

    /// What a new profile starts with: one page on iPhone and iPad (a
    /// phone held upright has no room for two), two pages on Apple TV. An
    /// iPhone Duo starts on Automatic: closed it shows one page, held open
    /// wide a page on each half.
    public static let platformDefault: PageLayout = {
        #if os(iOS)
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return touchDefault(model: ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine)
        #else
        return .double
        #endif
    }()

    static func touchDefault(model: String) -> PageLayout {
        model == "iPhone19,4" ? .automatic : .single // iPhone Duo
    }

    /// The choices a picker offers, in order. `touch` (iPhone, iPad) adds
    /// Automatic, which needs a screen that rotates.
    public static func options(touch: Bool) -> [PageLayout] {
        touch ? [.automatic, .single, .double] : [.single, .double]
    }

    /// The layout actually drawn. Single Page and Two Pages are shown as
    /// set, whichever way the screen is turned; Automatic picks by shape.
    public func resolved(portrait: Bool) -> PageLayout {
        switch self {
        case .single, .double: return self
        case .automatic: return portrait ? .single : .double
        }
    }
}

public enum ReaderBackground: String, Codable, CaseIterable, Sendable, Identifiable {
    /// White while the app is light, black while it's dark (Settings >
    /// Display > Appearance, or the device's setting).
    case automatic
    case black
    case gray
    case white

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }

    /// The background drawn: Automatic picks white or black from the app's
    /// look; the others are drawn as set.
    public func resolved(appIsDark: Bool) -> ReaderBackground {
        self == .automatic ? (appIsDark ? .black : .white) : self
    }

    /// Whether the page is light, so the reader's bars and menus are drawn
    /// light over it (and dark over a black or grey page).
    public func isLight(appIsDark: Bool) -> Bool {
        resolved(appIsDark: appIsDark) == .white
    }
}

/// Where taps turn pages on a touch screen (iPhone, iPad), modeled on
/// Mihon/Suwayomi's tap zones. The screen is split into a 3 x 3 grid and
/// each layout gives every cell Previous, Next or Menu (show or hide the
/// controls); `TapZoneGrid` holds the cells and does the hit-testing.
public enum TapZones: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Saved by builds before 2026-12-02: Right and Left in the paged
    /// reader, L-shape in the vertical reader. No longer offered (John:
    /// it was the same as Right and Left); kept so saved settings load
    /// unchanged. Pickers show what it resolves to (`choices`, `resolved`).
    case `default`
    /// Both side columns go forward; the bottom of the middle goes back.
    case edge
    /// The top third is Menu; below it the left third goes back and the
    /// rest forward.
    case kindle
    /// Top band and left middle go back, right middle and bottom band
    /// forward, the centre is Menu.
    case lShape
    /// The left and right thirds go left and right on screen (back and
    /// forward follow the reading direction).
    case rightAndLeft
    /// Every tap only shows or hides the controls; turn by swiping.
    case disabled

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .default: return "Default"
        case .edge: return "Edge"
        case .kindle: return "Kindle"
        case .lShape: return "L-Shape"
        case .rightAndLeft: return "Right and Left"
        case .disabled: return "Disabled"
        }
    }

    /// The layout new settings start with (vertical-reader defaults start
    /// on L-Shape, `ReaderSettings.webtoonDefault`).
    public static let standard: TapZones = .rightAndLeft

    /// The layouts offered in the options and Default Reader Settings.
    public static let choices: [TapZones] = [.edge, .kindle, .lShape, .rightAndLeft, .disabled]

    /// The layout `.default` stands for in a reading mode; every other
    /// layout is itself.
    public func resolved(for mode: ReadingMode) -> TapZones {
        guard self == .default else { return self }
        return mode == .webtoon ? .lShape : .rightAndLeft
    }

    /// Whether Invert Tap Zones' Horizontal changes anything: a layout
    /// that's the same mirrored left to right (Edge) doesn't. Callers pass
    /// a `resolved` layout (`.default` counts as Right and Left).
    public var horizontalInvertMatters: Bool {
        switch self {
        case .lShape, .kindle, .rightAndLeft, .default: return true
        case .edge, .disabled: return false
        }
    }

    /// Whether Invert Tap Zones' Vertical changes anything: a layout
    /// that's the same upside down (Right and Left) doesn't.
    public var verticalInvertMatters: Bool {
        switch self {
        case .lShape, .kindle, .edge: return true
        case .rightAndLeft, .default, .disabled: return false
        }
    }

    /// Whether an Invert Tap Zones choice does something with this layout
    /// (the others show greyed out). None always does; Both only when
    /// both directions do.
    public func allows(_ invert: TapZoneInvert) -> Bool {
        switch invert {
        case .none: return true
        case .horizontal: return horizontalInvertMatters
        case .vertical: return verticalInvertMatters
        case .both: return horizontalInvertMatters && verticalInvertMatters
        }
    }

    /// `invert` without the directions that do nothing with this layout,
    /// so a layout change never leaves a greyed-out choice selected.
    public func limiting(_ invert: TapZoneInvert) -> TapZoneInvert {
        let h = invert.flipsHorizontally && horizontalInvertMatters
        let v = invert.flipsVertically && verticalInvertMatters
        switch (h, v) {
        case (true, true): return .both
        case (true, false): return .horizontal
        case (false, true): return .vertical
        case (false, false): return .none
        }
    }

    /// Tolerant: values written by older builds map to their closest
    /// layout, and an unknown value (a newer build's) falls back to
    /// `standard`.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        // Builds before the Mihon-style layouts (2026-11-29).
        case "edges": self = .default
        case "leftHanded": self = .edge
        case "off": self = .disabled
        default: self = TapZones(rawValue: raw) ?? .standard
        }
    }
}

/// Mirrors the tap zones, as in Mihon: Horizontal swaps left and right,
/// Vertical swaps top and bottom.
public enum TapZoneInvert: String, Codable, CaseIterable, Sendable, Identifiable {
    case none
    case horizontal
    case vertical
    case both

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .none: return "None"
        case .horizontal: return "Horizontal"
        case .vertical: return "Vertical"
        case .both: return "Both"
        }
    }

    public var flipsHorizontally: Bool { self == .horizontal || self == .both }
    public var flipsVertically: Bool { self == .vertical || self == .both }
}

public extension ReaderSettings {
    /// The Tap Zones row's value: the layout, then "Inverted" when Invert
    /// changes it ("L-Shape, Inverted").
    var tapZonesSummary: String {
        let zones = tapZones.resolved(for: mode)
        return zones.limiting(tapZoneInvert) == .none ? zones.title : "\(zones.title), Inverted"
    }
}

/// iPad 4-koma: a whole strip at a time, or two panels like on iPhone.
public enum KomaView: String, Codable, CaseIterable, Sendable, Identifiable {
    case strip
    case pair
    /// Apple TV, experimental: a strip's pairs side by side
    /// (`KomaZoom.columns`).
    case sideBySide

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .strip: return "Whole Strip"
        case .pair: return "Two Panels"
        case .sideBySide: return "Side by Side (Experimental)"
        }
    }

    /// iPad: Whole Strip or Two Panels. Apple TV has no Whole Strip (a strip
    /// fit to the screen's height is no bigger than the page), so there the
    /// default reads Two Panels.
    public static func choices(tv: Bool) -> [KomaView] { tv ? [.strip, .sideBySide] : [.strip, .pair] }
    public func title(tv: Bool) -> String { tv && self == .strip ? KomaView.pair.title : title }
}

/// Panel by Panel: whether 4-koma pages are read two panels at a time, by
/// default or in one series. Automatic or Off, nothing else (John,
/// 2026-12-23); "tagged" and "on" from older versions load as Automatic
/// (`ReaderSettings` falls back to the default).
public enum FourKoma: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Every series: pages that don't look like 4-koma show whole.
    case automatic
    case off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .off: return "Off"
        }
    }

    /// Under the row in Default Reader Settings.
    public static let help = "4-koma pages zoom two panels at a time. Automatic finds them in any series; "
        + "turn it off for one series from the reader menu."

    /// "4-Koma", "4koma", "Yonkoma" and the like, in genres or tags.
    public static func isTag(_ names: [String]) -> Bool {
        names.contains { name in
            let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
            return key == "4koma" || key == "yonkoma"
        }
    }
}

/// Touch screens, paged reader: where a double tap zooms. A double-tap
/// gesture holds every single tap under it back by the double-tap
/// interval, so where it listens decides which taps act at once (John,
/// 2026-11-30: it got in the way of flipping through pages quickly).
/// Pinch zoom always works. Ignored on Apple TV.
public enum DoubleTapZoom: String, Codable, CaseIterable, Sendable, Identifiable {
    /// No double tap anywhere: every tap acts at once, pinch to zoom.
    case off
    /// Only where a tap shows the controls (the Menu zones, the centre in
    /// most layouts); taps that turn the page act at once. The default.
    case center
    /// The whole page, as in Mihon; taps that turn wait out the
    /// double-tap interval.
    case everywhere

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: return "Off"
        case .center: return "Center Only"
        case .everywhere: return "Everywhere"
        }
    }

    /// One line under the row saying what the choice does to taps.
    public var detail: String {
        switch self {
        case .off: return DeviceName.words("Every tap acts at once. Pinch to zoom.")
        case .center: return DeviceName.words("Double tap where a tap shows the controls. Taps that turn the page act at once.")
        case .everywhere: return DeviceName.words("Double tap anywhere. Taps that turn the page wait a moment for a second tap.")
        }
    }
}

/// iPad: when the Apple Pencil draws on a page (docs/ANNOTATIONS.md).
/// Ignored on iPhone (a finger draws there, only while annotating) and on
/// Apple TV.
public enum ApplePencilDraws: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The moment it touches a page, Annotate on or off (the default,
    /// John 2026-11-29).
    case always
    /// Only while Annotate is on; otherwise the Pencil reads like a finger.
    case whileAnnotating

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .always: return "Always"
        case .whileAnnotating: return "While Annotating"
        }
    }
}

/// Touch screens: keep the reader in one orientation while it's open.
/// Ignored on Apple TV.
public enum OrientationLock: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Follow the device (the default).
    case auto
    case portrait
    case landscape

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .auto: return "Follow Device"
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        }
    }
}

/// How the paged reader sizes a spread against the screen.
public enum PageFit: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The whole spread is visible (the default).
    case screen
    /// The spread fills the screen's width; up/down pans if it's taller.
    case width
    /// The spread fills the screen's height; left/right pans if it's wider.
    case height

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .screen: return "Fit Screen"
        case .width: return "Fit Width"
        case .height: return "Fit Height"
        }
    }
}

/// The way a book reads, as the arrow shown for a moment when it opens.
public enum ReadingDirectionCue: String, Sendable {
    /// Paged, left to right: pages turn toward the right.
    case right
    /// Paged, right to left (manga): pages turn toward the left.
    case left
    /// Vertical scroll (webtoon): read downward.
    case down

    /// "Reads right to left", for VoiceOver and the words under the arrow.
    public var label: String {
        switch self {
        case .right: return "Reads left to right"
        case .left: return "Reads right to left"
        case .down: return "Scroll down to read"
        }
    }

    /// SF Symbol for the arrow.
    public var systemImage: String {
        switch self {
        case .right: return "arrow.right"
        case .left: return "arrow.left"
        case .down: return "arrow.down"
        }
    }
}

/// Reader configuration. Profiles have a default; each series can override
/// it (changes made from the in-reader menu are saved per series, the way
/// Mihon and Kavita do it).
public struct ReaderSettings: Codable, Hashable, Sendable {
    public var mode: ReadingMode
    public var direction: ReadingDirection
    public var layout: PageLayout
    /// Show the chapter's first page alone (cover / right-hand first page).
    public var firstPageAlone: Bool
    /// Flip spread pairing by one page, for when pairs come out wrong.
    public var shiftPairing: Bool
    public var background: ReaderBackground
    /// Draw pages a little darker while the app is dark. Off by default.
    public var dimsInDarkMode: Bool
    /// Webtoon column width as a fraction of screen width (0.3...1.0).
    public var webtoonWidth: Double
    /// Points scrolled per remote press in webtoon mode, as a fraction of
    /// screen height.
    public var webtoonScrollStep: Double
    /// Paged reader: trim white or black margins detected around each page.
    public var cropBorders: Bool
    /// Paged reader: how a spread is sized against the screen.
    public var fit: PageFit
    /// Paged reader: magnification a click on the remote zooms to.
    public var zoomScale: Double
    /// Apple TV paged reader: zoom to half a page at a time and step
    /// through the halves with Down (`HalfPageZoom`) instead of zooming to
    /// `zoomScale`. Off by default. Ignored on iPhone and iPad.
    public var halfPageZoom: Bool
    /// Apple TV paged reader: the border that fades in around the screen
    /// in the last seconds of the page timer (`PageTimerBorder`), and its
    /// colour. Orange by default. Ignored on iPhone and iPad.
    public var pageTimerBorder: PageTimerBorder
    /// Single-page paged layout: show a wide page (a scanned two-page
    /// spread) as two screens, one half at a time, in reading order.
    public var splitWidePages: Bool
    /// Brightness, contrast, color mode, sharpening and upscaling.
    public var picture: PictureSettings
    /// Touch screens: where taps turn pages. Ignored on Apple TV.
    public var tapZones: TapZones
    /// Touch screens: mirror the tap zones. Ignored on Apple TV.
    public var tapZoneInvert: TapZoneInvert
    /// Touch screens: the reader's orientation. Ignored on Apple TV.
    public var orientationLock: OrientationLock
    /// Show an arrow for a moment when a book opens, pointing the way it
    /// reads (left, right, or down for vertical scroll). On by default.
    public var showsDirectionCue: Bool
    /// Paged reader: a page turn keeps the zoom instead of zooming back
    /// out; the next page opens zoomed at its start (`PagedViewport`
    /// `arriving`). On by default (John, 2026-11-30): turning a zoomed
    /// page carries on at the same zoom from the next page's first corner.
    public var keepZoom: Bool
    /// Touch screens, paged reader: where a double tap zooms (to
    /// `zoomScale`). Ignored on Apple TV.
    public var doubleTapZoom: DoubleTapZoom
    /// Apple TV paged reader: which way a swipe on the touch surface moves
    /// a page that is bigger than the screen (zoomed, Fit Width, Fit
    /// Height). Off (the default, John 2026-11-30): the view goes the way
    /// the finger goes, so a swipe right shows more of the right side, like
    /// moving focus. On: the page follows the finger, like a phone.
    /// iPhone and iPad always follow the finger (it's on the page).
    public var naturalScrolling: Bool
    /// Touch screens, paged reader: sliding up or down on a page sets the
    /// screen's brightness. Off by default (John, 2026-12-06); settings
    /// saved with it on keep it on. Ignored on Apple TV.
    public var brightnessSlide: Bool
    /// iPhone and iPad: a hold on Japanese text opens Look Up (word lookup,
    /// docs/LOOKUP.md), at any time, with no mode to turn on (John,
    /// 2026-12-01). On by default; off, a hold on text bookmarks like a
    /// hold anywhere and nothing of Look Up runs. Ignored on Apple TV.
    /// Saved as `holdLookUp`: the older `lookUp` key was the off-by-default
    /// mode switch and is no longer read.
    public var lookUp: Bool
    /// Look Up: the language sentence translations, meanings and the
    /// panel's labels are shown in, as a BCP 47 identifier ("de",
    /// "zh-Hans"); empty follows the device's language (`LookupLanguage`).
    /// Ignored on Apple TV.
    public var lookUpLanguage: String
    /// Look Up: the language a held page is read in. Automatic reads it as
    /// Japanese and, when that finds none, as Korean (John, 2026-12-22).
    /// Ignored on Apple TV.
    public var lookUpPageLanguage: LookUpPageLanguage
    /// iPad: whether the Apple Pencil draws on a page at any time or only
    /// while Annotate is on. Ignored on iPhone and Apple TV.
    public var pencilDraws: ApplePencilDraws
    /// iPhone and iPad image readers: a very narrow line at the bottom
    /// with the chapter's progress and the chapter numbers, while the
    /// controls are hidden (`ChapterProgressStrip`). On by default.
    /// Ignored on Apple TV for now.
    public var showsProgressStrip: Bool
    /// Paged reader, Single Page: read 4-koma pages two panels at a time
    /// (`KomaZoom`).
    public var fourKoma: FourKoma
    /// iPad: a whole strip or two panels at a time.
    public var komaView: KomaView

    public init(mode: ReadingMode = .paged,
                direction: ReadingDirection = .rightToLeft,
                layout: PageLayout = .platformDefault,
                firstPageAlone: Bool = true,
                shiftPairing: Bool = false,
                background: ReaderBackground = .automatic,
                webtoonWidth: Double = 0.6,
                webtoonScrollStep: Double = 0.75,
                cropBorders: Bool = false,
                fit: PageFit = .screen,
                zoomScale: Double = 2.0,
                halfPageZoom: Bool = false,
                pageTimerBorder: PageTimerBorder = .orange,
                splitWidePages: Bool = false,
                picture: PictureSettings = .default,
                tapZones: TapZones = .standard,
                tapZoneInvert: TapZoneInvert = .none,
                orientationLock: OrientationLock = .auto,
                showsDirectionCue: Bool = true,
                keepZoom: Bool = true,
                doubleTapZoom: DoubleTapZoom = .center,
                naturalScrolling: Bool = false,
                brightnessSlide: Bool = false,
                lookUp: Bool = true,
                lookUpLanguage: String = "",
                lookUpPageLanguage: LookUpPageLanguage = .automatic,
                pencilDraws: ApplePencilDraws = .always,
                showsProgressStrip: Bool = true,
                fourKoma: FourKoma = .automatic,
                komaView: KomaView = .strip,
                dimsInDarkMode: Bool = false) {
        self.mode = mode
        self.direction = direction
        self.layout = layout
        self.firstPageAlone = firstPageAlone
        self.shiftPairing = shiftPairing
        self.background = background
        self.webtoonWidth = webtoonWidth
        self.webtoonScrollStep = webtoonScrollStep
        self.cropBorders = cropBorders
        self.fit = fit
        self.zoomScale = zoomScale
        self.halfPageZoom = halfPageZoom
        self.pageTimerBorder = pageTimerBorder
        self.splitWidePages = splitWidePages
        self.picture = picture
        self.tapZones = tapZones
        self.tapZoneInvert = tapZoneInvert
        self.orientationLock = orientationLock
        self.showsDirectionCue = showsDirectionCue
        self.keepZoom = keepZoom
        self.doubleTapZoom = doubleTapZoom
        self.naturalScrolling = naturalScrolling
        self.brightnessSlide = brightnessSlide
        self.lookUp = lookUp
        self.lookUpLanguage = lookUpLanguage
        self.lookUpPageLanguage = lookUpPageLanguage
        self.pencilDraws = pencilDraws
        self.showsProgressStrip = showsProgressStrip
        self.fourKoma = fourKoma
        self.komaView = komaView
        self.dimsInDarkMode = dimsInDarkMode
    }

    private enum CodingKeys: String, CodingKey {
        case mode, direction, layout, firstPageAlone, shiftPairing, background
        case webtoonWidth, webtoonScrollStep, cropBorders, fit, zoomScale, splitWidePages, picture
        case tapZones, tapZoneInvert, orientationLock, showsDirectionCue
        case keepZoom, doubleTapZoom
        case naturalScrolling
        case brightnessSlide
        case lookUp = "holdLookUp"
        case lookUpLanguage
        case lookUpPageLanguage
        case pencilDraws
        case halfPageZoom
        case pageTimerBorder
        case showsProgressStrip
        case fourKoma
        case komaView
        case dimsInDarkMode
    }

    /// Missing or unknown values fall back to the defaults, so settings
    /// saved (or synced) by an older build without the newer fields still
    /// load instead of being thrown away.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ReaderSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        mode = value(.mode, d.mode)
        direction = value(.direction, d.direction)
        layout = value(.layout, d.layout)
        firstPageAlone = value(.firstPageAlone, d.firstPageAlone)
        shiftPairing = value(.shiftPairing, d.shiftPairing)
        background = value(.background, d.background)
        webtoonWidth = value(.webtoonWidth, d.webtoonWidth)
        webtoonScrollStep = value(.webtoonScrollStep, d.webtoonScrollStep)
        cropBorders = value(.cropBorders, d.cropBorders)
        fit = value(.fit, d.fit)
        zoomScale = value(.zoomScale, d.zoomScale)
        halfPageZoom = value(.halfPageZoom, d.halfPageZoom)
        pageTimerBorder = value(.pageTimerBorder, d.pageTimerBorder)
        splitWidePages = value(.splitWidePages, d.splitWidePages)
        picture = value(.picture, d.picture)
        tapZones = value(.tapZones, d.tapZones)
        tapZoneInvert = value(.tapZoneInvert, d.tapZoneInvert)
        orientationLock = value(.orientationLock, d.orientationLock)
        showsDirectionCue = value(.showsDirectionCue, d.showsDirectionCue)
        keepZoom = value(.keepZoom, d.keepZoom)
        doubleTapZoom = value(.doubleTapZoom, d.doubleTapZoom)
        naturalScrolling = value(.naturalScrolling, d.naturalScrolling)
        brightnessSlide = value(.brightnessSlide, d.brightnessSlide)
        lookUp = value(.lookUp, d.lookUp)
        lookUpLanguage = value(.lookUpLanguage, d.lookUpLanguage)
        lookUpPageLanguage = value(.lookUpPageLanguage, d.lookUpPageLanguage)
        pencilDraws = value(.pencilDraws, d.pencilDraws)
        showsProgressStrip = value(.showsProgressStrip, d.showsProgressStrip)
        fourKoma = value(.fourKoma, d.fourKoma)
        komaView = value(.komaView, d.komaView)
        dimsInDarkMode = value(.dimsInDarkMode, d.dimsInDarkMode)
    }

    public static let `default` = ReaderSettings()

    /// Default for webtoon-style series (long strips).
    /// L-Shape taps, as "Default" gave the vertical reader before it went
    /// (2026-12-02).
    public static let webtoonDefault = ReaderSettings(mode: .webtoon, direction: .leftToRight, layout: .single,
                                                      tapZones: .lShape)

    /// Zoom magnification kept within what the reader supports (1.25...4).
    public var clampedZoomScale: Double { min(4.0, max(1.25, zoomScale)) }

    public var clampedWebtoonWidth: Double { min(1.0, max(0.3, webtoonWidth)) }

    /// Which way the opening arrow points (`showsDirectionCue`).
    public var directionCue: ReadingDirectionCue {
        switch (mode, direction) {
        case (.webtoon, _): return .down
        case (.paged, .leftToRight): return .right
        case (.paged, .rightToLeft): return .left
        }
    }

    /// Spreads for a chapter under these settings. `alone`: pages that never
    /// share the screen (4-koma pages read panel by panel).
    public func layout(for sizes: [PageSize?], alone: Set<Int> = []) -> SpreadLayout {
        // Automatic is resolved by the reader before it gets here
        // (`ReaderSession.layoutSettings`); unresolved, it's a wide screen.
        switch (mode, layout.resolved(portrait: false)) {
        case (.paged, .double):
            return SpreadLayout(sizes: sizes, alone: alone, firstPageAlone: firstPageAlone, shift: shiftPairing)
        case (.paged, .single) where splitWidePages:
            return .singles(splitting: sizes, direction: direction)
        default:
            return .singles(pageCount: sizes.count)
        }
    }
}
