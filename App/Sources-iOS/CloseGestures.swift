import SwiftUI
import MangaCore

// How things close on iPhone, iPad and Mac (John, 2026-11-30: "every
// screen, a consistent close gesture"). The full table is in
// docs/CONTROLS.md, "Closing and going back". The rules:
//
// - Pushed pages: the system back button and the swipe from the left edge
//   (anywhere on the page on iOS 26). The app never hides the system back
//   button, so the swipe always works, except while picking items with
//   Select (MultiSelectBars.swift), where Done is the way out.
// - Slide-up sheets and panels: drag down, or tap outside
//   (`slideUpSheet()`, `TapOutsideToClose` in SlideUpSheet.swift).
// - Things over the page that aren't sheets: swipe down. The readers move
//   whole, bars included (ReaderCloseDrag.swift: page, PDF and book readers
//   swipe down, the vertical reader swipes right); the enlarged cover has
//   its own (CoverViewer).
// - Full-screen covers that aren't readers: a close button, top leading,
//   where the system puts Cancel (`modalCloseButton`).
// - Everything that closes also closes with Escape on a keyboard and on the
//   Mac (`closesOnEscape`), where there's no swipe.

extension View {
    /// Escape (a hardware keyboard on iPhone or iPad, or the Mac) runs
    /// `action` while this view is on screen. The frontmost one wins, so a
    /// sheet's Escape closes the sheet and not the page under it.
    func closesOnEscape(_ action: @escaping () -> Void) -> some View {
        background {
            Button("Close", action: action)
                .keyboardShortcut(.cancelAction)
                // Invisible and out of VoiceOver's way (VoiceOver has the
                // escape gesture); `.hidden()` would also drop the shortcut.
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    /// A round close button (✕) at the top leading corner, for a full-screen
    /// cover that has no other way out on a touch screen, plus Escape.
    /// `identifier` names it for UI tests.
    func modalCloseButton(identifier: String, perform action: @escaping () -> Void) -> some View {
        overlay(alignment: .topLeading) {
            ModalCloseButton(action: action)
                .accessibilityIdentifier(identifier)
                .padding(.leading, Space.m)
                .padding(.top, Space.s)
        }
        .closesOnEscape(action)
    }
}

/// The ✕ of `modalCloseButton`, also usable as a toolbar item.
struct ModalCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(panelName: "xmark")
                .font(AppFont.ui(.body, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel("Close")
    }
}
