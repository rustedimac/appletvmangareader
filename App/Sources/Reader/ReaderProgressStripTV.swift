#if os(tvOS)
import SwiftUI
import MangaCore

/// Apple TV's always-on chapter progress bar (MangaCore
/// `ChapterProgressStrip`; iPhone and iPad have `ReaderProgressStrip`): a
/// thin line along the bottom with the open chapter's number at its start,
/// the next chapter's at its end and the chapter's progress between them.
/// It shows while nothing else is up and gives way to what a tap on the
/// touch surface shows (the page number, title, clock and hint), so the two
/// never show together. No plate and no focus: the remote never lands on
/// it, and the numbers and line carry their own soft shadow over white and
/// black pages alike.
///
/// It sits in the page number's row (`ReaderPill`), inside the 60 pt
/// bottom and 80 pt side safe areas, so the page timer's ring in the row
/// above stays clear of it. Right-to-left manga runs right to left.
struct ReaderProgressStripTV: View {
    let session: ReaderSession

    /// The line itself.
    static let track: CGFloat = 6
    /// Between a number and the line.
    static let gap: CGFloat = Space.s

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
                strip(content)
                    .padding(.horizontal, Layout.safeSide)
                    .padding(.bottom, ReaderPill.bottomInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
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
        .frame(height: ReaderPill.rowHeight)
        // Page 1 on the right for right-to-left manga, as on the scrubber.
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
            .shadow(color: .black.opacity(0.75), radius: 2)
            .shadow(color: .black.opacity(0.35), radius: 6)
    }

    private func line(_ fraction: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                // A thin dark rim keeps the unread part visible over a
                // white page, where the faint white alone disappears.
                Capsule().fill(.white.opacity(0.35))
                    .overlay(Capsule().strokeBorder(.black.opacity(0.3), lineWidth: 1)) // chrome-ok: a progress track edge, not a control
                Capsule().fill(AppColor.progress)
                    .frame(width: max(Self.track, geo.size.width * fraction))
            }
            .frame(height: Self.track)
            .frame(maxHeight: .infinity)
        }
        .shadow(color: .black.opacity(0.6), radius: 2)
        .animation(.easeOut(duration: 0.2), value: fraction)
    }
}
#endif
