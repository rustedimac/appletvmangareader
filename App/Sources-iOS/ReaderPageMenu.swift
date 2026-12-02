import SwiftUI
import UIKit
import MangaCore

// Holding a page (docs/IOS.md §3, docs/LOOKUP.md): with Look Up on, a hold
// reads the part of the page under the finger (nothing is read ahead, like
// text selection in Photos), and on Japanese text opens Look Up on that
// bubble; a hold anywhere else bookmarks the page (or removes its
// bookmark). Look Up off, nothing of Look Up runs: every hold bookmarks. Share Page is in the reader options'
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
    /// Reads the text under a hold, then opens Look Up when the hold lasts
    /// `LookupSession.holdDuration`.
    @State private var holdTask: Task<Void, Never>?
    /// The text under the finger is still being read.
    @State private var reading = false
    /// The page hold passed while the text under it was being read: it
    /// bookmarks once the read finds no Japanese text there.
    @State private var bookmarkWaits = false

    /// A finger that moves further than this is scrolling or swiping, not holding.
    private static let holdSlop: CGFloat = 10
    /// Longest wait for the text under a hold (the first read on a device
    /// loads the text recognition models).
    private static let readTimeout: Double = 6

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
                // Still reading what's under the finger: bookmark only if it isn't text.
                guard !reading else { bookmarkWaits = true; return }
                bookmark()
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
                    // A read still going on finishes: a hold that passed
                    // off text still bookmarks; Look Up doesn't open.
                    cancelPress(keepReading: reading && bookmarkWaits)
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

    /// A finger came down with Look Up on: the part of the page under it is
    /// read; on Japanese text the bubble fills in for the rest of the hold,
    /// and if the finger stays, Look Up opens on it. Hold Text to Look Up
    /// off: nothing happens here.
    private func pressBegan(at point: CGPoint) {
        guard session.settings.lookUp, canHold, let spot = lookupSpot(at: point) else { return }
        holdTask?.cancel()
        bookmarkWaits = false
        reading = true
        let start = ContinuousClock.now
        holdTask = Task { @MainActor in
            let hit = await session.lookup.read(at: spot)
            guard !Task.isCancelled else { return }
            reading = false
            guard let hit, touch != nil else {
                if hit == nil, bookmarkWaits { bookmark() }
                bookmarkWaits = false
                return
            }
            bookmarkWaits = false
            let remaining = max(0.25, LookupSession.holdDuration - start.duration(to: .now) / .seconds(1))
            session.lookup.beginPress(hit, duration: remaining)
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, session.lookup.pressing == hit else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            session.holdConsumesRelease = true
            session.lookup.select(hit)
        }
        // A read that doesn't finish counts as no text, so a hold off text
        // still bookmarks.
        let read = holdTask
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.readTimeout))
            guard reading, holdTask == read else { return }
            holdTask?.cancel()
            holdTask = nil
            reading = false
            if bookmarkWaits { bookmark() }
            bookmarkWaits = false
        }
    }

    /// The finger moved or lifted. `keepReading`: a hold that already passed
    /// lets the read finish, to bookmark if it found no text.
    private func cancelPress(keepReading: Bool = false) {
        if !keepReading {
            holdTask?.cancel()
            holdTask = nil
            reading = false
            bookmarkWaits = false
        }
        session.lookup.endPress()
    }

    private func bookmark() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        session.toggleBookmark()
    }

    /// The page point under the finger: the vertical reader asks its strip
    /// (UIKit), the page reader the pages' overlays.
    private func lookupSpot(at point: CGPoint) -> LookupSession.Spot? {
        switch session.settings.mode {
        case .webtoon: return session.webtoonInput?.lookupSpot(atWindowPoint: point)
        case .paged: return session.lookup.spot(atScreen: point)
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
