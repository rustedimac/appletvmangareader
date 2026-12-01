import SwiftUI

// One rule for every slide-up sheet and panel on iPhone and iPad (John,
// 2026-11-30): it opens from the bottom, can be dragged down by its grabber,
// and a tap anywhere outside it closes it, including on the page or grid
// behind it. That tap only closes the sheet: it never also turns the page,
// shows or hides the reader's bars, or opens what was under the finger.
//
// - System sheets (`.sheet`) use `slideUpSheet()`. Background interaction
//   stays off, so the system's dimming layer takes the outside tap and
//   closes the sheet.
// - Panels the app draws itself (the reader's Pages panel) put
//   `TapOutsideToClose` behind the panel.
// - Look Up keeps the page live under its sheet so another bubble can be
//   tapped; any other tap on the page closes it (`ReaderView.handleTap`).
//
// tools/check_sheets.py fails a sheet that sets detents without this.

extension View {
    /// A slide-up sheet: opens at half height (or `detents`), shows its
    /// grabber, and closes on a tap outside it.
    func slideUpSheet(_ detents: Set<PresentationDetent> = [.medium, .large]) -> some View {
        presentationDetents(detents)
            .presentationDragIndicator(.visible)
            // Off, so the dimming layer is there to take the outside tap.
            .presentationBackgroundInteraction(.disabled)
            // A swipe on the content scrolls it; only the grabber resizes
            // the sheet. With the default, the first swipe up grew the
            // reader options to full height and hid the page (John,
            // 2026-11-30).
            .presentationContentInteraction(.scrolls)
            // Escape on a keyboard or the Mac, where there's no drag
            // (CloseGestures.swift).
            .modifier(EscapeDismisses())
    }
}

/// Escape closes the sheet or cover this is in.
private struct EscapeDismisses: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.closesOnEscape { dismiss() }
    }
}

/// Goes behind a panel the app draws itself and covers the whole screen:
/// a tap anywhere it shows closes the panel and goes no further. VoiceOver
/// closes the panel with the escape gesture instead (the panel's own
/// `accessibilityAction(.escape)`), so this layer is hidden from it.
struct TapOutsideToClose: View {
    let action: () -> Void

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .onTapGesture(perform: action)
            .accessibilityHidden(true)
    }
}
