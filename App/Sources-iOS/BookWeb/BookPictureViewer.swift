import SwiftUI
import UIKit
import MangaCore

/// Picture zoom in the WebKit book reader (iPhone and iPad), like Photos
/// (docs/BOOKS-AND-PDF.md, "Picture zoom"; rules in MangaCore
/// `BookPictureZoom`). Text never zooms.
///
/// - A pinch that starts on a picture lifts it out of the page; it follows
///   the fingers. Let go near its own size and it settles back; let go
///   bigger (or spreading fast) and it stays as a full-screen viewer.
/// - Holding a finger on a picture opens the viewer, and so does a double
///   tap (`BookReaderView` tells a double tap from a single one).
/// - In the viewer: pinch and pan (a scroll view), double tap zooms in or
///   back to fit, and a tap, a swipe down at fit, or a pinch well under
///   fit puts the picture back into the page.
///
/// The pinch and the hold are recognizers on the window, as in the paged
/// reader (`WindowPinch`): on the page itself they lost to the reader's
/// taps. They only begin on a picture, so a pinch or a hold on text leaves
/// every other gesture alone. The view lets touches through while idle.
@MainActor
final class BookPictureViewer: UIView {
    enum Phase { case idle, lifting, settling, viewing, closing }
    private(set) var phase: Phase = .idle {
        didSet {
            if (phase == .idle) != (oldValue == .idle) { onActiveChange(phase != .idle) }
            accessibilityViewIsModal = phase == .viewing
        }
    }

    /// Whether a pinch or hold may start now (no options, panel or sheet).
    var canStart: () -> Bool = { false }
    /// The picture under a point in this view's coordinates.
    var pictureAt: (CGPoint) -> (BookWebSection, BookWebPicture)? = { _ in nil }
    var onActiveChange: (Bool) -> Void = { _ in }
    /// The page's colour: the viewer's ground, and what covers the
    /// picture's place in the page while it's out.
    var pageColor: UIColor = .black {
        didSet {
            backdrop.backgroundColor = pageColor
            hole.backgroundColor = pageColor
        }
    }

    private let backdrop = UIView()
    private let hole = UIView()
    private let imageView = UIImageView()
    private let scrollView = UIScrollView()
    private let pinch = UIPinchGestureRecognizer()
    private let hold = UILongPressGestureRecognizer()
    private let singleTap = UITapGestureRecognizer()
    private let doubleTap = UITapGestureRecognizer()
    private let swipe = UIPanGestureRecognizer()
    private weak var host: UIView?

    /// The picture's place in the page, in this view's coordinates, and
    /// the size the view had then (after a rotation the page moved, so the
    /// picture fades instead of flying back).
    private var source: CGRect = .zero
    private var sourceBounds: CGSize = .zero
    private var picture: BookWebPicture?
    private var loadTask: Task<Void, Never>?
    // The lift: the unbanded frame that follows the fingers exactly, and
    // what it was rebased on (when a finger joins or leaves).
    private var liftBase: CGRect = .zero
    private var liftAnchor: CGPoint = .zero
    private var liftScale: CGFloat = 1
    private var liftTouches = 0
    private var liftRaw: CGRect = .zero
    /// The viewer's zoom while its pinch moves (the scroll view's own
    /// value jumps back to fit as soon as the fingers lift).
    private var pinchZoom: CGFloat = 1
    private var laidOutSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        backdrop.alpha = 0
        backdrop.isUserInteractionEnabled = false
        hole.isUserInteractionEnabled = false
        imageView.contentMode = .scaleAspectFit
        imageView.isAccessibilityElement = true
        imageView.accessibilityTraits = .image
        imageView.accessibilityIdentifier = "book.pictureViewer.image"
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = BookPictureZoom.viewerMaxZoom
        scrollView.bouncesZoom = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        scrollView.isHidden = true
        scrollView.pinchGestureRecognizer?.addTarget(self, action: #selector(viewerPinch(_:)))
        addSubview(hole)
        addSubview(backdrop)
        addSubview(scrollView)
        accessibilityIdentifier = "book.pictureViewer"

        pinch.addTarget(self, action: #selector(liftPinch(_:)))
        pinch.delegate = self
        hold.addTarget(self, action: #selector(holdPicture(_:)))
        hold.minimumPressDuration = 0.45
        hold.delegate = self

        doubleTap.numberOfTapsRequired = 2
        doubleTap.addTarget(self, action: #selector(zoomToggle(_:)))
        singleTap.addTarget(self, action: #selector(tapClose(_:)))
        singleTap.require(toFail: doubleTap)
        swipe.addTarget(self, action: #selector(swipeDown(_:)))
        swipe.delegate = self
        addGestureRecognizer(doubleTap)
        addGestureRecognizer(singleTap)
        addGestureRecognizer(swipe)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Window recognizers

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window {
            guard host !== window else { return }
            detach()
            window.addGestureRecognizer(pinch)
            window.addGestureRecognizer(hold)
            host = window
        } else {
            detach()
            finish()
        }
    }

    private func detach() {
        host?.removeGestureRecognizer(pinch)
        host?.removeGestureRecognizer(hold)
        host = nil
    }

    /// Idle: every touch goes to the page below.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        phase == .viewing ? super.hitTest(point, with: event) : nil
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        backdrop.frame = bounds
        guard bounds.size != laidOutSize else { return }
        let rotated = laidOutSize != .zero
        laidOutSize = bounds.size
        guard rotated, phase != .idle else { return }
        // Turned while a picture is out: the viewer shows it fitted to
        // the new screen; one still in the fingers goes back (it fades,
        // as the page moved).
        if phase == .viewing {
            scrollView.frame = bounds
            fitScroll(to: fitRect())
        } else if phase == .lifting || phase == .settling {
            putBack()
        }
    }

    /// The picture fitted to the screen, centered.
    private func fitRect() -> CGRect {
        let size = imageView.image?.size ?? source.size
        let fit = BookPictureZoom.fit(width: size.width, height: size.height,
                                      inWidth: bounds.width, height: bounds.height)
        return CGRect(x: (bounds.width - fit.width) / 2, y: (bounds.height - fit.height) / 2,
                      width: fit.width, height: fit.height)
    }

    // MARK: Taking a picture out of the page

    /// Picks the picture up: its image (as on screen now, then its file),
    /// and a patch of page colour over its place in the page.
    private func take(_ web: BookWebSection, _ picture: BookWebPicture) {
        loadTask?.cancel()
        self.picture = picture
        source = web.frame(of: picture, in: self)
        sourceBounds = bounds.size
        imageView.image = web.snapshot(of: picture)
        imageView.accessibilityLabel = picture.description.isEmpty ? "Picture" : picture.description
        imageView.accessibilityHint = Platform.isMac ? "Puts it back in the page" : "Double-tap to put it back in the page"
        imageView.transform = .identity
        imageView.frame = source
        addSubview(imageView)
        hole.frame = source
        hole.isHidden = false
        backdrop.alpha = 0
        loadTask = Task { [weak self, weak web] in
            guard let web, let image = await web.fullImage(of: picture) else { return }
            guard let self, !Task.isCancelled, self.picture == picture else { return }
            self.imageView.image = image
        }
    }

    /// Opens the viewer at once (a hold, a double tap, VoiceOver).
    func open(_ web: BookWebSection, _ picture: BookWebPicture) {
        guard phase == .idle else { return }
        take(web, picture)
        phase = .settling
        if UIAccessibility.isReduceMotionEnabled {
            imageView.frame = fitRect()
            imageView.alpha = 0
            UIView.animate(withDuration: 0.2, animations: {
                self.imageView.alpha = 1
                self.backdrop.alpha = 1
            }, completion: { _ in self.enterViewer(at: self.fitRect()) })
        } else {
            settle(from: source)
        }
        UIAccessibility.post(notification: .screenChanged, argument: imageView)
    }

    @objc private func liftPinch(_ recognizer: UIPinchGestureRecognizer) {
        let location = recognizer.location(in: self)
        let touches = recognizer.numberOfTouches
        switch recognizer.state {
        case .began:
            guard phase == .idle, let (web, picture) = pictureAt(location) else { return }
            take(web, picture)
            liftBase = source
            liftRaw = source
            liftAnchor = location
            liftScale = recognizer.scale
            liftTouches = touches
            phase = .lifting
        case .changed:
            guard phase == .lifting else { return }
            if touches != liftTouches {
                // A finger joined or left: carry on from here.
                liftBase = liftRaw
                liftAnchor = location
                liftScale = recognizer.scale
                liftTouches = touches
            }
            drawLift(scale: recognizer.scale, at: location)
        case .ended, .cancelled, .failed:
            guard phase == .lifting else { return }
            let zoom = imageView.frame.width / max(1, source.width)
            if recognizer.state == .ended,
               BookPictureZoom.staysOpen(zoom: Double(zoom), velocity: Double(recognizer.velocity)) {
                phase = .settling
                settle(from: imageView.frame)
            } else {
                putBack()
            }
        default: break
        }
    }

    /// The fingers' frame, eased under the picture's own size.
    private func drawLift(scale: CGFloat, at location: CGPoint) {
        let m = scale / max(0.0001, liftScale)
        let raw = CGRect(x: location.x - (liftAnchor.x - liftBase.minX) * m,
                         y: location.y - (liftAnchor.y - liftBase.minY) * m,
                         width: liftBase.width * m, height: liftBase.height * m)
        liftRaw = raw
        let total = raw.width / max(1, source.width)
        let drawn = BookPictureZoom.liftZoom(Double(total))
        let k = CGFloat(drawn) / max(0.0001, total)
        imageView.frame = CGRect(x: location.x - (location.x - raw.minX) * k,
                                 y: location.y - (location.y - raw.minY) * k,
                                 width: raw.width * k, height: raw.height * k)
        backdrop.alpha = CGFloat(BookPictureZoom.backdrop(zoom: drawn))
    }

    @objc private func holdPicture(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, phase == .idle,
              let (web, picture) = pictureAt(recognizer.location(in: self)) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        open(web, picture)
    }

    // MARK: The viewer

    /// From where the picture is drawn now to its place in the viewer:
    /// fitted, or (bigger than fit) as big as it is, slid inside.
    private func settle(from frame: CGRect) {
        let fit = fitRect()
        var target = fit
        if frame.width > fit.width {
            let settled = BookPictureZoom.settledViewerFrame(
                .init(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height),
                fitWidth: fit.width, screenWidth: bounds.width, screenHeight: bounds.height)
            target = CGRect(x: settled.x, y: settled.y, width: settled.width, height: settled.height)
        }
        imageView.frame = frame
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            self.imageView.frame = target
            self.backdrop.alpha = 1
        }, completion: { _ in
            guard self.phase == .settling else { return }
            self.enterViewer(at: target)
        })
    }

    /// Hands the picture to the scroll view, drawn exactly where it is.
    private func enterViewer(at frame: CGRect) {
        imageView.alpha = 1
        scrollView.frame = bounds
        scrollView.isHidden = false
        scrollView.addSubview(imageView)
        fitScroll(to: frame)
        phase = .viewing
    }

    /// Sets the scroll view so the picture is drawn at `frame` (fit or
    /// bigger).
    private func fitScroll(to frame: CGRect) {
        let fit = fitRect()
        scrollView.zoomScale = 1
        imageView.transform = .identity
        imageView.frame = CGRect(origin: .zero, size: fit.size)
        scrollView.contentSize = fit.size
        let zoom = min(BookPictureZoom.viewerMaxZoom, max(1, frame.width / max(1, fit.width)))
        scrollView.zoomScale = zoom
        center()
        let size = scrollView.contentSize
        scrollView.contentOffset = CGPoint(x: size.width > bounds.width ? -frame.minX : 0,
                                           y: size.height > bounds.height ? -frame.minY : 0)
    }

    /// A picture smaller than the screen along a side sits in its middle.
    private func center() {
        let size = scrollView.contentSize
        imageView.center = CGPoint(x: max(size.width, scrollView.bounds.width) / 2,
                                   y: max(size.height, scrollView.bounds.height) / 2)
    }

    @objc private func zoomToggle(_ recognizer: UITapGestureRecognizer) {
        guard phase == .viewing else { return }
        let target = CGFloat(BookPictureZoom.viewerDoubleTap(from: Double(scrollView.zoomScale)))
        guard target > 1 else {
            scrollView.setZoomScale(1, animated: true)
            return
        }
        let point = recognizer.location(in: imageView)
        let size = CGSize(width: scrollView.bounds.width / target, height: scrollView.bounds.height / target)
        scrollView.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                                   width: size.width, height: size.height), animated: true)
    }

    @objc private func tapClose(_ recognizer: UITapGestureRecognizer) {
        guard phase == .viewing else { return }
        putBack()
    }

    @objc private func viewerPinch(_ recognizer: UIPinchGestureRecognizer) {
        guard phase == .viewing else { return }
        switch recognizer.state {
        case .began, .changed: pinchZoom = scrollView.zoomScale
        case .ended:
            if pinchZoom < CGFloat(BookPictureZoom.viewerCloseZoom) { putBack() }
            pinchZoom = 1
        default: pinchZoom = 1
        }
    }

    @objc private func swipeDown(_ recognizer: UIPanGestureRecognizer) {
        guard phase == .viewing else { return }
        let dy = max(0, recognizer.translation(in: self).y)
        switch recognizer.state {
        case .changed:
            scrollView.transform = CGAffineTransform(translationX: recognizer.translation(in: self).x * 0.5, y: dy)
            backdrop.alpha = 1 - min(0.7, dy / max(1, bounds.height * 0.6))
        case .ended where BookPictureZoom.swipeCloses(dy: Double(dy), velocity: Double(recognizer.velocity(in: self).y)):
            putBack()
        default:
            UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                           options: [.allowUserInteraction]) {
                self.scrollView.transform = .identity
                self.backdrop.alpha = 1
            }
        }
    }

    // MARK: Back into the page

    /// The picture goes back to its place in the page; after a rotation
    /// (the page moved) it fades instead.
    func putBack() {
        guard phase != .idle, phase != .closing else { return }
        let drawn = imageView.convert(imageView.bounds, to: self)
        phase = .closing
        imageView.layer.removeAllAnimations()
        scrollView.transform = .identity
        imageView.transform = .identity
        addSubview(imageView)
        imageView.frame = drawn
        scrollView.isHidden = true
        let back = bounds.size == sourceBounds && !UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: back ? 0.3 : 0.2, delay: 0, usingSpringWithDamping: back ? 0.92 : 1,
                       initialSpringVelocity: 0, options: [.beginFromCurrentState], animations: {
            if back {
                self.imageView.frame = self.source
            } else {
                self.imageView.alpha = 0
            }
            self.backdrop.alpha = 0
        }, completion: { _ in self.finish() })
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    private func finish() {
        loadTask?.cancel()
        loadTask = nil
        imageView.removeFromSuperview()
        imageView.image = nil
        imageView.alpha = 1
        imageView.transform = .identity
        scrollView.zoomScale = 1
        scrollView.isHidden = true
        scrollView.transform = .identity
        hole.isHidden = true
        backdrop.alpha = 0
        picture = nil
        phase = .idle
    }

    // UIView asks this for its own recognizers (taps, swipe), and as their
    // delegate it is also asked for the window's pinch and hold.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if recognizer === swipe {
            // Only at fit, and only mostly downward: zoomed, the scroll
            // view pans.
            guard phase == .viewing, scrollView.zoomScale <= 1.01 else { return false }
            let v = swipe.velocity(in: self)
            return v.y > 0 && v.y > abs(v.x)
        }
        if recognizer === pinch || recognizer === hold {
            // The window's pinch and hold: only from rest, on a picture.
            guard phase == .idle, window != nil, canStart() else { return false }
            return pictureAt(recognizer.location(in: self)) != nil
        }
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    override func accessibilityPerformEscape() -> Bool {
        guard phase == .viewing else { return false }
        putBack()
        return true
    }
}

extension BookPictureViewer: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        center()
        if scrollView.pinchGestureRecognizer?.state == .changed { pinchZoom = scrollView.zoomScale }
    }
}

extension BookPictureViewer: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard recognizer === pinch || recognizer === hold else { return true }
        return bounds.contains(touch.location(in: self))
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        recognizer === pinch || recognizer === hold
    }
}

/// The viewer in SwiftUI, over the whole reader.
struct BookPictureViewerLayer: UIViewRepresentable {
    let viewer: BookPictureViewer
    let session: BookReaderSession
    /// Whether a pinch or hold may start (no options or panel open).
    let canStart: Bool

    func makeUIView(context: Context) -> BookPictureViewer { viewer }

    func updateUIView(_ view: BookPictureViewer, context: Context) {
        let session = self.session
        let canStart = self.canStart
        view.pageColor = session.settings.theme.backgroundColor
        view.canStart = { canStart }
        view.pictureAt = { [weak view] point in
            guard let view else { return nil }
            return session.picture(at: point, in: view)
        }
        view.onActiveChange = { active in session.isPictureZoomed = active }
        session.closePicture = { [weak view] in view?.putBack() }
        // Weak session: it stores this closure, so a strong one would keep every book.
        session.openPicture = { [weak view, weak session] picture in
            guard let view, let web = session?.shownWebSection(picture.section) else { return }
            view.open(web, picture)
        }
    }
}
