import SwiftUI
import MangaCore

// Swipe to close, the same in every reader: page and PDF readers and the
// book reader swipe down, the vertical reader swipes right
// (docs/CONTROLS.md, "Closing and going back"). John, 2026-12-04: only the
// page moved with the finger and the bars caught up after the release; the
// whole reader (page, bars, everything) moves and fades together instead.
//
// The reader's gesture reports how far the finger has pulled
// (`ReaderCloseDrag.pull`); the reader's root view draws it
// (`readerCloseDragEffect`), so the page, its backdrop and the bars move
// as one. The reader's cover has a clear presentation background, so the
// screen it was opened from shows through as it fades, like closing a
// photo in Photos. A swipe that closes slides the reader the rest of the
// way out and fades it to nothing, then closes it with no second
// animation.

/// How far a swipe to close has pulled the reader. One per reader, handed
/// down in the environment (`readerCloseDrag`).
@MainActor @Observable
final class ReaderCloseDrag {
    /// The finger's pull: `height` for a swipe down, `width` for a swipe
    /// right. Zero at rest.
    private(set) var offset: CGSize = .zero
    /// The reader is sliding out after a swipe that closes it.
    private(set) var isLeaving = false
    /// The reader's size, for `progress`.
    @ObservationIgnored var size: CGSize = .zero

    /// 0 at rest, 1 a full screen away.
    var progress: CGFloat {
        let down = size.height > 0 ? offset.height / size.height : 0
        let right = size.width > 0 ? offset.width / size.width : 0
        return min(1, max(0, max(down, right)))
    }

    /// Follows the finger (no animation). Only downward or rightward pulls
    /// move the reader; pass zero for the other axis.
    func pull(_ translation: CGSize) {
        guard !isLeaving else { return }
        let next = CGSize(width: max(0, translation.width), height: max(0, translation.height))
        if next != offset { offset = next }
    }

    /// The swipe didn't close: the reader springs back.
    func cancel() {
        guard !isLeaving, offset != .zero else { return }
        withAnimation(Self.settle) { offset = .zero }
    }

    /// The swipe closes: the reader carries on the way it was going, fades
    /// out, then `close` runs with animations off (the system's slide
    /// down would otherwise play on top).
    func finish(close: @escaping () -> Void) {
        guard !isLeaving else { return }
        isLeaving = true
        let sideways = offset.width > offset.height
        let target = sideways ? CGSize(width: max(size.width, offset.width), height: 0)
                              : CGSize(width: 0, height: max(size.height, offset.height))
        withAnimation(.easeIn(duration: Self.leaveDuration)) {
            offset = target
        } completion: {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { close() }
        }
    }

    /// Quick, no bounce, like a page that didn't turn.
    static let settle = Animation.spring(duration: 0.3, bounce: 0)
    static let leaveDuration = 0.2
}

extension EnvironmentValues {
    /// The open reader's swipe to close; nil outside a reader.
    @Entry var readerCloseDrag: ReaderCloseDrag? = nil
}

extension View {
    /// Moves, shrinks and fades this whole view with `drag`: the reader's
    /// root, so everything in it goes together. Also puts `drag` in the
    /// environment for the reader's gestures.
    func readerCloseDragEffect(_ drag: ReaderCloseDrag) -> some View {
        modifier(ReaderCloseDragEffect(drag: drag))
            .environment(\.readerCloseDrag, drag)
            // The screen the reader was opened from shows through as it
            // fades. At rest the reader's own backdrop covers it all.
            .presentationBackground(.clear)
    }
}

/// Its own view, so a moving finger redraws only this transform and not
/// the reader's whole body.
private struct ReaderCloseDragEffect: ViewModifier {
    let drag: ReaderCloseDrag
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let progress = drag.progress
        content
            .offset(drag.offset)
            // Shrinks to 85% about a third of the way (not with Reduce
            // Motion), fades to half a screen down, gone when it leaves.
            .scaleEffect(reduceMotion ? 1 : 1 - min(0.15, progress * 0.4))
            .opacity(drag.isLeaving ? 0 : 1 - min(0.5, Double(progress)))
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { drag.size = $0 }
    }
}

extension View {
    /// The book reader's swipe down: reports to the reader's
    /// `ReaderCloseDrag` (which moves the whole reader) and closes it when
    /// let go far enough down, or quickly, with the page reader's
    /// thresholds (MangaCore `ReaderTouch.swipeDownCloses`). A slanted or
    /// sideways swipe is left alone; taps still go through.
    func readerSwipeDownToClose(isEnabled: Bool = true, perform action: @escaping () -> Void) -> some View {
        modifier(ReaderSwipeDownToClose(isEnabled: isEnabled, action: action))
    }
}

private struct ReaderSwipeDownToClose: ViewModifier {
    let isEnabled: Bool
    let action: () -> Void
    @Environment(\.readerCloseDrag) private var closeDrag
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
            .simultaneousGesture(drag, including: isEnabled ? .all : .subviews)
            .onChange(of: isEnabled) { _, enabled in if !enabled { closeDrag?.cancel() } }
    }

    private var drag: some Gesture {
        // In the window: this view moves with the drag (see PagedReaderView).
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                let dx = Double(value.translation.width), dy = Double(value.translation.height)
                closeDrag?.pull(CGSize(width: 0, height: ReaderTouch.isCloseDrag(dx: dx, dy: dy)
                                           ? value.translation.height : 0))
            }
            .onEnded { value in
                if ReaderTouch.swipeDownCloses(dx: Double(value.translation.width),
                                               dy: Double(value.translation.height),
                                               velocity: Double(value.velocity.height),
                                               height: Double(height)) {
                    if let closeDrag { closeDrag.finish(close: action) } else { action() }
                } else {
                    closeDrag?.cancel()
                }
            }
    }
}
