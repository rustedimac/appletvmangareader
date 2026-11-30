import Foundation

/// Where ink lives: page units. The whole, uncropped page is
/// `PageInk.unitsWide` units wide and as tall as its shape needs, whatever
/// the screen, zoom, fit, crop or page layout (docs/ANNOTATIONS.md). Ink is
/// saved in these units, so it stays on the same spot of the artwork
/// everywhere, and its line widths scale with the page.
public enum PageInk {
    /// The width of every page's ink canvas.
    public static let unitsWide: Double = 1000

    /// The ink canvas for a page of this shape.
    public static func canvas(for page: PageSize) -> Extent {
        guard page.width > 0, page.height > 0 else { return Extent(width: unitsWide, height: unitsWide) }
        return Extent(width: unitsWide, height: unitsWide * page.height / page.width)
    }
}

/// How one page's ink canvas sits over the frame the reader gives that page.
///
/// The frame shows the page after Crop Borders and, for a split wide page,
/// one half of it. The ink canvas always covers the whole uncropped page,
/// so it is usually bigger than the frame and starts above and to the left
/// of it; the reader clips it to the frame.
public struct InkPlacement: Hashable, Sendable {
    /// Screen points per page unit.
    public var scale: Double
    /// The canvas's top-left corner, in points from the frame's top-left
    /// (zero or negative).
    public var originX: Double
    public var originY: Double
    /// The whole canvas in points.
    public var width: Double
    public var height: Double

    /// - Parameters:
    ///   - frame: the size the page (or half) is drawn at, in points.
    ///   - crop: margins trimmed from what the frame shows, as fractions of
    ///     it before trimming (for a split page, fractions of the half).
    ///   - half: which half the frame shows, for a split wide page.
    public init(frame: Extent, crop: CropInsets = .zero, half: PageHalf? = nil) {
        let uncroppedWidth = frame.width / crop.visibleWidth
        let uncroppedHeight = frame.height / crop.visibleHeight
        width = uncroppedWidth * (half == nil ? 1 : 2)
        height = uncroppedHeight
        scale = width / PageInk.unitsWide
        originX = -crop.left * uncroppedWidth - (half == .right ? uncroppedWidth : 0)
        originY = -crop.top * uncroppedHeight
    }

    /// The canvas in page units.
    public var canvas: Extent {
        Extent(width: PageInk.unitsWide, height: scale > 0 ? height / scale : PageInk.unitsWide)
    }

    /// A point in the frame (points) as page units.
    public func units(x: Double, y: Double) -> (x: Double, y: Double) {
        guard scale > 0 else { return (0, 0) }
        return ((x - originX) / scale, (y - originY) / scale)
    }

    /// A page-unit point as points in the frame.
    public func points(x: Double, y: Double) -> (x: Double, y: Double) {
        (x * scale + originX, y * scale + originY)
    }

    /// The part of the canvas the frame shows, in page units.
    public func visibleUnits(frame: Extent) -> PageFrame {
        let origin = units(x: 0, y: 0)
        guard scale > 0 else { return PageFrame(x: 0, y: 0, width: 0, height: 0) }
        return PageFrame(x: origin.x, y: origin.y, width: frame.width / scale, height: frame.height / scale)
    }
}
