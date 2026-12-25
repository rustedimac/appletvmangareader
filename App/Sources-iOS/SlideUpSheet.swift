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
    /// `selection`: the height it's at, to change it from code.
    /// `closeButton`: a ✕ on the Mac, unless it's a popover there or has its
    /// own way out.
    func slideUpSheet(_ detents: Set<PresentationDetent> = [.medium, .large],
                      selection: Binding<PresentationDetent>? = nil, closeButton: Bool = true) -> some View {
        modifier(SheetDetents(detents: detents, selection: selection))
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
            .modifier(SheetCloses(hasButton: closeButton))
    }
}

private struct SheetDetents: ViewModifier {
    let detents: Set<PresentationDetent>
    let selection: Binding<PresentationDetent>?

    func body(content: Content) -> some View {
        if let selection {
            content.presentationDetents(detents, selection: selection)
        } else {
            content.presentationDetents(detents)
        }
    }
}

/// Escape closes the sheet this is in, and on the Mac a ✕.
private struct SheetCloses: ViewModifier {
    let hasButton: Bool
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            #if targetEnvironment(macCatalyst)
            // The grabber can't be dragged there, and a click beside the
            // sheet does nothing.
            .overlay(alignment: .topTrailing) { if hasButton { ModalCloseButton { dismiss() }.padding(Space.s) } }
            #endif
            .closesOnEscape { dismiss() }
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
