import Foundation

/// One setting row in the in-reader menu.
public enum ReaderMenuItem: String, CaseIterable, Sendable, Identifiable {
    case mode
    case layout
    case direction
    case firstPageAlone
    case fit
    case cropBorders
    case zoom
    /// Apple TV only for now (`items(for:touch:)`): on touch screens a
    /// zoomed page doesn't turn.
    case keepZoom
    /// Apple TV only: which way a touch-surface swipe moves a page bigger
    /// than the screen. Under Keep Zoom.
    case naturalScrolling
    case splitWidePages
    /// iPhone and iPad, paged Single Page: 4-koma panel pairs.
    case fourKoma
    /// iPad: a whole strip or two panels at a time (`KomaView`).
    case komaView
    case background
    /// Pages a little darker while the app is dark.
    case dimInDarkMode
    case webtoonWidth
    case autoScroll
    /// The arrow shown for a moment when a book opens. Last of the shared
    /// rows, so the rows above keep their places.
    case directionCue
    /// The narrow chapter progress line shown while the controls (Apple
    /// TV: the page number and info) are hidden (`ChapterProgressStrip`).
    case progressStrip
    /// Touch screens only (`items(for:touch:)`): layout and Invert, set
    /// on their own page (`tapZonesSummary` is the row's value).
    case tapZones
    /// Paged reader: slide up or down for the screen's brightness.
    case brightnessSlide
    case orientationLock
    /// Touch screens, paged reader: where a double tap zooms.
    case doubleTapZoom
    /// iPhone and iPad: Japanese word lookup (docs/LOOKUP.md).
    case lookUp
    /// The language Look Up reads pages in (touch screens, under Hold Text to Look Up).
    case lookUpPageLanguage
    /// iPad page reader: when the Apple Pencil draws. Shown in the
    /// Annotations group (`annotationItems(for:pad:)`), not with the rows
    /// above.
    case pencilDraws
    /// Apple TV paged reader: the colour of the border that fades in as
    /// the page timer runs out (`PageTimerBorder`). Shown under the Page
    /// Timer speed, in Page Display.
    case pageTimerBorder

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .mode: return "Reading Mode"
        case .layout: return "Page Layout"
        case .direction: return "Direction"
        case .firstPageAlone: return "Cover on Its Own Page"
        case .fit: return "Page Fit"
        case .cropBorders: return "Crop Borders"
        case .zoom: return "Click to Zoom"
        case .keepZoom: return "Keep Zoom"
        case .naturalScrolling: return "Natural Scrolling"
        case .splitWidePages: return "Split Wide Pages"
        case .fourKoma: return "Panel by Panel"
        case .komaView: return "Panel View"
        case .background: return "Background"
        case .dimInDarkMode: return "Dim in Dark Mode"
        case .webtoonWidth: return "Column Width"
        case .autoScroll: return "Auto-Scroll"
        case .directionCue: return "Direction Arrow"
        case .progressStrip: return "Chapter Progress Bar"
        case .tapZones: return DeviceName.isMac ? "Click Zones" : "Tap Zones"
        case .brightnessSlide: return "Slide for Brightness"
        case .orientationLock: return "Orientation"
        case .doubleTapZoom: return DeviceName.isMac ? "Double-Click to Zoom" : "Double Tap to Zoom"
        case .lookUp: return DeviceName.isMac ? "Look Up" : "Hold Text to Look Up"
        case .lookUpPageLanguage: return "Page Language"
        case .pencilDraws: return "Apple Pencil Draws"
        case .pageTimerBorder: return "Timer Border"
        }
    }

    /// The row's name on a touch screen, where it differs: the zoom row
    /// is how far a double tap zooms.
    public var touchTitle: String {
        self == .zoom ? "Zoom Level" : title
    }
}

public extension ReaderMenuItem {
    /// Whether `settings` (a series') differ from `defaults` in this row's
    /// value: the series has its own setting there. Auto-Scroll's speed
    /// isn't saved per series, so it never differs.
    func differs(_ settings: ReaderSettings, from defaults: ReaderSettings) -> Bool {
        switch self {
        case .mode: return settings.mode != defaults.mode
        case .layout: return settings.layout != defaults.layout
        case .direction: return settings.direction != defaults.direction
        case .firstPageAlone: return settings.showsFirstPageAlone != defaults.showsFirstPageAlone
        case .fit: return settings.fit != defaults.fit
        case .cropBorders: return settings.cropBorders != defaults.cropBorders
        case .zoom: return settings.zoomScale != defaults.zoomScale || settings.halfPageZoom != defaults.halfPageZoom
        case .keepZoom: return settings.keepZoom != defaults.keepZoom
        case .naturalScrolling: return settings.naturalScrolling != defaults.naturalScrolling
        case .splitWidePages: return settings.splitWidePages != defaults.splitWidePages
        case .fourKoma: return settings.fourKoma != defaults.fourKoma
        case .komaView: return settings.komaView != defaults.komaView
        case .background: return settings.background != defaults.background
        case .dimInDarkMode: return settings.dimsInDarkMode != defaults.dimsInDarkMode
        case .webtoonWidth: return settings.webtoonWidth != defaults.webtoonWidth
        case .autoScroll: return false
        case .directionCue: return settings.showsDirectionCue != defaults.showsDirectionCue
        case .progressStrip: return settings.showsProgressStrip != defaults.showsProgressStrip
        case .tapZones: return settings.tapZones != defaults.tapZones || settings.tapZoneInvert != defaults.tapZoneInvert
        case .brightnessSlide: return settings.brightnessSlide != defaults.brightnessSlide
        case .orientationLock: return settings.orientationLock != defaults.orientationLock
        case .doubleTapZoom: return settings.doubleTapZoom != defaults.doubleTapZoom
        case .lookUp: return settings.lookUp != defaults.lookUp
        case .lookUpPageLanguage: return settings.lookUpPageLanguage != defaults.lookUpPageLanguage
        case .pencilDraws: return settings.pencilDraws != defaults.pencilDraws
        case .pageTimerBorder: return settings.pageTimerBorder != defaults.pageTimerBorder
        }
    }
}

/// The groups of rows in the reader options and Default Reader Settings on
/// iPhone and iPad, top to bottom (`ReaderMenuOptions.touchSections`).
public enum ReaderMenuSection: String, CaseIterable, Sendable, Identifiable {
    /// How the book is read: mode and direction.
    case reading
    /// Paged reader: how pages are laid out on the screen.
    case pages
    /// How the page is drawn and what shows around it.
    case display
    /// What fingers do: tap zones and double-tap zoom.
    case touch
    /// The vertical reader's own rows: column width and auto-scroll (its
    /// counterpart to Pages, in the place Default Reader Settings has it).
    case verticalScroll

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .reading: return "Reading"
        case .pages: return "Pages"
        case .display: return "Display"
        case .touch: return DeviceName.isMac ? "Trackpad and Mouse" : "Taps and Zoom"
        case .verticalScroll: return "Vertical Scroll"
        }
    }
}

/// The groups the reader options keep closed under the everyday rows
/// (`ReaderMenuOptions.plan`). A tap or click on a group's title opens it
/// in place.
public enum ReaderMenuGroup: String, CaseIterable, Sendable, Identifiable {
    /// How the page is drawn and what shows around it, and the page timer.
    case display
    /// What fingers do (tap zones, Look Up, double-tap zoom); on Apple TV
    /// the click-to-zoom rows.
    case touch
    /// iPhone and iPad page reader: the chapter's ink.
    case annotations
    /// Contrast, color and the scan clean-up rows.
    case picture
    /// iPhone and iPad, a PDF with its file on the device: the voice, speed
    /// and highlight (docs/READ_ALOUD.md).
    case readAloud
    /// iPhone and iPad, last: the connected game controller's buttons and
    /// keyboard's keys. No settings in it.
    case controls

    public var id: String { rawValue }

    /// `touch`: iPhone and iPad. Apple TV has no taps, so its group is Zoom.
    public func title(touch: Bool) -> String {
        switch self {
        case .display: return "Page Display"
        case .touch: return !touch ? "Zoom" : DeviceName.isMac ? "Trackpad and Mouse" : "Taps and Zoom"
        case .annotations: return "Annotations"
        case .picture: return "Picture"
        case .readAloud: return "Read Aloud"
        case .controls: return "Controls"
        }
    }
}

/// One row in the reader menu's Picture tab.
public enum PictureMenuItem: String, CaseIterable, Sendable, Identifiable {
    case brightness
    case contrast
    case color
    /// Page Tone: a warm or sepia tint over every page (`PageTint`).
    case tint
    /// Scan Clean-Up: old scans' yellowed paper and faded ink
    /// (`PictureTone`). Its key stays "tone" for saved focus and tests.
    case tone
    /// Old-scan clean-up: grain and JPEG blocks.
    case denoise
    case sharpen
    case upscaling

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .brightness: return "Brightness"
        case .contrast: return "Contrast"
        case .color: return "Color"
        case .tint: return "Page Tone"
        case .tone: return "Scan Clean-Up"
        case .denoise: return "Noise Reduction"
        case .sharpen: return "Sharpen"
        case .upscaling: return "Upscaling"
        }
    }
}

/// What the in-reader menu shows for a given set of settings, and the small
/// rules behind each control. Kept out of the UI so it can be unit tested.
public enum ReaderMenuOptions {
    /// Rows that apply to the current settings, top to bottom. Options that
    /// can't affect what's on screen are hidden (pairing in single-page
    /// layout, column width in paged mode, and so on), the way Mihon swaps
    /// its reading-mode sheet per mode.
    /// `touch` adds the touch-screen rows (iPhone, iPad). `koma`: the series
    /// has 4-koma pages, so Panel by Panel comes first, whatever the page
    /// layout, with its Panel View right under it (John, 2026-12-23).
    public static func items(for settings: ReaderSettings, touch: Bool = false, koma: Bool = false) -> [ReaderMenuItem] {
        // Touch screens group their rows (`touchSections`).
        if touch { return touchSections(for: settings, koma: koma).flatMap(\.items) }
        var items: [ReaderMenuItem]
        switch settings.mode {
        case .paged:
            items = komaItems(for: settings, koma: koma) + [.mode, .layout, .direction]
            if settings.layout != .single { items.append(.firstPageAlone) }
            items += [.fit, .cropBorders, .zoom, .keepZoom, .naturalScrolling]
            if settings.layout != .double { items.append(.splitWidePages) }
            items += [.background, .dimInDarkMode]
        case .webtoon:
            items = [.mode, .webtoonWidth, .autoScroll, .background, .dimInDarkMode]
        }
        items.append(.directionCue)
        // Apple TV page timer: its border sits under the timer's speed,
        // after the rows above (they keep their places).
        if settings.mode == .paged { items.append(.pageTimerBorder) }
        return items
    }

    private static func komaItems(for settings: ReaderSettings, koma: Bool) -> [ReaderMenuItem] {
        !koma ? [] : settings.fourKoma == .off ? [.fourKoma] : [.fourKoma, .komaView]
    }

    /// Whether the series has its own value for any of `items` (a group's
    /// rows), so the group's title can say "This Series".
    public static func differs(_ items: [ReaderMenuItem], settings: ReaderSettings, defaults: ReaderSettings) -> Bool {
        items.contains { $0.differs(settings, from: defaults) }
    }

    /// One titled group of rows on a touch screen.
    public struct TouchSection: Hashable, Sendable, Identifiable {
        public let section: ReaderMenuSection
        public let items: [ReaderMenuItem]
        public var id: String { section.rawValue }
    }

    /// The reader options on iPhone and iPad, grouped: Reading (how the
    /// book is read), Pages (paged layout), Display (how the page is
    /// drawn), Taps and Zoom (what taps do: zones, Look Up, double-tap
    /// zoom), Vertical Scroll (the
    /// vertical reader's column and auto-scroll). Related rows sit together
    /// and a row that depends on another comes right after it. Rows that
    /// can't affect what's on screen are left out, as on Apple TV, and a
    /// group with no rows is dropped.
    public static func touchSections(for settings: ReaderSettings, koma: Bool = false) -> [TouchSection] {
        var reading: [ReaderMenuItem] = [.mode]
        var pages: [ReaderMenuItem] = []
        var display: [ReaderMenuItem] = []
        var touch: [ReaderMenuItem] = [.tapZones]
        var vertical: [ReaderMenuItem] = []
        // A slide up or down on a side edge sets the screen's brightness;
        // the vertical reader scrolls with that slide.
        // A Mac's screen isn't an app's to dim.
        #if !targetEnvironment(macCatalyst)
        if settings.mode == .paged { touch.append(.brightnessSlide) }
        #endif
        // A tap on Japanese text opens Look Up instead of its zone.
        touch.append(.lookUp)
        // Which language a held page is read in: nothing to set with Look Up off.
        if settings.lookUp { touch.append(.lookUpPageLanguage) }
        switch settings.mode {
        case .paged:
            reading = komaItems(for: settings, koma: koma) + reading + [.direction]
            pages.append(.layout)
            if settings.layout != .single { pages.append(.firstPageAlone) }
            if settings.layout != .double { pages.append(.splitWidePages) }
            display += [.fit, .cropBorders]
            touch.append(.doubleTapZoom)
            // How far a double tap zooms: nothing to set when it's off.
            if settings.doubleTapZoom != .off { touch.append(.zoom) }
        case .webtoon:
            vertical += [.webtoonWidth, .autoScroll]
        }
        // The progress bar sits with the other things shown over the page.
        display += [.background, .dimInDarkMode, .directionCue, .progressStrip, .orientationLock]
        return [TouchSection(section: .reading, items: reading),
                TouchSection(section: .pages, items: pages),
                TouchSection(section: .display, items: display),
                TouchSection(section: .touch, items: touch),
                TouchSection(section: .verticalScroll, items: vertical)].filter { !$0.items.isEmpty }
    }

    /// The reader options as they are laid out: the everyday rows, always
    /// on the first screen, then the groups that stay closed until asked for.
    public struct Plan: Hashable, Sendable {
        public struct Group: Hashable, Sendable, Identifiable {
            public let group: ReaderMenuGroup
            public let items: [ReaderMenuItem]
            public var id: String { group.rawValue }
        }

        /// Panel by Panel and Panel View (a series with 4-koma pages),
        /// Reading Mode, Page Layout, Direction, Cover on Its Own Page (it
        /// follows the layout it depends on), Page Fit; in the vertical
        /// reader Reading Mode, Column Width, Auto-Scroll.
        public let everyday: [ReaderMenuItem]
        /// Page Display, then Taps and Zoom (Zoom on Apple TV). A group
        /// with no rows is dropped. Annotations and Picture follow them in
        /// the menu with rows of their own (`annotationItems`,
        /// `pictureItems`).
        public let groups: [Group]
    }

    /// Rows that are on the first screen when they apply.
    static let everydayItems: Set<ReaderMenuItem> = [.fourKoma, .komaView, .mode, .layout, .direction, .firstPageAlone, .fit,
                                                     .webtoonWidth, .autoScroll]
    /// Rows of the Taps and Zoom group (Zoom on Apple TV).
    static let touchGroupItems: Set<ReaderMenuItem> = [.zoom, .keepZoom, .naturalScrolling, .tapZones,
                                                       .brightnessSlide, .lookUp, .lookUpPageLanguage, .doubleTapZoom]

    /// The same rows as `items(for:touch:)`, split into the everyday rows
    /// and the closed groups. The first screen is what people change while
    /// reading; everything else is one tap away (John, 2026-12-04).
    public static func plan(for settings: ReaderSettings, touch: Bool = false, koma: Bool = false) -> Plan {
        let all = items(for: settings, touch: touch, koma: koma)
        var everyday: [ReaderMenuItem]
        switch settings.mode {
        case .paged: everyday = [.fourKoma, .komaView, .mode, .layout, .direction, .firstPageAlone, .fit]
        case .webtoon: everyday = [.mode, .webtoonWidth, .autoScroll]
        }
        everyday = everyday.filter { all.contains($0) }
        let zoom = all.filter { touchGroupItems.contains($0) }
        let display = all.filter { !everydayItems.contains($0) && !touchGroupItems.contains($0) }
        return Plan(everyday: everyday,
                    groups: [Plan.Group(group: .display, items: display),
                             Plan.Group(group: .touch, items: zoom)].filter { !$0.items.isEmpty })
    }

    /// Setting rows of the Annotations group (iPhone and iPad page reader,
    /// docs/ANNOTATIONS.md). Apple Pencil Draws is for iPad only: on iPhone
    /// a finger draws, and only while Annotate is on.
    public static func annotationItems(for settings: ReaderSettings, pad: Bool) -> [ReaderMenuItem] {
        settings.mode == .paged && pad ? [.pencilDraws] : []
    }

    /// Magnifications offered for click-to-zoom in the paged reader.
    public static let zoomScales: [Double] = [1.5, 2, 3]

    /// The zoom row's choices: the magnifications, then Half Page on Apple
    /// TV (`HalfPageZoom`; touch screens zoom with a double tap or a pinch).
    public static func zoomChoices(tv: Bool) -> [ZoomChoice] {
        zoomScales.map(ZoomChoice.scale) + (tv ? [.halfPage] : [])
    }

    /// Under the zoom row while Half Page is picked.
    public static let halfPageFootnote =
        "Half Page zooms to half a page. Press down for the next half, up to go back."

    /// Under the Timer Border choices.
    public static let pageTimerBorderFootnote =
        "A border in this color fades in for the last 5 seconds of the page timer."

    /// "2×", "1.5×".
    public static func zoomLabel(_ scale: Double) -> String {
        let rounded = (scale * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        return "\(text)×"
    }

    /// Rows of the Picture tab. Page Tone is a live tint, so both readers
    /// have it. Scan clean-up, noise reduction, sharpening and upscaling
    /// re-render page images, which only the paged reader does.
    /// `brightness: false` leaves out the Brightness row: on iPhone and
    /// iPad the screen's own brightness does that job (a slide up or down
    /// in the paged reader, Control Center anywhere).
    public static func pictureItems(for settings: ReaderSettings, brightness: Bool = true) -> [PictureMenuItem] {
        let items: [PictureMenuItem]
        switch settings.mode {
        case .paged: items = PictureMenuItem.allCases
        case .webtoon: items = [.brightness, .contrast, .color, .tint]
        }
        return brightness ? items : items.filter { $0 != .brightness }
    }

    /// Column width steps for the webtoon reader, as a fraction of screen width.
    public static let webtoonWidths: [Double] = [0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0]

    /// The width step closest to `width`.
    public static func nearestWidthIndex(_ width: Double) -> Int {
        var best = 0
        for (i, w) in webtoonWidths.enumerated() where abs(w - width) < abs(webtoonWidths[best] - width) {
            best = i
        }
        return best
    }

    /// Moves the webtoon width by `steps` presets, clamped to the range.
    public static func steppedWidth(_ width: Double, by steps: Int) -> Double {
        let i = min(webtoonWidths.count - 1, max(0, nearestWidthIndex(width) + steps))
        return webtoonWidths[i]
    }

    public static func canStepWidth(_ width: Double, by steps: Int) -> Bool {
        steppedWidth(width, by: steps) != webtoonWidths[nearestWidthIndex(width)]
    }

    /// "60%".
    public static func widthLabel(_ width: Double) -> String {
        "\(Int((webtoonWidths[nearestWidthIndex(width)] * 100).rounded()))%"
    }

    /// The page position line in the menu header, e.g. "Pages 2–3 of 20".
    public static func positionLabel(visiblePages: [Int], pageCount: Int) -> String {
        guard pageCount > 0, let first = visiblePages.first else { return "" }
        if visiblePages.count > 1, let last = visiblePages.last {
            return "Pages \(first + 1)–\(last + 1) of \(pageCount)"
        }
        return "Page \(first + 1) of \(pageCount)"
    }
}

public extension ReaderSettings {
    /// A copy with one field changed: `settings.with(\.layout, .single)`.
    func with<Value>(_ keyPath: WritableKeyPath<ReaderSettings, Value>, _ value: Value) -> ReaderSettings {
        var copy = self
        copy[keyPath: keyPath] = value
        return copy
    }

    /// These settings with the ones that belong to a kind of page taken
    /// from `other`: how pages are laid out, sized and coloured. Manga and
    /// PDFs each have their own default for them; every other setting is
    /// shared (Default Reader Settings > All Readers), and so is 4-Koma,
    /// whose rows are on the Manga page only.
    func withPages(of other: ReaderSettings) -> ReaderSettings {
        var copy = self
        copy.mode = other.mode
        copy.direction = other.direction
        copy.layout = other.layout
        copy.firstPageAlone = other.firstPageAlone
        copy.shiftPairing = other.shiftPairing
        copy.splitWidePages = other.splitWidePages
        copy.fit = other.fit
        copy.cropBorders = other.cropBorders
        copy.background = other.background
        copy.dimsInDarkMode = other.dimsInDarkMode
        copy.webtoonWidth = other.webtoonWidth
        copy.webtoonScrollStep = other.webtoonScrollStep
        copy.picture = other.picture
        return copy
    }
}
