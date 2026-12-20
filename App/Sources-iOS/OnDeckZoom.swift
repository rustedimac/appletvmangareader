import SwiftUI
import UIKit
import MangaCore

/// The reader opening out of the On Deck bar and closing back into it, as
/// Music's player opens out of its mini player (John, 2026-12-14 and
/// 2026-12-15, with a recording of Music as the reference). See
/// docs/ON_DECK.md.
///
/// Built by hand (`OnDeckZoomCover`), because Apple's zoom transition only
/// scales a flat picture of the reader: Music's player is one card that
/// grows out of the mini player while its parts move on their own. The
/// reader's cover is put up with no animation and a clear background, and
/// over the screen behind it one progress (0 at the bar, 1 full screen)
/// draws, in step:
///
/// - **The card:** grows from the bar's capsule to the whole window, in the
///   reader's page color, its corners rounding up to a screen's curve and
///   flattening as it lands. The screen behind dims.
/// - **The cover:** flies from the bar's thumbnail to the middle of the
///   screen, one picture the whole way.
/// - **The bar's own row:** a picture of it rides the card's top edge and
///   fades out in the first quarter.
/// - **The reader** fades in over the card once the card is full and the
///   reader shows its page (`readerShowedPage`), so its bars never ride up
///   mid-screen.
///
/// Closing (`OnDeckCloseHost`, the same however the reader was opened):
/// the reader dissolves where it is while a frosted card, the cover
/// dissolving in on it, shrinks from the reader's frame (after a swipe,
/// where the finger let it go, `closeFrom`) into the bar. Reduce Motion
/// keeps the usual slide; a series that asks for the PIN opens with it.
@MainActor
enum OnDeckZoom {
    /// The id of the iPad bar on the menu's row.
    static let padSource = "onDeck.pad"

    /// The id of one tab's bar: on iPhone each tab draws its own bar, so
    /// each needs its own.
    static func source(tab: String) -> String { "onDeck.tab.\(tab)" }

    // MARK: The bar

    /// Where each bar is in the window, by id, as last laid out.
    static var barFrames: [String: CGRect] = [:]

    /// The bar laid out last: the one on screen now (each iPhone tab's bar
    /// sits in the same place). A reader opened anywhere else closes into it.
    static var lastBar: CGRect?
    /// The window's size when `lastBar` was laid out: after a rotation
    /// under the reader the bar has moved, and the reader slides away as usual.
    private static var lastBarWindow: CGSize = .zero

    /// Records where bar `source` is now.
    static func barMoved(_ source: String, to frame: CGRect) {
        barFrames[source] = frame
        lastBar = frame
        lastBarWindow = windowSize
    }

    /// A picture of the tapped bar, taken as it opens: the card's first
    /// frame, and its row riding the card's top edge.
    static var barPicture: UIImage?

    /// Pictures the bar `source` as it is on screen now.
    static func keepBarPicture(_ source: String) {
        barPicture = nil
        guard let window = keyWindow, let frame = barFrames[source], frame.width > 0, frame.height > 0 else { return }
        let format = UIGraphicsImageRendererFormat(for: window.traitCollection)
        barPicture = UIGraphicsImageRenderer(bounds: frame, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
    }

    /// The cover's place inside a bar laid out in `bar`, as `OnDeckBar`
    /// draws it.
    static func thumbnailFrame(in bar: CGRect) -> CGRect {
        let height = bar.height - 2 * OnDeckMetrics.coverMargin
        return CGRect(x: bar.minX + OnDeckMetrics.coverInset(barHeight: bar.height),
                      y: bar.minY + OnDeckMetrics.coverMargin,
                      width: height * OnDeckMetrics.coverAspect, height: height)
    }

    /// The cover's place at full screen: in the middle, at most 60% of the
    /// width and 45% of the height.
    static func bigCoverFrame(in window: CGRect) -> CGRect {
        let width = max(0, min(window.width * 0.6, window.height * 0.45 * OnDeckMetrics.coverAspect, 360))
        let height = width / OnDeckMetrics.coverAspect
        return CGRect(x: window.midX - width / 2, y: window.midY - height / 2, width: width, height: height)
    }

    /// Where a swipe to close left the reader's picture, in window points
    /// (`ReaderCloseDrag.windowFrame`): the close starts there. Taken once.
    static var closeFrom: CGRect?

    // MARK: Look

    /// The card's corners mid-way and while a swipe pulls it: about a
    /// screen's own curve, as Music's card.
    static let cardRadius: CGFloat = 44
    /// How dark the screen behind gets under the full-size card.
    static let dimOpacity: Double = 0.4

    // MARK: Timing

    /// Out of the bar: about as long as Music's (0.45 s to full screen).
    static var openAnimation: Animation { .spring(duration: 0.45 * timeScale, bounce: 0.12) }
    /// Back into the bar: a touch quicker, no bounce.
    static var closeAnimation: Animation { .spring(duration: 0.4 * timeScale, bounce: 0) }
    /// The reader and the cover dissolving into each other, both ways:
    /// soft but quick (John, 2026-12-20: the swap was abrupt).
    static var dissolveAnimation: Animation { .easeInOut(duration: 0.28 * timeScale) }

    /// UI tests only (`-slowOnDeckZoom`): the card's motion runs ten times
    /// slower, so screenshots catch its frames (`OnDeckZoomUITests`).
    static var timeScale: Double { isSlowedForTests ? 10 : 1 }

    private static var isSlowedForTests: Bool {
        UITestingSeed.isUITesting && UITestingSeed.arguments.contains("-slowOnDeckZoom")
    }

    /// Opens or closes now, or, under `-slowOnDeckZoom`, a second and a half
    /// after the tap: a UI test's tap waits for the app's animations to
    /// end, so the motion starts after the tap returns and its frames can be
    /// kept as screenshots.
    static func afterTestPause(_ action: @escaping () -> Void) {
        guard isSlowedForTests else { return action() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: action)
    }

    /// The key window's size: the reader's cover fills it.
    static var windowSize: CGSize { keyWindow?.bounds.size ?? .zero }

    /// The key window. With two iPad windows side by side, the one last
    /// tapped: the one whose bar was tapped or whose reader is closing.
    static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
    }

    /// Whether the topmost presented screen sits right over the tabs (the
    /// On Deck bar shows behind it), not over another cover such as a
    /// series page opened from a link.
    static var isOverTabs: Bool {
        guard let above = keyWindow?.rootViewController?.presentedViewController?.presentedViewController
        else { return true }
        // A sheet or popover over the reader is fine; another full cover isn't.
        return above.modalPresentationStyle != .fullScreen && above.modalPresentationStyle != .overFullScreen
    }

    /// Whether a closing reader can shrink into a bar now: it sits right
    /// over the tabs and a bar has been laid out. Else the usual slide.
    static var canCloseIntoBar: Bool { isOverTabs && lastBar != nil && lastBarWindow == windowSize }

}


/// The reader's cover when it opens out of the On Deck bar (`OnDeckZoom`):
/// the card over the screen behind, then the reader dissolving in over it.
/// Closing is `OnDeckCloseHost`'s, as for any reader.
struct OnDeckZoomCover: View {
    let route: DeepLinkRoute
    let entry: OnDeckEntry
    let source: String

    /// 0 at the bar, 1 full screen.
    @State private var progress: CGFloat = 0
    /// The card is full screen.
    @State private var opened = false
    /// The reader shows its page (or can't).
    @State private var pageShown = false
    /// The reader is showing over the card.
    @State private var readerShown = false
    /// The card is gone from under the reader (it would show through the
    /// reader's swipe to close).
    @State private var cardGone = false
    /// Taken as it opened.
    @State private var barPicture = OnDeckZoom.barPicture

    var body: some View {
        ZStack {
            if !cardGone {
                GeometryReader { proxy in
                    let window = CGRect(origin: .zero, size: proxy.size)
                    let bar = OnDeckZoom.barFrames[source] ?? Self.fallbackBar(in: window)
                    OnDeckCard(progress: progress, bar: bar, top: window, window: window,
                               barPicture: barPicture, closing: false, entry: entry)
                }
                .ignoresSafeArea()
                // Light or dark as the reader will be (the reader sets this
                // where it's presented, so the cover has to as well).
                .readerKnowsAppLook()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            DeepLinkView(link: route.link)
                .environment(\.readerShowedPage, {
                    pageShown = true
                    reveal()
                })
                .opacity(readerShown ? 1 : 0)
                .allowsHitTesting(readerShown)
        }
        .presentationBackground(.clear)
        .onAppear {
            withAnimation(OnDeckZoom.openAnimation) {
                progress = 1
            } completion: {
                opened = true
                reveal()
            }
        }
        // Never stays a card: a reader that never reports in shows anyway.
        .task {
            try? await Task.sleep(for: .seconds(4 * OnDeckZoom.timeScale))
            pageShown = true
            reveal()
        }
    }

    /// The cover dissolves into the reader once the card is full and the
    /// page is up.
    private func reveal() {
        guard opened, pageShown, !readerShown else { return }
        withAnimation(OnDeckZoom.dissolveAnimation) {
            readerShown = true
        } completion: {
            cardGone = true
        }
    }

    /// No bar measured (shouldn't happen): a bar's size at the bottom.
    private static func fallbackBar(in window: CGRect) -> CGRect {
        CGRect(x: window.minX + OnDeckMetrics.phoneSideInset, y: window.maxY - 140,
               width: window.width - 2 * OnDeckMetrics.phoneSideInset, height: OnDeckMetrics.phoneHeight)
    }
}

/// The card between the bar and the reader, drawn at `progress` (0 at the
/// bar, 1 at `top`). Animatable, so one spring moves all of it in step;
/// `coverShown` dissolves the cover in on its own, quicker clock.
private struct OnDeckCard: View, Animatable {
    var progress: CGFloat
    let bar: CGRect
    let top: CGRect
    let window: CGRect
    /// The bar's row, riding the card's top edge (opening only).
    let barPicture: UIImage?
    /// Shrinking into the bar: a frosted card over the reader dissolving
    /// away, no dimming.
    let closing: Bool
    let entry: OnDeckEntry
    /// How much the cover shows (closing: 0 to 1 as the reader dissolves).
    var coverShown: CGFloat = 1

    @Environment(AppModel.self) private var model
    @Environment(\.appIsDark) private var appIsDark

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, coverShown) }
        set { progress = newValue.first; coverShown = newValue.second }
    }

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        ZStack(alignment: .topLeading) {
            if !closing {
                // The screen behind dims as the card grows.
                Color.black
                    .opacity(OnDeckZoom.dimOpacity * Double(clamped))
                    .frame(width: window.width, height: window.height)
            }
            card(clamped: clamped)
            cover(clamped: clamped)
        }
        .frame(width: window.width, height: window.height, alignment: .topLeading)
    }

    /// The card, from the bar's frame to `top`.
    private func card(clamped: CGFloat) -> some View {
        let frame = Self.mix(bar, top, progress)
        let width = max(0, frame.width), height = max(0, frame.height)
        return ZStack(alignment: .topLeading) {
            if closing {
                // Clear over the reader as it dissolves, frosted like the
                // bar's glass by 40% of the way (John, 2026-12-19: it stayed
                // black all the way down into the bar).
                Rectangle().fill(.regularMaterial)
                    .opacity(Double(Self.ramp(1 - clamped, from: 0, to: 0.4)))
            } else {
                // Opening, it thickens over the first stretch, so the bar's
                // own glass is what shows at first.
                fill.opacity(Double(Self.ramp(clamped, from: 0, to: 0.15)))
            }
            if let barPicture {
                // Pinned to the card's top edge, gone by a quarter.
                Image(uiImage: barPicture)
                    .resizable()
                    .frame(width: bar.width, height: bar.height)
                    .offset(x: (width - bar.width) / 2)
                    .opacity(Double(1 - Self.ramp(clamped, from: 0, to: 0.25)))
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: Self.radius(progress, bar: bar), style: .continuous))
        // Closing, the card thins out only as it reaches the bar's size, so
        // the real bar under it takes over where the card lands.
        .opacity(closing ? Double(Self.ramp(clamped, from: 0, to: 0.04)) : 1)
        .shadow(color: .black.opacity(Double((closing ? 0.15 : 0.25) * clamped)),
                radius: 6 + 18 * clamped, y: 3 + 9 * clamped)
        .offset(x: frame.minX, y: frame.minY)
    }

    /// The cover: one picture from the bar's thumbnail to the middle of the
    /// card's full frame (after a swipe, where the finger left the page).
    private func cover(clamped: CGFloat) -> some View {
        let frame = Self.mix(OnDeckZoom.thumbnailFrame(in: bar), OnDeckZoom.bigCoverFrame(in: top), progress)
        let radius = OnDeckMetrics.coverRadius + (Radius.poster - OnDeckMetrics.coverRadius) * clamped
        return PosterImage(url: entry.coverURL, server: model.client(for: entry.series), title: "",
                           blurred: model.onDeckCoverIsBlurred(entry))
            .frame(width: max(0, frame.width), height: max(0, frame.height))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .opacity(Double(min(max(coverShown, 0), 1)))
            .offset(x: frame.minX, y: frame.minY)
    }

    /// The card's color: the reader's page, so the reader fades in over
    /// its own ground. The book reader's paper follows the app.
    private var fill: Color {
        if entry.isEPUB { return Color(uiColor: .systemBackground) }
        return model.readerSettings(for: entry.series).background.color(appIsDark: appIsDark)
    }

    /// The bar's capsule, rounding up to about a screen's curve by a third
    /// of the way, then flattening into the window's own corners at the end.
    private static func radius(_ t: CGFloat, bar: CGRect) -> CGFloat {
        let start = bar.height / 2, mid = OnDeckZoom.cardRadius
        let grown = start + (mid - start) * ramp(t, from: 0, to: 0.35)
        return max(0, grown * (1 - ramp(t, from: 0.85, to: 1)))
    }

    /// 0 below `from`, 1 above `to`, straight in between.
    private static func ramp(_ t: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat {
        min(max((t - from) / (to - from), 0), 1)
    }

    private static func mix(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t,
               width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t)
    }
}

/// Every reader closes into the On Deck bar the same way, however it was
/// opened (John, 2026-12-19: "as long as the On Deck gets to be up, it
/// should minimize into On Deck"). Around the reader's cover (`ReaderHost`,
/// the link reader): the reader dissolves where it is, after a swipe where
/// the finger let it go, while a frosted card with the cover dissolving in
/// shrinks from there into the bar; then the cover goes with no slide of
/// its own. No picture of the reader is taken, so nothing stalls as it
/// starts. Reduce Motion, a cover under this one (a series page opened from
/// a link) or no bar laid out yet: the usual slide.
struct OnDeckCloseHost: ViewModifier {
    let series: SeriesRef

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Shrinking: what the card draws.
    @State private var shrink: Shrink?
    /// 1 where the reader was, 0 at the bar.
    @State private var progress: CGFloat = 1
    /// The reader has dissolved into the cover.
    @State private var dissolved = false

    private struct Shrink {
        let entry: OnDeckEntry
        let bar: CGRect
        /// Where a swipe left the page; nil: the whole window.
        let top: CGRect?
    }

    func body(content: Content) -> some View {
        ZStack {
            content
                .environment(\.readerClosesIntoOnDeck, closes)
                .opacity(dissolved ? 0 : 1)
                .allowsHitTesting(shrink == nil)
            if let shrink {
                GeometryReader { proxy in
                    let window = CGRect(origin: .zero, size: proxy.size)
                    OnDeckCard(progress: progress, bar: shrink.bar, top: shrink.top ?? window, window: window,
                               barPicture: nil, closing: true, entry: shrink.entry, coverShown: dissolved ? 1 : 0)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                if UITestingSeed.isUITesting {
                    // UI tests: the card is shrinking (`OnDeckZoomUITests`).
                    Color.clear.frame(width: 1, height: 1)
                        .accessibilityElement()
                        .accessibilityIdentifier("onDeck.closing")
                }
            }
        }
    }

    /// What the reader calls as it closes into On Deck; Reduce Motion, none.
    private var closes: (() -> Void)? {
        reduceMotion ? nil : {
            let top = OnDeckZoom.closeFrom
            OnDeckZoom.closeFrom = nil
            shrinkIntoBar(from: top)
        }
    }

    /// The reader has closed (its session saved the series On Deck).
    private func shrinkIntoBar(from top: CGRect?, tries: Int = 0) {
        guard OnDeckZoom.canCloseIntoBar, let bar = OnDeckZoom.lastBar,
              let entry = model.onDeckEntry, entry.series == series else {
            // A series going On Deck for the first time: its bar lays out
            // behind the reader a frame or two after the close saved it.
            guard OnDeckZoom.isOverTabs, tries < 15 else { return dismiss() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60) { shrinkIntoBar(from: top, tries: tries + 1) }
            return
        }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            progress = 1
            shrink = Shrink(entry: entry, bar: bar, top: top)
        }
        // A frame later, so the card is up before it moves: the reader and
        // the cover dissolve on their own clock while the card shrinks.
        DispatchQueue.main.async {
            withAnimation(OnDeckZoom.dissolveAnimation) { dissolved = true }
            withAnimation(OnDeckZoom.closeAnimation) {
                progress = 0
            } completion: {
                withTransaction(instant) { dismiss() }
            }
        }
    }
}
