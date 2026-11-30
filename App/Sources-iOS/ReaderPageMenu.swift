import SwiftUI
import UIKit
import MangaCore

// Long-press a page (docs/IOS.md §3): bookmark it or share its image.

extension View {
    /// Adds the long-press page menu to an image reader.
    func readerPageMenu(session: ReaderSession) -> some View {
        modifier(ReaderPageMenu(session: session))
    }
}

private struct ReaderPageMenu: ViewModifier {
    let session: ReaderSession
    @Environment(\.imagePipeline) private var pipeline
    @State private var showsMenu = false
    @State private var sharing: SharedPage?
    @State private var loadingShare = false

    func body(content: Content) -> some View {
        content
            // Simultaneous, so it fires as soon as the hold passes with the
            // finger still down: as a plain long press it waited for the
            // page's tap gesture to fail, which only happens on release.
            .simultaneousGesture(LongPressGesture(minimumDuration: ReaderTouch.holdDuration).onEnded { _ in
                guard session.loadState == .loaded, session.edge == nil, !session.isMenuPresented,
                      !session.isTutorial else { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                // The finger's release must not also count as a tap on the
                // page (turn, bars). The menu's buttons never get it: a
                // touch stays with the view it started on.
                session.holdConsumesRelease = true
                showsMenu = true
            })
            // When the finger lifts, the release has been ignored; later taps work.
            .simultaneousGesture(DragGesture(minimumDistance: 0).onEnded { _ in
                guard session.holdConsumesRelease else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { session.holdConsumesRelease = false }
            })
            .confirmationDialog("Page \(session.currentPage + 1)", isPresented: $showsMenu, titleVisibility: .visible) {
                Button(session.isShowingBookmarkedPage ? "Remove Bookmark" : "Bookmark This Page") {
                    session.toggleBookmark()
                }
                .accessibilityIdentifier("reader.pageMenu.bookmark")
                Button("Share Page") { Task { await share() } }
                    .accessibilityIdentifier("reader.pageMenu.share")
                // Japanese word lookup for the pages on screen, whatever the
                // Look Up setting says (docs/LOOKUP.md).
                Button("Look Up") { lookUp() }
                    .accessibilityIdentifier("reader.pageMenu.lookUp")
            }
            .sheet(item: $sharing) { page in
                ActivitySheet(items: [page.image])
                    .presentationDetents([.medium, .large]) // sheet-ok: the share sheet draws its own header; a tap outside still closes it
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

    /// Loads the page on screen at a good sharing size and opens the share sheet.
    private func share() async {
        guard !loadingShare, let url = session.page(session.currentPage)?.url else { return }
        loadingShare = true
        defer { loadingShare = false }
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
