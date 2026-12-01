import SwiftUI
import UIKit
import MangaCore

// Long-press a page (docs/IOS.md §3): bookmark it or look up its text.
// Share Page is in the reader options' header (`ReaderShareButton`).

extension View {
    /// Adds the long-press page menu to an image reader.
    func readerPageMenu(session: ReaderSession, annotations: ReaderAnnotations? = nil) -> some View {
        modifier(ReaderPageMenu(session: session, annotations: annotations))
    }
}

private struct ReaderPageMenu: ViewModifier {
    let session: ReaderSession
    /// A Pencil held on the page draws; it doesn't open this menu.
    let annotations: ReaderAnnotations?
    @Environment(\.imagePipeline) private var pipeline
    @State private var showsMenu = false

    private func openMenu() {
        guard session.loadState == .loaded, session.edge == nil, !session.isMenuPresented,
              !session.isTutorial, annotations?.inkTouchIsRecent != true,
              annotations?.fingerDraws != true else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        // The finger's release must not also count as a tap on the page
        // (turn, bars). The menu's buttons never get it: a touch stays
        // with the view it started on.
        session.holdConsumesRelease = true
        showsMenu = true
    }

    func body(content: Content) -> some View {
        content
            // Simultaneous, so it fires as soon as the hold passes with the
            // finger still down: as a plain long press it waited for the
            // page's tap gesture to fail, which only happens on release.
            .simultaneousGesture(LongPressGesture(minimumDuration: ReaderTouch.holdDuration).onEnded { _ in openMenu() },
                                 including: annotations?.blocksReaderGestures == true ? .subviews : .all)
            // When the finger lifts, the release has been ignored; later taps work.
            .simultaneousGesture(DragGesture(minimumDistance: 0).onEnded { _ in
                guard session.holdConsumesRelease else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { session.holdConsumesRelease = false }
            }, including: annotations?.blocksReaderGestures == true ? .subviews : .all)
            .confirmationDialog("Page \(session.currentPage + 1)", isPresented: $showsMenu, titleVisibility: .visible) {
                Button(session.isShowingBookmarkedPage ? "Remove Bookmark" : "Bookmark This Page") {
                    session.toggleBookmark()
                }
                .accessibilityIdentifier("reader.pageMenu.bookmark")
                // Japanese word lookup for the pages on screen, whatever the
                // Look Up setting says (docs/LOOKUP.md).
                Button("Look Up") { lookUp() }
                    .accessibilityIdentifier("reader.pageMenu.lookUp")
            }
    }

    /// Makes the Japanese text on the pages on screen tappable until the reader moves on.
    private func lookUp() {
        let pages = session.visiblePages.compactMap { session.page($0)?.url.absoluteString }
        session.lookup.arm(pages: pages)
        if !session.lookup.needsDictionary {
            session.show(ReaderNotice(text: "Tap Japanese text to look it up", systemImage: "character.book.closed"))
        }
    }
}

/// Share Page: the page on screen at a good sharing size, in the system
/// share sheet. In the reader options' header (iPhone and iPad).
struct ReaderShareButton: View {
    let session: ReaderSession
    @Environment(\.imagePipeline) private var pipeline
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
        guard !loading, let url = session.page(session.currentPage)?.url else { return }
        loading = true
        defer { loading = false }
        let images = PageImages(pipeline: pipeline, server: session.server,
                                targetSize: CGSize(width: 2048, height: 2048))
        guard let loaded = try? await images.load(url) else {
            session.show(ReaderNotice(text: "Couldn't load the page", systemImage: "exclamationmark.triangle"))
            return
        }
        sharing = SharedPage(image: UIImage(cgImage: loaded.cgImage))
    }
}

private struct SharedPage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// The system share sheet.
private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
