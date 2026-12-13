import SwiftUI
import MangaCore

/// Search in the book: a field, then every place found with the words
/// around it (the match in bold) under its chapter's name. Picking one
/// opens its page and calls `onOpen` (which closes the drawer or panel).
/// Apple TV: the drawer's Search tab. iPhone/iPad: the Search panel,
/// opened from the Chapters panel's magnifier.
///
/// Identifiers: `book.search.field`, `book.search.status`,
/// `book.search.hit.<section>.<n>`.
struct BookSearchPane: View {
    let session: BookReaderSession
    var onOpen: () -> Void
    @State private var query = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            TextField("Search in Book", text: $query)
                .font(SettingsFieldFont.text)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.search)
                #endif
                .focused($fieldFocused)
                .onSubmit { session.search(query) }
                .accessibilityIdentifier("book.search.field")
            if let status {
                Text(status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("book.search.status")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: platformValue(tv: 16, touch: Space.s)) {
                    ForEach(session.searchHits) { hit in
                        Button {
                            Task {
                                await session.jump(to: hit)
                                onOpen()
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(chapterTitle(hit))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1) // full-text: the hit opens the chapter
                                Text(highlighted(hit.snippet))
                                    .lineLimit(2) // full-text: the hit opens the page with the whole text
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        #if os(iOS)
                        .buttonStyle(.plain)
                        #endif
                        .accessibilityIdentifier("book.search.hit.\(hit.id)")
                    }
                }
                .padding(.vertical, Space.xs)
            }
        }
        .onAppear {
            query = session.searchQuery
            #if os(iOS)
            if session.searchHits.isEmpty { fieldFocused = true }
            #endif
        }
    }

    private var status: String? {
        let count = session.searchHits.count
        switch session.searchState {
        case .idle: return nil
        case .searching: return count == 0 ? "Searching…" : "Searching… \(count) found"
        case .done:
            if count == 0 { return "Not found in this book" }
            if count >= BookSearch.maxHits { return "First \(count) places" }
            return count == 1 ? "1 place" : "\(count) places"
        }
    }

    private func chapterTitle(_ hit: BookSearchHit) -> String {
        BookChapterNav.current(in: session.chapterStops, at: BookCursor(section: hit.section, page: 0))?.entry.title
            ?? session.chapter.title
    }

    private func highlighted(_ snippet: String) -> AttributedString {
        var text = AttributedString(snippet)
        for range in BookSearch.ranges(of: session.searchQuery, in: snippet) {
            if let r = Range(range, in: text) { text[r].font = .body.weight(.bold) }
        }
        return text
    }
}
