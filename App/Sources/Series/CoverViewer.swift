import SwiftUI
import MangaCore

/// The series cover enlarged over a dimmed series page, like Suwayomi's
/// web UI (John, 2026-11-29: "not its own page or fullscreen, enlarged view
/// only"). Tap outside the cover to close; on tvOS, Menu or Select closes
/// it. On iPhone/iPad a swipe down on the cover closes it too (the cover
/// follows the finger and the page behind brightens, like Photos), and
/// Escape on a keyboard or the Mac; the cover pinches up to 4x, pans while
/// zoomed, and a double-tap zooms to 2x and back; closing resets the zoom. Presented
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
    @State private var pinchStart: CGFloat?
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
                    .clipShape(RoundedRectangle(cornerRadius: Radius.poster))
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
                    .scaleEffect(zoom)
                    .offset(offset)
                    #if os(iOS)
                    .offset(y: pull)
                    .scaleEffect(pullScale(geo.size.height))
                    .gesture(pan)
                    .simultaneousGesture(pinch)
                    .onTapGesture(count: 2) { setZoom(zoom > 1.01 ? 1 : 2) }
                    #endif
                    .scaleEffect(shown || reduceMotion ? 1 : 0.85)
                    .opacity(shown ? 1 : 0)
                    .accessibilityElement()
                    .accessibilityLabel("Cover of \(title)")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityHint("Tap outside the cover to close")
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
            .onAppear { screenHeight = geo.size.height }
            .onChange(of: geo.size.height) { _, h in screenHeight = h }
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
    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? zoom
                if pinchStart == nil { pinchStart = start }
                pull = 0
                zoom = min(Self.maxZoom, max(1, start * value.magnification))
            }
            .onEnded { _ in
                pinchStart = nil
                if zoom <= 1.01 { setZoom(1) }
            }
    }

    /// Moves a zoomed cover. At 1x a swipe down pulls the cover down and
    /// closes it when let go far enough (or quickly), with the page
    /// reader's thresholds (MangaCore `ReaderTouch.swipeDownCloses`).
    private var pan: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard zoom > 1.01 else {
                    let dx = Double(value.translation.width), dy = Double(value.translation.height)
                    pull = pinchStart == nil && ReaderTouch.isCloseDrag(dx: dx, dy: dy) ? value.translation.height : 0
                    return
                }
                let start = dragStart ?? offset
                if dragStart == nil { dragStart = start }
                offset = CGSize(width: start.width + value.translation.width,
                                height: start.height + value.translation.height)
            }
            .onEnded { value in
                dragStart = nil
                guard zoom <= 1.01, pull > 0 else { return }
                if ReaderTouch.swipeDownCloses(dx: Double(value.translation.width),
                                               dy: Double(value.translation.height),
                                               velocity: Double(value.velocity.height),
                                               height: Double(screenHeight)) {
                    close()
                } else {
                    withAnimation(.spring(duration: 0.25)) { pull = 0 }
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

extension View {
    /// Shows `CoverViewer` over everything (tab bar included) while
    /// `isPresented`, with no slide-up: the viewer animates itself.
    func coverViewer(isPresented: Binding<Bool>, url: URL?, server: MangaServer?, title: String) -> some View {
        fullScreenCover(isPresented: isPresented) {
            CoverViewer(url: url, server: server, title: title)
                .presentationBackground(.clear)
        }
        .transaction(value: isPresented.wrappedValue) { $0.disablesAnimations = true }
    }
}
