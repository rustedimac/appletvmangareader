import SwiftUI
import MangaCore

/// iPhone and iPad: the card at the end of a chapter (the paged reader's
/// end slot). One dark card on every page colour, near the bottom of the
/// screen: the 。 ring with its motion (`CompletionRing`), "<chapter>
/// finished", "Chapter 3 of 10" and a Next button for the next chapter.
/// After the last chapter in the list the ring ends in eight ticks instead
/// of dots, and the button closes the reader.
///
/// The motion is decoration only: the words and the button are there from
/// the first frame, and a swipe, a tap zone or Next works at once
/// (docs/DESIGN_GUIDE.md "Chapter finished").
struct ReaderFinishedCard: View {
    let session: ReaderSession
    /// The card is the spread on screen (not a neighbour built for a swipe),
    /// so the ring plays.
    var isOnScreen: Bool

    @Environment(\.readerClose) private var closeReader
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let next = session.chapter(across: .end)
        VStack(spacing: 0) {
            CompletionRing(kind: next == nil ? .series : .chapter, isActive: isOnScreen)
                .padding(.bottom, ReaderFinishedCardMetrics.ringGap)
            Text("\(session.chapter.title) finished")
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2) // full-text: long-press menu
                .fullTextMenu("\(session.chapter.title) finished")
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("reader.finished.title")
            if let position {
                Text(position)
                    .font(TextStyle.fineDetail)
                    .foregroundStyle(ReaderFinishedCardMetrics.secondary)
                    .padding(.top, Space.xs)
                    .accessibilityIdentifier("reader.finished.position")
            }
            // Leaving (or coming back to) the picked release.
            if next != nil, let note = session.releaseNote {
                Label(note, panelImage: "person.2")
                    .font(TextStyle.fineDetail)
                    .foregroundStyle(.tint)
                    .padding(.top, Space.xs)
                    .accessibilityIdentifier("reader.transition.release")
            }
            button(next: next)
                .padding(.top, Space.l)
        }
        .padding(EdgeInsets(top: 18, leading: Space.l, bottom: 14, trailing: Space.l))
        .frame(maxWidth: ReaderFinishedCardMetrics.maxWidth)
        .background {
            RoundedRectangle(cornerRadius: Radius.group, style: .continuous)
                .fill(ReaderFinishedCardMetrics.ground)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.transition")
        .padding(.horizontal, ReaderFinishedCardMetrics.sideInset)
        .padding(.bottom, ReaderFinishedCardMetrics.bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    /// "Chapter 3 of 10": where this chapter sits in the series.
    private var position: String? {
        guard let index = session.chapterIndex, session.chapters.count > 1 else { return nil }
        return "Chapter \(index + 1) of \(session.chapters.count)"
    }

    @ViewBuilder
    private func button(next: Chapter?) -> some View {
        Button {
            if next != nil {
                Task { await session.nextChapter() }
            } else {
                closeReader()
            }
        } label: {
            HStack(spacing: Space.s) {
                if let next {
                    Text("Next")
                        .font(TextStyle.fineDetail)
                        .foregroundStyle(ReaderFinishedCardMetrics.secondary)
                    Text(next.title)
                        .font(TextStyle.detail(weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1) // full-text: a tap opens that chapter, whose title the top bar's popover shows whole
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("reader.transition.target")
                    Image(panelName: "chevron.forward")
                        .font(TextStyle.detail(weight: .semibold))
                        .foregroundStyle(ReaderFinishedCardMetrics.secondary)
                        .accessibilityHidden(true)
                } else {
                    Text("Close Reader")
                        .font(TextStyle.detail(weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("reader.transition.none")
                }
            }
            .padding(.horizontal, Space.l)
            .frame(maxWidth: .infinity, minHeight: Size.minTarget)
            .background(ReaderFinishedCardMetrics.buttonFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(next.map { "Next: \($0.title)" } ?? "Close Reader")
        .accessibilityIdentifier("reader.finished.next")
    }
}

enum ReaderFinishedCardMetrics {
    /// From the screen's sides (narrow screens).
    static let sideInset: CGFloat = 14
    /// From the bottom of the screen.
    static let bottomInset: CGFloat = 40
    /// No wider than this on iPad and sideways iPhone.
    static let maxWidth: CGFloat = 420
    /// Between the ring and the title.
    static let ringGap: CGFloat = 10
    /// The card: dark on every page colour, so the orange ring keeps its
    /// contrast (John, 2026-12-06: one dark card).
    static let ground = Color(white: 0.165).opacity(0.96)
    /// Secondary text on the card (#98989F, 6.6:1 on it).
    static let secondary = Color(white: 0.6)
    /// The Next button's fill.
    static let buttonFill = Color.white.opacity(0.08)
}
