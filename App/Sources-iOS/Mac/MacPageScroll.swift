#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit
import MangaCore

/// Two fingers on the trackpad and the mouse wheel over a page (docs/MAC.md,
/// "Keys, trackpad and menus"). Sideways, the page follows the fingers as it
/// does one finger on iPad; up and down turns one page a scroll, and a wheel
/// one page a notch. A page bigger than the window pans instead.
struct MacPageScroll: ViewModifier {
    static let turnsPagesKey = "mac.scrollTurnsPages"

    var isEnabled = true
    /// The page is bigger than the window.
    var pans: () -> Bool = { false }
    /// The scroll as the one-finger drag it stands for.
    let drag: (PageSwipeRecognizer.Value, _ ended: Bool) -> Void
    let turn: (_ forward: Bool) -> Void

    @AppStorage(Self.turnsPagesKey) private var turnsPages = true
    /// Decided at the first move, kept until the fingers lift.
    @State private var job: ReaderTouch.PageScroll?
    @State private var lastNotch = Date.distantPast
    /// How far the wheel had come before this notch.
    @State private var wheelTotal: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .gesture(MacScrollRecognizer(isWheel: false, isEnabled: isEnabled, changed: scrolled, ended: lifted))
            .gesture(MacScrollRecognizer(isWheel: true, isEnabled: isEnabled, changed: wheeled, ended: lifted))
    }

    private func scrolled(_ value: PageSwipeRecognizer.Value) {
        let dx = Double(value.translation.width), dy = Double(value.translation.height)
        if job == nil {
            guard dx != 0 || dy != 0 else { return }
            job = ReaderTouch.pageScroll(dx: dx, dy: dy, pans: pans(), turnsPages: turnsPages)
        }
        switch job {
        case .drag: drag(value, false)
        case .turn:
            guard abs(dy) >= ReaderTouch.scrollTurnDistance else { return }
            job = .nothing
            turn(ReaderTouch.scrollGoesForward(dy: dy))
        case .nothing, nil: break
        }
    }

    private func wheeled(_ value: PageSwipeRecognizer.Value) {
        if job == nil { job = pans() ? .drag : .turn }
        if job == .drag { return drag(value, false) }
        let total = value.translation.height == 0 ? value.translation.width : value.translation.height
        let dy = total - wheelTotal
        wheelTotal = total
        // A fast spin is one page at a time, not a blur.
        guard dy != 0, Date.now.timeIntervalSince(lastNotch) > 0.15 else { return }
        lastNotch = .now
        turn(ReaderTouch.scrollGoesForward(dy: dy))
    }

    private func lifted(_ value: PageSwipeRecognizer.Value) {
        if job == .drag { drag(value, true) }
        job = nil
        wheelTotal = 0
    }
}

/// Scrolls only, never a click: the trackpad's, or the wheel's.
private struct MacScrollRecognizer: UIGestureRecognizerRepresentable {
    let isWheel: Bool
    let isEnabled: Bool
    let changed: (PageSwipeRecognizer.Value) -> Void
    let ended: (PageSwipeRecognizer.Value) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> PageSwipeRecognizer.Coordinator { .init() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.allowedScrollTypesMask = isWheel ? .discrete : .continuous
        pan.allowedTouchTypes = []
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { pan.isEnabled = isEnabled }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let moved = pan.translation(in: pan.view), speed = pan.velocity(in: pan.view)
        let value = PageSwipeRecognizer.Value(translation: CGSize(width: moved.x, height: moved.y),
                                              startLocation: context.converter.localLocation,
                                              velocity: CGSize(width: speed.x, height: speed.y),
                                              isCancelled: pan.state == .cancelled)
        switch pan.state {
        case .began, .changed: changed(value)
        case .ended, .cancelled: ended(value)
        default: break
        }
    }
}
#endif
