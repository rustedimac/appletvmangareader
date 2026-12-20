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
    /// Where the reader is laid out in the window, for `windowFrame`.
    @ObservationIgnored var frame: CGRect = .zero
    /// Whether closing now shrinks the reader back into the On Deck bar it
    /// came out of (`OnDeckZoom`): then a swipe that closes skips its slide
    /// off the screen, and the card back into the bar starts where the
    /// finger left the reader (`OnDeckZoom.closeFrom`). Set by the reader
    /// once its session exists.
    @ObservationIgnored var zoomsOnClose: (() -> Bool)?
    /// Opened out of the On Deck bar: the reader moves as one card, its
    /// ground with it, over a dimmed screen (`readerCloseDragEffect`). Set
    /// with `zoomsOnClose`, before any pull.
    @ObservationIgnored var isCard = false
    /// Runs as a pull starts, with the reader still at rest: the reader
    /// keeps its picture for the next zoom out of the bar (`OnDeckZoom`).
    @ObservationIgnored var willPull: (() -> Void)?
    /// Closed by a swipe into the bar: no more pulls.
    private var zoomedHome = false

    /// 0 at rest, 1 a full screen away.
    var progress: CGFloat {
        let down = size.height > 0 ? offset.height / size.height : 0
        let right = size.width > 0 ? offset.width / size.width : 0
        return min(1, max(0, max(down, right)))
    }

    /// Follows the finger (no animation). Only downward or rightward pulls
    /// move the reader; pass zero for the other axis.
    func pull(_ translation: CGSize) {
        guard !isLeaving, !zoomedHome else { return }
        let next = CGSize(width: max(0, translation.width), height: max(0, translation.height))
        if offset == .zero, next != .zero { willPull?() }
        if next != offset { offset = next }
    }

    /// The swipe didn't close: the reader springs back.
    func cancel() {
        guard !isLeaving, !zoomedHome, offset != .zero else { return }
        withAnimation(Self.settle) { offset = .zero }
    }

    /// The swipe closes: the page and bars carry on the way they were going
    /// until they're off the screen (John, 2026-12-06: it vanished once
    /// past the threshold), while the backdrop fades out; then `close`
    /// runs with animations off (the system's slide down would otherwise
    /// play on top).
    func finish(close: @escaping () -> Void) {
        guard !isLeaving, !zoomedHome else { return }
        // A reader over another cover, or before any bar was laid out,
        // slides off as usual: the card would have nowhere to go.
        if zoomsOnClose?() == true, OnDeckZoom.canCloseIntoBar {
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
    /// Moves and shrinks this view with `drag`: the reader's page and
    /// bars together. `backdrop` (the reader's background colour) stays
    /// put and fades instead, so the screen the reader was opened from
    /// shows through (John, 2026-12-06: the black slid down too). Nil when
    /// the view carries its own ground (the book reader's paper), which
    /// then moves and fades with it. Also puts `drag` in the environment
    /// for the reader's gestures.
    func readerCloseDragEffect(_ drag: ReaderCloseDrag, backdrop: Color? = nil) -> some View {
        modifier(ReaderCloseDragEffect(drag: drag, backdrop: backdrop))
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
    let backdrop: Color?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let progress = drag.progress
        let isCard = drag.isCard
        content
            // Where it sits at rest (before the pull moves it).
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { drag.frame = $0 }
            .background {
                // Opened out of the On Deck bar: the ground moves with the
                // page, as one card (`isCard`).
                if isCard, let backdrop { backdrop.ignoresSafeArea() }
            }
            // The card's rounded corners, out to the window's edges;
            // otherwise nothing is cut.
            .clipShape(ReaderCardShape(radius: isCard ? OnDeckZoom.cardRadius * min(1, progress * 10) : 0,
                                       insets: maskInsets(isCard: isCard)))
            .offset(drag.offset)
            // Shrinks to 85% about a third of the way (not with Reduce
            // Motion). With its own ground it also fades to half a screen
            // down; over a backdrop the page stays solid and slides out.
            // As a card it stays solid.
            .scaleEffect(ReaderCloseDrag.scale(progress: progress, reduceMotion: reduceMotion))
            .opacity(isCard || backdrop != nil ? 1 : 1 - min(0.5, Double(progress)))
            .background {
                if isCard {
                    // The screen behind, dimmed under the card, lightening
                    // as it's pulled away.
                    Color.black
                        .opacity(progress > 0 ? OnDeckZoom.dimOpacity * (1 - min(1, Double(progress))) : 0)
                        .ignoresSafeArea()
                } else if let backdrop {
                    // Gone by half a screen down, and while leaving.
                    backdrop
                        .opacity(drag.isLeaving ? 0 : 1 - min(1, Double(progress) * 2))
                        .ignoresSafeArea()
                }
            }
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { drag.size = $0 }
    }

    /// The clip reaches the window's edges from the reader's laid-out frame
    /// (inside the safe area); not a card, it reaches far past them.
    private func maskInsets(isCard: Bool) -> EdgeInsets {
        guard isCard else { return EdgeInsets(top: -10_000, leading: -10_000, bottom: -10_000, trailing: -10_000) }
        let window = OnDeckZoom.windowSize, frame = drag.frame
        return EdgeInsets(top: -max(0, frame.minY), leading: -max(0, frame.minX),
                          bottom: -max(0, window.height - frame.maxY), trailing: -max(0, window.width - frame.maxX))
    }
}

/// A rounded rectangle grown past the view's frame by `insets` (negative
/// insets grow it).
private struct ReaderCardShape: Shape {
    var radius: CGFloat
    var insets: EdgeInsets

    func path(in rect: CGRect) -> Path {
        let grown = CGRect(x: rect.minX + insets.leading, y: rect.minY + insets.top,
                           width: rect.width - insets.leading - insets.trailing,
                           height: rect.height - insets.top - insets.bottom)
        // A plain rectangle at rest, the cheapest clip.
        return radius > 0 ? Path(roundedRect: grown, cornerRadius: radius, style: .continuous) : Path(grown)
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
