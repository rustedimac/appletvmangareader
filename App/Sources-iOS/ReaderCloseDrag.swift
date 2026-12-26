import SwiftUI
import MangaCore

// Swipe to close, the same in every reader: page and PDF readers and the
// book reader swipe down, the vertical reader swipes right
// (docs/CONTROLS.md, "Closing and going back"). John, 2026-12-04: only the
// page moved with the finger and the bars caught up after the release; the
// whole reader (page, bars, everything) moves and fades together instead.
//
// The reader's gesture reports how far the finger has pulled
// (`ReaderCloseDrag.pull`). John, 2026-12-20: only the page follows the
// finger; the bars and the page's background stay where they are and fade
// (the bars go as the pull starts, the background by a third of the screen
// down), the same for a flick or a slow drag. The page readers move their
// page with `readerCloseDragMoves`; the book reader, whose paper is its
// page, moves whole (`readerCloseDragEffect(moves: true)`). The reader's
// cover has a clear presentation background, so the screen it was opened
// from shows through. A swipe that closes either shrinks into the On Deck
// bar (`OnDeckZoom`) or slides the page the rest of the way out, then
// closes with no second animation.

/// How far a swipe to close has pulled the reader. One per reader, handed
/// down in the environment (`readerCloseDrag`).
@MainActor @Observable
final class ReaderCloseDrag {
    /// The finger's pull: `height` for a swipe down, `width` for a swipe
    /// right. Zero at rest.
    private(set) var offset: CGSize = .zero
    /// The reader is sliding out after a swipe that closes it.
    private(set) var isLeaving = false
    /// A pull is under way (or the reader is leaving): the bars step aside.
    /// Changes only as a pull starts and ends, so the reader's body doesn't
    /// redraw for every move of the finger.
    private(set) var isPulled = false
    /// The reader's size, for `progress`.
    @ObservationIgnored var size: CGSize = .zero
    /// Where the reader is laid out in the window, for `windowFrame`.
    @ObservationIgnored var frame: CGRect = .zero
    /// Whether closing now shrinks the reader back into the On Deck bar it
    /// came out of (`OnDeckZoom`): then a swipe that closes skips its slide
    /// off the screen, and the card back into the bar starts where the
    /// finger left the reader (`OnDeckZoom.closeFrom`). Set by the reader
    /// once its session exists.
    @ObservationIgnored var zoomsOnClose: (() -> Bool)?
    /// Closed by a swipe into the bar: no more pulls.
    private var zoomedHome = false

    /// 0 at rest, 1 a full screen away.
    var progress: CGFloat {
        // Read before the size checks: a view that first asks while the
        // reader isn't measured yet must still follow the pull. Else the
        // backdrop never faded (2026-12-21).
        let offset = offset
        let down = size.height > 0 ? offset.height / size.height : 0
        let right = size.width > 0 ? offset.width / size.width : 0
        return min(1, max(0, max(down, right)))
    }

    /// Follows the finger (no animation). Only downward or rightward pulls
    /// move the reader; pass zero for the other axis.
    func pull(_ translation: CGSize) {
        guard !isLeaving, !zoomedHome else { return }
        let next = CGSize(width: max(0, translation.width), height: max(0, translation.height))
        if next != offset { offset = next }
        if isPulled != (next != .zero) { isPulled = next != .zero }
    }

    /// The swipe didn't close: the reader springs back.
    func cancel() {
        guard !isLeaving, !zoomedHome, offset != .zero else { return }
        withAnimation(Self.settle) { offset = .zero }
        isPulled = false
    }

    /// The swipe closes: the page and bars carry on the way they were going
    /// until they're off the screen (John, 2026-12-06: it vanished once
    /// past the threshold), while the backdrop fades out; then `close`
    /// runs with animations off (the system's slide down would otherwise
    /// play on top).
    func finish(close: @escaping () -> Void) {
        guard !isLeaving, !zoomedHome else { return }
        // A reader over another cover slides off as usual: the card would
        // have nowhere to go. A bar not laid out yet (a first close) is
        // waited for (`OnDeckCloseHost`).
        if zoomsOnClose?() == true, OnDeckZoom.isOverTabs {
            // Into the On Deck bar from here (John, 2026-12-09): the card
            // takes the reader from where the finger left it, as Music's
            // player shrinks into its mini player from mid-swipe.
            zoomedHome = true
            OnDeckZoom.closeFrom = windowFrame()
            close()
            return
        }
        isLeaving = true
        let sideways = offset.width > offset.height
        // A screen and a bit past the finger, so the shrunken page's top
        // edge clears the bottom (or its left edge the right side) too.
        let target = sideways ? CGSize(width: size.width * 1.1 + offset.width * 0.1, height: 0)
                              : CGSize(width: 0, height: size.height * 1.1 + offset.height * 0.1)
        let travelled = sideways ? offset.width / max(1, size.width) : offset.height / max(1, size.height)
        // The rest of the way at about the pace the finger left it.
        let duration = Self.leaveDuration * Double(max(0.4, 1 - travelled))
        withAnimation(.easeOut(duration: duration)) {
            offset = target
        } completion: {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { close() }
        }
    }

    /// How small the reader is drawn at `progress`: 85% about a third of
    /// the way down, full size with Reduce Motion.
    static func scale(progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        reduceMotion ? 1 : 1 - min(0.15, progress * 0.4)
    }

    /// Where the page and bars are drawn now, for a reader filling `bounds`:
    /// offset by the pull, then scaled about the middle
    /// (`readerCloseDragEffect`).
    func visualFrame(in bounds: CGRect, reduceMotion: Bool) -> CGRect {
        let scale = Self.scale(progress: progress, reduceMotion: reduceMotion)
        let width = bounds.width * scale, height = bounds.height * scale
        return CGRect(x: bounds.midX - width / 2 + offset.width * scale,
                      y: bounds.midY - height / 2 + offset.height * scale,
                      width: width, height: height)
    }

    /// Where the whole window's picture of the reader is drawn now: the
    /// window moved by the pull and scaled about the reader's middle, as
    /// `readerCloseDragEffect` draws the reader. In window points.
    func windowFrame() -> CGRect {
        let scale = Self.scale(progress: progress, reduceMotion: false)
        let window = OnDeckZoom.windowSize
        let mid = CGPoint(x: frame.midX, y: frame.midY)
        return CGRect(x: mid.x - mid.x * scale + offset.width * scale,
                      y: mid.y - mid.y * scale + offset.height * scale,
                      width: window.width * scale, height: window.height * scale)
    }

    /// Quick, no bounce, like a page that didn't turn.
    static let settle = Animation.spring(duration: 0.3, bounce: 0)
    static let leaveDuration = 0.35
}

extension EnvironmentValues {
    /// The open reader's swipe to close; nil outside a reader.
    @Entry var readerCloseDrag: ReaderCloseDrag? = nil
}

extension View {
    /// The reader's root: puts `drag` in the environment for the reader's
    /// gestures and clears the cover's background, so the screen behind
    /// shows through. `backdrop` (the page's background colour) stays put
    /// and fades by a third of the screen down. With `moves` the whole view
    /// follows the finger and fades to half (the book reader: its paper is
    /// its page); else the page readers move only their page
    /// (`readerCloseDragMoves`).
    func readerCloseDragEffect(_ drag: ReaderCloseDrag, backdrop: Color? = nil, moves: Bool = false) -> some View {
        modifier(ReaderCloseDragEffect(drag: drag, backdrop: backdrop, moves: moves))
            .environment(\.readerCloseDrag, drag)
            // The screen the reader was opened from shows through as it
            // fades. At rest the reader's own backdrop covers it all.
            .presentationBackground(.clear)
    }

    /// The page readers' page: follows the finger, shrinking to 85% about a
    /// third of the way, and stays solid.
    func readerCloseDragMoves(_ drag: ReaderCloseDrag) -> some View {
        modifier(ReaderCloseDragMove(drag: drag))
    }
}

/// Its own view, so a moving finger redraws only this and not the reader's
/// whole body.
private struct ReaderCloseDragEffect: ViewModifier {
    let drag: ReaderCloseDrag
    let backdrop: Color?
    let moves: Bool

    func body(content: Content) -> some View {
        if moves {
            content
                .modifier(ReaderCloseDragMove(drag: drag))
                .opacity(1 - min(0.5, Double(drag.progress)))
        } else {
            content
                .background {
                    if let backdrop {
                        backdrop
                            .opacity(drag.isLeaving ? 0 : 1 - min(1, Double(drag.progress) * 3))
                            .ignoresSafeArea()
                    }
                }
        }
    }
}

/// Moves and shrinks the view with the pull, and reports its frame for
/// `windowFrame`.
private struct ReaderCloseDragMove: ViewModifier {
    let drag: ReaderCloseDrag
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            // Where it sits at rest (before the pull moves it).
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { drag.frame = $0 }
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { drag.size = $0 }
            .offset(drag.offset)
            .scaleEffect(ReaderCloseDrag.scale(progress: drag.progress, reduceMotion: reduceMotion))
    }
}

extension View {
    /// The book reader's swipe down: reports to the reader's
    /// `ReaderCloseDrag` (which moves the whole reader) and closes it when
    /// let go far enough down, or quickly, with the page reader's
    /// thresholds (MangaCore `ReaderTouch.swipeDownCloses`). A slanted or
    /// sideways swipe is left alone; taps still go through. With
    /// `brightness` (Slide for Brightness), a drag that starts up or down
    /// on a side edge sets the screen's brightness instead, as in the
    /// page reader (`ReaderTouch.pagedDrag`).
    func readerSwipeDownToClose(isEnabled: Bool = true, brightness: Bool = false,
                                perform action: @escaping () -> Void) -> some View {
        modifier(ReaderSwipeDownToClose(isEnabled: isEnabled, brightness: brightness, action: action))
    }
}

private struct ReaderSwipeDownToClose: ViewModifier {
    let isEnabled: Bool
    let brightness: Bool
    let action: () -> Void
    @Environment(\.readerCloseDrag) private var closeDrag
    @State private var size: CGSize = .zero
    /// The drag sets the brightness, decided at its first move. Gesture
    /// state, so a drag the system cancels ends the slide too.
    @GestureState private var slidingBrightness: Bool?
    /// The same decision, kept for `onEnded` (gesture state has reset by then).
    @State private var endsAsBrightness = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
            .simultaneousGesture(drag, including: isEnabled ? .all : .subviews)
            .onChange(of: isEnabled) { _, enabled in if !enabled { closeDrag?.cancel() } }
            .onChange(of: slidingBrightness) { old, new in
                if old == true, new == nil { ReaderScreenBrightness.shared.slideEnded() }
            }
    }

    private var drag: some Gesture {
        // In the window: this view moves with the drag (see PagedReaderView).
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($slidingBrightness) { value, state, _ in
                if state == nil { state = kind(value) == .brightness }
                if state == true {
                    ReaderScreenBrightness.shared.slide(dy: Double(value.translation.height), height: Double(size.height))
                }
            }
            .onChanged { value in
                endsAsBrightness = slidingBrightness == true
                guard !endsAsBrightness else { return }
                let dx = Double(value.translation.width), dy = Double(value.translation.height)
                closeDrag?.pull(CGSize(width: 0, height: ReaderTouch.isCloseDrag(dx: dx, dy: dy)
                                           ? value.translation.height : 0))
            }
            .onEnded { value in
                // A brightness slide never closes.
                if endsAsBrightness {
                    endsAsBrightness = false
                    closeDrag?.cancel()
                    return
                }
                if ReaderTouch.swipeDownCloses(dx: Double(value.translation.width),
                                               dy: Double(value.translation.height),
                                               velocity: Double(value.velocity.height),
                                               height: Double(size.height)) {
                    if let closeDrag { closeDrag.finish(close: action) } else { action() }
                } else {
                    closeDrag?.cancel()
                }
            }
    }

    private func kind(_ value: DragGesture.Value) -> ReaderTouch.PagedDrag {
        ReaderTouch.pagedDrag(dx: Double(value.translation.width), dy: Double(value.translation.height),
                              canPan: false, startX: Double(value.startLocation.x),
                              width: Double(size.width), brightness: brightness)
    }
}
