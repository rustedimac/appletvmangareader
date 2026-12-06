import SwiftUI
import MangaCore

/// The book reader's bottom bar on iPhone and iPad: Previous Chapter and
/// Next Chapter at the ends, and between them the chapter's name over the
/// page line ("Page 4 of 12 · 35%"). Tapping the name opens Contents on
/// the current chapter, to jump anywhere in the book.
///
/// The "chapters" are the rows of the book's Contents (`BookChapterNav`).
/// A book with only one (a short text with no table of contents) gets the
/// name and page line without the arrows. The bar is clear while the book
/// loads and on the start and end cards, as the image readers' page bar is.
///
/// Laid out like `ReaderPageBar`: 44 pt buttons at the capsule's ends, so
/// their glyphs line up with Close and Reader Options in the top bar.
struct BookChapterBar: View {
    let session: BookReaderSession

    static func shows(_ session: BookReaderSession) -> Bool {
        session.loadState == .loaded && session.edge == nil && session.sectionCount > 0
    }

    var body: some View {
        let arrows = session.hasChapterNav
        HStack(spacing: 0) {
            if arrows {
                arrow(forward: false)
            }
            Button {
                session.openContents()
            } label: {
                VStack(spacing: 0) {
                    HStack(spacing: Space.xxs) {
                        Image(systemName: "list.bullet")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                        Text(title).lineLimit(1)
                    }
                    .font(.subheadline.weight(.semibold))
                    Text(pageLine)
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1)
                        .accessibilityIdentifier("book.chapter.page")
                }
                .padding(.horizontal, arrows ? 0 : Space.s)
                .frame(maxWidth: .infinity, minHeight: Size.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Two short lines fit the 44 pt row even at large text sizes.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityLabel("Contents")
            .accessibilityValue("\(title), \(pageLine)")
            .accessibilityIdentifier("book.chapter.contents")
            if arrows {
                arrow(forward: true)
            }
        }
        .readerBarSurface(fallback: EdgeInsets(top: Space.xs, leading: Space.s, bottom: Space.xs, trailing: Space.s))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.chapter.bar")
    }

    private var title: String {
        session.currentTOCEntry?.title ?? session.manifest?.title ?? session.chapter.title
    }

    private var pageLine: String {
        let count = session.pageCount
        guard count > 0 else { return "\(session.percent)%" }
        return "Page \(min(session.cursor.page, count - 1) + 1) of \(count) · \(session.percent)%"
    }

    private func arrow(forward: Bool) -> some View {
        let target = session.chapterStop(forward: forward)
        return Button {
            Task { await session.goToChapter(forward: forward) }
        } label: {
            Image(systemName: forward ? "forward.end.fill" : "backward.end.fill")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .disabled(target == nil)
        .accessibilityShowsLargeContentViewer()
        .accessibilityLabel(forward ? "Next Chapter" : "Previous Chapter")
        .accessibilityValue(target?.entry.title ?? "")
        .accessibilityIdentifier(forward ? "book.chapter.next" : "book.chapter.previous")
    }
}
