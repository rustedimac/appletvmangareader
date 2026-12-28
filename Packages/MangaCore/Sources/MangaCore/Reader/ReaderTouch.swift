import Foundation

/// Where a tap landed, as fractions of the reader's size (0...1, from the
/// top left).
public struct TapLocation: Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    /// A tap at `point` in a reader `width` x `height` points big. A size
    /// that isn't known yet counts as the middle.
    public init(x: Double, y: Double, width: Double, height: Double) {
        func fraction(_ v: Double, _ size: Double) -> Double {
            guard size > 0, v.isFinite else { return 0.5 }
            return min(1, max(0, v / size))
        }
        self.init(x: fraction(x, width), y: fraction(y, height))
    }

    /// The middle of the screen.
    public static let center = TapLocation(x: 0.5, y: 0.5)
}

/// What a tap zone does, in reading order.
public enum TapZoneAction: String, Hashable, Sendable, CaseIterable {
    case previous
    case next
    /// Show or hide the reader's controls.
    case menu

    public var title: String {
        switch self {
        case .previous: return "Previous"
        case .next: return "Next"
        case .menu: return "Menu"
        }
    }
}

/// The tap zones on screen for one set of settings: a 3 x 3 grid of
/// actions (every layout's boundaries fall on thirds), already mirrored for
/// a right-to-left book and for Invert Tap Zones. The touch reader
/// hit-tests taps with it and the zone overlay draws it, so what the
/// overlay shows is exactly what a tap does.
public struct TapZoneGrid: Hashable, Sendable {
    /// Rows top to bottom, each three cells left to right.
    public let cells: [[TapZoneAction]]

    public init(cells: [[TapZoneAction]]) {
        self.cells = cells
    }

    /// The grid for a layout. In the paged reader a right-to-left book
    /// mirrors it, so Next sits on the side the pages move toward (Right
    /// and Left turns by screen side, which comes to the same thing).
    /// The vertical reader always reads down and isn't mirrored for
    /// direction. Invert Tap Zones mirrors on top of that.
    public init(zones: TapZones, mode: ReadingMode, direction: ReadingDirection,
                invert: TapZoneInvert = .none) {
        let P = TapZoneAction.previous, N = TapZoneAction.next, M = TapZoneAction.menu
        // Left to right, Next on the right (Mihon's layouts).
        var grid: [[TapZoneAction]]
        switch zones.resolved(for: mode) {
        case .lShape:
            grid = [[P, P, P],
                    [P, M, N],
                    [N, N, N]]
        case .kindle:
            grid = [[M, M, M],
                    [P, N, N],
                    [P, N, N]]
        case .edge:
            grid = [[N, M, N],
                    [N, M, N],
                    [N, P, N]]
        case .rightAndLeft, .default:
            grid = [[P, M, N],
                    [P, M, N],
                    [P, M, N]]
        case .disabled:
            grid = Array(repeating: [M, M, M], count: 3)
        }
        let rtl = mode == .paged && direction == .rightToLeft
        if rtl != invert.flipsHorizontally { grid = grid.map { $0.reversed() } }
        if invert.flipsVertically { grid.reverse() }
        self.init(cells: grid)
    }

    /// The action under a tap.
    public func action(at location: TapLocation) -> TapZoneAction {
        func index(_ f: Double) -> Int {
            guard f.isFinite else { return 1 }
            return min(2, max(0, Int(f * 3)))
        }
        return cells[index(location.y)][index(location.x)]
    }

    /// One labeled rectangle of the overlay, in fractions of the screen.
    public struct Area: Hashable, Sendable {
        public let action: TapZoneAction
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double
    }

    /// The grid as labeled rectangles for the overlay: runs of the same
    /// action in a row join, then runs with the same columns in the rows
    /// below join them (L-shape gives two Previous and two Next areas, as
    /// in Mihon). Areas don't overlap and cover the screen.
    public var areas: [Area] {
        struct Run { var action: TapZoneAction; var col: Int; var cols: Int; var row: Int; var rows: Int }
        var done: [Run] = []
        var open: [Run] = []
        for (r, row) in cells.enumerated() {
            var runs: [Run] = []
            var c = 0
            while c < 3 {
                var end = c + 1
                while end < 3 && row[end] == row[c] { end += 1 }
                runs.append(Run(action: row[c], col: c, cols: end - c, row: r, rows: 1))
                c = end
            }
            var next: [Run] = []
            for run in runs {
                if let i = open.firstIndex(where: { $0.action == run.action && $0.col == run.col && $0.cols == run.cols }) {
                    var grown = open.remove(at: i)
                    grown.rows += 1
                    next.append(grown)
                } else {
                    next.append(run)
                }
            }
            done += open
            open = next
        }
        done += open
        return done
            .sorted { ($0.row, $0.col) < ($1.row, $1.col) }
            .map { Area(action: $0.action, x: Double($0.col) / 3, y: Double($0.row) / 3,
                        width: Double($0.cols) / 3, height: Double($0.rows) / 3) }
    }
}

/// What a tap or swipe does in a reader on a touch screen.
public enum ReaderTouchAction: Hashable, Sendable {
    /// Show or hide the reader's controls.
    case toggleChrome
    /// Paged and book readers: turn as if that side of the screen was pressed.
    case turn(ScreenDirection)
    /// Vertical reader: scroll one step forward (down) or back (up).
    case scroll(forward: Bool)
    case none
}

/// The touch rules for the readers (docs/IOS.md §3), kept here so they're
/// unit tested. The app maps gestures to these and acts on the result.
public enum ReaderTouch {
    /// Pinch zoom range in the paged reader.
    public static let maxZoom = 4.0
    /// Double-tap zooms to this, or back to fit when zoomed.
    public static let doubleTapZoom = 2.0
    /// A swipe turns when the finger travels this share of the width...
    public static let swipeDistance = 0.18
    /// ...or is flung this fast (points per second), whatever the distance.
    public static let swipeVelocity = 600.0

    /// The screen direction that moves forward in `direction`.
    public static func forwardScreenDirection(_ direction: ReadingDirection) -> ScreenDirection {
        direction == .rightToLeft ? .left : .right
    }

    /// What a single tap does.
    /// - `zoomed`: the paged reader is zoomed in; taps don't turn then
    ///   (they'd lose the zoom), they only toggle the controls.
    public static func tap(_ location: TapLocation, zones: TapZones, invert: TapZoneInvert = .none,
                           mode: ReadingMode, direction: ReadingDirection,
                           zoomed: Bool = false) -> ReaderTouchAction {
        guard !zoomed else { return .toggleChrome }
        let grid = TapZoneGrid(zones: zones, mode: mode, direction: direction, invert: invert)
        let action = grid.action(at: location)
        guard action != .menu else { return .toggleChrome }
        let forward = action == .next
        switch mode {
        case .paged:
            let ahead = forwardScreenDirection(direction)
            return .turn(forward ? ahead : (ahead == .left ? .right : .left))
        case .webtoon:
            return .scroll(forward: forward)
        }
    }

    /// Whether a double-tap zooms where this tap landed, by the Double Tap
    /// to Zoom setting. Center Only (the default): only where a single tap
    /// doesn't turn (Menu zones, anywhere while zoomed, everywhere with Tap
    /// Zones disabled), so taps that turn act at once instead of waiting
    /// out the double-tap interval (John, 2026-11-29: taps felt late).
    /// Everywhere: the whole page. Off: nowhere, so every tap acts at once.
    public static func doubleTapZooms(_ location: TapLocation, zones: TapZones, invert: TapZoneInvert = .none,
                                      direction: ReadingDirection = .leftToRight, zoomed: Bool = false,
                                      setting: DoubleTapZoom = .center) -> Bool {
        switch setting {
        case .off: return false
        case .everywhere: return true
        case .center:
            return zoomed || TapZoneGrid(zones: zones, mode: .paged, direction: direction, invert: invert)
                .action(at: location) == .menu
        }
    }

    /// The same rule per cell of the tap-zone grid (rows top to bottom):
    /// where the paged reader puts its double-tap gesture.
    public static func doubleTapCells(for settings: ReaderSettings, zoomed: Bool = false) -> [[Bool]] {
        let grid = TapZoneGrid(zones: settings.tapZones, mode: .paged, direction: settings.direction,
                               invert: settings.tapZoneInvert)
        return grid.cells.map { row in
            row.map { action in
                switch settings.doubleTapZoom {
                case .off: return false
                case .everywhere: return true
                case .center: return zoomed || action == .menu
                }
            }
        }
    }

    /// The page turn a finished horizontal swipe asks for, if any. `dx` is
    /// the finger's travel (positive = to the right), `velocity` its speed
    /// at release, `width` the reader's width. Dragging the page to the
    /// right brings in what's on its left, like pressing left.
    public static func swipeTurn(dx: Double, dy: Double = 0, velocity: Double, width: Double) -> ScreenDirection? {
        guard width > 0, abs(dx) > abs(dy) else { return nil }
        let far = abs(dx) >= width * swipeDistance
        let fast = abs(velocity) >= swipeVelocity && abs(dx) > 20 && (velocity > 0) == (dx > 0)
        guard far || fast else { return nil }
        return dx > 0 ? .left : .right
    }

    /// What a one-finger drag does in the paged reader. Decided once, when
    /// the drag starts, and kept until the finger lifts, so a page turn
    /// that wanders up or down never changes the brightness and a
    /// brightness slide never turns the page or closes the reader.
    public enum PagedDrag: Hashable, Sendable {
        /// Move a spread that's bigger than the screen (zoomed, Fit Width).
        case pan
        /// Swipe sideways to turn.
        case turn
        /// Slide up or down on a side edge for the screen's brightness.
        case brightness
    }

    /// The job of a drag whose first movement was `dx`, `dy`, starting
    /// `startX` points from the reader's leading edge in a reader `width`
    /// points wide. A spread that can be moved is always panned (up and
    /// down scroll it there). At fit, a drag that starts more up-and-down
    /// than sideways sets the brightness when it starts on a side edge
    /// (`brightnessEdge` of the width on the left or right); in the middle
    /// it's left to the page turn and swipe-down-to-close rules (John,
    /// 2026-12-01: both gestures, split by where the finger lands).
    /// Anything else, ties included, is a page-turn swipe. With
    /// `brightness` off (the Slide for Brightness setting) an up-and-down
    /// drag is never brightness.
    public static func pagedDrag(dx: Double, dy: Double, canPan: Bool,
                                 startX: Double, width: Double, brightness: Bool = true) -> PagedDrag {
        if canPan { return .pan }
        guard brightness, abs(dy) > abs(dx), isBrightnessEdge(startX: startX, width: width) else { return .turn }
        return .brightness
    }

    /// Share of the reader's width, on each side, where an up-and-down
    /// slide sets the brightness.
    public static let brightnessEdge = 0.25

    /// Whether `startX` lies in the left or right brightness strip.
    public static func isBrightnessEdge(startX: Double, width: Double) -> Bool {
        guard width > 0, startX.isFinite else { return false }
        let edge = width * brightnessEdge
        return startX <= edge || startX >= width - edge
    }

    /// Sliding this share of the reader's height covers the whole
    /// brightness range, so one comfortable stroke goes from dim to full.
    public static let brightnessTravel = 0.6

    /// The screen brightness (0...1) for a slide that began at `start` and
    /// has moved `dy` points (negative = up) in a reader `height` points
    /// tall. Up is brighter, down is dimmer.
    public static func brightness(start: Double, dy: Double, height: Double) -> Double {
        let from = start.isFinite ? min(1, max(0, start)) : 0.5
        guard height > 0, dy.isFinite else { return from }
        return min(1, max(0, from - dy / (height * brightnessTravel)))
    }

    /// "45%" for the brightness indicator.
    public static func brightnessLabel(_ level: Double) -> String {
        let clamped = level.isFinite ? min(1, max(0, level)) : 0
        return "\(Int((clamped * 100).rounded()))%"
    }

    /// Paged reader: how far down (a fraction of the screen height) a
    /// mostly vertical swipe has to go to close the reader, or…
    public static let closeSwipeDistance = 0.18
    /// …how fast (points per second) a shorter one has to be going.
    public static let closeSwipeVelocity = 800.0

    /// Whether a mostly vertical downward drag is a swipe to close the
    /// page reader (John, 2026-11-30: like the Photos viewer). The drag must
    /// lean at least 1.5 : 1 toward vertical, so a slightly slanted page-turn
    /// swipe never closes. Callers only ask when the page isn't zoomed or
    /// being panned, and never in the vertical reader (down scrolls there).
    public static func swipeDownCloses(dx: Double, dy: Double, velocity: Double, height: Double) -> Bool {
        guard height > 0, dy > 0, isCloseDrag(dx: dx, dy: dy) else { return false }
        let far = dy >= height * closeSwipeDistance
        let fast = velocity >= closeSwipeVelocity && dy > 40
        return far || fast
    }

    /// The drag leans vertical and down enough to be (the start of) a swipe
    /// to close, so the page follows the finger down instead of sideways.
    /// Not in the first 12 points: a sideways swipe can start downward, and
    /// a reader that has been picked up doesn't turn its page.
    /// Never on the Mac, where a window's own buttons close it.
    public static func isCloseDrag(dx: Double, dy: Double) -> Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        dy > 12 && dy >= abs(dx) * 1.5
        #endif
    }

    /// Vertical reader: how far right (a fraction of the screen width) a
    /// mostly horizontal swipe has to go to close the reader. Fast swipes
    /// use `closeSwipeVelocity`.
    public static let closeSideSwipeDistance = 0.3

    /// Whether a mostly horizontal swipe to the right closes the vertical
    /// reader (John, 2026-11-30). Down scrolls there, so the close swipe is
    /// sideways; it must lean 1.5 : 1 toward horizontal so a slanted scroll
    /// never closes.
    public static func swipeRightCloses(dx: Double, dy: Double, velocity: Double, width: Double) -> Bool {
        guard width > 0, isSideCloseDrag(dx: dx, dy: dy) else { return false }
        let far = dx >= width * closeSideSwipeDistance
        let fast = velocity >= closeSwipeVelocity && dx > 40
        return far || fast
    }

    /// The drag leans right enough to be (the start of) a swipe to close the
    /// vertical reader, so the strip follows the finger sideways.
    public static func isSideCloseDrag(dx: Double, dy: Double) -> Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        dx > 0 && dx >= abs(dy) * 1.5
        #endif
    }

    /// How long a finger holds still before a hold acts (the page menu),
    /// in seconds. The hold acts as soon as this passes, with the finger
    /// still down; lifting it afterwards does nothing more (John,
    /// 2026-11-30: the menu only came up on release).
    public static let holdDuration = 0.4

    /// Pinch result kept in range.
    public static func clampedZoom(_ zoom: Double) -> Double {
        guard zoom.isFinite else { return 1 }
        return min(maxZoom, max(1, zoom))
    }

    /// A trackpad scroll up or down turns the page once it goes this far.
    public static let scrollTurnDistance = 60.0

    public enum PageScroll { case drag, turn, nothing }

    /// What a trackpad scroll does, by its first move: drags a page bigger
    /// than the window, or one going sideways, or turns the page.
    public static func pageScroll(dx: Double, dy: Double, pans: Bool, turnsPages: Bool) -> PageScroll {
        if pans { return .drag }
        guard turnsPages else { return .nothing }
        return abs(dx) > abs(dy) ? .drag : .turn
    }

    /// Fingers going up, or the wheel rolled down.
    public static func scrollGoesForward(dy: Double) -> Bool { dy < 0 }

    /// Zoom In and Zoom Out in the Mac's Reader menu: a quarter more or
    /// less each time, the last step out landing on exactly fit.
    public static func steppedZoom(from zoom: Double, closer: Bool) -> Double {
        let next = clampedZoom(closer ? zoom * 1.25 : zoom / 1.25)
        return next < 1.05 ? 1 : next
    }

    /// A pinch that ends below this goes back to fit, so a page let go just
    /// past fit isn't left a little zoomed (swipes would pan, not turn).
    public static let pinchSnapZoom = 1.25

    /// Where a pinch settles when the fingers lift.
    public static func settledPinchZoom(_ zoom: Double) -> Double {
        let clamped = clampedZoom(zoom)
        return clamped < pinchSnapZoom ? 1 : clamped
    }

    /// Double-tap: zoom in to `zoomScale` (the reader's zoom setting) when
    /// at fit, back to fit when zoomed.
    public static func doubleTapTarget(currentZoom: Double, zoomScale: Double = doubleTapZoom) -> Double {
        currentZoom > 1.001 ? 1 : clampedZoom(zoomScale)
    }

    /// Whether a Mac window is a one-page shape (`effectiveLayout`'s
    /// portrait): until two pages fit side by side at its full height, or for
    /// the vertical reader until its column has room to spare. `panels`: what the
    /// panels beside the page take, which doesn't change the layout.
    public static func isOnePageWindow(width: Double, height: Double, strip: Bool, panels: Double = 0) -> Bool {
        strip ? width + panels < 700 : width + panels < height * 1.36
    }

    /// The layout drawn for the window's shape. Single Page and Two Pages
    /// are shown as set in either orientation; only Automatic follows the
    /// window (one page upright, two side by side when wide). The saved
    /// setting is never changed.
    public static func effectiveLayout(_ layout: PageLayout, portrait: Bool) -> PageLayout {
        layout.resolved(portrait: portrait)
    }

    /// The vertical reader's column fills a portrait window (a phone held
    /// upright has no room to spare); landscape uses the Column Width
    /// setting. On a folding iPhone held open wide the default width is half
    /// the screen, about as wide as the same phone closed; any other pick
    /// is used as it is. The saved width is never changed.
    public static func effectiveWebtoonWidth(_ width: Double, portrait: Bool, foldsWide: Bool = false) -> Double {
        if portrait { return 1.0 }
        return foldsWide && width == ReaderSettings().webtoonWidth ? 0.5 : width
    }
}
