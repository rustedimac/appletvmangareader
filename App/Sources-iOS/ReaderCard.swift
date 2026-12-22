import SwiftUI
import UIKit
import MangaCore

/// The reader as one card, on its way between the full screen and the On
/// Deck bar, as Music's player and its mini player (John, 2026-12-21). It
/// lies over the whole window and shows pictures of the reader; the reader
/// itself is hidden meanwhile. See docs/ON_DECK.md.
///
/// The card has the screen's own corners from the first moment. Its top, its
/// bottom, its sides and the page inside it each have a spring: the top
/// leads at full width, the sides draw in as it arrives, and the bottom edge
/// tucks in last. The bar's row rides the top edge, and the page shrinks
/// into the bar's cover.
///
/// Every spring is a Core Animation one, sent off before the reader is saved
/// and torn down (or built): iOS draws the frames by itself, so nothing the
/// app does meanwhile holds the card up. Drawing it from SwiftUI, a frame at
/// a time, stood still for 0.17 s after a swipe.
@MainActor
final class ReaderCard: UIView {
    /// Whether a card is up: the On Deck bar is hidden then, the card is it.
    @MainActor @Observable
    final class Status {
        fileprivate(set) var isUp = false
    }

    static let status = Status()

    /// The card a reader is opening under, until the reader takes over.
    private(set) static weak var opening: ReaderCard?

    /// How long each part takes, in seconds.
    private enum Pace {
        static let top = 0.38, sides = 0.38
        static let bottomIn = 0.52, bottomOut = 0.3
        static let pageIn = 0.4, pageOut = 0.38
        static let fade = 0.22
        /// The bar's glass into the card's frost.
        static let glass = 0.2
        /// The title is gone before the growing cover gets to it, and comes
        /// once the shrinking one has left it.
        static let rowOut = 0.08, rowIn = 0.36
        /// When the card is as good as in place (the springs' last points
        /// don't show), and how long it takes to give way to what's there.
        static let landed = 0.65, full = 0.5, handOver = 0.2
    }

    /// How dark the screen behind gets under the full-size card.
    private static let dimOpacity: CGFloat = 0.4

    private let dim = UIView()
    /// Its contents are laid out in the window's x and from the card's top.
    private let card = UIView()
    private static let frosted = UIBlurEffect(style: .systemThickMaterial)
    private let frost = UIVisualEffectView(effect: frosted)
    /// The bar's cover, from the page's size down to the thumbnail's.
    private let cover = UIImageView()
    /// Over the cover: the page dissolving into it (closing), or a picture
    /// of the bar's cover until the sharp one has loaded (opening).
    private var page: UIView?
    /// What fills the card at full size: the picture of the reader
    /// (closing), or its page color (opening).
    private let screen = UIView()
    private let row = UIView()
    private let screenRadius: CGFloat
    /// When it set off for the bar, or off the screen.
    private var setOff = 0.0
    /// Springing back to the full screen, with no finger on it.
    private var isGoingBack = false

    /// Pulled: a touch on the card. The hidden reader gets none, so a pull
    /// whose end went missing would stay up for good without it.
    var onTouch: (() -> Void)?
    /// Opening: called once the card is full and the page is up.
    var onReveal: (() -> Void)?
    private var isFull = false
    private var pageIsUp = false

    private init(window: UIWindow) {
        screenRadius = window.screenCornerRadius
        super.init(frame: window.bounds)
        isUserInteractionEnabled = false
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        layer.zPosition = 1
        layer.speed = Float(1 / OnDeckZoom.timeScale)
        dim.backgroundColor = .black
        dim.alpha = Self.dimOpacity
        card.clipsToBounds = true
        card.layer.cornerCurve = .continuous
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerCurve = .continuous
        cover.backgroundColor = UIColor(PosterPlaceholder.fill)
        for view in [dim, card, frost, screen] { view.frame = bounds }
        for view in [card, cover] { view.layer.anchorPoint = .zero }
        addSubview(dim)
        addSubview(card)
        for view in [frost, screen, row, cover] { card.addSubview(view) }
        window.addSubview(self)
        Self.status.isUp = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The screen turned under a card on its way (a series can hold its
    /// reader in landscape while it is open): its size and place are stale,
    /// so what it stands for shows at once.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != dim.bounds.size else { return }
        if Self.opening === self {
            isFull = true
            pageShown()
        } else if setOff > 0 {
            handOver(over: 0)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { onTouch?() }

    // MARK: Closing

    /// The reader on screen, picked up as a card. `page` is where its page is
    /// drawn (nil: text, or a strip that fills the screen) and `ground` the
    /// color around it.
    convenience init?(pickingUp frame: CGRect?, ground: UIColor) {
        guard let window = OnDeckZoom.keyWindow, let picture = window.snapshotView(afterScreenUpdates: false)
        else { return nil }
        let page = frame.flatMap {
            window.resizableSnapshotView(from: $0, afterScreenUpdates: false, withCapInsets: .zero)
        }
        self.init(window: window)
        isUserInteractionEnabled = true
        place(bounds, radius: screenRadius)
        screen.addSubview(picture)
        cover.frame = frame ?? OnDeckZoom.fullCoverFrame(in: bounds)
        if let page, let frame {
            // The page alone rides the cover; its place in the picture is
            // the reader's own color.
            let hole = UIView(frame: frame)
            hole.backgroundColor = ground
            screen.addSubview(hole)
            cover.addSubview(page)
            self.page = page
        } else {
            cover.alpha = 0
        }
        if UITestingSeed.isUITesting {
            isAccessibilityElement = true
            accessibilityIdentifier = "reader.card"
        }
    }

    /// The card of a reader closed (Escape) while it was still opening: it turns
    /// around where it is.
    static func turnAround() -> ReaderCard? {
        defer { opening = nil }
        return opening
    }

    /// Follows the finger.
    func follow(_ offset: CGSize) {
        card.layer.position = CGPoint(x: offset.width, y: offset.height)
        dim.alpha = Self.dimOpacity * (1 - min(1, max(offset.width / bounds.width, offset.height / bounds.height)))
    }

    /// The finger caught the card springing back: where it is now.
    func grab() -> CGSize {
        isGoingBack = false
        let at = card.layer.presentation()?.position ?? card.layer.position
        for view in [card, dim] { view.layer.removeAllAnimations() }
        return CGSize(width: at.x, height: at.y)
    }

    /// The swipe didn't close: back to the full screen, then `done`, unless
    /// a finger caught it on the way.
    func putBack(done: @escaping () -> Void) {
        isGoingBack = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.isGoingBack else { return }
            done()
            self.handOver(over: 0)
        }
        spring(card, "position.x", to: 0, Pace.top)
        spring(card, "position.y", to: 0, Pace.top)
        spring(dim, "opacity", to: Self.dimOpacity, Pace.top)
        CATransaction.commit()
    }

    /// Into the On Deck bar at `bar`, carrying on at the finger's speed.
    func land(on bar: CGRect, velocity: CGVector) {
        isGoingBack = false
        setOff = CACurrentMediaTime()
        isUserInteractionEnabled = false
        if UITestingSeed.isUITesting { accessibilityIdentifier = "onDeck.closing" }
        let swiped = velocity != .zero
        spring(card, "position.y", to: bar.minY, Pace.top, damping: swiped ? 0.8 : 1, velocity: velocity.dy)
        spring(card, "position.x", to: bar.minX, Pace.sides, velocity: velocity.dx)
        spring(card, "bounds.origin.x", to: bar.minX, Pace.sides)
        spring(card, "bounds.size.width", to: bar.width, Pace.sides)
        spring(card, "bounds.size.height", to: bar.height, Pace.bottomIn)
        spring(card, "cornerRadius", to: bar.height / 2, Pace.bottomIn)
        spring(dim, "opacity", to: 0, Pace.top)
        let thumbnail = OnDeckZoom.thumbnailFrame(in: bar)
        if let page {
            // Fills the cover all the way, about its middle.
            let scale = max(thumbnail.width / page.bounds.width, thumbnail.height / page.bounds.height)
            spring(page, "position.x", to: thumbnail.width / 2, Pace.pageIn)
            spring(page, "position.y", to: thumbnail.height / 2, Pace.pageIn)
            spring(page, "transform.scale", to: scale, Pace.pageIn)
            fade(page, to: 0)
        }
        moveCover(to: thumbnail.offsetBy(dx: 0, dy: -bar.minY), Pace.pageIn, height: Pace.bottomIn,
                  corners: [0, 12, OnDeckMetrics.coverRadius])
        fade(cover, to: 1)
        fade(screen, to: 0)
        CATransaction.flush()
        after(Pace.landed) { $0.handOver(over: Pace.handOver) }
    }

    /// No bar to go into: off the screen, the way the finger was going.
    func leave(velocity: CGVector) {
        isGoingBack = false
        setOff = CACurrentMediaTime()
        isUserInteractionEnabled = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.handOver(over: 0) }
        // By its speed too: a flick can close before the card has moved.
        if velocity.dx > velocity.dy || card.layer.position.x > card.layer.position.y {
            spring(card, "position.x", to: bounds.width, Pace.top, velocity: velocity.dx)
        } else {
            spring(card, "position.y", to: bounds.height, Pace.top, velocity: velocity.dy)
        }
        spring(dim, "opacity", to: 0, Pace.top)
        CATransaction.commit()
        CATransaction.flush()
    }

    // MARK: Opening

    /// Lying on the bar at `bar`, `ground` the reader's page color.
    convenience init(rising bar: CGRect, in window: UIWindow, ground: UIColor) {
        let thumbnail = OnDeckZoom.thumbnailFrame(in: bar)
        // From inside its round corners, which would grow with it.
        let picture = window.resizableSnapshotView(from: thumbnail.insetBy(dx: 2, dy: 2 / OnDeckMetrics.coverAspect),
                                                   afterScreenUpdates: false, withCapInsets: .zero)
        self.init(window: window)
        Self.opening = self
        place(bar, radius: bar.height / 2)
        dim.alpha = 0
        screen.backgroundColor = ground
        screen.alpha = 0
        frost.effect = UIGlassEffect(style: .regular) // the bar's own
        cover.frame = thumbnail.offsetBy(dx: 0, dy: -bar.minY)
        cover.layer.cornerRadius = OnDeckMetrics.coverRadius
        if let picture {
            picture.frame = cover.bounds
            cover.addSubview(picture)
            page = picture
        }
    }

    /// To the full screen. The reader is built under it meanwhile.
    func fill() {
        spring(card, "position.x", to: 0, Pace.sides)
        spring(card, "position.y", to: 0, Pace.top)
        spring(card, "bounds.origin.x", to: 0, Pace.sides)
        spring(card, "bounds.size.width", to: bounds.width, Pace.sides)
        spring(card, "bounds.size.height", to: bounds.height, Pace.bottomOut)
        spring(card, "cornerRadius", to: screenRadius, Pace.bottomOut)
        spring(dim, "opacity", to: Self.dimOpacity, Pace.top)
        let full = OnDeckZoom.fullCoverFrame(in: bounds)
        moveCover(to: full, Pace.pageOut, height: Pace.pageOut, corners: [OnDeckMetrics.coverRadius, 12, 0])
        if let page {
            spring(page, "position.x", to: full.width / 2, Pace.pageOut)
            spring(page, "position.y", to: full.height / 2, Pace.pageOut)
            spring(page, "transform.scale", to: full.width / page.bounds.width, Pace.pageOut)
        }
        fade(row, to: 0, over: Pace.rowOut)
        // Not by opacity: glass still draws at 0.
        UIView.animate(withDuration: Pace.glass) { self.frost.effect = Self.frosted }
        fade(screen, to: 1, after: 0.16)
        CATransaction.flush()
        after(Pace.full) { $0.isFull = true; $0.reveal() }
        // Never stays a card: a reader that never reports in shows anyway.
        after(4) { $0.pageShown() }
    }

    /// The reader under the card shows its page (or can't).
    func pageShown() {
        pageIsUp = true
        reveal()
    }

    /// The cover dissolves into the reader.
    private func reveal() {
        guard isFull, pageIsUp, Self.opening === self else { return }
        Self.opening = nil
        onReveal?()
        handOver(over: Pace.handOver)
    }

    // MARK: Contents

    /// The cover, sharp enough for the full card. Blurred as the bar blurs it.
    func loadCover(of series: SeriesSummary, model: AppModel) {
        guard let url = series.coverURL, let server = model.client(for: series.ref) else { return }
        let size = OnDeckZoom.fullCoverFrame(in: bounds).size, scale = traitCollection.displayScale
        let pixels = CGSize(width: (size.width * scale).rounded(.up), height: (size.height * scale).rounded(.up))
        Task {
            guard let image = try? await ImagePipeline.shared.load(url, server: server, targetSize: pixels, scaling: .fill)
            else { return }
            show(image.image, blurred: model.isBlurred(series))
            if Self.opening === self { page?.removeFromSuperview() }
        }
    }

    private func show(_ image: UIImage, blurred: Bool) {
        cover.image = blurred
            ? ImageRenderer(content: Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 120, height: 120 / OnDeckMetrics.coverAspect).clipped()
                .blur(radius: BlurredPoster.radius, opaque: true)).uiImage
            : image
    }

    /// The bar's own title and place, riding the card's top edge.
    func show(_ entry: OnDeckEntry, in bar: CGRect) {
        let thumbnail = OnDeckZoom.thumbnailFrame(in: bar)
        let x = thumbnail.maxX + OnDeckMetrics.gap
        let text = UIHostingConfiguration {
            OnDeckText(entry: entry).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                // Its layer is at its target at once, under the status bar
                // for a card on its way up: that must not push the text down.
                .ignoresSafeArea()
        }.margins(.all, 0).makeContentView()
        row.frame = CGRect(x: x, y: 0, width: bar.maxX - OnDeckMetrics.trailingInset - x, height: bar.height)
        text.frame = row.bounds
        row.subviews.first?.removeFromSuperview()
        row.addSubview(text)
    }

    /// Fades the row in, for a card on its way into the bar.
    func fadeRowIn() {
        row.layer.opacity = 0
        fade(row, to: 1, after: max(0, Pace.rowIn - (CACurrentMediaTime() - setOff) / OnDeckZoom.timeScale))
    }

    // MARK: Moving

    private func place(_ frame: CGRect, radius: CGFloat) {
        card.layer.position = frame.origin
        card.bounds = CGRect(x: frame.minX, y: 0, width: frame.width, height: frame.height)
        card.layer.cornerRadius = radius
    }

    private func moveCover(to frame: CGRect, _ duration: Double, height: Double, corners: [CGFloat]) {
        spring(cover, "position.x", to: frame.minX, duration)
        spring(cover, "position.y", to: frame.minY, height)
        spring(cover, "bounds.size.width", to: frame.width, duration)
        spring(cover, "bounds.size.height", to: frame.height, duration)
        let round = CAKeyframeAnimation(keyPath: "cornerRadius")
        round.values = corners
        round.keyTimes = [0, 0.4, 1]
        round.duration = duration
        cover.layer.cornerRadius = corners.last ?? 0
        cover.layer.add(round, forKey: "cornerRadius")
    }

    /// Springs one number of a layer from where it's drawn now to `target`.
    private func spring(_ view: UIView, _ key: String, to target: CGFloat, _ duration: Double, damping: CGFloat = 1,
                        velocity: CGFloat = 0) {
        let layer = view.layer
        let drawn = layer.animation(forKey: key) == nil ? layer : layer.presentation() ?? layer
        let from = drawn.value(forKeyPath: key) as? CGFloat ?? target
        layer.setValue(target, forKeyPath: key)
        guard abs(target - from) > 0.01 else { return }
        let move = CASpringAnimation(perceptualDuration: duration, bounce: 1 - damping)
        move.keyPath = key
        move.fromValue = from
        move.toValue = target
        move.initialVelocity = velocity / (target - from)
        move.duration = move.settlingDuration
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        layer.add(move, forKey: key)
    }

    private func fade(_ view: UIView, to opacity: Float, over duration: Double = Pace.fade, after delay: Double = 0) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = view.layer.opacity
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.beginTime = view.layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        fade.fillMode = .backwards
        view.layer.opacity = opacity
        view.layer.add(fade, forKey: "opacity")
    }

    private func after(_ delay: Double, _ action: @escaping (ReaderCard) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay * OnDeckZoom.timeScale) { [weak self] in
            if let self { action(self) }
        }
    }

    /// What the card stood for shows under it, and the card goes.
    private func handOver(over duration: Double) {
        Self.status.isUp = false
        UIView.animate(withDuration: duration, delay: 0.02) { self.alpha = 0 } completion: { _ in
            self.removeFromSuperview()
        }
    }
}

private extension UIWindow {
    /// The radius of the screen's (or the iPad window's) own corners.
    var screenCornerRadius: CGFloat {
        let probe = UIView(frame: bounds)
        // A square screen's card still gets round corners.
        probe.cornerConfiguration = .corners(radius: .containerConcentric(minimum: Radius.group))
        addSubview(probe)
        defer { probe.removeFromSuperview() }
        // Only the minimum until the view has been laid out.
        probe.layoutIfNeeded()
        return probe.effectiveRadius(corner: .topLeft)
    }
}
