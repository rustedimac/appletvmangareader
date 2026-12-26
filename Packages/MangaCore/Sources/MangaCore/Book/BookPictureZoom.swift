import Foundation

/// Zooming a picture in a book (docs/BOOKS-AND-PDF.md, "Picture zoom").
/// Text never zooms: a pinch on text does nothing, and the text size is a
/// setting. Only pictures lift out of the page.
///
/// iPhone and iPad: a pinch on a picture lifts it out of the page and it
/// follows the fingers, like Photos. Let go near its own size and it
/// settles back into the page; let go bigger and it stays as a full-screen
/// viewer (pinch, pan, double tap; a tap or a swipe down puts it back).
/// Holding a finger on a picture, or a double tap on it, opens the viewer
/// too. These are the rules; the app draws them.
public enum BookPictureZoom {
    /// A picture on the page in view, in screen points.
    public struct Frame: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var midX: Double { x + width / 2 }
        public var midY: Double { y + height / 2 }

        /// How far a point is from the frame (0 inside it).
        public func distance(toX px: Double, y py: Double) -> Double {
            let dx = max(x - px, 0, px - (x + width))
            let dy = max(y - py, 0, py - (y + height))
            return (dx * dx + dy * dy).squareRoot()
        }
    }

    /// Pictures smaller than this on screen (both sides) are ornaments:
    /// rules, dingbats, drop-cap pictures. They don't lift.
    public static let minimumSide = 44.0
    /// A touch this close to a picture's edge still counts as on it.
    public static let touchSlop = 12.0

    /// Whether a picture this big on screen can be zoomed.
    public static func isZoomable(width: Double, height: Double) -> Bool {
        width >= minimumSide && height >= minimumSide
    }

    /// The picture under a touch: inside it, or the nearest within
    /// `touchSlop` of its edge. `nil` over text.
    public static func picture(atX x: Double, y: Double, in frames: [Frame]) -> Int? {
        var best: (index: Int, distance: Double)?
        for (index, frame) in frames.enumerated()
        where isZoomable(width: frame.width, height: frame.height) {
            let d = frame.distance(toX: x, y: y)
            guard d <= touchSlop else { continue }
            if best == nil || d < best!.distance { best = (index, d) }
        }
        return best?.index
    }

    // MARK: Lifting (iPhone and iPad)

    /// How small a lifted picture may be pinched: it gives a little below
    /// its size on the page, then stops (natural-log units, ~0.7x).
    public static let shrinkStretch = 0.35

    /// The zoom drawn for the fingers' zoom, relative to the picture's
    /// size on the page: as the fingers say above 1x, eased below it.
    public static func liftZoom(_ fingers: Double) -> Double {
        guard fingers.isFinite, fingers > 0 else { return 1 }
        guard fingers < 1 else { return fingers }
        let over = log(1 / fingers)
        return exp(-shrinkStretch * over / (over + shrinkStretch))
    }

    /// Let go below this zoom (of its size on the page), the picture goes
    /// back into the page...
    public static let staysOpenZoom = 1.25
    /// ...unless the fingers were still spreading this fast (scale per
    /// second); a quick spread opens it even from a small zoom.
    public static let openVelocity = 1.2

    /// Whether a lifted picture stays as the full-screen viewer when the
    /// fingers lift, from its zoom then and the pinch's speed.
    public static func staysOpen(zoom: Double, velocity: Double) -> Bool {
        if velocity <= -openVelocity { return false }
        if velocity >= openVelocity { return true }
        return zoom >= staysOpenZoom
    }

    /// How much of the page the viewer's ground covers while a picture is
    /// lifted: none at its own size, all by half as big again.
    public static func backdrop(zoom: Double) -> Double {
        min(1, max(0, (zoom - 1) / 0.5))
    }

    // MARK: The viewer (iPhone and iPad)

    /// The viewer opens with the picture fitted to the screen; it zooms
    /// in from there up to this.
    public static let viewerMaxZoom = 4.0
    /// A double tap in the viewer zooms to this, or back to fit.
    public static let viewerDoubleTapZoom = 2.5
    /// Pinched this far under fit and let go, the viewer closes.
    public static let viewerCloseZoom = 0.8

    /// The double tap's target in the viewer.
    public static func viewerDoubleTap(from zoom: Double) -> Double {
        zoom > 1.01 ? 1 : viewerDoubleTapZoom
    }

    /// A picture's size fitted inside a screen: the side that reaches the
    /// screen's edge first decides.
    public static func fit(width: Double, height: Double, inWidth w: Double, height h: Double) -> (width: Double, height: Double) {
        guard width > 0, height > 0, w > 0, h > 0 else { return (0, 0) }
        let scale = min(w / width, h / height)
        return (width * scale, height * scale)
    }

    /// Where a picture lands when the fingers lift with it bigger than
    /// fit: the same size (at most `viewerMaxZoom` of fit), slid inside
    /// the screen, or centered along a side shorter than the screen.
    /// `fitWidth` is the picture's fitted width; the result is the frame
    /// in screen points.
    public static func settledViewerFrame(_ drawn: Frame, fitWidth: Double, screenWidth w: Double,
                                          screenHeight h: Double) -> Frame {
        guard drawn.width > 0, fitWidth > 0 else { return drawn }
        let zoom = min(viewerMaxZoom, max(1, drawn.width / fitWidth))
        let k = zoom * fitWidth / drawn.width
        // Scaled about the frame's middle, so a pinch past the most zoom
        // eases back around the fingers' area.
        let width = drawn.width * k, height = drawn.height * k
        func axis(_ mid: Double, _ length: Double, _ screen: Double) -> Double {
            let origin = mid - length / 2
            if length <= screen { return (screen - length) / 2 }
            return min(0, max(screen - length, origin))
        }
        return Frame(x: axis(drawn.midX, width, w), y: axis(drawn.midY, height, h), width: width, height: height)
    }

    /// A swipe down in the viewer (at fit) closes it when let go this far
    /// down (points) or this fast (points per second).
    public static let swipeCloseDistance = 100.0
    public static let swipeCloseVelocity = 800.0

    public static func swipeCloses(dy: Double, velocity: Double) -> Bool {
        dy >= swipeCloseDistance || (velocity >= swipeCloseVelocity && dy > 10)
    }

    // MARK: Apple TV

    /// Apple TV's zoom steps: the first view fits the picture to the
    /// screen, or shows it at its own size when it's smaller (never blown
    /// up); each click then goes to 1.5x and 2x of that, and back
    /// (John, 2026-12-08).
    public static let tvSteps = [1.0, 1.5, 2.0]

    /// The first view's scale of a picture `width` x `height` (its own
    /// size in points) on a `w` x `h` screen.
    public static func tvFirstScale(width: Double, height: Double, screenWidth w: Double, screenHeight h: Double) -> Double {
        guard width > 0, height > 0, w > 0, h > 0 else { return 1 }
        return min(1, w / width, h / height)
    }

    /// The step after `step` (0 = the first view), going round.
    public static func tvNextStep(after step: Int) -> Int {
        (max(0, step) + 1) % tvSteps.count
    }

    /// Left/right in the viewer: the picture before or after, if any.
    public static func tvPicture(after index: Int, forward: Bool, count: Int) -> Int? {
        let next = index + (forward ? 1 : -1)
        return (0..<count).contains(next) ? next : nil
    }
}
