import SwiftUI
import MangaCore

/// The always-on chapter progress bar (MangaCore `ChapterProgressStrip`,
/// John 2026-12-07): while the controls are hidden, a bare line on the
/// screen's very bottom edge with the chapter's progress, and nothing else
/// (John, 2026-12-16: no numbers, bar only). The reader keeps the page
/// above it (`ReaderView`) and the line sits on a band of the page
/// background (`ReaderProgressLine`), so no picture shows under it. It
/// takes no touches.
///
/// It spans the page bar's column (`ReaderBarSideInset`), its ends on the
/// bar's text line; on an iPhone held upright, whose screen corners are
/// rounded far wider than that line, `phoneCorner` more on each side
/// keeps the ends in view. Right-to-left books run right to left, as the
/// page slider does.
struct ReaderProgressStrip: View {
    let session: ReaderSession
    /// An iPhone with rounded corners (it has a home indicator) held upright.
    @State private var uprightRoundedPhone = false
    @Environment(\.appIsDark) private var appIsDark

    /// Extra side inset on `uprightRoundedPhone`: the ends sit 58 pt or more
    /// from the edge, clear of the corner's curve at the bottom.
    static let phoneCorner: CGFloat = Space.xl

    /// The line, and the band the reader keeps for it under the page.
    static let height: CGFloat = 3

    var body: some View {
        let lastPage = session.visiblePages.max() ?? session.currentPage
        let content = ChapterProgressStrip.content(chapters: session.chapters, index: session.chapterIndex,
                                                   lastVisiblePage: lastPage, pageCount: session.pageCount)
        ZStack {
            if let content {
                ZStack {
                    ReaderProgressLine.band(session, height: Self.height, appIsDark: appIsDark)
                    ReaderProgressLine(session: session, content: content, height: Self.height)
                        // The bar's capsule ends sit `inset` in from the column and its
                        // text `textTrailing` in from those: the line's ends go there.
                        .padding(.horizontal, ReaderBarMetrics.inset + ReaderBarMetrics.textTrailing
                                    + (uprightRoundedPhone ? Self.phoneCorner : 0))
                        .modifier(ReaderBarSideInset())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .transition(.opacity)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .background {
            Color.clear
                .onGeometryChange(for: Bool.self) {
                    UIDevice.current.userInterfaceIdiom == .phone && $0.safeAreaInsets.bottom > 0
                        && $0.size.height > $0.size.width
                } action: { uprightRoundedPhone = $0 }
        }
        .allowsHitTesting(false)
    }
}
