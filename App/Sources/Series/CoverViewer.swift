import SwiftUI
import MangaCore

/// The series cover enlarged over a dimmed series page, like Suwayomi's
/// web UI (John, 2026-11-29: "not its own page or fullscreen, enlarged view
/// only"). Tap outside the cover to close; on tvOS, Menu or Select closes
/// it. On iPhone/iPad a swipe down on the cover closes it too (the cover
/// follows the finger and the page behind brightens, like Photos), and
/// Escape on a keyboard or the Mac; the cover pinches up to 4x into the
/// spot between the fingers and pans with them, like Photos (MangaCore
/// `PinchZoom`), pans while zoomed with a rubber band at its edges, and a
/// double-tap zooms to 2x and back; closing resets the zoom. Presented
/// without the system's slide (`CoverViewer.present`), it fades and grows
/// in itself; Reduce Motion fades only.
struct CoverViewer: View {
    let url: URL?
    let server: MangaServer?
    let title: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var zoom: CGFloat = 1
    #if os(iOS)
    /// The pinch under way, and its last midpoint, scale and finger count.
    @State private var pinchZoom: PinchZoom?
    @State private var pinchLast = PinchRecognizer.Value(scale: 1, location: .zero, touches: 0)
    #endif
    /// The cover's size at 1x and the space it's centered in.
    @State private var coverSize: CGSize = .zero
    @State private var areaSize: CGSize = .zero
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize?
    /// How far a swipe down at 1x has pulled the cover (`pan`).
    @State private var pull: CGFloat = 0
    @State private var screenHeight: CGFloat = 0

    static let maxZoom: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            // On a TV the cover can be bigger: most of the safe height.
            let maxWidth = min(geo.size.width * 0.85, platformValue(tv: 900, touch: 520))
            let maxHeight = geo.size.height * platformValue(tv: 0.85, touch: 0.8)
            ZStack {
                Color.black
                    .opacity(shown ? 0.65 * (1 - Double(pullProgress(geo.size.height))) : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                PosterImage(url: url, server: server, title: title, contentMode: .fit)
                    // Ratio first, so the box is a true 2:3 inside the
                    // limits (the other way round it filled the width).
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .frame(maxWidth: maxWidth, maxHeight: maxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
                    .scaleEffect(zoom)
                    .offset(offset)
                    #if os(iOS)
                    .offset(y: pull)
                    .scaleEffect(pullScale(geo.size.height))
                    .gesture(pan)
                    .onTapGesture(count: 2) { setZoom(zoom > 1.01 ? 1 : 2) }
                    #endif
                    .scaleEffect(shown || reduceMotion ? 1 : 0.85)
                    .opacity(shown ? 1 : 0)
                    .accessibilityElement()
                    .accessibilityLabel("Cover of \(title)")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityHint(DeviceName.words("Tap outside the cover to close"))
                    .accessibilityIdentifier("series.coverViewer.image")
                    #if os(tvOS)
                    // Back closes it, and so does the center button (John,
                    // 2026-11-29): the cover holds focus so Select reaches
                    // it. After the identifier, so the image stays its own
                    // accessibility element. No zoom on the TV.
                    .focusable() // focus-ok: an enlarged cover whose only action is closing
                    .onTapGesture(perform: close)
                    #endif
            }
            .frame(width: geo.size.width, height: geo.size.height)
            #if os(iOS)
            // On the whole area, so the fingers' midpoint is in its coordinates.
            .gesture(PinchRecognizer(began: pinchBegan, changed: pinchChanged, ended: pinchEnded))
            #endif
            .onChange(of: geo.size, initial: true) { _, size in
                screenHeight = size.height
                areaSize = size
                // The 2:3 box inside the limits, as laid out above.
                let width = min(maxWidth, maxHeight * 2 / 3)
                coverSize = CGSize(width: width, height: width * 3 / 2)
            }
        }
        .accessibilityAction(.escape, close)
        // A container, so its id doesn't replace the image's own.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("series.coverViewer")
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0.1)) { shown = true }
        }
        #if os(tvOS)
        .onExitCommand(perform: close)
        #else
        .closesOnEscape(close)
        // Not closed by the system: it slid down, dim and all, on Escape on the
        // Mac. Should it do so anyway, the cover fades where it is.
        .interactiveDismissDisabled()
        .background { FadingCover() }
        #endif
    }

    /// The cover shrinks to 80% as it's pulled a screen down (not with Reduce Motion).
    private func pullScale(_ height: CGFloat) -> CGFloat {
        reduceMotion ? 1 : 1 - pullProgress(height) * 0.2
    }

    /// 0 at rest, 1 when a swipe down has pulled the cover a screen down.
    private func pullProgress(_ height: CGFloat) -> CGFloat {
        height > 0 ? min(1, max(0, pull / height)) : 0
    }

    private func setZoom(_ value: CGFloat) {
        let change = {
            zoom = value
            if value <= 1.01 { offset = .zero }
        }
        if reduceMotion { change() } else { withAnimation(.easeInOut(duration: 0.25), change) }
    }

    #if os(iOS)
    private var canvas: Extent { Extent(width: Double(coverSize.width), height: Double(coverSize.height)) }
    private var area: Extent { Extent(width: Double(areaSize.width), height: Double(areaSize.height)) }

    /// The zoom and pan as a `ZoomTransform`: the cover is drawn centered,
    /// scaled about its center, then moved by `offset`.
    private func transform(zoom: CGFloat, offset: CGSize) -> ZoomTransform {
        ZoomTransform(zoom: Double(zoom),
                      x: Double(coverSize.width * zoom / 2 - areaSize.width / 2 - offset.width),
                      y: Double(coverSize.height * zoom / 2 - areaSize.height / 2 - offset.height))
    }

    private func apply(_ t: ZoomTransform) {
        let z = CGFloat(t.zoom)
        zoom = z
        offset = CGSize(width: coverSize.width * z / 2 - areaSize.width / 2 - CGFloat(t.x),
                        height: coverSize.height * z / 2 - areaSize.height / 2 - CGFloat(t.y))
    }

    /// Inside the zoom limits and the cover's edges.
    private func settle(_ t: ZoomTransform) {
        let settled = PagedViewport(t, canvas: canvas, screen: area, maxZoom: Double(Self.maxZoom))
            .transform(canvas: canvas, screen: area)
        let change = { apply(settled) }
        if reduceMotion { change() } else { withAnimation(.spring(duration: 0.35, bounce: 0), change) }
    }

    private func pinchBegan(_ value: PinchRecognizer.Value) {
        guard coverSize != .zero, areaSize != .zero else { return }
        if pull != 0 { withMotion(.spring(duration: 0.25)) { pull = 0 } }
        dragStart = nil
        // Scale from the fingers' first spread, so a quick pinch isn't cut short.
        let pinch = PinchZoom(start: transform(zoom: zoom, offset: offset),
                              anchorX: Double(value.location.x), anchorY: Double(value.location.y),
                              maxZoom: Double(Self.maxZoom))
        pinchZoom = pinch
        pinchLast = value
        pinchDraw(pinch, scale: value.scale, location: value.location)
    }

    private func pinchDraw(_ pinch: PinchZoom, scale: CGFloat, location: CGPoint) {
        let x = Double(location.x), y = Double(location.y)
        apply(pinch.banded(pinch.raw(scale: Double(scale), x: x, y: y), x: x, y: y,
                           canvas: canvas, screen: area))
    }

    private func pinchChanged(_ value: PinchRecognizer.Value) {
        guard var pinch = pinchZoom, value.touches >= 2 else { return }
        if value.touches != pinchLast.touches {
            pinch = pinch.rebased(oldScale: Double(pinchLast.scale), oldX: Double(pinchLast.location.x),
                                  oldY: Double(pinchLast.location.y), newScale: Double(value.scale),
                                  newX: Double(value.location.x), newY: Double(value.location.y))
            pinchZoom = pinch
        }
        pinchLast = value
        pinchDraw(pinch, scale: value.scale, location: value.location)
    }

    private func pinchEnded(_ value: PinchRecognizer.Value) {
        guard let pinch = pinchZoom else { return }
        pinchZoom = nil
        dragStart = nil
        // A quick pinch can end with no update since it began.
        if value.scale != pinchLast.scale { pinchDraw(pinch, scale: value.scale, location: pinchLast.location) }
        // Back to fit just past it, back to the most zoom past that (around
        // the fingers' last midpoint), and inside the cover's edges.
        let settled = pinch.settled(transform(zoom: zoom, offset: offset),
                                    x: Double(pinchLast.location.x), y: Double(pinchLast.location.y),
                                    canvas: canvas, screen: area)
        let change = { apply(settled.transform(canvas: canvas, screen: area)) }
        if reduceMotion { change() } else { withAnimation(.spring(duration: 0.35, bounce: 0), change) }
    }

    /// Moves a zoomed cover. At 1x a swipe down pulls the cover down and
    /// closes it when let go far enough (or quickly), with the page
    /// reader's thresholds (MangaCore `ReaderTouch.swipeDownCloses`).
    private var pan: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard pinchZoom == nil else { return }
                guard zoom > 1.01 else {
                    let dx = Double(value.translation.width), dy = Double(value.translation.height)
                    // From where it counts as a pull (12 points), so it doesn't hop.
                    pull = ReaderTouch.isCloseDrag(dx: dx, dy: dy) ? value.translation.height - 12 : 0
                    return
                }
                let start = dragStart ?? offset
                if dragStart == nil { dragStart = start }
                // Follows the finger, with a rubber band past the cover's edges.
                var t = transform(zoom: zoom, offset: CGSize(width: start.width + value.translation.width,
                                                             height: start.height + value.translation.height))
                t.x = PinchZoom.bandedOffset(t.x, canvasLen: canvas.width, screenLen: area.width, zoom: t.zoom)
                t.y = PinchZoom.bandedOffset(t.y, canvasLen: canvas.height, screenLen: area.height, zoom: t.zoom)
                apply(t)
            }
            .onEnded { value in
                let panned = dragStart != nil
                dragStart = nil
                guard pinchZoom == nil else { return }
                if panned, zoom > 1.01 {
                    settle(transform(zoom: zoom, offset: offset))
                    return
                }
                guard zoom <= 1.01, pull > 0 else { return }
                if ReaderTouch.swipeDownCloses(dx: Double(value.translation.width),
                                               dy: Double(value.translation.height),
                                               velocity: Double(value.velocity.height),
                                               height: Double(screenHeight)) {
                    close()
                } else {
                    withMotion(.spring(duration: 0.25)) { pull = 0 }
                }
            }
    }
    #endif

    private func close() {
        withAnimation(.easeIn(duration: 0.15)) {
            shown = false
            zoom = 1
            offset = .zero
        } completion: {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { dismiss() }
        }
    }
}

#if os(iOS)
/// The cover this is in fades in place when UIKit shows or closes it, instead
/// of sliding over the whole window.
struct FadingCover: UIViewControllerRepresentable {
    /// Also as it opens, for a cover presented with no animation (`MacCovers`).
    var fadesIn = false

    func makeUIViewController(context: Context) -> Probe {
        let probe = Probe()
        probe.fadesIn = fadesIn
        return probe
    }

    func updateUIViewController(_ controller: Probe, context: Context) {}

    final class Probe: UIViewController {
        var fadesIn = false

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            var cover = parent
            while let up = cover?.parent { cover = up }
            cover?.modalTransitionStyle = .crossDissolve
            guard fadesIn, let view = cover?.view else { return }
            fadesIn = false
            view.alpha = 0
            DispatchQueue.main.async { UIView.animate(withDuration: 0.2) { view.alpha = 1 } }
        }
    }
}
#endif

#if !targetEnvironment(macCatalyst)
extension View {
    /// A cover the page behind shows through (the Mac's is in `MacCovers`).
    func clearCover<Cover: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Cover) -> some View {
        fullScreenCover(isPresented: isPresented) { content().presentationBackground(.clear) }
    }
}
#endif

extension View {
    /// Shows `CoverViewer` over everything (tab bar included) while
    /// `isPresented`, with no slide-up: the viewer animates itself.
    func coverViewer(isPresented: Binding<Bool>, url: URL?, server: MangaServer?, title: String) -> some View {
        clearCover(isPresented: isPresented) {
            CoverViewer(url: url, server: server, title: title)
        }
        .transaction(value: isPresented.wrappedValue) { $0.disablesAnimations = true }
    }
}
