import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The shape of the reader as it closes into the On Deck bar, a little like
/// the Mac's genie minimize (John, 2026-12-09: "I'd like the reader UI to
/// 'morph' into the on deck row a bit like a genie effect"). The app draws
/// a picture of the reader in thin horizontal strips; this says where each
/// strip goes at a given moment.
///
/// Two overlapping phases over `progress` 0...1:
/// - **Funnel** (0 to 0.45): the reader's sides bend in toward the bar,
///   along an S-curve from full width at the reader's top to the bar's
///   width at the bar's top, and its bottom edge comes up to the bar's
///   bottom.
/// - **Slide** (0.2 to 1): the top comes down to the bar's top, so the
///   page flows down through the funnel, narrowing as it goes.
///
/// While it moves the neck pinches in by up to `pinch` of the bar's width
/// (most at the middle, none at the ends), so a bar nearly as wide as the
/// screen (iPhone) still reads as squeezing in rather than a plain shrink.
/// At 1 every strip lies inside `target`.
public struct OnDeckGenie: Sendable, Equatable {
    /// Where the reader's picture is at the start (window coordinates).
    public var source: CGRect
    /// The On Deck bar (window coordinates).
    public var target: CGRect

    public static let funnelEnd = 0.45
    public static let slideStart = 0.2
    public static let pinch = 0.22

    public init(source: CGRect, target: CGRect) {
        self.source = source
        self.target = target
    }

    /// How far the sides have bent (0...1).
    public func funnel(_ progress: Double) -> Double {
        Self.smooth(progress / Self.funnelEnd)
    }

    /// How far the top has come down (0...1).
    public func slide(_ progress: Double) -> Double {
        Self.smooth((progress - Self.slideStart) / (1 - Self.slideStart))
    }

    /// Where the row `fraction` of the way down the picture (0 top, 1
    /// bottom) is drawn.
    public func y(ofRow fraction: Double, progress: Double) -> Double {
        let top = Self.mix(Double(source.minY), Double(target.minY), slide(progress))
        let bottom = Self.mix(Double(source.maxY), Double(target.maxY), funnel(progress))
        return Self.mix(top, bottom, fraction)
    }

    /// The left and right edge of the shape at height `y`.
    public func edges(atY y: Double, progress: Double) -> (left: Double, right: Double) {
        let span = Double(target.minY - source.minY)
        // A reader already pulled down past the bar's top: straight sides.
        let curve = span < 1 ? 1 : Self.smooth((y - Double(source.minY)) / span)
        let bend = curve * funnel(progress)
        let p = min(1, max(0, progress))
        let pinch = Self.pinch * Double(target.width) * sin(Double.pi * p)
        return (Self.mix(Double(source.minX), Double(target.minX) + pinch, bend),
                Self.mix(Double(source.maxX), Double(target.maxX) - pinch, bend))
    }

    /// Where a strip of the picture, rows `top` to `bottom` (fractions of
    /// its height), is drawn: its height from `y(ofRow:)`, its width from
    /// `edges(atY:)` at its middle.
    public func strip(from top: Double, to bottom: Double, progress: Double) -> CGRect {
        let y0 = y(ofRow: top, progress: progress)
        let y1 = y(ofRow: bottom, progress: progress)
        let sides = edges(atY: (y0 + y1) / 2, progress: progress)
        return CGRect(x: sides.left, y: y0, width: max(0, sides.right - sides.left), height: max(0, y1 - y0))
    }

    static func smooth(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        return x * x * (3 - 2 * x)
    }

    static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
}
