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
    case background
    case webtoonWidth
    case autoScroll
    /// The arrow shown for a moment when a book opens. Last of the shared
    /// rows, so the rows above keep their places.
    case directionCue
    /// Touch screens only (`items(for:touch:)`).
    case tapZones
    case tapZoneInvert
    /// Paged reader: slide up or down for the screen's brightness.
    case brightnessSlide
    case orientationLock
    /// iPhone and iPad: Japanese word lookup (docs/LOOKUP.md).
    case lookUp
    /// iPad page reader: when the Apple Pencil draws. Shown in the
    /// Annotations group (`annotationItems(for:pad:)`), not with the rows
    /// above.
    case pencilDraws

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .mode: return "Reading Mode"
        case .layout: return "Page Layout"
        case .direction: return "Direction"
        case .firstPageAlone: return "First Page Alone"
        case .fit: return "Page Fit"
        case .cropBorders: return "Crop Borders"
        case .zoom: return "Click to Zoom"
        case .keepZoom: return "Keep Zoom"
        case .naturalScrolling: return "Natural Scrolling"
        case .splitWidePages: return "Split Wide Pages"
        case .background: return "Background"
        case .webtoonWidth: return "Column Width"
        case .autoScroll: return "Auto-Scroll"
        case .directionCue: return "Direction Arrow"
        case .tapZones: return "Tap Zones"
        case .tapZoneInvert: return "Invert Tap Zones"
        case .brightnessSlide: return "Slide for Brightness"
        case .orientationLock: return "Orientation"
        case .lookUp: return "Hold Text to Look Up"
        case .pencilDraws: return "Apple Pencil Draws"
        }
    }
}

/// One row in the reader menu's Picture tab.
public enum PictureMenuItem: String, CaseIterable, Sendable, Identifiable {
    case brightness
    case contrast
    case color
    /// Old-scan clean-up: paper and ink.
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
        case .tone: return "Page Tone"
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
    /// `touch` adds the touch-screen rows (iPhone, iPad).
    public static func items(for settings: ReaderSettings, touch: Bool = false) -> [ReaderMenuItem] {
        var items: [ReaderMenuItem]
        switch settings.mode {
        case .paged:
            items = [.mode, .layout, .direction]
            if settings.layout != .single { items.append(.firstPageAlone) }
            items += [.fit, .cropBorders, .zoom]
            if !touch { items += [.keepZoom, .naturalScrolling] }
            if settings.layout != .double { items.append(.splitWidePages) }
            items.append(.background)
        case .webtoon:
            items = [.mode, .webtoonWidth, .autoScroll, .background]
        }
        items.append(.directionCue)
        if touch {
            items.append(.tapZones)
            // Nothing to mirror when every tap only toggles the controls.
            if settings.tapZones != .disabled { items.append(.tapZoneInvert) }
            // The vertical reader scrolls with that slide.
            if settings.mode == .paged { items.append(.brightnessSlide) }
            items.append(.orientationLock)
            items.append(.lookUp)
        }
        return items
    }

    /// Setting rows of the Annotations group (iPhone and iPad page reader,
    /// docs/ANNOTATIONS.md). Apple Pencil Draws is for iPad only: on iPhone
    /// a finger draws, and only while Annotate is on.
    public static func annotationItems(for settings: ReaderSettings, pad: Bool) -> [ReaderMenuItem] {
        settings.mode == .paged && pad ? [.pencilDraws] : []
    }

    /// Magnifications offered for click-to-zoom in the paged reader.
    public static let zoomScales: [Double] = [1.5, 2, 3]

    /// "2×", "1.5×".
    public static func zoomLabel(_ scale: Double) -> String {
        let rounded = (scale * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        return "\(text)×"
    }

    /// Rows of the Picture tab. Page tone, noise reduction, sharpening and
    /// upscaling re-render page images, which only the paged reader does.
    /// `brightness: false` leaves out the Brightness row: on iPhone and
    /// iPad the screen's own brightness does that job (a slide up or down
    /// in the paged reader, Control Center anywhere).
    public static func pictureItems(for settings: ReaderSettings, brightness: Bool = true) -> [PictureMenuItem] {
        let items: [PictureMenuItem]
        switch settings.mode {
        case .paged: items = PictureMenuItem.allCases
        case .webtoon: items = [.brightness, .contrast, .color]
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
}
