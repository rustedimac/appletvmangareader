import Foundation

/// A zoom and pan in screen points: the picture is scaled by `zoom` about
/// its top-left, and `x`/`y` are where the screen's top-left falls inside
/// the scaled picture (negative along an axis where the picture is
/// narrower than the screen and centered). Unlike `PagedViewport` it can
/// sit past the picture's edges or outside the zoom limits, which is how a
/// pinch draws its rubber band.
public struct ZoomTransform: Hashable, Sendable {
    public var zoom: Double
    public var x: Double
    public var y: Double

    public init(zoom: Double, x: Double, y: Double) {
        self.zoom = zoom
        self.x = x
        self.y = y
    }

    /// The picture point (in unscaled picture points) under a screen point.
    public func picturePoint(atScreen sx: Double, _ sy: Double) -> (x: Double, y: Double) {
        let z = zoom > 0 ? zoom : 1
        return ((sx + x) / z, (sy + y) / z)
    }

    /// The same transform at another zoom, keeping the picture point under
    /// the screen point (sx, sy) where it is.
    public func rezoomed(to newZoom: Double, aroundScreen sx: Double, _ sy: Double) -> ZoomTransform {
        let p = picturePoint(atScreen: sx, sy)
        return ZoomTransform(zoom: newZoom, x: p.x * newZoom - sx, y: p.y * newZoom - sy)
    }

    /// Snapped to device pixels, for drawing.
    public func rounded(scale: Double) -> ZoomTransform {
        let s = max(1, scale)
        return ZoomTransform(zoom: zoom, x: (x * s).rounded() / s, y: (y * s).rounded() / s)
    }
}

public extension PagedViewport {
    /// This viewport as a transform in points (not snapped to pixels).
    func transform(canvas: Extent, screen: Extent) -> ZoomTransform {
        // Like `offset`, but not rounded, for smooth pinches.
        func axis(_ pos: Double, _ canvasLen: Double, _ screenLen: Double) -> Double {
            let len = canvasLen * zoom
            return len >= screenLen ? pos * (len - screenLen) : (len - screenLen) / 2
        }
        return ZoomTransform(zoom: zoom, x: axis(x, canvas.width, screen.width),
                             y: axis(y, canvas.height, screen.height))
    }

    /// The viewport nearest a transform: zoom held to 1...`maxZoom`, the
    /// position clamped to the picture's edges.
    init(_ t: ZoomTransform, canvas: Extent, screen: Extent, maxZoom: Double = ReaderTouch.maxZoom) {
        let z = min(maxZoom, max(1, t.zoom.isFinite ? t.zoom : 1))
        let travelW = max(0, canvas.width * z - screen.width)
        let travelH = max(0, canvas.height * z - screen.height)
        self.init(zoom: z,
                  x: travelW > 0 ? t.x / travelW : 0.5,
                  y: travelH > 0 ? t.y / travelH : 0.5)
    }
}

/// A two-finger pinch on a zoomable picture, like the Photos viewer:
///
/// - The zoom is anchored on the fingers: the picture point that was
///   between them when they went down stays between them.
/// - Moving both fingers pans at the same time.
/// - Past the zoom limits (1x and `maxZoom`) and past the picture's edges
///   it gives with a rubber band instead of stopping dead.
/// - When the fingers lift it settles: back to fit if let go just past it
///   (`ReaderTouch.settledPinchZoom`), back to `maxZoom` around the fingers
///   if pinched past it, then inside the edges.
///
/// The pinch keeps an unbanded ("raw") transform that follows the fingers
/// exactly; the band is applied only to what's drawn, so pulling back
/// from a limit retraces the same path. When a finger joins or leaves
/// (the fingers' midpoint jumps) call `rebased` so the picture doesn't jump.
public struct PinchZoom: Hashable, Sendable {
    /// The raw transform when the fingers went down (or the last rebase).
    public var start: ZoomTransform
    /// The fingers' midpoint then, in screen points.
    public var anchorX: Double
    public var anchorY: Double
    /// The recognizer's cumulative scale then.
    public var baseScale: Double
    public var maxZoom: Double

    public init(start: ZoomTransform, anchorX: Double, anchorY: Double, baseScale: Double = 1,
                maxZoom: Double = ReaderTouch.maxZoom) {
        self.start = start
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.baseScale = baseScale > 0 ? baseScale : 1
        self.maxZoom = maxZoom
    }

    /// How far past a zoom limit a pinch can stretch, in natural-log units:
    /// about 1.35x past the most zoom, and down to about 0.7x of fit.
    public static let zoomStretchIn = 0.3
    public static let zoomStretchOut = 0.35

    /// The transform that follows the fingers exactly: zoomed by how far
    /// they've spread, around the picture point first between them, which
    /// is now at their current midpoint.
    public func raw(scale: Double, x: Double, y: Double) -> ZoomTransform {
        let m = scale.isFinite && scale > 0 ? scale / baseScale : 1
        let p = start.picturePoint(atScreen: anchorX, anchorY)
        let z = start.zoom * m
        return ZoomTransform(zoom: z, x: p.x * z - x, y: p.y * z - y)
    }

    /// What's drawn for a raw transform: the zoom and the edges rubber-banded.
    /// `x`/`y` are the fingers' midpoint, which the zoom band keeps still.
    public func banded(_ raw: ZoomTransform, x: Double, y: Double,
                       canvas: Extent, screen: Extent) -> ZoomTransform {
        let z = Self.bandedZoom(raw.zoom, max: maxZoom)
        var t = raw.rezoomed(to: z, aroundScreen: x, y)
        t.x = Self.bandedOffset(t.x, canvasLen: canvas.width, screenLen: screen.width, zoom: z)
        t.y = Self.bandedOffset(t.y, canvasLen: canvas.height, screenLen: screen.height, zoom: z)
        return t
    }

    /// Restarts from the current raw transform at a new midpoint and
    /// recognizer scale, for when a finger joins or leaves (both can jump
    /// then). `oldScale`/`oldX`/`oldY` are from the last update before it.
    public func rebased(oldScale: Double, oldX: Double, oldY: Double,
                        newScale: Double, newX: Double, newY: Double) -> PinchZoom {
        // The picture stays where it is; the new midpoint becomes the
        // anchor, so `raw` at the new scale and midpoint is `current` again.
        let current = raw(scale: oldScale, x: oldX, y: oldY)
        return PinchZoom(start: current, anchorX: newX, anchorY: newY, baseScale: newScale, maxZoom: maxZoom)
    }

    /// Where the picture settles when the fingers lift, from what was drawn
    /// last and the fingers' last midpoint.
    public func settled(_ drawn: ZoomTransform, x: Double, y: Double,
                        canvas: Extent, screen: Extent) -> PagedViewport {
        let target = ReaderTouch.settledPinchZoom(drawn.zoom)
        let t = drawn.rezoomed(to: target, aroundScreen: x, y)
        return PagedViewport(t, canvas: canvas, screen: screen, maxZoom: maxZoom)
    }

    // MARK: Rubber band

    /// The zoom drawn for a raw zoom: unchanged inside 1...max, eased past
    /// either limit so it slows and stops a little beyond.
    public static func bandedZoom(_ zoom: Double, max maxZoom: Double) -> Double {
        guard zoom.isFinite, zoom > 0 else { return 1 }
        if zoom > maxZoom {
            return maxZoom * exp(ease(log(zoom / maxZoom), limit: zoomStretchIn))
        }
        if zoom < 1 {
            return exp(-ease(log(1 / zoom), limit: zoomStretchOut))
        }
        return zoom
    }

    /// Eases an overshoot toward `limit`: about 1:1 at first, never past it.
    static func ease(_ over: Double, limit: Double) -> Double {
        guard over > 0, limit > 0 else { return 0 }
        return limit * over / (over + limit)
    }

    /// One axis of the pan: free inside the picture's travel (or held at
    /// center when it's narrower than the screen), with a rubber band past
    /// that like a scroll view's (UIScrollView's 0.55 constant).
    public static func bandedOffset(_ offset: Double, canvasLen: Double, screenLen: Double, zoom: Double) -> Double {
        let len = canvasLen * zoom
        let lo: Double, hi: Double
        if len >= screenLen {
            lo = 0
            hi = len - screenLen
        } else {
            lo = (len - screenLen) / 2
            hi = lo
        }
        if offset < lo { return lo - rubber(lo - offset, dimension: screenLen) }
        if offset > hi { return hi + rubber(offset - hi, dimension: screenLen) }
        return offset
    }

    /// UIScrollView's rubber band: `(1 - 1 / (d * 0.55 / dim + 1)) * dim`.
    public static func rubber(_ distance: Double, dimension: Double) -> Double {
        guard distance > 0, dimension > 0 else { return 0 }
        return (1 - 1 / (distance * 0.55 / dimension + 1)) * dimension
    }
}
