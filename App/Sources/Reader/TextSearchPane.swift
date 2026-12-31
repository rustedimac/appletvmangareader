import SwiftUI
import MangaCore

/// Search in a book or a PDF: a field that searches as you type, then every
/// place found with the words around it (the match in bold) under a heading (the chapter in a
/// book, the page in a PDF). Picking one opens it, then calls `onOpen`
/// (which closes the drawer or panel).
///
/// The book reader's `BookSearchPane` and the image readers' PDF search
/// (`ReaderTextSearchPane`) are both this view, so they look and behave
/// the same: Apple TV shows it in the drawer's Search tab, iPhone and iPad
/// in a panel above the bar.
///
/// Identifiers, under `identifier` (`book.search`, `reader.search`):
/// `.field`, `.status`, `.hit.<section>.<n>`.
struct TextSearchPane: View {
    /// The field's placeholder: "Search in Book", "Search in PDF".
    let placeholder: String
    let identifier: String
    /// The query as searched.
    let query: String
    let hits: [BookSearchHit]
    /// The one opened last, while its page is there (the Mac shows it).
    var current: BookSearchHit.ID?
    let status: String?
    var search: (String) -> Void
    var heading: (BookSearchHit) -> String
    var open: (BookSearchHit) async -> Void
    var onOpen: () -> Void
    /// False inside a view that already scrolls (the image readers' Apple
    /// TV drawer): the places are a plain list in it.
    var scrolls = true
    @State private var text = ""
    /// The Search key searched this text already.
    @State private var submitted = false
    @FocusState private var fieldFocused: Bool
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            field
            if let status {
                Text(status)
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("\(identifier).status")
            }
            if scrolls {
                #if targetEnvironment(macCatalyst)
                // The scroll bar at the panel's edge, not over the words.
                // Room for a row's light on the other side.
                ScrollViewReader { proxy in
                    ScrollView { places.padding(.vertical, Space.xs).padding(.leading, Space.s).padding(.trailing, Space.l) }
                        .onChange(of: current) { if let id = $1 { proxy.scrollTo(id) } } // ⌘G
                }
                .padding(.leading, -Space.s)
                .padding(.trailing, -Space.l)
                #else
                ScrollView { places.padding(.vertical, Space.xs) }
                #endif
            } else {
                places
            }
        }
        .onAppear {
            text = query
            #if os(iOS)
            if hits.isEmpty { fieldFocused = true }
            #endif
        }
        #if targetEnvironment(macCatalyst)
        .onChange(of: window?.findsAsked) { fieldFocused = true }
        #endif
    }

    private var field: some View {
        #if targetEnvironment(macCatalyst)
        HStack(spacing: Space.xs) {
            Image(panelName: "magnifyingglass").foregroundStyle(.secondary)
            textField.textFieldStyle(.plain)
        }
        .macSearchBox(height: MacOptionMetrics.row)
        #else
        textField
        #endif
    }

    private var textField: some View {
        TextField(placeholder, text: $text)
            .font(SettingsFieldFont.text)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #if !targetEnvironment(macCatalyst)
            .textFieldStyle(.roundedBorder)
            #endif
            .submitLabel(.search)
            #endif
            .focused($fieldFocused)
            .onSubmit { submitted = true; search(text) }
            // Without waiting for the keyboard's Search key.
            .task(id: text) {
                submitted = false
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled, !submitted, BookSearch.normalized(text) ?? "" != query { search(text) }
            }
            .accessibilityIdentifier("\(identifier).field")
    }

    private var places: some View {
        LazyVStack(alignment: .leading, spacing: Platform.isMac ? 0 : platformValue(tv: 16, touch: Space.s)) {
            ForEach(hits) { hit in
                Button { go(to: hit) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(heading(hit))
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: the hit opens the chapter or page
                        Text(words(hit))
                            .lineLimit(2) // full-text: the hit opens the page with the whole text
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Platform.isMac ? Space.xs : 0) // the room between them, lit with them
                    .contentShape(Rectangle())
                    #if targetEnvironment(macCatalyst)
                    .background {
                        if hit.id == current { RoundedRectangle(cornerRadius: Radius.small).fill(AppColor.tintSoft).padding(.horizontal, -Space.s) }
                    }
                    #endif
                    .hoverFill(past: Space.s)
                }
                #if targetEnvironment(macCatalyst)
                .accessibilityAddTraits(hit.id == current ? .isSelected : [])
                #endif
                #if os(iOS)
                .buttonStyle(.plain)
                #endif
                #if targetEnvironment(macCatalyst)
                .contextMenu {
                    FullTextSection(hit.before + hit.match + hit.after)
                    Button { go(to: hit) } label: { Label("Go to This Place", panelImage: "book") }
                }
                #endif
                .accessibilityIdentifier("\(identifier).hit.\(hit.id)")
            }
        }
    }

    private func go(to hit: BookSearchHit) {
        #if targetEnvironment(macCatalyst)
        UIResponder.endTyping() // the arrows are the page's now
        #endif
        Task {
            await open(hit)
            onOpen()
        }
    }

    /// Only the hit's own match is bold, so two in one sentence differ.
    private func words(_ hit: BookSearchHit) -> AttributedString {
        var match = AttributedString(hit.match)
        match.font = AppFont.ui(.body, weight: .bold)
        return AttributedString(hit.before) + match + AttributedString(hit.after)
    }
}

/// The line under the search field, the same words in a book and a PDF.
enum TextSearchStatus {
    /// `searching`: places are still being looked for. `notFound`: "Not
    /// found in this book", "Not found in this PDF".
    static func text(searching: Bool, count: Int, notFound: String) -> String {
        if searching { return count == 0 ? "Searching…" : "Searching… \(count) found" }
        if count == 0 { return notFound }
        if count >= BookSearch.maxHits { return "First \(count) places" }
        return count == 1 ? "1 place" : "\(count) places"
    }
}

/// Search in the open PDF chapter of the image readers
/// (`ReaderSession.textSearch`): places under their page ("Page 12", with
/// the PDF's own chapter when it has some). Picking one opens that page and
/// closes the drawer or panel. Apple TV: the drawer's Search tab, for PDF
/// chapters. iPhone/iPad: the Pages panel's magnifier.
///
/// Identifiers: `reader.search.field`, `reader.search.status`,
/// `reader.search.hit.<page>.<n>`.
struct ReaderTextSearchPane: View {
    let session: ReaderSession
    var scrolls = true
    @State private var opened: BookSearchHit?

    var body: some View {
        let search = session.textSearch
        TextSearchPane(placeholder: "Search in PDF", identifier: "reader.search",
                       query: search.query, hits: search.hits,
                       current: opened.flatMap { session.visiblePages.contains($0.section) ? $0.id : nil }, status: search.status,
                       search: { opened = nil; session.searchText($0) }, heading: { session.textSearchHeading($0) },
                       open: { opened = $0; session.jump(toPage: $0.section) }, onOpen: {}, scrolls: scrolls)
    }
}
