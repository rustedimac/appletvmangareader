import SwiftUI
import MangaCore

/// Series detail's bookmarked pages, above the chapter list. Picking one
/// opens the reader on that page; holding select offers Remove.
///
/// Apple TV: each card is focused through the series page's own focus
/// state (`focus`, `focusKey`), so the page can send focus to a card, and
/// Right from the last card calls `rightFromLast` (the page sends it to
/// All Releases, John 2026-12-08). The section is not a focus section of
/// its own: its strip spans the page, and as one it caught every Down
/// from the buttons above and every Up from All Releases.
struct SeriesBookmarksSection<FocusKey: Hashable>: View {
    @Environment(AppModel.self) private var model
    let series: SeriesRef
    let chapters: [Chapter]
    var focus: FocusState<FocusKey?>.Binding
    let focusKey: (Bookmark) -> FocusKey
    var rightFromLast: (() -> Void)? = nil
    let open: (Chapter, Bookmark) -> Void

    #if os(iOS)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var noteTarget: BookmarkNoteTarget?
    #endif

    var body: some View {
        let bookmarks = model.bookmarks(for: series)
        if !bookmarks.isEmpty {
            #if os(iOS)
            // Collapsible (John, 2026-11-30): out of the way until needed.
            // Collapsed by default (Settings > Customize Home > Series
            // Pages); tapping the header remembers this series' choice.
            let collapsed = model.browsePreferences.bookmarksSection(for: series).isCollapsed
            VStack(alignment: .leading, spacing: 12) {
                // The 44 pt target reaches into the space around the
                // header text (about 12 pt each side) without moving it:
                // the page keeps the same gaps as the Chapters header.
                header(count: bookmarks.count, collapsed: collapsed)
                    .padding(.vertical, Platform.isMac ? -Space.xs : -Space.m)
                if !collapsed {
                    strip(bookmarks)
                        .transition(.opacity)
                }
            }
            #else
            VStack(alignment: .leading, spacing: 12) {
                RowCardHeader("Bookmarks")
                    .accessibilityIdentifier("series.bookmarks")
                strip(bookmarks)
            }
            #endif
        }
    }

    private func strip(_ bookmarks: [Bookmark]) -> some View {
        ScrollView(.horizontal) {
            // Cards keep their own height, so a taller card (a note
            // preview) just makes the strip taller.
            LazyHStack(alignment: .top, spacing: platformValue(tv: 30, touch: Space.m)) {
                ForEach(bookmarks) { bookmark in
                    card(bookmark, isLast: bookmark.id == bookmarks.last?.id)
                }
            }
            .padding(.vertical, platformValue(tv: 20, touch: 0))
        }
        #if os(iOS)
        .bookmarkNoteEditor(item: $noteTarget)
        #endif
        .scrollClipDisabled()
        .edgeToEdgeStrip()
    }

    #if os(iOS)
    /// "Bookmarks ›" (collapsed, with the count) or "Bookmarks ⌄": the
    /// section header's look on the row text line, the whole header a
    /// 44 pt tall button.
    private func header(count: Int, collapsed: Bool) -> some View {
        Button {
            let next: SectionDisclosure = collapsed ? .expanded : .collapsed
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                model.updateBrowse { $0.setBookmarksSection(next, for: series) }
            }
        } label: {
            HStack(spacing: Space.xs) {
                Text("Bookmarks")
                if collapsed {
                    Text("\(count)")
                        .monospacedDigit()
                }
                // After the text: a leading symbol's ink starts inside its
                // frame and would put the title off the row text line.
                Image(panelName: "chevron.right") // row-ok: a collapsible header's disclosure chevron, not navigation
                    .font(AppFont.ui(.caption, weight: .semibold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                if !Platform.isMac { Spacer(minLength: 0) }
            }
            .font(AppFont.ui(.callout, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, RowCardMetrics.inset)
            // The Mac: only the words, as the pointer's fill is.
            .frame(maxWidth: Platform.isMac ? nil : .infinity, minHeight: Platform.isMac ? Size.icon : Size.minTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDimButtonStyle(past: Platform.isMac ? Space.s : Space.xs))
        .accessibilityLabel("Bookmarks")
        .accessibilityValue(collapsed ? "Collapsed, \(count) \(count == 1 ? "bookmark" : "bookmarks")" : "Expanded")
        .accessibilityHint(collapsed ? "Shows this series' bookmarks" : "Hides this series' bookmarks")
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityIdentifier("series.bookmarks")
    }
    #endif

    private func card(_ bookmark: Bookmark, isLast: Bool) -> some View {
        let chapter = chapters.first { $0.id == bookmark.chapterID }
        return Button {
            if let chapter { open(chapter, bookmark) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(chapter?.title ?? (bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle))
                } icon: {
                    Image(panelName: "bookmark.fill")
                        #if os(iOS)
                        .foregroundStyle(.red)
                        #endif
                }
                .fullTextOnFocus(1)
                Text(bookmark.pageLabel)
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
            }
            .frame(width: platformValue(tv: 380, touch: 180), alignment: .leading)
        }
        .cardButtonStyle()
        #if os(tvOS)
        .focused(focus, equals: focusKey(bookmark))
        .onMoveCommand { direction in
            // Nothing is to the right of the last card for the remote to
            // find on its own.
            if direction == .right, isLast { rightFromLast?() }
        }
        #endif
        .disabled(chapter == nil)
        .accessibilityIdentifier("series.bookmark.\(bookmark.chapterID).\(bookmark.page)")
        // Apple TV: Play/Pause opens the page too, like Select.
        .onPlayButton { if let chapter { open(chapter, bookmark) } }
        #if targetEnvironment(macCatalyst)
        .seriesMenu(bookmark.series, title: [chapter?.title ?? bookmark.chapterTitle]) {
            if let chapter { Button("Open \(bookmark.pageLabel)") { open(chapter, bookmark) } }
            Button(bookmark.note.isEmpty ? "Add Note…" : "Edit Note…") { noteTarget = BookmarkNoteTarget(bookmark: bookmark) }
            Button("Remove Bookmark", role: .destructive) { model.removeBookmark(bookmark, undoable: true) }
        }
        #else
        .contextMenu {
            FullTextSection(chapter?.title ?? (bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle))
            Button(role: .destructive) { model.removeBookmark(bookmark, undoable: true) } label: {
                Label("Remove Bookmark", panelImage: "bookmark.slash")
            }
        }
        #endif
    }
}
