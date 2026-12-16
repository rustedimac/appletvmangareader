#if os(tvOS)
import SwiftUI
import MangaCore

/// Apple TV's always-on chapter progress bar (MangaCore
/// `ChapterProgressStrip`; iPhone and iPad have `ReaderProgressStrip`): a
/// bare line on the screen's very bottom edge with the chapter's progress,
/// and nothing else (John, 2026-12-16: no numbers, bar only). The reader
/// keeps the page above it (`ReaderView`), so no picture sits under it.
/// It shows while nothing else is up and gives way to what a tap on the
/// touch surface shows (the page number, title, clock and hint), so the two
/// never show together. No focus: the remote never lands on it.
///
/// Its ends sit on the 80 pt side safe area, the page number row's sides.
/// Right-to-left manga runs right to left.
struct ReaderProgressStripTV: View {
    let session: ReaderSession

    /// The line, and the band the reader keeps for it under the page.
    static let height: CGFloat = 6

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
                line(content)
                    .padding(.horizontal, Layout.safeSide)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    private func line(_ content: ChapterProgressStrip.Content) -> some View {
        let rtl = session.settings.mode == .paged && session.settings.direction == .rightToLeft
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                // On the page's backdrop, not a picture: the reader's
                // scheme (light over a white page) keeps the track visible.
                Capsule().fill(Color.primary.opacity(0.2))
                Capsule().fill(AppColor.progress)
                    .frame(width: max(Self.height, geo.size.width * content.fraction))
            }
        }
        .frame(height: Self.height)
        .animation(.easeOut(duration: 0.2), value: content.fraction)
        // Page 1 on the right for right-to-left manga, as on the scrubber.
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .ignore)
        // A volume label already says "Vol."; a bare number is a chapter.
        .accessibilityLabel(Text(content.current.hasPrefix("Vol.") ? content.current : "Chapter \(content.current)"))
        .accessibilityValue(Text("\(Int((content.fraction * 100).rounded())) percent"))
        .accessibilityIdentifier("reader.progressStrip")
    }
}
#endif
