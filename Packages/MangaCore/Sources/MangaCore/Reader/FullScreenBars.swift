import Foundation

/// When the Mac reader's bars show in full screen (docs/MAC.md): they come with
/// the pointer, go when it rests or the page turns, and stay after a click
/// until the next one. Each event says whether to show them; nil leaves them.
public struct FullScreenBars: Sendable {
    /// The few points a hand moves while it clicks.
    public static let slop: Double = 6

    private var isPinned = false
    /// Where the pointer was when the bars last went.
    private var leftFrom: CGPoint

    public init(pointer: CGPoint) { leftFrom = pointer }

    public func pointerMoved(to point: CGPoint) -> Bool? {
        hypot(point.x - leftFrom.x, point.y - leftFrom.y) > Self.slop ? true : nil
    }

    /// The pointer rested for two seconds, or the page turned.
    public mutating func rested(at point: CGPoint, onBar: Bool) -> Bool? {
        guard !isPinned, !onBar else { return nil }
        leftFrom = point
        return false
    }

    public mutating func clicked(at point: CGPoint) -> Bool {
        isPinned.toggle()
        leftFrom = point
        return isPinned
    }
}
