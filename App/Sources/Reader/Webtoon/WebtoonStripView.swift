import SwiftUI
import UIKit
import MangaCore

/// The scroll view behind the webtoon reader. It takes focus so it gets the
/// Siri Remote: swipes on the touch surface pan it (indirect touches), and
/// clicks are handed to `onPress`. Presses it doesn't handle (Menu) go up
/// the responder chain, so SwiftUI's exit command still closes the reader.
final class WebtoonScrollView: UIScrollView {
    /// Return true if the press was handled. `began` is false on release.
    var onPress: ((UIPress.PressType, _ began: Bool) -> Bool)?

    override var canBecomeFocused: Bool { true }

    /// Exposed for UI tests: whether the strip has the remote, and where it
    /// is. Worked out when asked, not on every scrolled frame.
    override var accessibilityValue: String? {
        get {
            guard UITestingSeed.isUITesting else { return nil }
            var base = "\(isFocused ? "focused" : "unfocused"); offset=\(Int(contentOffset.y.rounded())); viewport=\(Int(bounds.height))"
            if let zoom = zoomReport?() { base += "; " + zoom }
            if isFinished?() == true { base += "; finished" }
            guard let meter = meterReport?() else { return base }
            return base + "; meter: " + meter
        }
        set {}
    }

    /// Where the reader is, as VoiceOver says it: the name of what has
    /// focus on Apple TV.
    var spokenPage: (() -> String?)?
    override var accessibilityLabel: String? {
        get { spokenPage?() }
        set {}
    }

    #if os(iOS)
    /// VoiceOver, Switch Control and Voice Control: a step on or back.
    var onAccessibilityStep: ((_ forward: Bool) -> Void)?

    /// Three fingers: the page follows them, as in any scroll view. The
    /// system's own answer needs its scrolling on, and it is off here.
    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .up, .next: onAccessibilityStep?(true)
        case .down, .previous: onAccessibilityStep?(false)
        default: return false
        }
        return true
    }
    #endif

    /// The frame-rate meter's numbers, when it's on (`FrameMeter`), for UI tests.
    var meterReport: (() -> String)?
    /// "zoom=2.00" while pinched in (iPhone/iPad), for UI tests.
    var zoomReport: (() -> String?)?
    /// Whether the chapter on screen counts as read to its end, for UI tests.
    var isFinished: (() -> Bool)?

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let rest = presses.filter { !(onPress?($0.type, true) ?? false) }
        if !rest.isEmpty { super.pressesBegan(rest, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let rest = presses.filter { !(onPress?($0.type, false) ?? false) }
        if !rest.isEmpty { super.pressesEnded(rest, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let rest = presses.filter { !(onPress?($0.type, false) ?? false) }
        if !rest.isEmpty { super.pressesCancelled(rest, with: event) }
    }
}

/// Holds the scroll view and tells the controller when its size changes.
final class WebtoonContainerView: UIView {
    let scrollView = WebtoonScrollView()
    var onLayout: (() -> Void)?
    /// The view joined or left a window (the pinch lives on the window).
    var onWindow: ((UIWindow?) -> Void)?
    /// The frame-rate meter, when it's on (`FrameMeter`).
    var meterView: UIView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let meterView { addSubview(meterView) }
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(scrollView)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [scrollView] }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Size and centre, not `frame`: the strip carries a transform while
        // it's pinch-zoomed, and setting the frame of a transformed view
        // shrinks its bounds (CI, 2026-12-05: a layout pass at 4x left the
        // strip a quarter of the screen tall, and it couldn't be pinched out).
        if scrollView.bounds.size != bounds.size { scrollView.bounds.size = bounds.size }
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        if scrollView.center != middle { scrollView.center = middle }
        if let meterView {
            let size = meterView.intrinsicContentSize
            let inset = safeAreaInsets
            meterView.frame = CGRect(x: (bounds.width - size.width) / 2, y: max(inset.top, 8) + 4,
                                     width: size.width, height: size.height)
        }
        onLayout?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindow?(window)
        if window != nil { requestFocus() }
    }

    /// Moves focus to the strip, e.g. after the reader menu closes. Asks the
    /// window's root controller to re-run focus too, because a request from
    /// a view outside the focused branch is otherwise ignored.
    func requestFocus() {
        guard window != nil, !scrollView.isFocused else { return }
        UIFocusSystem.focusSystem(for: self)?.requestFocusUpdate(to: scrollView)
        setNeedsFocusUpdate()
        if let root = window?.rootViewController {
            root.setNeedsFocusUpdate()
            root.updateFocusIfNeeded()
        } else {
            updateFocusIfNeeded()
        }
    }
}

final class WebtoonPageView: UIView {
    var kind: WebtoonItemKind?
    var url: URL?
    var loadTask: Task<Void, Never>?
    /// The column width (device pixels) the shown image was decoded for.
    private(set) var shownWidth: Int?
    private var image: WebtoonPageImage?
    private var tileLayers: [CALayer] = []
    private let spinner = UIActivityIndicatorView(style: .large)
    private let failureView = WebtoonPageFailureView()
    /// The page didn't load; it shows why and how to retry.
    private(set) var isShowingFailure = false
    private var pageLabel = ""
    static let placeholderColor = UIColor(white: 0.5, alpha: 0.12)
    #if os(iOS)
    /// Look Up (docs/LOOKUP.md): keeps this page's picture for a hold and
    /// draws the held bubble and the selection over it while Look Up is on.
    /// A hold reads the page through `WebtoonStripController.lookupSpot(atWindowPoint:)`.
    weak var lookupSession: ReaderSession?
    private var lookupHost: UIHostingController<WebtoonLookupLayer>?
    #endif

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isAccessibilityElement = true
        spinner.hidesWhenStopped = true
        addSubview(spinner)
        failureView.isHidden = true
        addSubview(failureView)
        showPlaceholder()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func prepare(kind: WebtoonItemKind, url: URL?, label: String, identifier: String) {
        if self.kind != kind || self.url != url {
            loadTask?.cancel()
            loadTask = nil
            showPlaceholder()
        }
        let changed = self.url != url
        self.kind = kind
        self.url = url
        #if os(iOS)
        if changed || lookupHost == nil { updateLookupLayer() }
        #endif
        pageLabel = label
        accessibilityLabel = isShowingFailure ? "\(label) didn't load" : label
        accessibilityIdentifier = identifier
    }

    func recycle() {
        loadTask?.cancel()
        loadTask = nil
        kind = nil
        url = nil
        showPlaceholder()
    }

    func showPlaceholder() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tileLayers.forEach { $0.removeFromSuperlayer() }
        tileLayers = []
        CATransaction.commit()
        image = nil
        shownWidth = nil
        #if os(iOS)
        updateLookupLayer()
        #endif
        backgroundColor = Self.placeholderColor
        accessibilityValue = "loading"
        accessibilityLabel = pageLabel
        accessibilityHint = nil
        isAccessibilityElement = true
        isShowingFailure = false
        failureView.isHidden = true
        spinner.startAnimating()
    }

    /// Try Again on a touch screen (Apple TV retries with Select).
    var onRetry: (() -> Void)? {
        get { failureView.onRetry }
        set { failureView.onRetry = newValue }
    }

    /// The page couldn't be loaded even after automatic retries. The strip
    /// keeps its place; Try Again (Select on Apple TV) retries.
    func showFailure(_ message: String, pageNumber: Int) {
        if !isShowingFailure { showPlaceholder() }
        isShowingFailure = true
        spinner.stopAnimating()
        failureView.configure(title: "Page \(pageNumber) didn't load", message: message)
        failureView.isHidden = false
        accessibilityValue = "failed"
        accessibilityLabel = "\(pageLabel) didn't load"
        accessibilityHint = Platform.retryHint.isEmpty ? nil : Platform.retryHint
        #if !os(tvOS)
        // VoiceOver reads the card's title and reason, then its Try Again
        // button, instead of the page as one element.
        isAccessibilityElement = false
        #endif
        setNeedsLayout()
    }

    func show(_ image: WebtoonPageImage) {
        self.image = image
        shownWidth = image.displayWidth
        isShowingFailure = false
        failureView.isHidden = true
        accessibilityLabel = pageLabel
        accessibilityHint = nil
        isAccessibilityElement = true
        spinner.stopAnimating()
        backgroundColor = .clear
        accessibilityValue = UITestingSeed.isUITesting ? "loaded" : nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tileLayers.forEach { $0.removeFromSuperlayer() }
        tileLayers = image.tiles.map { tile in
            let layer = CALayer()
            layer.contents = tile
            layer.contentsGravity = .resize
            layer.magnificationFilter = .linear
            layer.minificationFilter = .linear
            layer.allowsEdgeAntialiasing = false
            self.layer.addSublayer(layer)
            return layer
        }
        layoutTiles()
        CATransaction.commit()
        #if os(iOS)
        updateLookupLayer()
        #endif
    }

    #if os(iOS)
    private func updateLookupLayer() {
        guard let session = lookupSession, let page = url?.absoluteString else {
            lookupHost?.rootView = WebtoonLookupLayer(session: nil, page: "", image: nil)
            return
        }
        let root = WebtoonLookupLayer(session: session, page: page, image: image)
        if let lookupHost {
            lookupHost.rootView = root
        } else {
            let host = UIHostingController(rootView: root)
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            host.safeAreaRegions = []
            host.view.frame = bounds
            addSubview(host.view)
            lookupHost = host
        }
        // Above the tile layers, which `show` adds after the subviews.
        if let view = lookupHost?.view { bringSubviewToFront(view) }
    }
    #endif

    override func layoutSubviews() {
        super.layoutSubviews()
        spinner.center = CGPoint(x: bounds.midX, y: min(bounds.midY, 300))
        // As `PageFailureCard`: 16 pt from the edges, at most 640 pt wide.
        let size = failureView.sizeThatFits(CGSize(width: min(bounds.width - 32, 640), height: bounds.height))
        failureView.frame = CGRect(x: (bounds.width - size.width) / 2, y: max(0, min(bounds.midY, 360) - size.height / 2),
                                   width: size.width, height: size.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutTiles()
        CATransaction.commit()
        #if os(iOS)
        lookupHost?.view.frame = bounds
        #endif
    }

    /// Places tiles at whole device pixels. If the page is shown at another
    /// size than it was decoded for (the width setting just changed), the
    /// tiles stretch to fill until the new decode arrives.
    private func layoutTiles() {
        guard let image, !tileLayers.isEmpty else { return }
        let total = CGFloat(max(1, image.displayHeight))
        let scale = max(1, window?.screen.scale ?? traitCollection.displayScale)
        for (layer, tile) in zip(tileLayers, image.plan.tiles) {
            let y = (bounds.height * CGFloat(tile.displayY) / total * scale).rounded() / scale
            let maxY = (bounds.height * CGFloat(tile.displayY + tile.displayHeight) / total * scale).rounded() / scale
            layer.frame = CGRect(x: 0, y: y, width: bounds.width, height: maxY - y)
        }
    }
}

/// "Page 4 didn't load", the reason, and one way to retry: the Try Again
/// pill (John 2026-12-05: no "Tap to retry" line). On Apple TV it's drawn
/// as the focused control (the strip holds focus, and Select retries); on
/// touch screens it's a real button.
final class WebtoonPageFailureView: UIView {
    private let icon = UIImageView(image: UIImage(panelName: "exclamationmark.triangle"))
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let stack = UIStackView()
    var onRetry: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Only the Try Again button takes touches; the rest of the card
        // lets them through to the strip.
        isUserInteractionEnabled = !Platform.isTV
        // The paged reader's card: a dark plate whatever the app's
        // appearance, so its text reads on any page background.
        overrideUserInterfaceStyle = .dark
        backgroundColor = UIColor(white: 0.12, alpha: 0.92)
        layer.cornerRadius = Radius.card
        layer.cornerCurve = .continuous
        icon.tintColor = .supportingLabel
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title2)
        titleLabel.font = AppFont.uiFont(.headline)
        titleLabel.textColor = .label
        messageLabel.font = AppFont.uiFont(.callout)
        messageLabel.textColor = .supportingLabel
        messageLabel.numberOfLines = 2
        for label in [titleLabel, messageLabel] { label.textAlignment = .center }
        let retry = makeRetryControl()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16 // as PageFailureCard
        [icon, titleLabel, messageLabel, retry].forEach(stack.addArrangedSubview)
        addSubview(stack)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The white Try Again capsule, the same as the paged reader's
    /// `PageFailureCard`.
    private func makeRetryControl() -> UIView {
        #if os(tvOS)
        let label = PaddedLabel()
        label.text = "Try Again"
        label.font = AppFont.uiFont(.headline)
        label.textColor = .black
        label.backgroundColor = .white
        label.layer.masksToBounds = true
        label.textAlignment = .center
        // Select presses it, so VoiceOver calls it a button.
        label.accessibilityTraits = .button
        return label
        #else
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = .white
        config.baseForegroundColor = .black
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 36, bottom: 10, trailing: 36)
        config.attributedTitle = AttributedString("Try Again", attributes: AttributeContainer(
            [.font: AppFont.uiFont(.headline)]))
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in self?.onRetry?() })
        button.accessibilityIdentifier = "reader.webtoon.retry"
        return button
        #endif
    }

    /// Touches outside the button go to the strip (scrolling, the reader's taps).
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit is UIControl || hit?.superview is UIControl ? hit : nil
    }

    func configure(title: String, message: String) {
        titleLabel.text = title
        messageLabel.text = message
        setNeedsLayout()
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let fitted = stack.systemLayoutSizeFitting(CGSize(width: size.width - 2 * Self.inset, height: UIView.layoutFittingCompressedSize.height),
                                                   withHorizontalFittingPriority: .fittingSizeLevel,
                                                   verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: min(size.width, max(fitted.width + 2 * Self.inset, 300)), height: fitted.height + 2 * Self.inset)
    }

    /// Room around the card's content, as `PageFailureCard`'s padding.
    static let inset: CGFloat = 32

    override func layoutSubviews() {
        super.layoutSubviews()
        stack.frame = bounds.insetBy(dx: Self.inset, dy: Self.inset)
    }
}

/// A label with room around its text, for the Try Again pill: a capsule,
/// the same shape as the paged reader's `PageFailureCard`.
final class PaddedLabel: UILabel {
    var insets = UIEdgeInsets(top: 10, left: 36, bottom: 10, right: 36)

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }
}

/// Divider between two chapters, Mihon style: what you finished and what's next.
final class WebtoonBreakView: UIView {
    private let finishedLabel = UILabel()
    private let nextLabel = UILabel()
    /// "Next chapter is from <group>" (`ReleaseHandoff`), under Next.
    private let releaseLabel = UILabel()
    /// In a list that moves on after a number of chapters: the list's next
    /// series, under Next. Scrolling on keeps reading this series.
    private let nextSeriesButton = UIButton(type: .system)
    private var onNextSeries: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        nextSeriesButton.titleLabel?.font = AppFont.uiFont(.headline)
        nextSeriesButton.titleLabel?.numberOfLines = 2
        nextSeriesButton.titleLabel?.textAlignment = .center
        nextSeriesButton.isHidden = true
        nextSeriesButton.accessibilityIdentifier = "reader.webtoon.break.nextSeries"
        nextSeriesButton.addAction(UIAction { [weak self] _ in self?.onNextSeries?() }, for: .primaryActionTriggered)
        nextSeriesButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nextSeriesButton)
        finishedLabel.font = AppFont.uiFont(.callout)
        finishedLabel.textColor = .supportingLabel
        nextLabel.font = AppFont.uiFont(.title3)
        nextLabel.textColor = .label
        releaseLabel.font = AppFont.uiFont(.callout)
        releaseLabel.textColor = .tintColor
        releaseLabel.accessibilityIdentifier = "reader.webtoon.break.release"
        for label in [finishedLabel, nextLabel, releaseLabel] {
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            finishedLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            finishedLabel.bottomAnchor.constraint(equalTo: centerYAnchor, constant: -6),
            nextLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            nextLabel.topAnchor.constraint(equalTo: centerYAnchor, constant: 6),
            releaseLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            releaseLabel.topAnchor.constraint(equalTo: nextLabel.bottomAnchor, constant: 8),
            nextSeriesButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            nextSeriesButton.topAnchor.constraint(equalTo: nextLabel.bottomAnchor, constant: 8),
            nextSeriesButton.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
        ])
        isAccessibilityElement = true
        accessibilityIdentifier = "reader.webtoon.break"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `nextSeries`: where the list moves on, the next series' title; nil
    /// anywhere else.
    func configure(finished finishedTitle: String?, next nextTitle: String, releaseNote: String? = nil,
                   nextSeries: String? = nil, onNextSeries: (() -> Void)? = nil) {
        finishedLabel.text = finishedTitle.map { "Finished \($0)" }
        nextLabel.text = "Next: \(nextTitle)"
        releaseLabel.text = releaseNote
        // Like the end card: the next series takes the release note's place.
        releaseLabel.isHidden = releaseNote == nil || nextSeries != nil
        self.onNextSeries = onNextSeries
        nextSeriesButton.setTitle(nextSeries.map { "Next Series: \($0)" }, for: .normal)
        nextSeriesButton.isHidden = nextSeries == nil
        // One element for the labels; with the button, its parts read (and
        // focus) on their own.
        isAccessibilityElement = nextSeries == nil
        accessibilityLabel = [nextTitle, releaseNote].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Footer after the series' last chapter: "No more chapters", or in a
/// list's Start Reading the list's next series, which a tap (Select on
/// Apple TV) opens.
final class WebtoonEndView: UIView {
    private let label = UILabel()
    private let nextButton = UIButton(type: .system)
    private var onNext: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.text = "No more chapters"
        label.font = AppFont.uiFont(.title3)
        label.textColor = .supportingLabel
        label.textAlignment = .center
        nextButton.titleLabel?.font = AppFont.uiFont(.headline)
        nextButton.titleLabel?.numberOfLines = 2
        nextButton.titleLabel?.textAlignment = .center
        nextButton.isHidden = true
        nextButton.accessibilityIdentifier = "reader.webtoon.nextSeries"
        nextButton.addAction(UIAction { [weak self] _ in self?.onNext?() }, for: .primaryActionTriggered)
        let stack = UIStackView(arrangedSubviews: [label, nextButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
        ])
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = "reader.webtoon.end"
    }

    /// `nextSeries`: the list's next series, nil when there is none.
    func configure(nextSeries: String?, onNext: (() -> Void)?) {
        self.onNext = onNext
        // Like the paged card: the next series in place of "No more chapters".
        label.isHidden = nextSeries != nil
        nextButton.setTitle(nextSeries.map { "Next Series: \($0)" }, for: .normal)
        nextButton.isHidden = nextSeries == nil
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// Smooth remote-driven scrolling: clicks glide to a target (presses in a
/// row add up), and holding a direction scrolls continuously, speeding up
/// the longer it's held. Also runs auto-scroll and game controller stick
/// scrolling. Motion is timed by the clock, not by frame count, so a slow
/// frame never shortens a step, and the position is tracked below a pixel
/// so slow auto-scroll still moves smoothly.
///
/// Clicks, holds and (Apple TV) touch-surface drags all move one target,
/// and the strip follows it with `SmoothFollower`, so its speed never jumps
/// from one frame to the next: a click mid-glide, a click turning into a
/// hold, a hold letting go and uneven touch samples all blend (John,
/// 2026-12-08: "it skips around as I scroll down both using touchpad and
/// buttons"). Before, each click restarted an ease-out at full speed and a
/// hold started at a viewport a second from a standstill.
@MainActor
final class WebtoonScrollDriver {
    weak var scrollView: UIScrollView?
    /// Largest offset in points.
    var maxOffset: () -> CGFloat = { 0 }
    var onMove: (() -> Void)?
    /// Whether the strip has nothing more to load below; auto-scroll stops
    /// at the bottom then, and otherwise waits there for the next chapter.
    var atEnd: () -> Bool = { true }
    /// Auto-scroll reached the end of the series and stopped.
    var onAutoScrollEnded: (() -> Void)?
    /// Each frame while moving: the time since the last frame and the
    /// display's frame duration, in seconds (the frame-rate meter).
    var onFrame: ((CFTimeInterval, CFTimeInterval) -> Void)?
    /// The strip started moving (the display link started).
    var onStart: (() -> Void)?
    /// The strip came to rest.
    var onIdle: (() -> Void)?
    /// A finger (or trackpad) is dragging the strip. The display link keeps
    /// running meanwhile so the screen stays at its full refresh rate.
    private var interacting = false
    /// Auto-scroll speed level, or nil when auto-scroll is off.
    var autoLevel: Int? {
        didSet { if autoLevel != nil { start() } }
    }
    /// Game controller stick speed, in points per second (positive is down).
    var stickVelocity: CGFloat = 0 {
        didSet { if stickVelocity != 0 { start() } }
    }
    private(set) var target: CGFloat?
    /// Follows `target` (nil when nothing chases it).
    private var follower: SmoothFollower?
    /// The unrounded position; the scroll view gets it snapped to pixels.
    private var exactY: CGFloat = 0
    private var holdDirection: CGFloat = 0
    /// Momentum after a swipe, in points per second.
    private var flingVelocity: CGFloat = 0
    private var holdStart: CFTimeInterval = 0
    private var lastTick: CFTimeInterval = 0
    /// The display link's timestamp at the previous frame (0 at a start).
    private var lastFrame: CFTimeInterval = 0
    /// The offset the previous frame showed, for `onMotion`.
    private var lastShownOffset: CGFloat = 0
    /// Each frame while moving: how far the strip moved since the previous
    /// frame, in points, whoever moved it (the meter's jump count).
    var onMotion: ((CGFloat) -> Void)?
    private var link: CADisplayLink?
    /// How long a press must be held before it turns into continuous scrolling.
    let holdDelay: CFTimeInterval = 0.5
    /// About how long one click's glide takes (the follower's smooth time).
    let glideDuration: CFTimeInterval = 0.16
    /// Apple TV touch surface: how closely the strip trails the finger. Short
    /// enough to feel attached, long enough to even out touch samples that
    /// arrive unevenly against the frames.
    let fingerSmoothing: CFTimeInterval = 0.05

    private final class Proxy: NSObject {
        weak var driver: WebtoonScrollDriver?
        @objc func tick(_ link: CADisplayLink) { MainActor.assumeIsolated { driver?.tick(link) } }
    }

    var isActive: Bool { link != nil }

    /// Coasting after a swipe: a finger touching down stops it.
    var isCoasting: Bool { flingVelocity != 0 }

    /// The display link's frame rate: the screen's full rate (120 Hz on
    /// ProMotion, 60 elsewhere). Without asking, a ProMotion screen may run
    /// a custom display link at 60 or lower, which reads as choppy next to
    /// the system's own 120 Hz scrolling.
    static func frameRateRange(screenMaximum fps: Int) -> CAFrameRateRange {
        let maxRate = Float(max(60, fps))
        return CAFrameRateRange(minimum: min(80, maxRate), maximum: maxRate, preferred: maxRate)
    }

    /// A drag started: keep frames coming at the full rate until it ends.
    func beginInteraction() {
        interacting = true
        start()
    }

    func endInteraction() {
        interacting = false
        stopIfIdle()
    }

    /// Coasts after a swipe, slowing down like a scroll view does.
    func fling(velocity: CGFloat) {
        target = nil
        flingVelocity = velocity
        if abs(velocity) > 20 { start() }
    }

    func glide(to y: CGFloat) {
        chase(y, smoothing: glideDuration)
    }

    /// Apple TV touch surface: the strip trails the finger's spot closely.
    func follow(to y: CGFloat) {
        chase(y, smoothing: fingerSmoothing)
    }

    /// Moves the target; the strip keeps whatever speed it has and blends
    /// toward it (a coast after a swipe carries on into the glide).
    private func chase(_ y: CGFloat, smoothing: CFTimeInterval) {
        guard let scrollView else { return }
        let carried = flingVelocity
        flingVelocity = 0
        target = min(max(0, y), maxOffset())
        if var f = follower {
            f.smoothTime = smoothing
            follower = f
        } else {
            let at = link == nil ? scrollView.contentOffset.y : exactY
            follower = SmoothFollower(position: Double(at), velocity: Double(carried), smoothTime: smoothing)
        }
        start()
    }

    /// Ends a touch-surface drag: eases into `y` and stops there, or coasts
    /// at `velocity` (points per second) when it's a flick.
    func release(at y: CGFloat, velocity: CGFloat) {
        if velocity != 0 {
            target = nil
            follower = nil
            fling(velocity: velocity)
        } else {
            chase(y, smoothing: glideDuration)
        }
    }

    func beginHold(forward: Bool) {
        flingVelocity = 0
        holdDirection = forward ? 1 : -1
        holdStart = CACurrentMediaTime()
        start()
    }

    func endHold() {
        guard holdDirection != 0 else { return }
        let wasContinuous = CACurrentMediaTime() - holdStart >= holdDelay
        holdDirection = 0
        // A long hold eases to a stop from its speed, without coming back;
        // a click keeps gliding to its target.
        if wasContinuous, let f = follower {
            target = min(max(0, CGFloat(f.stopTarget)), maxOffset())
        } else if wasContinuous, target == nil {
            stopIfIdle()
        }
    }

    func stop() {
        target = nil
        follower = nil
        flingVelocity = 0
        holdDirection = 0
        autoLevel = nil
        stickVelocity = 0
        interacting = false
        link?.invalidate()
        link = nil
        onIdle?()
    }

    /// Content above moved by `delta` points; keep the glide in step.
    func shift(by delta: CGFloat) {
        guard delta != 0, let t = target else { return }
        target = t + delta
        follower?.position += Double(delta)
    }

    private func start() {
        guard link == nil else { return }
        lastTick = CACurrentMediaTime()
        lastFrame = 0
        exactY = scrollView?.contentOffset.y ?? 0
        let proxy = Proxy()
        proxy.driver = self
        let link = CADisplayLink(target: proxy, selector: #selector(Proxy.tick(_:)))
        let fps = scrollView?.window?.windowScene?.screen.maximumFramesPerSecond ?? 60
        link.preferredFrameRateRange = Self.frameRateRange(screenMaximum: fps)
        link.add(to: .main, forMode: .common)
        self.link = link
        onStart?()
    }

    private func stopIfIdle() {
        if target == nil && holdDirection == 0 && flingVelocity == 0 && autoLevel == nil && stickVelocity == 0 && !interacting {
            follower = nil
            link?.invalidate()
            link = nil
            onIdle?()
        }
    }

    private func tick(_ link: CADisplayLink) {
        guard let scrollView else { stop(); return }
        if lastFrame > 0 {
            onFrame?(link.timestamp - lastFrame, link.targetTimestamp - link.timestamp)
            onMotion?(scrollView.contentOffset.y - lastShownOffset)
        }
        lastFrame = link.timestamp
        lastShownOffset = scrollView.contentOffset.y
        // Positions are for the moment this frame reaches the screen, and
        // steps are measured between those moments, so every frame moves by
        // the same amount at a steady rate (the time this code happens to
        // run at varies, which reads as judder at 120 Hz).
        let now = link.targetTimestamp
        let dt = min(0.25, max(0, now - lastTick))
        lastTick = now
        let scale = max(1, scrollView.traitCollection.displayScale)
        // Something else moved the strip (a swipe, a re-layout): follow it.
        if abs(exactY - scrollView.contentOffset.y) >= 1 / scale { exactY = scrollView.contentOffset.y }
        var y = exactY
        let holding = holdDirection != 0 && now - holdStart >= holdDelay
        if holding {
            // A hold moves the target on from the click's step it started
            // with, faster the longer it's held; the strip follows it.
            let speed = WebtoonScrolling.holdSpeed(heldFor: now - holdStart - holdDelay,
                                                   viewport: Double(scrollView.bounds.height))
            let from = target ?? y
            target = min(max(0, from + holdDirection * CGFloat(speed) * CGFloat(dt)), maxOffset())
        }
        if target != nil, follower == nil {
            follower = SmoothFollower(position: Double(y), smoothTime: glideDuration)
        }
        if let t = target, var f = follower {
            f.position = Double(y)
            f.step(toward: Double(t), dt: dt)
            y = CGFloat(f.position)
            if !holding, !interacting, f.hasSettled(at: Double(t)) {
                y = t
                target = nil
                follower = nil
            } else {
                follower = f
            }
        } else if flingVelocity != 0 {
            y += flingVelocity * CGFloat(dt)
            flingVelocity *= CGFloat(pow(0.998, dt * 1000))
            if abs(flingVelocity) < 10 || y <= 0 || y >= maxOffset() { flingVelocity = 0 }
        } else if stickVelocity != 0 || autoLevel != nil {
            y += stickVelocity * CGFloat(dt)
            if let level = autoLevel {
                let next = WebtoonAutoScroll.advance(offset: Double(min(y, maxOffset())), dt: dt, level: level,
                                                     viewport: Double(scrollView.bounds.height),
                                                     maxOffset: Double(maxOffset()), atEnd: atEnd())
                if let next {
                    y = CGFloat(next)
                } else {
                    autoLevel = nil
                    onAutoScrollEnded?()
                }
            }
        } else if interacting {
            // The finger moves the strip; this frame only keeps the rate up.
            exactY = scrollView.contentOffset.y
            return
        } else if holdDirection == 0 {
            stopIfIdle()
            return
        }
        y = min(max(0, y), maxOffset())
        exactY = y
        let snapped = (y * scale).rounded() / scale
        if snapped != scrollView.contentOffset.y {
            scrollView.contentOffset.y = snapped
        }
        onMove?()
        stopIfIdle()
    }
}
