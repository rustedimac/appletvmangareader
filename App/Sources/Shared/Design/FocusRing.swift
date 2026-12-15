import SwiftUI

/// Apple TV focus ring width: thick enough to read from the couch.
enum FocusRingMetrics {
    static let width: CGFloat = platformValue(tv: 4, touch: 3)
}

extension View {
    /// The violet focus ring (`AppColor.focus`) inside `shape` while
    /// `isFocused`. Apple TV covers and cards draw it on top of the system
    /// lift, so focus reads as the brand and not only as a bigger cover
    /// (John, 2026-12-04: "violet focus ring on Apple TV"). System buttons
    /// keep the system's focused platter; this is for artwork, where the
    /// card style alone shows no colour. Drawn inside the edge, so the
    /// card style's own clipping never cuts it.
    func focusRing<S: InsettableShape>(_ isFocused: Bool, in shape: S) -> some View {
        overlay {
            if isFocused {
                shape.strokeBorder(AppColor.focus, lineWidth: FocusRingMetrics.width)
                    .accessibilityHidden(true)
            }
        }
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    /// `focusRing(_:in:)` for the label of a `.card` button, which knows
    /// its focus only through the environment.
    func focusRing<S: InsettableShape>(in shape: S) -> some View {
        modifier(EnvironmentFocusRing(shape: shape))
    }
}

private struct EnvironmentFocusRing<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content.focusRing(isFocused, in: shape)
    }
}
