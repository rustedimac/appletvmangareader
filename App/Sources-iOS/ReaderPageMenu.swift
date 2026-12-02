import SwiftUI
import UIKit
import MangaCore

// Holding a page (docs/IOS.md §3, docs/LOOKUP.md): with Look Up on, a hold
// on Japanese text it has read opens Look Up on that bubble; a hold anywhere
// else bookmarks the page (or removes its bookmark). Look Up off, nothing of
// Look Up runs: every hold bookmarks. Share Page is in the reader options'
// header (`ReaderShareButton`).

extension View {
    /// Adds the page hold to an image reader.
    func readerPageMenu(session: ReaderSession, annotations: ReaderAnnotations? = nil) -> some View {
        modifier(ReaderPageMenu(session: session, annotations: annotations))
    }
}

private struct ReaderPageMenu: ViewModifier {
    let session: ReaderSession
    /// A Pencil held on the page draws; it doesn't bookmark or look up.
    let annotations: ReaderAnnotations?
    /// Where the finger came down, while it's down (global coordinates).
    @State private var touch: CGPoint?
    /// Opens Look Up when a hold on text lasts `LookupSession.holdDuration`.
    @State private var holdTask: Task<Void, Never>?

    /// A finger that moves further than this is scrolling or swiping, not holding.
    private static let holdSlop: CGFloat = 10

    func body(content: Content) -> some View {
        content
            // Simultaneous, so it fires as soon as the hold passes with the
            // finger still down: as a plain long press it waited for the
            // page's tap gesture to fail, which only happens on release.
            .simultaneousGesture(LongPressGesture(minimumDuration: ReaderTouch.holdDuration).onEnded { _ in
                guard canHold else { return }
                // The finger's release must not also count as a tap on the
                // page (turn, bars).
                session.holdConsumesRelease = true
                // A hold on text belongs to Look Up, which opens a moment
                // later: it never bookmarks.
                guard session.lookup.pressing == nil else { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                session.toggleBookmark()
            }, including: gestureMask)
            // Where the finger is, for a hold on text; when it lifts, the
            // release has been ignored and later taps work.
            .simultaneousGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    if touch == nil {
                        touch = value.startLocation
                        pressBegan(at: value.startLocation)
                    } else if hypot(value.translation.width, value.translation.height) > Self.holdSlop {
                        cancelPress()
                    }
                }
                .onEnded { _ in
                    touch = nil
                    cancelPress()
                    guard session.holdConsumesRelease else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { session.holdConsumesRelease = false }
                }, including: gestureMask)
    }

    /// While ink is being drawn, the page's own gestures stay out of the way.
    private var gestureMask: GestureMask {
        annotations?.blocksReaderGestures == true ? .subviews : .all
    }

    private var canHold: Bool {
        session.loadState == .loaded && session.edge == nil && !session.isMenuPresented && !session.isTutorial
            && annotations?.inkTouchIsRecent != true && annotations?.fingerDraws != true
    }

    /// A finger on text Look Up has read: the bubble fills in, and if the
    /// finger stays, Look Up opens on it. Look Up off: nothing happens here.
    private func pressBegan(at point: CGPoint) {
        guard session.settings.lookUp, canHold, let hit = lookupHit(at: point) else { return }
        session.lookup.beginPress(hit)
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(LookupSession.holdDuration))
            guard !Task.isCancelled, session.lookup.pressing == hit else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            session.holdConsumesRelease = true
            session.lookup.select(hit)
        }
    }

    private func cancelPress() {
        holdTask?.cancel()
        holdTask = nil
        session.lookup.endPress()
    }

    /// The bubble under the finger: the vertical reader asks its strip
    /// (UIKit), the page reader the pages' overlays.
    private func lookupHit(at point: CGPoint) -> LookupSession.Hit? {
        switch session.settings.mode {
        case .webtoon: return session.webtoonInput?.lookupHit(atWindowPoint: point)
        case .paged: return session.lookup.hit(atScreen: point)
        }
    }
}

/// Share Page: the page on screen at a good sharing size, in the system
/// share sheet. In the reader options' header (iPhone and iPad).
///
/// With annotations shown and ink on the page, the shared picture carries
/// the visible layers drawn on top (`AnnotatedPageRenderer`); otherwise
/// it is the plain page. In a two-page spread it is the current page only.
struct ReaderShareButton: View {
    let session: ReaderSession
    @Environment(\.imagePipeline) private var pipeline
    /// The open chapter's ink; nil in the book reader.
    @Environment(ReaderAnnotations.self) private var annotations: ReaderAnnotations?
    @State private var sharing: SharedPage?
    @State private var loading = false

    var body: some View {
        Button {
            Task { await share() }
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                // The glyph's trailing edge on the rows' trailing line; the
                // whole 44 pt square is the target.
                .frame(width: Size.minTarget, height: Size.minTarget, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(loading || session.loadState != .loaded || session.pageCount == 0)
        .accessibilityLabel("Share Page")
        .accessibilityIdentifier("reader.menu.share")
        .sheet(item: $sharing) { page in
            ActivitySheet(items: [page.image])
                .presentationDetents([.medium, .large]) // sheet-ok: the share sheet draws its own header; a tap outside still closes it
        }
    }

    private func share() async {
        let index = session.currentPage
        guard !loading, let url = session.page(index)?.url else { return }
        loading = true
        defer { loading = false }
        let images = PageImages(pipeline: pipeline, server: session.server,
                                targetSize: CGSize(width: 2048, height: 2048))
        guard let loaded = try? await images.load(url) else {
            session.show(ReaderNotice(text: "Couldn't load the page", systemImage: "exclamationmark.triangle"))
            return
        }
        let drawings = annotations?.visibleDrawings(page: index) ?? []
        sharing = SharedPage(image: AnnotatedPageRenderer.image(page: loaded.cgImage, drawings: drawings))
    }
}

private struct SharedPage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// The system share sheet.
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
