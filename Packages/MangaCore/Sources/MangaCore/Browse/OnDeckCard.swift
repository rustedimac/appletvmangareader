import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The reader opening out of the On Deck bar and closing back into it, as
/// Apple Music's player does with its mini player (John, 2026-12-13, with a
/// recording of Music as the reference). The reader is drawn as one rounded
/// card: at `progress` 0 it is the bar, at 1 the whole reader.
///
/// - The card's edges move from the bar's to the reader's; its sides a
///   little behind its top, so the card first rises out of the bar and
///   then widens (and on the way back narrows into the bar as it lands).
/// - Its corners go from the bar's (a capsule) to the screen's.
/// - The reader inside keeps its shape: scaled to the card's width and
///   pinned to the card's top, so the card shows the reader's top part
///   until it is tall enough to show all of it.
/// - The bar's own picture shows over the card near the bar and fades out
///   as the card grows (`barOpacity`).
public struct OnDeckCard: Sendable, Equatable {
    /// The whole reader (window coordinates).
    public var reader: CGRect
    /// The On Deck bar (window coordinates).
    public var bar: CGRect
    /// The screen's corner radius (the reader's corners when full).
    public var readerRadius: CGFloat

    public init(reader: CGRect, bar: CGRect, readerRadius: CGFloat) {
        self.reader = reader
        self.bar = bar
        self.readerRadius = readerRadius
    }

    /// How far behind the top the sides move (they follow `progress` to
    /// this power, so they stay near the bar's width early on).
    public static let sideLag = 1.6

    /// The card at `progress`.
    public func frame(_ progress: Double) -> CGRect {
        let p = Self.clamped(progress)
        let side = pow(p, Self.sideLag)
        let minX = Self.lerp(bar.minX, reader.minX, side)
        let maxX = Self.lerp(bar.maxX, reader.maxX, side)
        let minY = Self.lerp(bar.minY, reader.minY, p)
        let maxY = Self.lerp(bar.maxY, reader.maxY, p)
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    /// The card's corner radius at `progress`: the bar's half height (a
    /// capsule) to the screen's, never more than half the card's height.
    public func radius(_ progress: Double) -> CGFloat {
        let p = Self.clamped(progress)
        let r = Self.lerp(bar.height / 2, readerRadius, p)
        let card = frame(p)
        return min(r, min(card.width, card.height) / 2)
    }

    /// Where the whole reader is drawn at `progress`: scaled to the card's
    /// width, pinned to its top (the card clips it).
    public func content(_ progress: Double) -> CGRect {
        let card = frame(progress)
        guard reader.width > 0 else { return card }
        let scale = card.width / reader.width
        return CGRect(x: card.minX, y: card.minY, width: card.width, height: reader.height * scale)
    }

    /// The reader's scale at `progress` (1 when full).
    public func scale(_ progress: Double) -> CGFloat {
        reader.width > 0 ? frame(progress).width / reader.width : 1
    }

    /// The bar over the card: all of it until a tenth of the way (on the way
    /// back it is whole while the card's last stretch, already empty,
    /// lands), gone by half way.
    public static func barOpacity(_ progress: Double) -> Double {
        1 - smooth((clamped(progress) - barFadeStart) / (barFadeEnd - barFadeStart))
    }

    public static let barFadeStart = 0.1

    /// The reader in the card: none until a quarter of the way, all of it
    /// from just past half way. Gone while the card is still well above
    /// the bar's size, so no squeezed ghost of the reader's top bar sits
    /// over the bar as it lands; the bar fades in over the same stretch.
    public static func readerOpacity(_ progress: Double) -> Double {
        smooth((clamped(progress) - readerFadeStart) / (readerFadeEnd - readerFadeStart))
    }

    public static let readerFadeStart = 0.25
    public static let readerFadeEnd = 0.55

    /// The motion's curve: a spring from 0 to 1 that settles with a hint of
    /// overshoot, as Music's player does (`response` seconds a swing,
    /// `damping` 1 for none). `t` in seconds.
    public static func spring(_ t: Double, response: Double = springResponse,
                              damping: Double = springDamping) -> Double {
        guard t > 0 else { return 0 }
        let omega = 2 * Double.pi / response
        if damping >= 1 {
            return 1 - exp(-omega * t) * (1 + omega * t)
        }
        let decay = damping * omega
        let swing = omega * (1 - damping * damping).squareRoot()
        return 1 - exp(-decay * t) * (cos(swing * t) + decay / swing * sin(swing * t))
    }

    public static let springResponse = 0.7
    public static let springDamping = 0.88
    /// When the spring has settled (within a hair of 1).
    public static let springLength = 1.2

    public static let barFadeEnd = 0.5

    static func clamped(_ value: Double) -> Double { min(max(value, 0), 1) }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        a + (b - a) * CGFloat(t)
    }

    /// Smoothstep on 0...1.
    static func smooth(_ t: Double) -> Double {
        let x = clamped(t)
        return x * x * (3 - 2 * x)
    }
}
