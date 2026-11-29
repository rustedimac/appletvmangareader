import Foundation

/// Tells a swipe on the Siri Remote's touch surface from an arrow press
/// (a click on the edge of the surface, the click pad's ring, a game
/// controller's d-pad). tvOS reports both as the same move command; the
/// paged reader uses this so that (John, 2026-11-28):
///
/// - a swipe over a zoomed page only drags it with the finger, never also
///   jumping it a screen the other way, and
/// - bookmarks (Up) and page thumbnails (Down) come only from presses,
///   never from swipes.
///
/// Times are in seconds on any one clock (the app uses
/// `CACurrentMediaTime`).
public struct RemoteMoveSource: Hashable, Sendable {
    /// A move this soon after a touch on the surface came from it.
    public static let touchWindow: Double = 0.5
    /// A move this soon after an arrow press came from the press.
    public static let pressWindow: Double = 0.4

    public private(set) var lastTouch: Double = -.infinity
    public private(set) var lastArrowPress: Double = -.infinity

    public init() {}

    /// A finger touched or moved on the touch surface.
    public mutating func noteTouch(at time: Double) { lastTouch = time }
    /// An arrow was pressed.
    public mutating func noteArrowPress(at time: Double) { lastArrowPress = time }

    /// Whether a move command arriving at `time` came from a swipe: a
    /// finger was on the surface moments ago and no arrow was pressed.
    public func isSwipe(at time: Double) -> Bool {
        time - lastTouch < Self.touchWindow && time - lastArrowPress > Self.pressWindow
    }
}
