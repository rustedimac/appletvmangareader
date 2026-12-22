import SwiftUI
import UIKit
import MangaCore

/// The reader opening out of the On Deck bar and closing back into it, as
/// Music's player does with its mini player (John, 2026-12-14 to
/// 2026-12-21). `ReaderCard` is the card that moves; this is what it needs
/// to know of the bar and the window. See docs/ON_DECK.md.
@MainActor
enum OnDeckZoom {
    /// The id of the iPad bar on the menu's row, for Go to Series' zoom.
    static let padSource = "onDeck.pad"

    /// The id of one tab's bar: on iPhone each tab draws its own bar, so
    /// each needs its own.
    static func source(tab: String) -> String { "onDeck.tab.\(tab)" }

    /// Where the bar sits in the window, also while nothing is on deck
    /// (`BottomChrome.deckFrame`): a first close lands there before the bar
    /// is laid out.
    static var barFrame: CGRect?

    /// `barFrame`, unless it is from before a rotation under the reader or
    /// another cover hides the tabs: the reader's card leaves the screen then.
    static var landing: CGRect? {
        guard let barFrame, isOverTabs, keyWindow?.bounds.contains(barFrame) == true else { return nil }
        return barFrame
    }

    /// The cover's place inside a bar laid out in `bar`, as `OnDeckBar`
    /// draws it.
    static func thumbnailFrame(in bar: CGRect) -> CGRect {
        let height = bar.height - 2 * OnDeckMetrics.coverMargin
        return CGRect(x: bar.minX + OnDeckMetrics.coverInset(barHeight: bar.height),
                      y: bar.minY + OnDeckMetrics.coverMargin,
                      width: height * OnDeckMetrics.coverAspect, height: height)
    }

    /// The cover's place at full screen: about where its page will be.
    static func fullCoverFrame(in window: CGRect) -> CGRect {
        let width = min(window.width, window.height * OnDeckMetrics.coverAspect)
        let height = width / OnDeckMetrics.coverAspect
        return CGRect(x: window.midX - width / 2, y: window.midY - height / 2, width: width, height: height)
    }

    /// UI tests only (`-slowOnDeckZoom`): the card moves ten times slower,
    /// so screenshots catch its frames (`OnDeckZoomUITests`).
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

    /// The key window. With two iPad windows side by side, the one last
    /// tapped: the one whose bar was tapped or whose reader is closing.
    static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
    }

    /// Whether the topmost presented screen sits right over the tabs (the
    /// On Deck bar shows behind it), not over another cover such as a
    /// series page opened from a link.
    private static var isOverTabs: Bool {
        guard let above = keyWindow?.rootViewController?.presentedViewController?.presentedViewController
        else { return true }
        // A sheet or popover over the reader is fine; another full cover isn't.
        return above.modalPresentationStyle != .fullScreen && above.modalPresentationStyle != .overFullScreen
    }

    /// Opens a reader out of the bar: the card sets off, then `present` puts
    /// the reader's cover up under it, with no animation of its own.
    static func open(_ entry: OnDeckEntry, model: AppModel, present: @escaping () -> Void) {
        guard let bar = landing, let window = keyWindow else { return present() }
        afterTestPause {
            let dark = window.traitCollection.userInterfaceStyle == .dark
            let ground = entry.isEPUB ? model.bookSettings.theme(appIsDark: dark).backgroundColor
                : UIColor(model.readerSettings(for: entry.series).background.color(appIsDark: dark))
            let card = ReaderCard(rising: bar, in: window, ground: ground)
            card.show(entry, in: bar)
            card.loadCover(of: entry.summary, model: model)
            card.fill()
            DispatchQueue.main.async { instantly(present) }
        }
    }

    /// Runs `action` with SwiftUI's and the system's animations off.
    static func instantly(_ action: () -> Void) {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant, action)
    }
}

/// Around a reader's cover: a reader opening out of the bar stays hidden
/// until its card fills the screen and its page is up.
struct OpensUnderReaderCard: ViewModifier {
    @State private var hasCard = ReaderCard.opening != nil
    @State private var isRevealed = false

    func body(content: Content) -> some View {
        if hasCard {
            content
                .environment(\.readerShowedPage) { ReaderCard.opening?.pageShown() }
                .opacity(isRevealed ? 1 : 0)
                .presentationBackground(.clear)
                .onAppear {
                    // Gone already if the screen turned in between.
                    if let card = ReaderCard.opening { card.onReveal = { isRevealed = true } } else { isRevealed = true }
                }
                // Closed while it still loaded: nothing left to wait for.
                .onDisappear { ReaderCard.opening?.pageShown() }
        } else {
            content
        }
    }
}
