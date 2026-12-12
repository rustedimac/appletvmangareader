import SwiftUI
import MangaCore

/// Series detail's bookmarked pages, above the chapter list. Picking one
/// opens the reader on that page; holding select offers Remove.
struct SeriesBookmarksSection: View {
    @Environment(AppModel.self) private var model
    let series: SeriesRef
    let chapters: [Chapter]
    let open: (Chapter, Int) -> Void

    #if os(iOS)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                    .padding(.vertical, -Space.m)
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
            .tvFocusSection()
            #endif
        }
    }

    private func strip(_ bookmarks: [Bookmark]) -> some View {
        ScrollView(.horizontal) {
            // Cards keep their own height, so a taller card (a note
            // preview) just makes the strip taller.
            LazyHStack(alignment: .top, spacing: platformValue(tv: 30, touch: Space.m)) {
                ForEach(bookmarks) { bookmark in
                    card(bookmark)
                }
            }
            .padding(.vertical, platformValue(tv: 20, touch: 0))
        }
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
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                Spacer(minLength: 0)
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, RowCardMetrics.inset)
            .frame(maxWidth: .infinity, minHeight: Size.minTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDimButtonStyle())
        .accessibilityLabel("Bookmarks")
        .accessibilityValue(collapsed ? "Collapsed, \(count) \(count == 1 ? "bookmark" : "bookmarks")" : "Expanded")
        .accessibilityHint(collapsed ? "Shows this series' bookmarks" : "Hides this series' bookmarks")
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityIdentifier("series.bookmarks")
    }
    #endif

    private func card(_ bookmark: Bookmark) -> some View {
        let chapter = chapters.first { $0.id == bookmark.chapterID }
        return Button {
            if let chapter { open(chapter, bookmark.page) }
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
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(width: platformValue(tv: 380, touch: 180), alignment: .leading)
        }
        .cardButtonStyle()
        .disabled(chapter == nil)
        .accessibilityIdentifier("series.bookmark.\(bookmark.chapterID).\(bookmark.page)")
        // Apple TV: Play/Pause opens the page too, like Select.
        .onPlayButton { if let chapter { open(chapter, bookmark.page) } }
        .contextMenu {
            FullTextSection(chapter?.title ?? (bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle))
            Button(role: .destructive) { model.removeBookmark(bookmark) } label: {
                Label("Remove Bookmark", panelImage: "bookmark.slash")
            }
        }
    }
}
