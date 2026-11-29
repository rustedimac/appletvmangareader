import SwiftUI
import MangaCore

/// Series detail's bookmarked pages, above the chapter list. Picking one
/// opens the reader on that page; holding select offers Remove.
struct SeriesBookmarksSection: View {
    @Environment(AppModel.self) private var model
    let series: SeriesRef
    let chapters: [Chapter]
    let open: (Chapter, Int) -> Void

    var body: some View {
        let bookmarks = model.bookmarks(for: series)
        if !bookmarks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                RowCardHeader("Bookmarks")
                    .accessibilityIdentifier("series.bookmarks")
                ScrollView(.horizontal) {
                    LazyHStack(spacing: platformValue(tv: 30, touch: Space.m)) {
                        ForEach(bookmarks) { bookmark in
                            card(bookmark)
                        }
                    }
                    .padding(.vertical, platformValue(tv: 20, touch: 0))
                }
                .scrollClipDisabled()
                #if os(iOS)
                .scrollIndicators(.hidden)
                #endif
            }
            .tvFocusSection()
        }
    }

    private func card(_ bookmark: Bookmark) -> some View {
        let chapter = chapters.first { $0.id == bookmark.chapterID }
        return Button {
            if let chapter { open(chapter, bookmark.page) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(chapter?.title ?? (bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle))
                } icon: {
                    Image(systemName: "bookmark.fill")
                        #if os(iOS)
                        .foregroundStyle(.red)
                        #endif
                }
                .lineLimit(1)
                Text(bookmark.pageLabel)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(width: platformValue(tv: 380, touch: 180), alignment: .leading)
        }
        .cardButtonStyle()
        .disabled(chapter == nil)
        .accessibilityIdentifier("series.bookmark.\(bookmark.chapterID).\(bookmark.page)")
        .contextMenu {
            Button(role: .destructive) { model.removeBookmark(bookmark) } label: {
                Label("Remove Bookmark", systemImage: "bookmark.slash")
            }
        }
    }
}
