import SwiftUI
import MangaCore

/// The series cover enlarged over a dimmed series page, like Suwayomi's
/// web UI (John, 2026-11-29: "not its own page or fullscreen, enlarged view
/// only"). Tap outside the cover to close; on tvOS, Menu or Select closes
/// it. On
/// iPhone/iPad the cover pinches up to 4x, pans while zoomed, and a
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
    @State private var pinchStart: CGFloat?
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize?

    static let maxZoom: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            // On a TV the cover can be bigger: most of the safe height.
            let maxWidth = min(geo.size.width * 0.85, platformValue(tv: 900, touch: 520))
            let maxHeight = geo.size.height * platformValue(tv: 0.85, touch: 0.8)
            ZStack {
                Color.black
                    .opacity(shown ? 0.65 : 0)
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
        #endif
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
                zoom = min(Self.maxZoom, max(1, start * value.magnification))
            }
            .onEnded { _ in
                pinchStart = nil
                if zoom <= 1.01 { setZoom(1) }
            }
    }

    /// Moves a zoomed cover; at 1x it stays put.
    private var pan: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard zoom > 1.01 else { return }
                let start = dragStart ?? offset
                if dragStart == nil { dragStart = start }
                offset = CGSize(width: start.width + value.translation.width,
                                height: start.height + value.translation.height)
            }
            .onEnded { _ in dragStart = nil }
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
