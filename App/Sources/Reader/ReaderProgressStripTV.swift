#if os(tvOS)
import SwiftUI
import MangaCore

/// Apple TV's always-on chapter progress bar (MangaCore
/// `ChapterProgressStrip`; iPhone and iPad have `ReaderProgressStrip`): a
/// bare line just above the screen's bottom edge with the chapter's progress,
/// and nothing else (John, 2026-12-16: no numbers, bar only). The reader
/// keeps the page above it (`ReaderView`) and the line sits on a band of
/// the page background (`ReaderProgressLine`), so no picture shows under it.
/// It shows while nothing else is up and gives way to what a tap on the
/// touch surface shows (the page number, title, clock and hint), so the two
/// never show together. No focus: the remote never lands on it.
///
/// Its ends sit on the 80 pt side safe area, the page number row's sides,
/// and it stands `lift` above the edge, so a TV that crops its edges
/// (overscan, no Just Scan) still shows it (John, 2026-12-16).
/// Right-to-left manga runs right to left.
struct ReaderProgressStripTV: View {
    let session: ReaderSession
    @Environment(\.appIsDark) private var appIsDark

    /// The line, and the band the reader keeps for it under the page.
    static let height: CGFloat = 6
    /// Above the bottom edge: about 3% of a 1080 pt screen.
    static let lift: CGFloat = 32
    /// The page-background band under the page: the line and the lift.
    static let band: CGFloat = lift + height

    /// On in the settings, and nothing else up: not the page number and
    /// what comes with it (a tap, a held flip; always under UI tests unless
    /// `-readerHUDOnTap`), not the options or scrubber, the end cards, a
    /// download or the tutorial.
    static func shows(_ session: ReaderSession) -> Bool {
        ChapterProgressStrip.shows(enabled: session.settings.showsProgressStrip,
                                   controlsVisible: session.isHUDVisible || ReaderHUDPolicy.showsPageNumber(session),
                                   menuOpen: session.isMenuPresented, annotating: false,
                                   loaded: session.loadState == .loaded && session.download == nil,
                                   onEndCard: session.edge != nil, tutorial: session.isTutorial)
    }

    var body: some View {
        ZStack {
            if Self.shows(session),
               let content = ChapterProgressStrip.content(chapters: session.chapters, index: session.chapterIndex,
                                                          lastVisiblePage: session.visiblePages.max() ?? session.currentPage,
                                                          pageCount: session.pageCount) {
                ZStack {
                    ReaderProgressLine.band(session, height: Self.band, appIsDark: appIsDark)
                    ReaderProgressLine(session: session, content: content, height: Self.height)
                        .padding(.horizontal, Layout.safeSide)
                        .padding(.bottom, Self.lift)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}
#endif
