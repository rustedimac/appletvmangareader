import SwiftUI
import UIKit
import MangaCore

/// The reader opening out of the On Deck bar and closing back into it, as
/// Music's player opens out of its mini player (John, 2026-12-14, with a
/// recording of Music: "Is it not possible to use whatever ... Apple uses
/// for their Apple Music?"). See docs/ON_DECK.md.
///
/// Apple's own zoom transition (iOS 18) does the motion: the bar is the
/// source (`matchedTransitionSource`, clipped to its capsule
/// as a rounded rectangle) and the
/// reader's full-screen cover zooms out of it (`navigationTransition(.zoom)`);
/// dismissing the cover zooms it back into the bar, however it closes.
/// What the system doesn't do is here:
///
/// - **The first frame:** the reader takes a moment to load, so the cover
///   zooms out with a picture of the reader as it was left
///   (`keepPicture`), or the series cover on the reader's page color, over
///   its loading screen until the reader shows its page
///   (`readerShowedPage`). Music's player has its content from the first
///   frame too.
/// - **Swipe to close:** the reader's own swipes move it with the finger
///   (`ReaderCloseDrag`); the system's swipe down on the cover is off
///   (`interactiveDismissDisabled`), so it never takes the page's swipes,
///   pinches or scrolling. A swipe that closes hands over to the zoom from
///   where the finger let go (`ReaderCloseDrag.zoomsOnClose`).
/// - **Reduce Motion:** no zoom; the reader opens and closes with the
///   system's usual presentation.
@MainActor
enum OnDeckZoom {
    /// The zoom's source id for the iPad bar on the menu's row.
    static let padSource = "onDeck.pad"

    /// The zoom's source id for one tab's bar: on iPhone each tab draws its
    /// own bar, so each needs its own id.
    static func source(tab: String) -> String { "onDeck.tab.\(tab)" }

    // MARK: Slowed for screenshots

    /// UI tests only (`-slowOnDeckZoom`): from the first tap on the bar, the
    /// window's animations run ten times slower, so screenshots catch the
    /// zoom's frames (`OnDeckZoomUITests`).
    static func slowDownIfAsked() {
        guard isSlowedForTests else { return }
        for window in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows) {
            window.layer.speed = 0.1
        }
    }

    private static var isSlowedForTests: Bool {
        UITestingSeed.isUITesting && UITestingSeed.arguments.contains("-slowOnDeckZoom")
    }

    /// Opens or closes now, or, under `-slowOnDeckZoom`, a second and a half
    /// after the tap: a UI test's tap waits for the app's animations to
    /// end, so the zoom starts after the tap returns and its frames can be
    /// kept as screenshots.
    static func afterTestPause(_ action: @escaping () -> Void) {
        guard isSlowedForTests else { return action() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: action)
    }

    // MARK: The reader's last picture

    /// The reader as it was left, for the next zoom out of the bar. One, in
    /// memory only: the series on deck.
    private static var kept: (series: SeriesRef, image: UIImage)?

    /// Pictures the reader on screen now (its full-screen cover) for the
    /// next zoom out of the bar. Called as it closes, or as a swipe to close
    /// starts, while it's still at rest.
    static func keepPicture(of series: SeriesRef) {
        guard let view = topPresentedView(), view.bounds.width > 0, view.bounds.height > 0 else { return }
        let format = UIGraphicsImageRendererFormat(for: view.traitCollection)
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
            _ = view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
        kept = (series, image)
    }

    /// The kept picture of this series' reader, if it fits the window as
    /// it is now (not after a rotation or a resize).
    static func picture(of series: SeriesRef) -> UIImage? {
        guard let kept, kept.series == series else { return nil }
        let size = windowSize
        guard abs(kept.image.size.width - size.width) < 2, abs(kept.image.size.height - size.height) < 2
        else { return nil }
        return kept.image
    }

    /// The key window's size: the reader's cover fills it.
    static var windowSize: CGSize { keyWindow?.bounds.size ?? .zero }

    /// The key window. With two iPad windows side by side, the one last
    /// tapped: the one whose bar was tapped or whose reader is closing.
    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
    }

    /// The topmost presented screen's view (the reader's cover).
    private static func topPresentedView() -> UIView? {
        guard let root = keyWindow?.rootViewController else { return nil }
        var top = root
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top === root ? nil : top.view
    }
}

/// The reader's cover when it zooms out of the On Deck bar
/// (`OnDeckZoom`): the reader, with the picture over its loading screen
/// until it shows its page.
struct OnDeckZoomCover: View {
    let route: DeepLinkRoute
    let entry: OnDeckEntry
    let source: String
    let namespace: Namespace.ID

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false

    var body: some View {
        DeepLinkView(link: route.link)
            .environment(\.readerZoomsIntoOnDeck, true)
            .environment(\.readerShowedPage, { lift() })
            .overlay {
                if !lifted {
                    curtain
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .navigationTransition(.zoom(sourceID: source, in: namespace))
            // The reader's own swipes close it (`ReaderCloseDrag`): the
            // system's swipe down on the zoom would take the page's.
            .interactiveDismissDisabled()
            // Never stays up: a reader that never reports in shows anyway.
            .task {
                try? await Task.sleep(for: .seconds(4))
                lift()
            }
    }

    /// The reader's page is up: the picture fades off it. A beat later, so
    /// the page's image has drawn.
    private func lift() {
        guard !lifted else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { lifted = true }
        }
    }

    /// The reader as it was left, or the series cover in the middle of the
    /// loading screen's page color (which shows around it).
    @ViewBuilder
    private var curtain: some View {
        if let picture = OnDeckZoom.picture(of: entry.series) {
            Image(uiImage: picture)
                .resizable()
                .ignoresSafeArea()
        } else {
            let size = OnDeckZoom.windowSize
            let width = max(0, min(size.width * 0.6, size.height * 0.45 * OnDeckMetrics.coverAspect, 360))
            PosterImage(url: entry.coverURL, server: model.client(for: entry.series), title: "",
                        blurred: model.onDeckCoverIsBlurred(entry))
                .frame(width: width, height: width / OnDeckMetrics.coverAspect)
                .clipShape(RoundedRectangle(cornerRadius: Radius.poster, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        }
    }
}
