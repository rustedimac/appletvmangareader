import SwiftUI
import UIKit
import MangaCore

/// The reader opening out of the On Deck bar and closing back into it, as
/// Apple Music's player does with its mini player (John, 2026-12-13, with a
/// recording of Music as the reference; this replaced a genie close).
///
/// The reader is one rounded card (`OnDeckCard` gives its shape at each
/// moment, `progress` 0 the bar, 1 the whole reader), moved by a spring
/// frame by frame:
/// - **Opening** (a tap on the bar): the reader's cover is presented with
///   no slide and drawn, live, scaled into the card as it grows out of the
///   bar. The bar fades out under it as the reader fades in.
/// - **Closing** into On Deck (Close, or a swipe down from where the finger
///   left it): the reader is pictured as it is on screen, dismissed at once,
///   and the picture shrinks as the card onto the bar, which fades in as
///   the card lands.
/// Reduce Motion: cross-fades, nothing moves. A close that doesn't leave
/// the series On Deck (end of the last chapter, On Deck off, the tutorial)
/// closes as before. See docs/ON_DECK.md.
@MainActor
@Observable
final class OnDeckMorph {
    static let shared = OnDeckMorph()

    /// Reduce Motion's cross-fade.
    static var reducedFade: Double { 0.25 * slowdown }
    /// UI tests only (`-slowOnDeckMorph`): eight times slower, so
    /// screenshots catch its frames (`OnDeckMorphUITests`).
    static var slowdown: Double {
        UITestingSeed.isUITesting && UITestingSeed.arguments.contains("-slowOnDeckMorph") ? 8 : 1
    }

    /// How much of the reader shows while the card moves: 0 the bar, 1 the
    /// whole reader. 1 at rest.
    private(set) var progress: Double = 1
    /// The card is moving: the bar shows at `OnDeckCard.barOpacity`, and
    /// appears in place instead of sliding up (the card is aiming at it).
    private(set) var isRunning = false

    /// The bar's opacity now.
    var barOpacity: Double { isRunning ? OnDeckCard.barOpacity(progress) : 1 }

    /// Each On Deck bar on screen (one per tab on iPhone), by its own id:
    /// its frame in the window. They all sit in the same place.
    @ObservationIgnored private var bars: [UUID: CGRect] = [:]
    /// Tab views that can show the bar (`IOSMainTabs`). None: nothing to
    /// close into (a reader opened from a demo or a test screen).
    @ObservationIgnored private var hosts = 0
    @ObservationIgnored private var stage: OnDeckMorphStage?
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var ticker: OnDeckTicker?
    /// A reader about to grow out of the bar: its card, until its cover
    /// shows.
    @ObservationIgnored private var pendingOpen: OnDeckCard?

    /// How the bar comes and goes: up from the bottom with a fade, or, while
    /// the card moves, in place (the card is aiming at it).
    static var onDeckTransition: AnyTransition {
        shared.isRunning ? .identity : .move(edge: .bottom).combined(with: .opacity)
    }

    // MARK: The bar and its host report in

    func hostAppeared() { hosts += 1 }
    func hostDisappeared() { hosts = max(0, hosts - 1) }

    func reportBar(_ id: UUID, frame: CGRect) {
        bars[id] = frame
        if let stage, frame.width > 0, frame.height > 0 { stage.card.bar = frame }
    }

    func removeBar(_ id: UUID) { bars[id] = nil }

    private var barFrame: CGRect? {
        bars.values.first { $0.width > 0 && $0.height > 0 }
    }

    /// Whether a reader closing now into On Deck could morph: asked by the
    /// swipe to close before it moves the reader off.
    func canMorph(model: AppModel) -> Bool {
        hosts > 0 && !isRunning && model.showsOnDeck
    }

    // MARK: Opening from the bar

    /// Before the bar's tap presents the reader: true when the reader will
    /// grow out of the bar, and then it must be presented with no animation
    /// (`openingCover` does the rest once it shows).
    func prepareOpen(reduceMotion: Bool) -> Bool {
        guard !reduceMotion, !isRunning, let bar = barFrame, let window = Self.keyWindow else { return false }
        pendingOpen = OnDeckCard(reader: window.bounds, bar: bar, readerRadius: Self.screenRadius(of: window))
        isRunning = true
        progress = 0
        // In case the cover never shows: the bar never stays faded.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.pendingOpen != nil else { return }
            self.pendingOpen = nil
            self.finish()
        }
        return true
    }

    /// The reader's cover appeared: draws it as the card at the bar, before
    /// the first frame shows, then grows it.
    func coverAppeared() {
        guard let card = pendingOpen else { return }
        pendingOpen = nil
        guard let view = Self.topPresentedView() else {
            finish()
            return
        }
        let shape = CAShapeLayer()
        view.layer.mask = shape
        let draw = { [weak self] (p: Double) in
            guard let self else { return }
            self.progress = p
            Self.place(view, mask: shape, card: card, progress: p)
        }
        draw(0)
        run(from: 0, to: 1, draw: draw) { [weak self] in
            view.transform = .identity
            view.alpha = 1
            view.layer.mask = nil
            self?.finish()
        }
    }

    /// The presented reader drawn as the card at `progress`: scaled and
    /// moved to the card, clipped to its rounded shape, fading in as the bar
    /// fades out.
    private static func place(_ view: UIView, mask: CAShapeLayer, card: OnDeckCard, progress p: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let frame = card.frame(p), scale = max(card.scale(p), 0.001)
        let size = view.bounds.size
        // Scaled about the view's middle, then moved so its top left sits
        // at the card's.
        view.transform = CGAffineTransform(translationX: frame.minX - card.reader.minX + (scale - 1) * size.width / 2,
                                           y: frame.minY - card.reader.minY + (scale - 1) * size.height / 2)
            .scaledBy(x: scale, y: scale)
        // The mask is in the view's own (unscaled) points.
        mask.path = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: size.width, height: frame.height / scale),
                                 cornerRadius: card.radius(p) / scale).cgPath
        view.alpha = OnDeckCard.readerOpacity(p)
        CATransaction.commit()
    }

    // MARK: Closing into the bar

    /// Call after the reader's session closed (which leaves its entry).
    /// When the series is On Deck now, takes over the closing: pictures
    /// the reader, dismisses it with no animation and shrinks the picture
    /// onto the bar; true then. False: the reader dismisses as usual.
    func closeReader(series: SeriesRef, model: AppModel, drag: ReaderCloseDrag?, reduceMotion: Bool,
                     dismiss: @escaping () -> Void) -> Bool {
        guard hosts > 0, !isRunning, model.onDeckEntry?.series == series,
              let shot = Self.pictureOfReader() else { return false }
        var source = shot.frame
        var image = shot.image
        var radius = Self.screenRadius(of: shot.window)
        if let drag, drag.offset != .zero {
            // A swipe to close left it moved and shrunk: start from there.
            let visual = drag.visualFrame(in: shot.frame, reduceMotion: reduceMotion).intersection(shot.frame)
            let pixels = CGRect(x: (visual.minX - shot.frame.minX) * shot.scale,
                                y: (visual.minY - shot.frame.minY) * shot.scale,
                                width: visual.width * shot.scale, height: visual.height * shot.scale).integral
            if !visual.isEmpty, let cropped = image.cropping(to: pixels) {
                image = cropped
                radius *= visual.width / max(shot.frame.width, 1)
                source = visual
            }
        }
        isRunning = true
        progress = 1
        // No bar yet (it appears with this close): aim at the bottom middle
        // until it reports where it is.
        let target = barFrame ?? CGRect(x: source.midX - 1, y: source.maxY - 2, width: 2, height: 2)
        let stage = OnDeckMorphStage(image: Image(decorative: image, scale: shot.scale),
                                     card: OnDeckCard(reader: source, bar: target, readerRadius: radius),
                                     reduced: reduceMotion)
        self.stage = stage
        show(stage, in: shot.scene)
        // The picture is up over the reader (the same pixels); now the
        // reader goes from under it, then the picture moves.
        DispatchQueue.main.async {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { dismiss() }
            DispatchQueue.main.async { self.runClose(stage) }
        }
        return true
    }

    private func runClose(_ stage: OnDeckMorphStage) {
        guard self.stage === stage else { return }
        run(from: 1, to: 0, draw: { [weak self] p in
            self?.progress = p
            stage.progress = p
        }) { [weak self] in
            self?.endClose(stage)
        }
    }

    private func endClose(_ stage: OnDeckMorphStage) {
        guard self.stage === stage else { return }
        self.stage = nil
        window?.isHidden = true
        window = nil
        finish()
    }

    private func finish() {
        ticker?.stop()
        ticker = nil
        progress = 1
        isRunning = false
    }

    // MARK: The motion

    /// Moves `progress` from one end to the other: along the spring, or
    /// with Reduce Motion (`stage.reduced` or no stage) a plain fade's
    /// timing. `draw` gets each frame's progress; `done` runs once.
    private func run(from start: Double, to end: Double, draw: @escaping (Double) -> Void,
                     done: @escaping () -> Void) {
        let reduced = stage?.reduced ?? false
        let length = (reduced ? Self.reducedFade : OnDeckCard.springLength * Self.slowdown)
        ticker?.stop()
        var finished = false
        let finishOnce = {
            guard !finished else { return }
            finished = true
            draw(end)
            done()
        }
        ticker = OnDeckTicker { elapsed in
            guard elapsed < length else {
                finishOnce()
                return false
            }
            let t = elapsed / Self.slowdown
            let eased = reduced ? elapsed / length : min(OnDeckCard.spring(t), 1)
            draw(start + (end - start) * eased)
            return true
        }
        // In case frames stop coming (the app went to the background
        // mid-way): never leave the card over the app. Well past a slow
        // first frame, which only pauses it (`OnDeckTicker`).
        DispatchQueue.main.asyncAfter(deadline: .now() + length + 4) { finishOnce() }
    }

    /// A window over the app that only draws: touches go through to the
    /// app under it.
    private func show(_ stage: OnDeckMorphStage, in scene: UIWindowScene) {
        let window = OnDeckMorphWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        window.isUserInteractionEnabled = false
        let host = UIHostingController(rootView: OnDeckMorphView(stage: stage))
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        self.window = window
    }

    // MARK: Screens and pictures

    /// The key window. Shortcut: with two iPad windows side by side this
    /// is the one last tapped, which is the one whose bar was tapped or
    /// whose reader is closing.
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

    /// The screen's corner radius, which the card's corners end at: an
    /// estimate for screens with rounded corners (a home indicator), square
    /// otherwise. Shortcut: UIKit has no public value for it, so 55 pt
    /// (current iPhones) and 18 pt (iPads) by eye.
    static func screenRadius(of window: UIWindow) -> CGFloat {
        guard window.safeAreaInsets.bottom > 0 else { return 0 }
        return window.traitCollection.userInterfaceIdiom == .pad ? 18 : 55
    }

    /// The reader as it is on screen: the topmost presented screen (the
    /// reader's full-screen cover), drawn with its clear background.
    private static func pictureOfReader()
        -> (image: CGImage, frame: CGRect, scale: CGFloat, scene: UIWindowScene, window: UIWindow)? {
        guard let window = keyWindow, let scene = window.windowScene, let view = topPresentedView(),
              view.bounds.width > 0, view.bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat(for: window.traitCollection)
        format.opaque = false
        let picture = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
            _ = view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
        guard let image = picture.cgImage else { return nil }
        return (image, view.convert(view.bounds, to: window), format.scale, scene, window)
    }
}

/// One close's picture and its card, drawn by `OnDeckMorphView`.
@MainActor
@Observable
final class OnDeckMorphStage {
    let image: Image
    /// The bar end follows the bar's frame while it settles in.
    var card: OnDeckCard
    var progress: Double = 1
    /// Reduce Motion: the picture stays where it is and fades.
    let reduced: Bool

    init(image: Image, card: OnDeckCard, reduced: Bool) {
        self.image = image
        self.card = card
        self.reduced = reduced
    }
}

private struct OnDeckMorphView: View {
    let stage: OnDeckMorphStage

    var body: some View {
        let p = stage.progress
        let card = stage.card
        let shape = stage.reduced ? card.reader : card.frame(p)
        let content = stage.reduced ? card.reader : card.content(p)
        let radius = stage.reduced ? card.readerRadius : card.radius(p)
        stage.image
            .resizable()
            .frame(width: content.width, height: content.height)
            .offset(x: content.minX, y: content.minY)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .mask(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .frame(width: shape.width, height: shape.height)
                    .offset(x: shape.minX, y: shape.minY)
            }
            .opacity(stage.reduced ? 1 - OnDeckCard.barOpacity(p) : OnDeckCard.readerOpacity(p))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Calls `tick` with the seconds since it started, once a screen frame,
/// until it returns false.
/// Time counts at most a 30th of a second a frame, so a busy main thread
/// (the reader setting up on a first open) pauses the card instead of
/// making it jump to its end.
@MainActor
private final class OnDeckTicker: NSObject {
    private var link: CADisplayLink?
    private var last = CACurrentMediaTime()
    private var elapsed = 0.0
    private let tick: (Double) -> Bool

    init(tick: @escaping (Double) -> Bool) {
        self.tick = tick
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step() {
        let now = CACurrentMediaTime()
        elapsed += min(now - last, 1.0 / 30)
        last = now
        if !tick(elapsed) { stop() }
    }

    func stop() {
        link?.invalidate()
        link = nil
    }
}

/// Never takes a touch: they go to the app's window under it.
private final class OnDeckMorphWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}
