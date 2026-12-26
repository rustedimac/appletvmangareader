import SwiftUI

extension AnyTransition {
    /// A panel sliding in from `edge` (reader options drawer, page scrubber,
    /// notices). With Reduce Motion on it fades in place instead, as Apple's
    /// HIG asks for movement that isn't essential (docs/DESIGN_GUIDE.md,
    /// "Motion").
    static func panelSlide(from edge: Edge, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }
}
