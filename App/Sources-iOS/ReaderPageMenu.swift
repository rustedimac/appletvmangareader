import SwiftUI
import UIKit
import MangaCore

// Long-press a page (docs/IOS.md §3): bookmark it or share its image.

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
    @State private var sharing: SharedPage?
    @State private var loadingShare = false

    private func openMenu() {
        guard session.loadState == .loaded, session.edge == nil, !session.isMenuPresented,
              !session.isTutorial, annotations?.inkTouchIsRecent != true,
              annotations?.fingerDraws != true else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        showsMenu = true
    }

    func body(content: Content) -> some View {
        content
            .gesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in openMenu() },
                     including: annotations?.blocksReaderGestures == true ? .subviews : .all)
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
                    .presentationDetents([.medium, .large])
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
