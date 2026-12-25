import SwiftUI
import MangaCore

// Swipe to close, the same in every reader: page and PDF readers and the
// book reader swipe down, the vertical reader swipes right
// (docs/CONTROLS.md, "Closing and going back"). The whole reader comes
// along as one card with the screen's own corners (`ReaderCard`; John,
// 2026-12-21), then goes into the On Deck bar or off the screen.

/// Takes the open reader off the screen: with the finger, or by its Close.
/// One per reader, handed down in the environment (`readerCloseDrag`).
@MainActor @Observable
final class ReaderCloseDrag {
    /// The card stands in for the reader, which is hidden meanwhile.
    private(set) var isPulled = false

    /// What the card shows of the reader and where it goes. Set by the
    /// reader once its session exists.
    struct Reader {
        let series: SeriesSummary
        let model: AppModel
        /// The page's color.
        let ground: () -> UIColor
        /// Whether closing now leaves the series On Deck.
        let goesOnDeck: () -> Bool
    }

    @ObservationIgnored var reader: Reader? {
        // Downloads the cover now, so a series' first close has it.
        didSet {
            if let reader, let url = reader.series.coverURL, let server = reader.model.client(for: reader.series.ref) {
                ImagePipeline.shared.prefetch([url], server: server)
            }
        }
    }
    /// Where the page is drawn in the window; nil for text and strips.
    @ObservationIgnored var pageFrame: () -> CGRect? = { nil }
    @ObservationIgnored private var card: ReaderCard?
    /// The finger's translation when it took the card; nil with no finger on
    /// it. The card starts from where the
    /// page is, not from where the finger is by the time it counts as a drag.
    @ObservationIgnored private var start: CGSize?
    @ObservationIgnored private var velocity = CGVector.zero
    @ObservationIgnored private var isClosing = false

    /// Follows the finger down or right; pass zero for the other axis.
    func pull(_ translation: CGSize) {
        guard !isClosing else { return }
        if card == nil {
            guard translation != .zero else { return }
            pickUp()
            start = translation
        }
        guard let card, let start else { return } // no start: on its way back
        card.follow(CGSize(width: max(0, translation.width - start.width),
                           height: max(0, translation.height - start.height)))
    }

    /// The swipe didn't close: the reader springs back.
    func cancel() {
        guard !isClosing, start != nil else { return }
        start = nil
        card?.putBack { [weak self] in
            self?.card = nil
            self?.isPulled = false
        }
    }

    /// The swipe closes, at the finger's speed (points a second).
    func finish(velocity: CGVector, close: () -> Void) {
        self.velocity = CGVector(dx: min(max(velocity.dx, 0), 3200), dy: min(max(velocity.dy, 0), 3200))
        close()
    }

    /// Takes the reader off the screen, then runs `action`, which saves it
    /// and dismisses its cover. The card is on its way by then, so whatever
    /// `action` does can't hold it up.
    func close(_ action: @escaping () -> Void) {
        guard !isClosing else { return }
        // The Mac: the window goes, not a card in it.
        guard !Platform.isMac else { return action() }
        // One still opening came out of the bar, also before its chapter has loaded.
        let onDeck = (reader?.goesOnDeck() == true || ReaderCard.opening != nil) && !UIAccessibility.isReduceMotionEnabled
        let bar = onDeck ? OnDeckZoom.landing : nil
        // Reduce Motion and no finger on it: the system's own slide.
        guard card != nil || !UIAccessibility.isReduceMotionEnabled else { return action() }
        isClosing = true
        OnDeckZoom.afterTestPause { [self] in
            if card == nil { pickUp() }
            guard let card, let reader else { return action() }
            if let bar { card.land(on: bar, velocity: velocity) } else { card.leave(velocity: velocity) }
            DispatchQueue.main.async {
                OnDeckZoom.instantly(action)
                // On deck now, with the line the bar shows.
                if let bar, let entry = reader.model.onDeckEntry {
                    card.show(entry, in: bar)
                    card.fadeRowIn()
                    card.keepPicture(for: entry)
                }
            }
        }
    }

    private func pickUp() {
        guard let reader, let card = ReaderCard.turnAround() ?? ReaderCard(pickingUp: pageFrame(), ground: reader.ground())
        else { return }
        card.loadCover(of: reader.series, model: reader.model)
        card.onTouch = { [weak self] in self?.cancel() }
        self.card = card
        isPulled = true
    }
}

extension EnvironmentValues {
    /// The open reader's swipe to close; nil outside a reader.
    @Entry var readerCloseDrag: ReaderCloseDrag? = nil
}

extension View {
    /// The reader's root: puts `drag` in the environment for the reader's
    /// gestures, and hides the reader while its card is up. The cover's
    /// background is clear, so the screen it was opened from shows behind.
    func readerCloseDragEffect(_ drag: ReaderCloseDrag) -> some View {
        modifier(ReaderCloseDragEffect(drag: drag))
            .environment(\.readerCloseDrag, drag)
            .presentationBackground(.clear)
    }
}

/// Its own view, so a swipe redraws only this and not the reader's body.
private struct ReaderCloseDragEffect: ViewModifier {
    let drag: ReaderCloseDrag

    func body(content: Content) -> some View {
        content.opacity(drag.isPulled ? 0 : 1)
    }
}

extension View {
    /// The book reader's swipe down: reports to the reader's
    /// `ReaderCloseDrag` (the whole reader comes along as a card) and closes it when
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
                // A drag the system cancels never reaches `onEnded`, and the
                // hidden reader gets no more touches to put it right. After
                // `onEnded`, which has closed or cancelled, this does nothing.
                if old != nil, new == nil { DispatchQueue.main.async { closeDrag?.cancel() } }
            }
    }

    private var drag: some Gesture {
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
                if closeDrag?.isPulled == true || ReaderTouch.isCloseDrag(dx: dx, dy: dy) {
                    closeDrag?.pull(CGSize(width: 0, height: value.translation.height))
                }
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
                    if let closeDrag { closeDrag.finish(velocity: CGVector(dx: 0, dy: value.velocity.height), close: action) } else { action() }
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
