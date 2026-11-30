import SwiftUI
import MangaCore

// How things close on iPhone, iPad and Mac (John, 2026-11-30: "every
// screen, a consistent close gesture"). The full table is in
// docs/CONTROLS.md, "Closing and going back". The rules:
//
// - Pushed pages: the system back button and the swipe from the left edge
//   (anywhere on the page on iOS 26). The app never hides the system back
//   button, so the swipe always works.
// - Slide-up sheets and panels: drag down, or tap outside
//   (`slideUpSheet()`, `TapOutsideToClose` in SlideUpSheet.swift).
// - Things over the page that aren't sheets (the enlarged cover, the book
//   reader): swipe down (`swipeDownToClose`). The page and vertical readers
//   have their own (PagedReaderView, WebtoonStripController).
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

    /// A swipe straight down moves the view with the finger, shrinking and
    /// fading it like the Photos viewer, and closes it when let go far
    /// enough down (or quickly), the same thresholds as the page reader
    /// (MangaCore `ReaderTouch.swipeDownCloses`). A slanted or sideways
    /// swipe is left alone. Taps still go through.
    func swipeDownToClose(isEnabled: Bool = true, perform action: @escaping () -> Void) -> some View {
        modifier(SwipeDownToClose(isEnabled: isEnabled, action: action))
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
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel("Close")
    }
}

private struct SwipeDownToClose: ViewModifier {
    let isEnabled: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var height: CGFloat = 0

    /// 0 at rest, 1 a full screen down.
    private var progress: CGFloat { height > 0 ? min(1, max(0, offset / height)) : 0 }
    /// Shrinks to 80% a full screen down (not with Reduce Motion).
    private var scale: CGFloat { reduceMotion ? 1 : 1 - progress * 0.2 }
    private var fade: Double { 1 - Double(progress) * 0.6 }

    func body(content: Content) -> some View {
        content
            .offset(y: offset)
            .scaleEffect(scale)
            .opacity(fade)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
            .simultaneousGesture(drag, including: isEnabled ? .all : .subviews)
            .onChange(of: isEnabled) { _, enabled in if !enabled { offset = 0 } }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let dx = Double(value.translation.width), dy = Double(value.translation.height)
                offset = ReaderTouch.isCloseDrag(dx: dx, dy: dy) ? value.translation.height : 0
            }
            .onEnded { value in
                if ReaderTouch.swipeDownCloses(dx: Double(value.translation.width),
                                               dy: Double(value.translation.height),
                                               velocity: Double(value.velocity.height),
                                               height: Double(height)) {
                    action()
                } else {
                    withAnimation(.spring(duration: 0.25)) { offset = 0 }
                }
            }
    }
}
