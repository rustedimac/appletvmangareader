#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

// The panels beside the page of a reading window (docs/MAC.md, "The panels"):
// Contents on the left, Options on the right. Without room for one it's a
// popover from its button.

/// The tabs of Contents: Pages in a manga or PDF, Images in a book.
enum ContentsTab: String, Identifiable {
    case pages, chapters, images, bookmarks

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

extension MacReader {
    var tabs: [ContentsTab] { isBook ? [.chapters, .images, .bookmarks] : [.pages, .chapters, .bookmarks] }

    var chapter: (Chapter, series: String) {
        switch self {
        case .pages(let session): (session.chapter, session.series.title)
        case .book(let session): (session.chapter, session.series.title)
        }
    }

    var model: AppModel {
        switch self {
        case .pages(let session): session.model
        case .book(let session): session.model
        }
    }

    /// The panel that's open as a popover. The page waits under it.
    var popover: ReaderPanel? {
        switch self {
        case .pages(let session): !session.isMenuPresented ? nil : session.overlay == .menu ? .options : .contents
        case .book(let session): session.isMenuPresented ? .options : session.panel == nil ? nil : .contents
        }
    }

    func setPopover(_ panel: ReaderPanel?) {
        guard panel != popover else { return }
        switch self {
        case .pages(let session):
            session.isMenuPresented = false
            if panel == .contents { session.openScrubber(fromMenu: false) } else if panel != nil { session.openMenu(tab: nil) }
        case .book(let session):
            session.panel = panel == .contents ? .chapters : nil
            session.isMenuPresented = panel == .options
        }
    }
}

/// A bar's button while its panel is open. Its own modifier: only it is drawn
/// again then, not the bar.
struct MacPanelButton: ViewModifier {
    let window: MacReadingWindowModel?
    let panel: ReaderPanel

    func body(content: Content) -> some View {
        let isOpen = window?.isOpen(panel) == true
        content
            .foregroundStyle(isOpen ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

/// The widths the panels were dragged to, the same in every window, kept on this Mac.
@MainActor @Observable
final class ReaderPanelWidths {
    static let shared = ReaderPanelWidths()
    private static let key = "mac.readerPanelWidths"
    var wanted: [ReaderPanel: Double] = Dictionary(uniqueKeysWithValues:
        (UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]).compactMap { name, width in ReaderPanel(rawValue: name).map { ($0, width) } }) {
        didSet { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: wanted.map { ($0.key.rawValue, $0.value) }), forKey: Self.key) }
    }
}

/// Reader > Go to Page… for manga and PDFs; a book's asks for the printed one
/// (`BookPageBar`).
private struct MacGoToPage: ViewModifier {
    let reader: MacReader

    func body(content: Content) -> some View {
        if case .pages(let session) = reader {
            let page = { (typed: String) in Int(typed.trimmingCharacters(in: .whitespaces)) }
            content
                .sheet(isPresented: Binding(get: { session.asksPage }, set: { session.asksPage = $0 })) {
                    MacFieldDialog(title: "Go to Page", message: "The chapter's pages, 1 to \(session.pageCount).", prompt: "Page", action: "Go", identifier: "goToPage",
                                   canAct: { page($0) != nil }) { if let page = page($0) { session.jump(toPage: max(1, page) - 1) } } // past the end is the last one
                }
        } else {
            content
        }
    }
}

/// Over the page, between the bars. The page makes room (`readerSides`).
struct MacSidePanels<Options: View>: View {
    let window: MacReadingWindowModel
    let reader: MacReader
    @ViewBuilder let options: () -> Options
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.readerBarsDocked) private var isDocked
    /// Then there's only the bar on top.
    @Environment(\.readerBarIsSmall) private var isSmall
    @Environment(AppModel.self) private var model
    @Environment(\.readerScheme) private var pageScheme
    @Environment(\.readerWindowScheme) private var windowScheme
    @State private var bookShare: BookShareRequest?

    var body: some View {
        ZStack {
            if window.built.contains(.contents) {
                side(MacContents(window: window, reader: reader), .contents, edge: .leading)
            }
            if window.built.contains(.options) {
                side(options(), .options, edge: .trailing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .padding(.top, isDocked ? ReaderBarMetrics.dockedHeight : 0)
        .padding(.bottom, isDocked && !isSmall ? ReaderBarMetrics.dockedHeight : 0)
        // Only the panels: the page takes its new size at once.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: window.panels)
        .onChange(of: ReaderPanelWidths.shared.wanted) { window.placePanels() }
        // The game controller's, Siri's and the layers' way in.
        .onChange(of: reader.popover) { _, asked in
            guard let asked, window.fits(asked) else { return }
            reader.setPopover(nil)
            window.open(asked)
        }
        .modifier(MacGoToPage(reader: reader))
        .bookShare($bookShare)
        .onChange(of: window.sharesBook) { _, asks in
            guard asks else { return }
            window.sharesBook = false
            bookShare = model.bookShare(reader.chapter.0, seriesTitle: reader.chapter.series)
        }
    }

    private func side(_ content: some View, _ panel: ReaderPanel, edge: Edge) -> some View {
        let away = (edge == .leading ? -1 : 1) * (window.widths[panel] ?? panel.width), isOpen = window.panels.contains(panel)
        return MacSidePanel(window: window, panel: panel, isLeading: edge == .leading, content: content)
            .frame(maxWidth: .infinity, alignment: edge == .leading ? .leading : .trailing)
            .offset(x: isOpen ? 0 : away)
            .allowsHitTesting(isOpen)
            .accessibilityHidden(!isOpen)
            .transition(.offset(x: away))
            .environment(\.colorScheme, windowScheme ?? pageScheme)
            .environment(\.readerScheme, windowScheme ?? pageScheme)
    }
}

/// Its own view: only it follows a drag.
private struct MacSidePanel<Content: View>: View {
    let window: MacReadingWindowModel
    let panel: ReaderPanel
    let isLeading: Bool
    let content: Content

    var body: some View {
        content
            .frame(width: window.shownWidth(panel))
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color(uiColor: .secondarySystemBackground))
            .overlay(alignment: isLeading ? .trailing : .leading) { Color(uiColor: .separator).frame(width: 1) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reader.side.\(panel.rawValue)")
            .overlay(alignment: isLeading ? .trailing : .leading) {
                MacDragEdge(label: "Width of \(panel.rawValue.capitalized)", isTrailing: isLeading) {
                    window.shownWidth(panel)
                } drag: {
                    window.drag(panel, to: $0)
                } end: {
                    window.endDrag(panel)
                } reset: {
                    ReaderPanelWidths.shared.wanted[panel] = nil
                }
                .accessibilityIdentifier("reader.side.\(panel.rawValue).edge")
                .offset(x: (isLeading ? 1 : -1) * MacDragEdge.width / 2)
            }
    }
}

/// On the button in the top bar, or on Space in a small window's one bar.
struct MacContentsPopover: ViewModifier {
    let window: MacReadingWindowModel
    @Environment(\.readerScheme) private var readerScheme

    func body(content: Content) -> some View {
        // Read here and first, so a change draws this again: with room for the panel
        // nothing else was, and a narrower window heard of no popover.
        let isAsked = window.reader?.popover == .contents
        let isOpen = isAsked && !window.fits(.contents)
        content.popover(isPresented: Binding(get: { isOpen }, set: {
            guard !$0 else { return }
            window.finds = false
            window.reader?.setPopover(nil)
        }), arrowEdge: .top) {
            if let reader = window.reader {
                MacContents(window: window, reader: reader)
                    .frame(width: ContentsMetrics.popover, height: 520)
                    .environment(reader.model) // the bar has none to hand on
                    .environment(window)
                    .preferredColorScheme(readerScheme)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }
}

struct MacContents: View {
    let window: MacReadingWindowModel
    let reader: MacReader

    var body: some View {
        @Bindable var window = window
        VStack(spacing: 0) {
            if window.finds {
                HStack {
                    Text("Find").font(AppFont.ui(.headline))
                    Spacer()
                    Button { window.finds = false } label: {
                        Text("Close").frame(minHeight: MacOptionMetrics.row).contentShape(Rectangle()).hoverFill(past: Space.s)
                    }
                    .accessibilityIdentifier("reader.contents.closeFind")
                }
                .padding([.horizontal, .top], Space.l)
                Group {
                    switch reader {
                    case .pages(let session): ReaderTextSearchPane(session: session)
                    case .book(let session): BookSearchPane(session: session) { session.panel = nil } // the popover's
                    }
                }
                .padding([.horizontal, .top], Space.l)
                // `onKeyPress` doesn't reach the field.
                .background { Color.clear.closesOnEscape { window.finds = false } }
            } else {
                ContentsTabs(tabs: reader.tabs, selection: window.contentsTab(of: reader)) { window.contentsTab = $0 }
                    .padding(.horizontal, Space.s) // as the rows under them
                    .padding(.vertical, Space.m)
                    .accessibilityIdentifier("reader.contents.tabs")
                tab
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .buttonStyle(.plain)
        // Another chapter that isn't a PDF.
        .onChange(of: reader.canFind) { if !$1 { window.finds = false } }
    }

    /// Not a drag's: the small pages are made for one size.
    private var width: CGFloat { window.fits(.contents) ? window.widths[.contents] ?? ReaderPanel.contents.width : ContentsMetrics.popover }

    @ViewBuilder private var tab: some View {
        switch (reader, window.contentsTab(of: reader)) {
        case (.pages(let session), .bookmarks): MacPageBookmarks(session: session)
        case (.pages(let session), .chapters): MacChapterList(window: window, session: session)
        case (.pages(let session), _): MacPageGrid(session: session, width: width, isOpen: window.isOpen(.contents))
        case (.book(let session), .bookmarks): BookMarksList(session: session, isPanel: true)
        case (.book(let session), .images): MacImageGrid(session: session, width: width, isOpen: window.isOpen(.contents))
        case (.book(let session), _): MacBookChapterList(session: session, isOpen: window.isOpen(.contents))
        }
    }
}

/// The system's segments, each as wide as its word: SwiftUI's are all alike, and
/// "Bookmarks" filled its own in 220 pt.
private struct ContentsTabs: UIViewRepresentable {
    let tabs: [ContentsTab]
    let selection: ContentsTab
    let pick: (ContentsTab) -> Void

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl(items: tabs.map(\.title))
        control.apportionsSegmentWidthsByContent = true
        for state in [UIControl.State.normal, .selected] {
            control.setTitleTextAttributes([.font: AppFont.uiFont(.footnote, weight: state == .selected ? .semibold : .regular)], for: state)
        }
        control.addAction(UIAction { [weak control] _ in
            if let index = control?.selectedSegmentIndex, index >= 0 { context.coordinator.picked?(index) }
        }, for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.picked = { pick(tabs[$0]) }
        for (index, tab) in tabs.enumerated() { control.setTitle(tab.title, forSegmentAt: index) }
        control.selectedSegmentIndex = tabs.firstIndex(of: selection) ?? 0
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: uiView.intrinsicContentSize.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var picked: ((Int) -> Void)? }
}

private enum ContentsMetrics {
    static let edge: CGFloat = Space.l
    static let gap: CGFloat = Space.m
    static let row: CGFloat = 28
    static let popover: CGFloat = 260

    /// Two across in the panel's usual width, more in a wider one; each as tall
    /// as a manga page that wide.
    static func grid(width: CGFloat) -> (columns: [GridItem], page: CGSize) {
        let room = width - 2 * edge + gap, count = max(2, (room / (88 + gap)).rounded(.down)), page = (room / count - gap).rounded(.down)
        return (Array(repeating: GridItem(.fixed(page), spacing: gap), count: Int(count)), CGSize(width: page, height: (page * 126 / 88).rounded()))
    }
}

/// The chapter's pages, two across. The one you're on has the ring.
private struct MacPageGrid: View {
    let session: ReaderSession
    let width: CGFloat
    /// It stays built while the panel is closed.
    let isOpen: Bool
    /// The chapter's ink (nil outside the page reader).
    @Environment(ReaderAnnotations.self) private var annotations: ReaderAnnotations?
    @State private var bookmarkedOnly = false

    var body: some View {
        let bookmarked = session.bookmarkedPagesInChapter
        // Read so the marks follow layer changes and saved ink.
        let _ = annotations?.revision
        let annotated = annotations?.pagesWithVisibleInk ?? []
        // Picked out here: an `if` in the grid has it build every page of the chapter.
        let pages = (0..<session.pageCount).filter { !bookmarkedOnly || bookmarked.contains($0) }
        let grid = ContentsMetrics.grid(width: width)
        ScrollViewReader { proxy in
            ScrollView {
                if !bookmarked.isEmpty || bookmarkedOnly {
                    Button { bookmarkedOnly.toggle() } label: {
                        Label("Bookmarked (\(bookmarked.count))", panelImage: bookmarkedOnly ? "bookmark.fill" : "bookmark")
                    }
                    .chipStyle(selected: bookmarkedOnly)
                    .padding(.bottom, Space.s)
                    .accessibilityAddTraits(bookmarkedOnly ? .isSelected : [])
                    .accessibilityIdentifier("reader.scrubber.bookmarkedOnly")
                }
                LazyVGrid(columns: grid.columns, spacing: ContentsMetrics.gap) {
                    ForEach(pages, id: \.self) { page in
                        MacPageCell(session: session, page: page, size: grid.page, bookmarked: bookmarked.contains(page), annotated: annotated.contains(page))
                    }
                }
                // As they lie open: page 1 on the right in right-to-left manga.
                .environment(\.layoutDirection, session.settings.mode == .paged && session.settings.direction == .rightToLeft
                             ? .rightToLeft : .leftToRight)
                .padding(.top, Space.xs) // the first row's light
                .padding(.bottom, ContentsMetrics.edge)
            }
            .onChange(of: isOpen, initial: true) {
                guard $1 else { return }
                proxy.scrollTo(session.currentPage, anchor: .center)
                // Rows never shown yet are only guessed at the first time.
                Task { proxy.scrollTo(session.currentPage, anchor: .center) }
            }
            // Its own view: a turn doesn't draw the grid again.
            .background { ReaderChangeWatcher(value: { session.currentPage }) { proxy.scrollTo($0) } }
        }
        .accessibilityIdentifier("reader.scrubber")
    }
}

/// Asks at every turn whether it's the page you're on; only the page left and the
/// new one are drawn again.
private struct MacPageCell: View {
    let session: ReaderSession
    let page: Int
    let size: CGSize
    let bookmarked: Bool
    let annotated: Bool
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?

    var body: some View {
        ReaderPageCell(session: session, page: page, size: size, isCurrent: session.visiblePages.contains(page),
                       bookmarked: bookmarked, annotated: annotated)
            .equatable()
            .hoverFill(edge: EdgeInsets(top: -Space.xs, leading: -Space.xs, bottom: 0, trailing: -Space.xs))
            .contextMenu {
                Button("Go to Page \(page + 1)") { session.jump(toPage: page) }
                Divider()
                Button(bookmarked ? "Remove Bookmark" : "Bookmark This Page") { session.toggleBookmark(ofPage: page) }
                Button("Share Page…") {
                    window?.sharedPage = page
                    window?.sharesPage = true
                }
            }
    }
}

/// A book's pictures, two across.
private struct MacImageGrid: View {
    let session: BookReaderSession
    let width: CGFloat
    /// Closed, it asks for nothing: every part of the book is fetched for them.
    let isOpen: Bool

    var body: some View {
        let images = session.galleryImages, grid = ContentsMetrics.grid(width: width)
        ScrollView {
            if images.isEmpty {
                Text(session.galleryState == .loaded ? "This book has no pictures." : "Looking through the book…")
                    .foregroundStyle(.secondary)
                    .padding(ContentsMetrics.edge)
                    .accessibilityIdentifier("book.images.empty")
            }
            LazyVGrid(columns: grid.columns, alignment: .leading, spacing: ContentsMetrics.gap) {
                ForEach(Array(images.enumerated()), id: \.element.id) { number, image in
                    BookImageCell(session: session, image: image, number: number + 1, size: grid.page)
                }
            }
            .padding(.horizontal, ContentsMetrics.edge)
            .padding(.bottom, ContentsMetrics.edge)
        }
        // It may show before the book is there, and stay for the next one.
        .onChange(of: isOpen && session.loadState == .loaded && session.galleryState == .idle, initial: true) {
            if $1 { session.loadGallery() }
        }
        .accessibilityIdentifier("book.images")
    }
}

private struct MacBookChapterList: View {
    let session: BookReaderSession
    let isOpen: Bool

    var body: some View {
        let stops = session.chapterStops
        let current = session.currentChapterStop?.index ?? stops.first?.index
        ContentsList(current: current.map { "\($0)" }, isOpen: isOpen) {
            ForEach(session.manifest?.landmarkEntries ?? []) { entry in
                ContentsRow(title: entry.title) { open(entry) }
                    .contextMenu { menu(entry) }
            }
            ForEach(stops, id: \.index) { stop in
                ContentsRow(title: stop.entry.title, level: stop.level, isCurrent: stop.index == current) { open(stop.entry) }
                    .contextMenu { menu(stop.entry) }
                    .id("\(stop.index)")
            }
        }
    }

    @ViewBuilder private func menu(_ entry: BookTOCEntry) -> some View {
        FullTextSection(entry.title)
        Button { open(entry) } label: { Label("Go to Chapter", panelImage: "book") }
    }

    private func open(_ entry: BookTOCEntry) {
        session.panel = nil // the popover's
        Task { await session.jump(to: entry) }
    }
}

/// The series' bookmarks, with their notes.
private struct MacPageBookmarks: View {
    let session: ReaderSession
    @State private var query = ""
    @State private var noteTarget: BookmarkNoteTarget?

    var body: some View {
        let all = session.seriesBookmarks
        let bookmarks = all.filter { $0.matches(query) }
        VStack(spacing: Space.s) {
            if !all.isEmpty {
                BookmarkSearchField(query: $query, identifier: "reader.menu.bookmarks.search", prompt: "Search", height: MacOptionMetrics.row)
                    .padding(.horizontal, ContentsMetrics.edge)
            }
            if bookmarks.isEmpty {
                Text(all.isEmpty ? "No bookmarks in this series yet. The bookmark in the top bar keeps the page you're on."
                     : "No bookmarks match \u{201C}\(query)\u{201D}.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, ContentsMetrics.edge)
                    .accessibilityIdentifier("reader.menu.bookmarks.empty")
            }
            ContentsList(current: nil) {
                ForEach(bookmarks) { bookmark in
                    let chapter = bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle
                    ContentsRow(title: chapter, detail: bookmark.pageLabel, note: bookmark.note) { session.open(bookmark) }
                        .disabled(!session.chapters.contains { $0.id == bookmark.chapterID })
                        .contextMenu {
                            Button(bookmark.note.isEmpty ? "Add Note…" : "Edit Note…") { noteTarget = BookmarkNoteTarget(bookmark: bookmark) }
                            Button("Remove Bookmark", role: .destructive) { session.model.removeBookmark(bookmark, undoable: true) }
                        }
                }
            }
        }
        .bookmarkNoteEditor(item: $noteTarget)
        .onChange(of: noteTarget?.id) { session.isEditingNote = $1 != nil }
    }
}

/// Rows that keep `current` in view.
struct ContentsList<Rows: View>: View {
    let current: String?
    /// It stays built while the panel is closed.
    var isOpen = true
    var goesTo: Binding<String?> = .constant(nil)
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { rows() }
                    .padding(.horizontal, Space.s)
                    .padding(.bottom, Space.s)
            }
            .onChange(of: isOpen, initial: true) {
                guard $1, let current else { return }
                proxy.scrollTo(current, anchor: .center)
                // Rows never shown yet are only guessed at the first time, and may come after.
                Task { proxy.scrollTo(current, anchor: .center) }
            }
            .onChange(of: current) { if let now = $1 { proxy.scrollTo(now) } }
            .onChange(of: goesTo.wrappedValue) {
                guard let to = $1 else { return }
                proxy.scrollTo(to, anchor: .center)
                goesTo.wrappedValue = nil
            }
        }
    }
}

struct ContentsHeading: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(AppFont.ui(.body, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(height: ContentsMetrics.row)
            .padding(.horizontal, Space.s)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The one you're in is bold and violet, with its `detail` or "Now".
struct ContentsRow: View {
    let title: String
    var level = 0
    var isCurrent = false
    var isRead = false
    var detail: String?
    var note = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Space.s) {
                    Text(title)
                        .font(AppFont.ui(.body, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : isRead ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                        .lineLimit(1) // full-text: tooltip
                    Spacer(minLength: Space.xs)
                    if isRead, !isCurrent || detail == nil {
                        Image(panelName: "checkmark").imageScale(.small).foregroundStyle(.secondary).accessibilityLabel("Read")
                    } else if isCurrent || detail != nil {
                        Text(detail ?? "Now").monospacedDigit().foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                }
                .frame(height: ContentsMetrics.row)
                if !note.isEmpty {
                    Text(note)
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(2) // full-text: tooltip
                        .padding(.bottom, Space.xs)
                }
            }
            .font(AppFont.ui(.body))
            .padding(.leading, CGFloat(min(level, 4)) * Space.m)
            .padding(.horizontal, Space.s)
            .contentShape(Rectangle())
            .hoverFill()
        }
        .help(note.isEmpty ? title : "\(title)\n\(note)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        // The mark of a read chapter brings it along.
        .accessibilityRemoveTraits(isCurrent ? [] : .isSelected)
    }
}
#endif
