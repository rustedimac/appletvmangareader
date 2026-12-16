import SwiftUI
import MangaCore

/// The always-on chapter progress bar (MangaCore `ChapterProgressStrip`,
/// John 2026-12-07): while the controls are hidden, a bare line on the
/// screen's very bottom edge with the chapter's progress, and nothing else
/// (John, 2026-12-16: no numbers, bar only). The reader keeps the page
/// above it (`ReaderView`), so no picture ever sits under the line. It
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
                line(content)
                    .modifier(ReaderBarSideInset())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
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
        // The bar's capsule ends sit `inset` in from the column and its
        // text `textTrailing` in from those: the line's ends go there.
        .padding(.horizontal, ReaderBarMetrics.inset + ReaderBarMetrics.textTrailing
                    + (uprightRoundedPhone ? Self.phoneCorner : 0))
        // Page 1 on the right for right-to-left manga, as on the slider.
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .ignore)
        // A volume label already says "Vol."; a bare number is a chapter.
        .accessibilityLabel(Text(content.current.hasPrefix("Vol.") ? content.current : "Chapter \(content.current)"))
        .accessibilityValue(Text("\(Int((content.fraction * 100).rounded())) percent"))
        .accessibilityIdentifier("reader.progressStrip")
    }
}
