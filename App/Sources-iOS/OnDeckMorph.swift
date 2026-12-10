import SwiftUI
import UIKit
import MangaCore

/// The reader closing into the On Deck bar, a little like the Mac's genie
/// minimize (John, 2026-12-09: "when i close the reader, I'd like the reader
/// UI to 'morph' into the on deck row a bit like a genie effect").
///
/// When a close leaves the series On Deck, the reader is pictured as it is
/// on screen (bars and all, or where a swipe to close left it), dismissed
/// at once with no slide, and the picture is drawn in thin strips over the
/// app (`OnDeckGenie` gives each strip's place) as it squeezes down into
/// the bar. The bar itself is clear until the picture is nearly there, then
/// the two cross-fade. Reduce Motion: the picture fades out while the bar
/// fades in, nothing moves. A close that doesn't leave it On Deck (the end
/// of the last chapter, On Deck off) closes as before. See docs/ON_DECK.md.
@MainActor
@Observable
final class OnDeckMorph {
    static let shared = OnDeckMorph()

    /// The genie's length.
    static var duration: Double { 0.5 * slowdown }
    /// The cross-fade into the bar at the genie's end.
    static var fade: Double { 0.16 * slowdown }
    /// Reduce Motion's cross-fade.
    static var reducedFade: Double { 0.25 * slowdown }
    /// UI tests only (`-slowOnDeckMorph`): eight times slower, so
    /// screenshots catch its frames (`OnDeckMorphUITests`).
    private static var slowdown: Double {
        UITestingSeed.isUITesting && UITestingSeed.arguments.contains("-slowOnDeckMorph") ? 8 : 1
    }

    /// The bar's opacity: 0 while the reader closes into it, so it fades in
    /// only at the end.
    private(set) var barOpacity: Double = 1
    /// A reader is closing into the bar: the bar appears where it sits,
    /// without its slide up, so the picture can aim at it.
    private(set) var isRunning = false

    /// Each On Deck bar on screen (one per tab on iPhone), by its own id:
    /// its frame in the window. They all sit in the same place.
    @ObservationIgnored private var bars: [UUID: CGRect] = [:]
    /// Tab views that can show the bar (`IOSMainTabs`). None: nothing to
    /// close into (a reader opened from a demo or a test screen).
    @ObservationIgnored private var hosts = 0
    @ObservationIgnored private var stage: OnDeckMorphStage?
    @ObservationIgnored private var window: UIWindow?

    /// How the bar comes and goes: up from the bottom with a fade, or, while
    /// a reader closes into it, in place (the picture is aiming at it).
    static var onDeckTransition: AnyTransition {
        shared.isRunning ? .identity : .move(edge: .bottom).combined(with: .opacity)
    }

    // MARK: The bar and its host report in

    func hostAppeared() { hosts += 1 }
    func hostDisappeared() { hosts = max(0, hosts - 1) }

    func reportBar(_ id: UUID, frame: CGRect) {
        bars[id] = frame
        if let stage, frame.width > 0, frame.height > 0 { stage.target = frame }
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

    // MARK: Closing the reader

    /// Call after the reader's session closed (which leaves its entry).
    /// When the series is On Deck now, takes over the closing: pictures
    /// the reader, dismisses it with no animation and morphs the picture
    /// into the bar; true then. False: the reader dismisses as usual.
    func closeReader(series: SeriesRef, model: AppModel, drag: ReaderCloseDrag?, reduceMotion: Bool,
                     dismiss: @escaping () -> Void) -> Bool {
        guard hosts > 0, !isRunning, model.onDeckEntry?.series == series,
              let shot = Self.pictureOfReader() else { return false }
        var source = shot.frame
        var image = shot.image
        if let drag, drag.offset != .zero {
            // A swipe to close left it moved and shrunk: start from there.
            let visual = drag.visualFrame(in: shot.frame, reduceMotion: reduceMotion).intersection(shot.frame)
            let pixels = CGRect(x: (visual.minX - shot.frame.minX) * shot.scale,
                                y: (visual.minY - shot.frame.minY) * shot.scale,
                                width: visual.width * shot.scale, height: visual.height * shot.scale).integral
            if !visual.isEmpty, let cropped = image.cropping(to: pixels) {
                image = cropped
                source = visual
            }
        }
        isRunning = true
        barOpacity = 0
        let stage = OnDeckMorphStage(strips: Self.strips(of: image, scale: shot.scale), source: source,
                                     target: barFrame ?? source)
        self.stage = stage
        show(stage, in: shot.scene)
        // The picture is up over the reader (the same pixels); now the
        // reader goes from under it, then the picture moves.
        DispatchQueue.main.async {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { dismiss() }
            DispatchQueue.main.async { self.run(stage, reduceMotion: reduceMotion) }
        }
        return true
    }

    private func run(_ stage: OnDeckMorphStage, reduceMotion: Bool) {
        guard self.stage === stage else { return }
        guard !reduceMotion, let target = barFrame else {
            // Reduce Motion, or no bar to aim at: a cross-fade.
            withAnimation(.easeOut(duration: Self.reducedFade)) {
                stage.opacity = 0
                barOpacity = 1
            } completion: { self.end(stage) }
            endLater(stage, after: Self.reducedFade)
            return
        }
        stage.target = target
        withAnimation(.easeInOut(duration: Self.duration)) {
            stage.progress = 1
        } completion: { self.end(stage) }
        withAnimation(.easeOut(duration: Self.fade).delay(Self.duration - Self.fade)) {
            stage.opacity = 0
            barOpacity = 1
        }
        endLater(stage, after: Self.duration)
    }

    /// In case an animation's completion never comes (the app went to the
    /// background mid-way): the picture never stays over the app.
    private func endLater(_ stage: OnDeckMorphStage, after seconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.4) { self.end(stage) }
    }

    private func end(_ stage: OnDeckMorphStage) {
        guard self.stage === stage else { return }
        self.stage = nil
        window?.isHidden = true
        window = nil
        barOpacity = 1
        isRunning = false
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

    // MARK: Picturing the reader

    /// The reader as it is on screen: the topmost presented screen (the
    /// reader's full-screen cover), drawn with its clear background.
    private static func pictureOfReader() -> (image: CGImage, frame: CGRect, scale: CGFloat, scene: UIWindowScene)? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow), let scene = window.windowScene,
              let root = window.rootViewController else { return nil }
        var top = root
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        guard top !== root, let view = top.view, view.bounds.width > 0, view.bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat(for: window.traitCollection)
        format.opaque = false
        let picture = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
            _ = view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
        guard let image = picture.cgImage else { return nil }
        return (image, view.convert(view.bounds, to: window), format.scale, scene)
    }

    /// The picture cut into horizontal strips a few points tall, on whole
    /// pixel rows, each drawn where `OnDeckGenie` puts it.
    private static func strips(of image: CGImage, scale: CGFloat) -> [OnDeckMorphStrip] {
        let height = image.height
        let count = max(1, min(stripCount, height))
        var rows = (0...count).map { Int((Double($0) * Double(height) / Double(count)).rounded()) }
        rows[count] = height
        return (0..<count).compactMap { i in
            let top = rows[i], bottom = rows[i + 1]
            guard bottom > top,
                  let piece = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: bottom - top))
            else { return nil }
            return OnDeckMorphStrip(image: Image(decorative: piece, scale: scale),
                                    top: Double(top) / Double(height), bottom: Double(bottom) / Double(height))
        }
    }

    /// Enough that the curved sides look smooth (about 5 pt a strip on
    /// iPhone, 7 on a 13-inch iPad).
    static let stripCount = 160
}

/// One morph's picture and where it goes, drawn by `OnDeckMorphView`.
@MainActor
@Observable
final class OnDeckMorphStage {
    let strips: [OnDeckMorphStrip]
    let source: CGRect
    /// The bar: follows its frame while it settles in.
    var target: CGRect
    var progress: Double = 0
    var opacity: Double = 1

    init(strips: [OnDeckMorphStrip], source: CGRect, target: CGRect) {
        self.strips = strips
        self.source = source
        self.target = target
    }
}

struct OnDeckMorphStrip {
    let image: Image
    /// Its rows, as fractions of the picture's height.
    let top: Double
    let bottom: Double
}

private struct OnDeckMorphView: View {
    let stage: OnDeckMorphStage

    var body: some View {
        OnDeckGenieCanvas(strips: stage.strips, genie: OnDeckGenie(source: stage.source, target: stage.target),
                          progress: stage.progress)
            .opacity(stage.opacity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Draws the strips at `progress`, which SwiftUI animates frame by frame.
private struct OnDeckGenieCanvas: View, Animatable {
    let strips: [OnDeckMorphStrip]
    let genie: OnDeckGenie
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            for strip in strips {
                var rect = genie.strip(from: strip.top, to: strip.bottom, progress: progress)
                guard rect.width > 0.5, rect.height > 0 else { continue }
                // A hair taller, so no seam shows between strips.
                rect.size.height += 0.5
                context.draw(strip.image, in: rect)
            }
        }
    }
}

/// Never takes a touch: they go to the app's window under it.
private final class OnDeckMorphWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}
