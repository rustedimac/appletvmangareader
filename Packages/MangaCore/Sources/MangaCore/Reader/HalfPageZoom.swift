import Foundation

/// A rectangle in a spread's content (`SpreadCanvas.content`), in points
/// from the content's top-left.
public struct ZoomRegion: Hashable, Sendable {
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
}

/// Apple TV paged reader, the Half Page zoom (John, 2026-12-02): instead of
/// a fixed magnification, zoom to half of one page at a time and step
/// through the halves with Down (back with Up), in reading order.
///
/// - Each page shows as its top half, then its bottom half. A two-page
///   spread is four steps (right-to-left manga: top right, bottom right,
///   top left, bottom left; left-to-right books the mirror), a single page
///   two (top, bottom).
/// - A page wider than tall (a scanned two-page spread shown whole) is
///   read as two columns, each top then bottom, so it is four steps too.
/// - Down on the last half turns the page and opens the next one on its
///   first half; Up on the first half goes back to the previous page's
///   last half. Reading on is one button.
/// - The two halves of a page overlap (John, 2026-12-08: "it's difficult
///   to see what i was reading"): each reaches `overlap` past the middle,
///   so the bottom of the top half shows again at the top of the next.
public enum HalfPageZoom {
    /// How much of a page's height the top and bottom halves share: an
    /// eighth, so each half is 9/16 of the page and about a fifth of every
    /// view repeats the one before.
    public static let overlap = 0.125

    /// The halves of a spread in reading order, in content coordinates.
    /// `frames` are the spread's page frames in screen order (left to
    /// right), as `SpreadGeometry.canvas` lays them out; `origin` is
    /// `SpreadCanvas.contentOrigin`.
    public static func regions(frames: [PageFrame], origin: (x: Double, y: Double),
                               direction: ReadingDirection) -> [ZoomRegion] {
        let ordered = direction == .rightToLeft ? Array(frames.reversed()) : frames
        var result: [ZoomRegion] = []
        for f in ordered where f.width > 0 && f.height > 0 {
            let x = f.x - origin.x, y = f.y - origin.y
            // A wide page reads as two columns, in reading order.
            var columns: [(x: Double, width: Double)]
            if f.width > f.height {
                let half = f.width / 2
                columns = [(x, half), (x + half, half)]
                if direction == .rightToLeft { columns.reverse() }
            } else {
                columns = [(x, f.width)]
            }
            let height = f.height * (1 + overlap) / 2
            for c in columns {
                result.append(ZoomRegion(x: c.x, y: y, width: c.width, height: height))
                result.append(ZoomRegion(x: c.x, y: y + f.height - height, width: c.width, height: height))
            }
        }
        return result
    }

    /// Zoom kept within what the reader supports.
    public static let zoomRange: ClosedRange<Double> = 1.25...4

    /// The view that shows `region` as large as fits the screen, centered on
    /// it (or as near as the content's edges allow).
    public static func viewport(for region: ZoomRegion, canvas: Extent, screen: Extent,
                                range: ClosedRange<Double> = zoomRange) -> PagedViewport {
        guard region.width > 0, region.height > 0, screen.width > 0, screen.height > 0 else {
            return PagedViewport()
        }
        let fit = min(screen.width / region.width, screen.height / region.height)
        let zoom = min(range.upperBound, max(range.lowerBound, fit))
        var v = PagedViewport(zoom: zoom)
        let t = v.travel(canvas: canvas, screen: screen)
        func position(_ mid: Double, _ travel: Double, _ screenLen: Double) -> Double {
            guard travel > 0 else { return 0.5 }
            return min(1, max(0, (mid * zoom - screenLen / 2) / travel))
        }
        v.x = position(region.midX, t.width, screen.width)
        v.y = position(region.midY, t.height, screen.height)
        return v
    }

    /// The region whose center is closest to the screen's center: where
    /// stepping carries on from after the view was dragged.
    public static func nearestIndex(to viewport: PagedViewport, regions: [ZoomRegion],
                                    canvas: Extent, screen: Extent) -> Int? {
        guard !regions.isEmpty, viewport.zoom > 0 else { return nil }
        let o = viewport.offset(canvas: canvas, screen: screen)
        let cx = (o.x + screen.width / 2) / viewport.zoom
        let cy = (o.y + screen.height / 2) / viewport.zoom
        var best = 0
        var bestDistance = Double.infinity
        for (i, r) in regions.enumerated() {
            let d = (r.midX - cx) * (r.midX - cx) + (r.midY - cy) * (r.midY - cy)
            if d < bestDistance - 0.0001 {
                best = i
                bestDistance = d
            }
        }
        return best
    }

    /// What a press of Up or Down does while zoomed to a half.
    public enum Step: Hashable, Sendable {
        /// Show this region of the same spread.
        case region(Int)
        /// Turn to the next spread and show its first half.
        case nextPage
        /// Turn to the previous spread and show its last half.
        case previousPage
    }

    /// Down steps forward, Up back; past either end the page turns.
    /// `index` is the half on screen; `count` how many the spread has.
    public static func step(down: Bool, from index: Int, count: Int) -> Step {
        guard count > 0 else { return down ? .nextPage : .previousPage }
        let i = min(count - 1, max(0, index))
        if down { return i + 1 < count ? .region(i + 1) : .nextPage }
        return i > 0 ? .region(i - 1) : .previousPage
    }
}

/// The zoom row's choices: a fixed magnification, or Half Page.
public enum ZoomChoice: Hashable, Sendable, Identifiable {
    case scale(Double)
    case halfPage

    public var id: String {
        switch self {
        case .scale(let z): return ReaderMenuOptions.zoomLabel(z).replacingOccurrences(of: "×", with: "x")
        case .halfPage: return "halfPage"
        }
    }

    public var title: String {
        switch self {
        case .scale(let z): return ReaderMenuOptions.zoomLabel(z)
        case .halfPage: return "Half Page"
        }
    }
}

public extension ReaderSettings {
    /// The zoom row's value. Half Page only counts on Apple TV; elsewhere
    /// the saved magnification shows.
    func zoomChoice(halfPageAvailable: Bool) -> ZoomChoice {
        halfPageAvailable && halfPageZoom ? .halfPage : .scale(zoomScale)
    }

    /// Settings with `choice` picked in the zoom row. Half Page keeps the
    /// magnification as it was, so iPhone and iPad (and older builds) still
    /// zoom to it.
    func with(zoomChoice choice: ZoomChoice) -> ReaderSettings {
        var s = self
        switch choice {
        case .scale(let z):
            s.zoomScale = z
            s.halfPageZoom = false
        case .halfPage:
            s.halfPageZoom = true
        }
        return s
    }
}
