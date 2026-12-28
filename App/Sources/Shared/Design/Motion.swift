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

extension View {
    /// A spinner that waits 0.3 s on the Mac, where a page mostly has its
    /// content by then: it only blinked.
    @ViewBuilder func showsLateOnMac() -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(LateOnMac())
        #else
        self
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct LateOnMac: ViewModifier {
    @State private var isLate = false

    func body(content: Content) -> some View {
        content
            .opacity(isLate ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                isLate = true
            }
    }
}
#endif

/// `withAnimation`, or straight there with Reduce Motion on: for anything the
/// app moves itself (a scroll, a zoom that settles, rows that open).
@MainActor func withMotion(_ animation: Animation = .default, _ change: () -> Void) {
    withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : animation, change)
}
