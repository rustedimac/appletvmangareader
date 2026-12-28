#if targetEnvironment(macCatalyst)
import SwiftUI

extension View {
    /// Arrows over a row of covers that runs on, while the pointer is there. On
    /// the row's scroll view. `step`: from one cover to the next; `middle`: of the
    /// covers' height, from the row's top.
    func macRowArrows(step: CGFloat, middle: CGFloat) -> some View { modifier(MacRowArrows(step: step, middle: middle)) }
}

private struct MacRowArrows: ViewModifier {
    let step: CGFloat
    let middle: CGFloat
    @State private var position = ScrollPosition(edge: .leading)
    @State private var row = Row()
    @State private var isPointedAt = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.contentMargin) private var contentMargin

    private struct Row: Equatable {
        var offset: CGFloat = 0
        var width: CGFloat = 0
        var content: CGFloat = 0
        var end: CGFloat { max(0, content - width) }
    }

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Row.self) {
                Row(offset: $0.contentOffset.x + $0.contentInsets.leading, width: $0.containerSize.width, content: $0.contentSize.width)
            } action: { row = $1 }
            // On to the window's edge, but not back under the sidebar, whose far
            // side it would show again. 8 pt for a selected cover's plate.
            .mask {
                Rectangle()
                    .padding(.leading, -Space.s)
                    .padding(.trailing, -contentMargin.value)
                    .padding(.vertical, -Space.s)
            }
            .overlay(alignment: .topLeading) { arrow(forward: false, shows: row.offset > 1) }
            .overlay(alignment: .topTrailing) { arrow(forward: true, shows: row.offset < row.end - 1) }
            .onHover { isPointedAt = $0 }
    }

    private static let size: CGFloat = 28

    private func arrow(forward: Bool, shows: Bool) -> some View {
        let isShown = isPointedAt && shows
        return Button { turn(forward) } label: {
            Image(panelName: forward ? "chevron.right" : "chevron.left") // row-ok: moves the row of covers
                .font(AppFont.ui(.body, weight: .semibold))
                .frame(width: Self.size, height: Self.size)
                .background(Color(uiColor: .systemBackground), in: Circle())
                .hoverFill(Circle())
                .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(forward ? "Next" : "Previous")
        .accessibilityHidden(true) // the row scrolls, and the arrow keys go through it
        .opacity(isShown ? 1 : 0)
        .allowsHitTesting(isShown)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isShown)
        // Half over the first or last cover's edge.
        .offset(x: forward ? Self.size / 2 : -Self.size / 2, y: middle - Self.size / 2)
    }

    /// On by the covers that fit, less one, to a cover's edge or the row's end.
    private func turn(_ forward: Bool) {
        let covers = max(1, ((row.width + 1) / step).rounded(.down) - 1)
        let at = (row.offset / step).rounded(forward ? .down : .up)
        let x = min(max(0, (at + (forward ? covers : -covers)) * step), row.end)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { position.scrollTo(x: x) }
    }
}
#endif
