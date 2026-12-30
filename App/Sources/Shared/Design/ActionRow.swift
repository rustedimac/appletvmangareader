import SwiftUI

/// A row of action buttons outside a form: leading-aligned, `Space.l`
/// apart, primary first and destructive last. Wrap each button label in
/// `.actionButtonSizing()` so short labels aren't stubby and long ones
/// don't become bars.
struct ActionRow<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        HStack(spacing: Space.l) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvFocusSection()
    }
}

extension View {
    /// Keeps a text button's label between `Size.buttonMinWidth` and
    /// `Size.buttonMaxWidth`, on one line. Apply to the label, not the
    /// button, so the system platter grows with it.
    func actionButtonSizing() -> some View {
        lineLimit(1)
            // The Mac's has no platter: its words start at the page's edge.
            .frame(minWidth: Size.buttonMinWidth - 2 * Space.l, maxWidth: Size.buttonMaxWidth - 2 * Space.l, alignment: Platform.isMac ? .leading : .center)
            .hoverFill(past: Space.s)
    }

    /// Centers a lone control (a button under a row of posters, say) and
    /// makes the whole width around it a focus section. tvOS moves focus to
    /// the nearest item in the direction pressed, so without this a centered
    /// button is only reachable from the items directly above or below it.
    func centeredFocusRow() -> some View {
        frame(maxWidth: .infinity).tvFocusSection()
    }

    /// An empty or loading screen still needs something focused, or tvOS
    /// hands the Menu press to the tab bar, or out of the app, instead of
    /// going back. The message takes focus without looking like a button.
    /// Apple TV only: iPhone and iPad have no Menu button to lose.
    @ViewBuilder func emptyStateFocus() -> some View {
        #if os(tvOS)
        focusable().centeredFocusRow() // focus-ok: empty screen needs a focus target for Menu to go back; no highlight
        #else
        frame(maxWidth: .infinity)
        #endif
    }

    /// A section label on a custom (non-Form) page.
    func sectionLabelStyle() -> some View {
        font(.headline).foregroundStyle(.secondary)
    }
}
