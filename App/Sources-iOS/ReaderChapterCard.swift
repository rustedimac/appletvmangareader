import SwiftUI
import MangaCore

/// iPhone and iPad: the card at either end of a chapter (the paged reader's
/// edge slots). The same dark card on every page colour, near the bottom of
/// the screen, whether the chapter was just finished or the reader went
/// back from its first page (John, 2026-12-14: the two ends "lacks
/// consistency").
///
/// - End: the 。 ring with its motion (`CompletionRing`), "<chapter>
///   finished" and "Chapter 3 of 10".
/// - Start: "Start of <chapter>" and "Chapter 3 of 10", no ring.
/// - Under a hairline, the chapter on the other side: "Next" or "Previous"
///   and its title, with an arrow on the side of the screen it lies on: a
///   right-to-left book's next chapter is to the left. It's a signpost, not
///   a button (John: the old Next button "doesn't really serve a purpose");
///   a swipe or a tap zone turns onto it, as from any page. VoiceOver can
///   open it from the row. The Mac: a click on the row opens it.
/// - After a series' last chapter in a list's Start Reading: "Next Series"
///   and the list's next series, turned onto the same way.
/// - Nothing on the other side: "No more chapters" or "This is the first
///   chapter", and Close Reader. After the last chapter the ring ends in
///   eight ticks instead of dots.
///
/// The motion is decoration only: the words are there from the first frame,
/// and a swipe or a tap zone works at once (docs/DESIGN_GUIDE.md "Chapter
/// cards").
struct ReaderChapterCard: View {
    let session: ReaderSession
    let edge: ChapterEdge
    /// The card is the spread on screen (not a neighbour built for a swipe),
    /// so the ring plays.
    var isOnScreen: Bool

    @Environment(\.readerClose) private var closeReader

    var body: some View {
        let other = session.chapter(across: edge)
        // Where a list moves on after its number of chapters, before the
        // series' last one: the chapter Keep Reading opens instead.
        let keep = edge == .end ? session.keepReadingChapter : nil
        // After a series' last chapter (or the list's number of chapters)
        // in a list's Start Reading: the list's next series, turned onto
        // like a chapter.
        let nextSeries = edge == .end ? session.upNextSeries : nil
        VStack(spacing: 0) {
            if edge == .end {
                CompletionRing(kind: other == nil ? .series : .chapter, isActive: isOnScreen)
                    .padding(.bottom, ReaderChapterCardMetrics.ringGap)
            }
            Text(title)
                .font(AppFont.ui(.headline))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2) // full-text: long-press menu
                .fullTextMenu(title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("reader.finished.title")
            if let position {
                Text(position)
                    .font(TextStyle.fineDetail)
                    .foregroundStyle(ReaderChapterCardMetrics.secondary)
                    .padding(.top, Space.xs)
                    .accessibilityIdentifier("reader.finished.position")
            }
            // Leaving (or coming back to) the picked release.
            if edge == .end, other != nil, keep == nil, let note = session.releaseNote {
                Label(note, panelImage: "person.2")
                    .font(TextStyle.fineDetail)
                    .foregroundStyle(.tint)
                    .padding(.top, Space.xs)
                    .accessibilityIdentifier("reader.transition.release")
            }
            Divider()
                .padding(.top, Space.l)
            if let nextSeries {
                neighbor(name: "Next Series", title: nextSeries.title, edge: .end)
                if let keep {
                    keepReadingButton(keep)
                        .padding(.bottom, ReaderChapterCardMetrics.buttonBottom)
                }
            } else if let other {
                neighbor(other)
            } else {
                Text(edge == .end ? "No more chapters" : "This is the first chapter")
                    .font(TextStyle.fineDetail)
                    .foregroundStyle(ReaderChapterCardMetrics.secondary)
                    .padding(.top, Space.m)
                    .accessibilityIdentifier("reader.transition.none")
                closeButton
                    .padding(.top, Space.s)
                    .padding(.bottom, ReaderChapterCardMetrics.buttonBottom)
            }
        }
        .padding(EdgeInsets(top: ReaderChapterCardMetrics.top, leading: Space.l, bottom: 0, trailing: Space.l))
        .frame(maxWidth: ReaderChapterCardMetrics.maxWidth)
        .background {
            RoundedRectangle(cornerRadius: Radius.group, style: .continuous)
                .fill(ReaderChapterCardMetrics.ground)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.transition")
        .padding(.horizontal, ReaderChapterCardMetrics.sideInset)
        .padding(.bottom, ReaderChapterCardMetrics.bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var title: String {
        edge == .end ? "\(session.chapter.title) finished" : "Start of \(session.chapter.title)"
    }

    /// "Chapter 3 of 10": where this chapter sits in the series.
    private var position: String? {
        guard let index = session.chapterIndex, session.chapters.count > 1 else { return nil }
        return "Chapter \(index + 1) of \(session.chapters.count)"
    }

    /// "Next  Chapter 12" with an arrow on the side the chapter lies on.
    /// Not a button: turning the page opens it.
    private func neighbor(_ other: Chapter) -> some View {
        neighbor(name: edge == .end ? "Next" : "Previous", title: other.title, edge: edge)
    }

    private func neighbor(name: String, title: String, edge: ChapterEdge) -> some View {
        let side = session.settings.direction.screenSide(across: edge)
        let row = HStack(spacing: Space.s) {
            if side == .left { arrow(side) }
            Text(name)
                .font(TextStyle.fineDetail)
                .foregroundStyle(ReaderChapterCardMetrics.secondary)
            Text(title)
                .font(TextStyle.detail(weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1) // full-text: turning onto it opens that chapter, whose title the top bar's popover shows whole
                .frame(maxWidth: .infinity, alignment: .leading)
            if side == .right { arrow(side) }
        }
        .frame(maxWidth: .infinity, minHeight: Size.minTarget)
        return Group {
            if Platform.isMac {
                Button { open(edge) } label: { row.padding(.horizontal, Space.s).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    // As far from the card's sides as from its bottom, and concentric with it.
                    .hoverFill(RoundedRectangle(cornerRadius: Radius.inner), edge: EdgeInsets(top: Space.xs, leading: 0, bottom: Space.xs, trailing: 0))
                    .padding(.horizontal, -Space.s)
            } else {
                row
            }
        }
        .padding(.bottom, ReaderChapterCardMetrics.rowBottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(title)")
        .accessibilityHint(side == .left ? "Turn the page to the left to open it."
                                         : "Turn the page to the right to open it.")
        .accessibilityAction(named: "Open") { open(edge) }
        .accessibilityIdentifier("reader.transition.target")
    }

    private func arrow(_ side: ScreenDirection) -> some View {
        Image(panelName: side == .left ? "arrow.left" : "arrow.right")
            .font(TextStyle.detail(weight: .semibold))
            .foregroundStyle(.white)
            .accessibilityHidden(true)
    }

    private func open(_ edge: ChapterEdge) {
        Task {
            if edge == .end {
                await session.nextChapter()
            } else {
                await session.previousChapter()
            }
        }
    }

    /// Where a list moves on before the series' last chapter: stays in the
    /// series and opens its next chapter (John, 2026-12-21).
    private func keepReadingButton(_ chapter: Chapter) -> some View {
        Button {
            Task { await session.keepReading() }
        } label: {
            Text("Keep Reading \(chapter.title)")
                .font(TextStyle.detail(weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1) // full-text: the next chapter's title, shown whole in the top bar once it opens
                .padding(.horizontal, Space.l)
                .frame(maxWidth: .infinity, minHeight: Size.minTarget)
                .background(ReaderChapterCardMetrics.buttonFill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverFill(Capsule())
        .accessibilityLabel("Keep Reading \(chapter.title)")
        .accessibilityHint("Stays in this series instead of moving on.")
        .accessibilityIdentifier("reader.transition.keepReading")
    }

    /// After the last chapter, or before the first: nothing to turn onto,
    /// so the card offers the way out (the top bar may be hidden).
    private var closeButton: some View {
        Button {
            closeReader()
        } label: {
            Text("Close Reader")
                .font(TextStyle.detail(weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, Space.l)
                .frame(maxWidth: .infinity, minHeight: Size.minTarget)
                .background(ReaderChapterCardMetrics.buttonFill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .hoverFill(Capsule())
        .accessibilityLabel("Close Reader")
        .accessibilityIdentifier("reader.finished.close")
    }
}

enum ReaderChapterCardMetrics {
    /// From the screen's sides (narrow screens).
    static let sideInset: CGFloat = 14
    /// From the bottom of the screen.
    static let bottomInset: CGFloat = 40
    /// No wider than this on iPad and sideways iPhone.
    static let maxWidth: CGFloat = 420
    /// Above the ring (end) or the title (start).
    static let top: CGFloat = 18
    /// Between the ring and the title.
    static let ringGap: CGFloat = 10
    /// Under the next/previous row: with the row's own 44 pt height its
    /// text sits as far from the card's bottom as the title from its top.
    static let rowBottom: CGFloat = 4
    /// Under Close Reader.
    static let buttonBottom: CGFloat = 14
    /// The card: dark on every page colour, so the orange ring keeps its
    /// contrast (John, 2026-12-06: one dark card).
    static let ground = Color(white: 0.165).opacity(0.96)
    /// Secondary text on the card (#98989F, 6.6:1 on it).
    static let secondary = Color(white: 0.6)
    /// Close Reader's fill.
    static let buttonFill = Color.white.opacity(0.08)
}
