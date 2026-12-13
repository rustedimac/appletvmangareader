import SwiftUI
import MangaCore

/// The always-on chapter progress bar (MangaCore `ChapterProgressStrip`,
/// John 2026-12-07): while the controls are hidden, a very narrow line at
/// the bottom of the image readers with the open chapter's number at its
/// start, the next chapter's at its end and the chapter's progress between
/// them. No buttons and no plate behind it: the numbers and the line carry
/// their own soft shadow so they read over white paper and black pages
/// alike. It takes no touches, so a tap on it is a tap on the page.
///
/// It lines up with the page bar it stands in for: the same column
/// (`ReaderBarSideInset`), the numbers' outer edges on the bar's content
/// margin, and it sits just above the home indicator, lower and smaller
/// than the bar. Right-to-left books run right to left, as the page
/// slider does.
struct ReaderProgressStrip: View {
    let session: ReaderSession
    @State private var safeBottom: CGFloat = 0

    /// The strip's height: one line of small numbers. The track is centred in it.
    static let height: CGFloat = 20
    /// The line itself.
    static let track: CGFloat = 3
    /// Between a number and the line.
    static let gap: CGFloat = Space.s

    /// Bottom edge of the strip above the screen's bottom edge: just
    /// above the home indicator's band where there is one (as the page bar
    /// sits, `ReaderBottomBarPlacement`), else `Space.s` from the edge.
    static func bottomInset(safeBottom: CGFloat) -> CGFloat {
        safeBottom > 0 ? ReaderBarMetrics.homeIndicatorClearance - Space.xs : Space.s
    }

    /// The strip's top edge above the screen's bottom edge, so the
    /// annotations button can keep clear of it.
    static func top(safeBottom: CGFloat) -> CGFloat {
        bottomInset(safeBottom: safeBottom) + height
    }

    var body: some View {
        let lastPage = session.visiblePages.max() ?? session.currentPage
        let content = ChapterProgressStrip.content(chapters: session.chapters, index: session.chapterIndex,
                                                   lastVisiblePage: lastPage, pageCount: session.pageCount)
        ZStack {
            if let content {
                strip(content)
                    .modifier(ReaderBarSideInset())
                    .padding(.bottom, Self.bottomInset(safeBottom: safeBottom))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { safeBottom = $0 }
        }
        .allowsHitTesting(false)
    }

    private func strip(_ content: ChapterProgressStrip.Content) -> some View {
        let rtl = session.settings.mode == .paged && session.settings.direction == .rightToLeft
        return HStack(spacing: Self.gap) {
            number(content.current)
            line(content.fraction)
            // The last chapter has no next number; a hidden one keeps the
            // line the same length and centred.
            number(content.next ?? content.current)
                .opacity(content.next == nil ? 0 : 1)
        }
        // The bar's capsule ends sit `inset` in from the column and its
        // text `textTrailing` in from those: the numbers' outer edges go
        // on that same line.
        .padding(.horizontal, ReaderBarMetrics.inset + ReaderBarMetrics.textTrailing)
        .frame(height: Self.height)
        // Page 1 on the right for right-to-left manga, as on the slider.
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .ignore)
        // A volume label already says "Vol."; a bare number is a chapter.
        .accessibilityLabel(Text(content.current.hasPrefix("Vol.") ? content.current : "Chapter \(content.current)"))
        .accessibilityValue(Text("\(Int((content.fraction * 100).rounded())) percent"))
        .accessibilityIdentifier("reader.progressStrip")
    }

    private func number(_ text: String) -> some View {
        Text(verbatim: text)
            .textStyle(.badge, weight: .semibold, digits: true)
            .foregroundStyle(.white)
            .lineLimit(1) // full-text: a chapter number
            .fixedSize()
            // Small numbers over any page: a soft dark halo, not a plate.
            .shadow(color: .black.opacity(0.75), radius: 1.5)
            .shadow(color: .black.opacity(0.35), radius: 4)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func line(_ fraction: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.35))
                Capsule().fill(AppColor.progress)
                    .frame(width: max(Self.track, geo.size.width * fraction))
            }
            .frame(height: Self.track)
            .frame(maxHeight: .infinity)
        }
        .shadow(color: .black.opacity(0.6), radius: 1.5)
        .animation(.easeOut(duration: 0.2), value: fraction)
    }
}
