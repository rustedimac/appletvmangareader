import SwiftUI
import MangaCore

/// Cover, title and tags, Continue/Start with the round download button
/// beside it, the synopsis, and the chapter list. On iPhone and iPad the
/// heart and the "…" menu sit in the top bar (John, 2026-12-04). Chapters open the reader full screen. Each chapter row has
/// a "…" button to its right (and the same items on a long press) with Mark
/// as Read, Mark as Unread and Mark Previous as Read; the "More" button
/// marks the whole series. The "…" button means none of this needs a long
/// press, which is easy to miss on the remote and in the Simulator.
struct SeriesDetailView: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary

    var body: some View {
        // A series the profile's filter blurs asks for the parental PIN on
        // every visit before any of it (cover, chapters, pages) loads. With
        // no parental PIN set there's nothing to ask for, so it opens.
        if model.isBlurred(series) && model.hasParentalPIN {
            PINGate(reason: "Enter the parental PIN to open \(series.title).") {
                SeriesDetailContent(series: series)
            }
        } else {
            SeriesDetailContent(series: series)
        }
    }

    /// Kavita synopses can contain HTML.
    static func plainText(_ s: String) -> String {
        s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The series page itself, once `SeriesDetailView` lets it show.
private struct SeriesDetailContent: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary

    @State private var detail: SeriesDetail?
    @State private var errorMessage: String?
    @State private var newestFirst = false
    @State private var reader: ReaderRoute?
    @State private var markError: MarkError?
    /// Which libraries/categories of its server the series is in.
    @State private var placement: SeriesPlacement?
    /// A tapped title or author waiting for Search in App / Search the Web.
    @State private var lookup: Lookup?
    /// The genre page a tag opened, or a Search in App's results, on top
    /// of this page so Back returns here (every platform; John 2026-12-04).
    @State private var query: SeriesQuery?
    /// The server's library page the location line opened: like `query`,
    /// only the fallback for a stack without a path.
    @State private var libraryPage: ServerLibraryRoute?
    @Environment(\.openServerLibrary) private var openServerLibrary
    /// Pushes `query` onto the tab's path; `query` is only the fallback
    /// for a stack without one (`seriesNavigation(path:)`).
    @Environment(\.openSeriesQuery) private var openSeriesQuery
    /// The cover enlarged over the page.
    @State private var showsCover = false
    /// The Tracking sheet (AniList / MyAnimeList links).
    @State private var showsTracking = false
    #if os(iOS)
    /// Delete Downloads asks first.
    @State private var confirmsDeleteDownloads = false
    #endif
    #if os(iOS)
    @Environment(\.openURL) private var openURL
    /// Where in the meta line the last tap landed, so the author choices
    /// point at the name that was tapped, not the middle of the page.
    @State private var metaTap: CGPoint?
    /// Where the title was tapped (its x places the choices).
    @State private var titleTap: CGPoint?
    #endif

    fileprivate struct Lookup: Identifiable {
        let id = UUID()
        var text: String
        #if os(iOS)
        /// What was tapped; the choices point at it.
        var source: Source = .title
        enum Source { case title, author }
        #endif
        #if os(tvOS)
        /// What had focus, to put it back when the panel closes.
        var origin: Field = .title
        /// The panel shows the web search QR code instead of the choices.
        var showsWebCode = false
        #endif
    }

    private struct MarkError: Identifiable {
        let id = UUID()
        var title: String
        var message: String
    }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var focus: Field?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    fileprivate enum Field: Hashable {
        case primary
        #if os(tvOS)
        case title
        case location
        case chip(String)
        case lookupApp
        case lookupWeb
        #endif
    }

    var body: some View {
        ScrollView(.vertical) {
            // Touch: the same 16 pt between the header's parts and the
            // Chapters line, whose 44 pt row adds a little above its label.
            VStack(alignment: .leading, spacing: platformValue(tv: 50, touch: Space.l)) {
                header
                if let detail {
                    SeriesBookmarksSection(series: series.ref, chapters: detail.chapters) { open($0, page: $1) }
                    chapterList(shown(detail), all: detail)
                } else if let errorMessage {
                    BrowseMessage(title: "Couldn't load this series", message: errorMessage,
                                  systemImage: "exclamationmark.triangle") { Task { await load() } }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .tvPadding(.horizontal, 20)
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            // Apple TV: Back scrolls up from the chapters before it leaves.
            .backScrollsToTop()
        }
        .screenMargins()
        .modifier(SeriesBackdrop(url: summary.coverURL, server: model.client(for: series.ref)))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .defaultFocus($focus, .primary)
        #if os(tvOS)
        // Title and author lookups slide in on the choices panel; Menu
        // closes it first (docs/DESIGN_GUIDE.md "Choices panel").
        .choicePanel(isPresented: lookup != nil) { lookupPanel }
        // The floating tab bar would sit over the panel's top edge.
        .toolbar(lookup != nil ? .hidden : .automatic, for: .tabBar)
        .onRemoteExit(perform: lookup == nil ? nil : closeLookup)
        #endif
        .navigationDestination(item: $query) { SeriesQueryView(query: $0) }
        .navigationDestination(item: $libraryPage) { ServerLibraryRoutePage(route: $0) }
        #if os(iOS)
        // The heart beside the "…" menu, in the top bar (John, 2026-12-04:
        // Favorite and Tracking as buttons on the page were redundant).
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                favoriteButton
                moreMenu
            }
        }
        .confirmationDialog(deleteDownloadsTitle, isPresented: $confirmsDeleteDownloads, titleVisibility: .visible) {
            Button("Delete Downloads", role: .destructive) { model.downloads?.deleteAll(of: series.ref) }
                .accessibilityIdentifier("series.download.deleteConfirm")
        } message: {
            Text("They can be downloaded again.")
        }
        #endif
        .task { await load() }
        .fullScreenCover(item: $reader, onDismiss: {
            // After the reader's last save lands, or the server answers
            // with the old page.
            Task {
                await model.waitForProgressSaves(series.ref)
                await load()
            }
        }) { route in
            ReaderHost(route: route)
        }
        .sheet(isPresented: $showsTracking) {
            SeriesTrackingView(series: summary)
        }
        .alert(markError?.title ?? "", isPresented: Binding(get: { markError != nil }, set: { if !$0 { markError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(markError?.message ?? "")
        }
    }

    private var synopsisMaxWidth: CGFloat {
        #if os(iOS)
        sizeClass == .compact ? .infinity : Size.readableText
        #else
        Size.readableText
        #endif
    }

    /// The grey lines under the title. Over the backdrop they are pulled
    /// 50 % toward the title color (secondary is the label at 60 %), which
    /// keeps them at text contrast on every cover tried (accent sample
    /// sheet, 24 covers).
    private var metaStyle: Color {
        SeriesBackdrop.shows(url: summary.coverURL, reduceTransparency: reduceTransparency)
            ? Color.primary.opacity(SeriesBackdropMetrics.metaOpacity) : Color.secondary
    }

    private var summary: SeriesSummary {
        // Keep the summary we navigated with (it has the library id and
        // cover), but take a better title from detail when there is one.
        var s = series
        if let d = detail?.summary {
            s.title = d.title.isEmpty ? s.title : d.title
            s.coverURL = s.coverURL ?? d.coverURL
            s.libraryID = s.libraryID ?? d.libraryID
            s.unreadCount = d.unreadCount ?? s.unreadCount
        }
        return s
    }

    @ViewBuilder
    private var header: some View {
        #if os(tvOS)
        HStack(alignment: .top, spacing: 60) {
            coverButton(width: 360)
            VStack(alignment: .leading, spacing: 20) {
                titleBlock
                aboutBlock
                actions.padding(.top, 10)
            }
        }
        // The section spans the page's width, so Up from the Release menu
        // (trailing end of the Chapters line, under no button) still lands
        // in the header instead of going nowhere.
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvFocusSection()
        #else
        // iPhone, compact iPad windows: a small cover beside the title, the
        // rest full width below. Regular width: the TV layout, smaller.
        if sizeClass == .compact {
            // The tags sit beside the cover, under the progress line; the
            // synopsis comes after the buttons, so opening it never moves
            // them.
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(alignment: .top, spacing: Space.l) {
                    cover(width: 120)
                    VStack(alignment: .leading, spacing: Space.s) {
                        titleBlock
                        tagLine
                    }
                }
                actions
                synopsisBlock
            }
        } else {
            HStack(alignment: .top, spacing: Space.xl) {
                cover(width: 220)
                VStack(alignment: .leading, spacing: Space.m) {
                    titleBlock
                    tagLine
                    actions.padding(.vertical, Space.xs)
                    synopsisBlock
                }
                // Lines stay readable on a wide iPad.
                .frame(maxWidth: Size.readableText, alignment: .leading)
            }
        }
        #endif
    }

    #if os(tvOS)
    /// The cover takes focus like any poster; a click shows it enlarged
    /// over the dimmed page (`CoverViewer`, John, 2026-11-29). Menu or
    /// Select closes it and focus comes back here.
    private func coverButton(width: CGFloat) -> some View {
        Button { showsCover = true } label: {
            PosterImage(url: summary.coverURL, server: model.client(for: series.ref), title: summary.title)
                .frame(width: width, height: width * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: Radius.poster))
        }
        .buttonStyle(.card)
        .accessibilityLabel("Cover of \(summary.title)")
        .accessibilityHint("Shows the cover larger")
        .accessibilityIdentifier("series.cover")
        .coverViewer(isPresented: $showsCover, url: summary.coverURL,
                     server: model.client(for: series.ref), title: summary.title)
    }
    #endif

    @ViewBuilder
    private func cover(width: CGFloat) -> some View {
        let image = PosterImage(url: summary.coverURL, server: model.client(for: series.ref), title: summary.title)
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: Radius.poster))
            .shadow(radius: platformValue(tv: 20, touch: 8))
        #if os(iOS)
        // Tap for the cover enlarged over the page (John, 2026-11-29).
        Button { showsCover = true } label: { image }
            .buttonStyle(.plain)
            .accessibilityLabel("Cover")
            .accessibilityHint("Shows the cover larger")
            .accessibilityIdentifier("series.cover")
            .coverViewer(isPresented: $showsCover, url: summary.coverURL,
                         server: model.client(for: series.ref), title: summary.title)
        #else
        image
        #endif
    }

    /// Title, authors and status, and where the series lives.
    @ViewBuilder
    private var titleBlock: some View {
        #if os(iOS)
        // Tap the title for Search in App / Search the Web (John, 2026-11-29).
        // The choices hang off the title itself, so their arrow points at
        // it (they used to hang off the whole page and point at nothing).
        // A wrapped title's frame is as wide as its longer line, so the
        // choices hang at the finger's x, like authors.
        Button { DispatchQueue.main.async { lookup = Lookup(text: summary.title, source: .title) } } label: {
            Text(summary.title)
                .font(.title2.bold())
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(SpatialTapGesture().onEnded { titleTap = $0.location })
        // Under the whole title (not the tapped line), so the choices
        // never hide its second line.
        .overlay(alignment: .bottomLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .modifier(lookupChoices(for: .title))
                .padding(.leading, max(1, titleTap?.x ?? 12))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityHint("Search for this title")
        .accessibilityIdentifier("series.title")
        if let line = metaText {
            // The author names are links (`handleLookup`). A link inside
            // Text has no frame of its own, so the choices hang off a
            // point-sized anchor where the finger landed (the start of
            // the line when VoiceOver opens the link).
            Text(line)
                .foregroundStyle(metaStyle)
                .environment(\.openURL, OpenURLAction(handler: handleLookup))
                .simultaneousGesture(SpatialTapGesture().onEnded { metaTap = $0.location })
                .overlay(alignment: .topLeading) {
                    lookupAnchor(.author, tap: metaTap, lineHeight: Self.lineHeight(.body))
                }
                .accessibilityIdentifier("series.meta")
        }
        #else
        // Click the title for Search in App or a web search on the phone
        // (John, 2026-11-29). Plain text until it has focus.
        Button { openLookup(summary.title, from: .title) } label: {
            Text(summary.title)
                .font(.title2.bold())
                .lineLimit(2)
        }
        .buttonStyle(LookupTextStyle())
        .focused($focus, equals: .title)
        .accessibilityHint("Search for this title")
        .accessibilityIdentifier("series.title")
        // Authors are chips under the title block (`lookupChips`), so the
        // line holds status, format and how much is read.
        if let detail {
            let line = MetaLine.join(metaDetails(detail))
            if !line.isEmpty {
                Text(line)
                    .foregroundStyle(metaStyle)
                    .accessibilityIdentifier("series.meta")
            }
        }
        #endif
        if let server = model.state.server(series.ref.serverID),
           let location = SeriesPlacement.line(server: server.name, placement: placement) {
            // "kavita-en.home · Manga": the server and the library or
            // categories the series is in there.
            // Wraps (only after a dot) into the room beside the cover
            // instead of cutting off (John, 2026-11-29).
            // A link to that server's library page, opened on the library
            // the series is in (John, 2026-12-05). Back returns here.
            Button {
                let route = ServerLibraryRoute(serverID: server.id, category: placement?.categories.first)
                if let openServerLibrary { openServerLibrary(route) } else { libraryPage = route }
            } label: {
                Label(MetaLine.wrapping(location), systemImage: server.kind.symbolName)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
            }
            #if os(iOS)
            // In the tint, like the author links on the line above.
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            #else
            .buttonStyle(LookupTextStyle(resting: metaStyle))
            .focused($focus, equals: .location)
            #endif
            .accessibilityLabel(location)
            .accessibilityHint("Opens this library")
            .accessibilityIdentifier("series.location")
        }
    }

    #if os(tvOS)
    /// Author and tag chips, then the synopsis.
    @ViewBuilder
    private var aboutBlock: some View {
        lookupChips
        synopsisBlock
    }
    #endif

    #if os(iOS)
    /// The genres and tags on one line: as many as fit, three at most, then
    /// "+N" for the rest (John, 2026-12-04). Each tag opens every series
    /// with it on this server.
    @ViewBuilder
    private var tagLine: some View {
        if let genres = detail?.genres, !genres.isEmpty {
            TagChips(tags: genres, collapsedLimit: SeriesPageMetrics.collapsedTags) {
                show(.genre($0, serverID: series.ref.serverID))
            }
        }
    }
    #endif

    /// Three lines, then "more" to open the rest (John, 2026-12-04; two
    /// lines before, five before that were too long and still cut off).
    @ViewBuilder
    private var synopsisBlock: some View {
        if let synopsis = detail?.synopsis.map(SeriesDetailView.plainText), !synopsis.isEmpty {
            ExpandableText(text: synopsis, collapsedLines: SeriesPageMetrics.synopsisLines, identifier: "series.synopsis")
                .font(.callout)
                // On a phone it ends where the button row ends; wider
                // windows keep lines readable.
                .frame(maxWidth: synopsisMaxWidth, alignment: .leading)
        }
    }

    #if os(iOS)
    /// Authors, then `metaDetails`, with each author name a link to search
    /// for them.
    private var metaText: AttributedString? {
        guard let detail else { return nil }
        var out = AttributedString()
        for (index, name) in detail.authors.enumerated() {
            if index > 0 { out += AttributedString(", ") }
            var run = AttributedString(name)
            run.link = Self.lookupURL(name)
            out += run
        }
        for part in metaDetails(detail) {
            if !out.characters.isEmpty { out += AttributedString(MetaLine.separator) }
            out += AttributedString(part)
        }
        return out.characters.isEmpty ? nil : out
    }

    private static let lookupScheme = "mangareader-lookup"

    private static func lookupURL(_ text: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = lookupScheme
        parts.host = "search"
        parts.queryItems = [URLQueryItem(name: "q", value: text)]
        return parts.url
    }

    private func handleLookup(_ url: URL) -> OpenURLAction.Result {
        guard url.scheme == Self.lookupScheme,
              let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "q" })?.value else { return .systemAction }
        // The tap gesture and the link fire on the same touch; let the tap
        // move the anchor first so the choices open at the name.
        DispatchQueue.main.async { lookup = Lookup(text: text, source: .author) }
        return .handled
    }

    /// A point just under the tapped line, at the finger, for the choices
    /// to point at, so the arrow doesn't sit on the letters. Without a tap
    /// (VoiceOver) it is under the start of the first line.
    private func lookupAnchor(_ source: Lookup.Source, tap: CGPoint?, lineHeight: CGFloat) -> some View {
        let x = max(1, tap?.x ?? 12)
        let line = max(1, ((tap?.y ?? 0) / lineHeight).rounded(.up))
        return Color.clear
            .frame(width: 1, height: 1)
            .modifier(lookupChoices(for: source))
            .padding(.leading, x)
            .padding(.top, line * lineHeight)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// One line of `style` at the current text size.
    private static func lineHeight(_ style: UIFont.TextStyle, bold: Bool = false) -> CGFloat {
        let font = UIFont.preferredFont(forTextStyle: style)
        guard bold, let descriptor = font.fontDescriptor.withSymbolicTraits(.traitBold) else { return font.lineHeight }
        return UIFont(descriptor: descriptor, size: 0).lineHeight
    }

    /// Search in App / Search the Web for a lookup from `source`, attached
    /// to the view it should point at.
    private func lookupChoices(for source: Lookup.Source) -> LookupChoices {
        LookupChoices(lookup: $lookup, source: source,
                      // On top of this page, like a tag, so Back returns
                      // here (John 2026-12-04; was the Search tab). After
                      // the popover's dismissal, which a push can't share.
                      searchInApp: { text in DispatchQueue.main.async { show(.search(text)) } },
                      searchWeb: { if let url = Self.webSearchURL($0) { openURL(url) } })
    }

    #endif

    /// A web search for a title or author: the default browser on iPhone
    /// and iPad, a QR code for the phone on Apple TV.
    static func webSearchURL(_ text: String) -> URL? {
        var parts = URLComponents(string: "https://www.google.com/search")
        parts?.queryItems = [URLQueryItem(name: "q", value: text)]
        return parts?.url
    }

    /// Opens a tag's series or a search's results on top of this page.
    private func show(_ next: SeriesQuery) {
        if let openSeriesQuery { openSeriesQuery(next) } else { query = next }
    }

    #if os(tvOS)
    /// Authors, then genres and tags, as focusable chips.
    @ViewBuilder
    private var lookupChips: some View {
        if let detail {
            let chips = detail.authors.map { LookupChip(kind: .author, text: $0) }
                + detail.genres.map { LookupChip(kind: .tag, text: $0) }
            if !chips.isEmpty {
                TagChips(chips: chips.reduce(into: [LookupChip]()) { if !$0.contains($1) { $0.append($1) } },
                         collapsedTagLimit: SeriesPageMetrics.collapsedTags,
                         focus: $focus, focusKey: { Field.chip($0.id) }) { chip in
                    switch chip.kind {
                    case .author: openLookup(chip.text, from: .chip(chip.id))
                    case .tag: show(.genre(chip.text, serverID: series.ref.serverID))
                    }
                }
            }
        }
    }

    private func openLookup(_ text: String, from origin: Field) {
        lookup = Lookup(text: text, origin: origin)
        // tvOS drops a focus change made in the pass the panel appears.
        DispatchQueue.main.async { focus = .lookupApp }
    }

    private func closeLookup() {
        let origin = lookup?.origin
        lookup = nil
        DispatchQueue.main.async { focus = origin }
    }

    /// The lookup panel: Search in App, or a QR code that opens a web
    /// search on the phone (Apple TV has no web browser).
    @ViewBuilder
    private var lookupPanel: some View {
        if let lookup {
            VStack(alignment: .leading, spacing: Space.s) {
                Image(systemName: "magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(lookup.text)
                    .font(.headline)
                    .lineLimit(2)
                    .padding(.bottom, Space.xs)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("series.lookup.title")
                if lookup.showsWebCode, let url = Self.webSearchURL(lookup.text),
                   let code = WiFiBackupView.qrImage(url.absoluteString) {
                    Text("Scan with your phone's camera to search the web.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(uiImage: code)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 360, height: 360)
                        .padding(Space.s)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: Radius.small))
                        .padding(.top, Space.s)
                        .accessibilityLabel("QR code for a web search for \(lookup.text)")
                        .accessibilityIdentifier("series.lookup.qr")
                    lookupButton("Close", systemImage: "xmark", field: .lookupWeb,
                                 identifier: "series.lookup.close") { closeLookup() }
                        .padding(.top, Space.s)
                } else {
                    lookupButton("Search in App", systemImage: "magnifyingglass", field: .lookupApp,
                                 identifier: "series.lookup.app") {
                        // Results open on top of this page, so Back comes
                        // back here with focus where it was (John,
                        // 2026-12-01: the Search tab's Back closed the app).
                        let text = lookup.text
                        closeLookup()
                        DispatchQueue.main.async { show(.search(text)) }
                    }
                    lookupButton("Search the Web on Phone", systemImage: "qrcode", field: .lookupWeb,
                                 identifier: "series.lookup.web") {
                        self.lookup?.showsWebCode = true
                        DispatchQueue.main.async { focus = .lookupWeb }
                    }
                    Text("Press Menu to go back.")
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .padding(.top, Space.xs)
                }
            }
            .tvFocusSection()
            .defaultFocus($focus, lookup.showsWebCode ? .lookupWeb : .lookupApp)
        }
    }

    private func lookupButton(_ title: String, systemImage: String, field: Field, identifier: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .lineLimit(1)
                .padding(.vertical, RowMetrics.textInset)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focused($focus, equals: field)
        .accessibilityIdentifier(identifier)
    }
    #endif

    /// Status, format and how much is read, each kept whole when wrapping.
    private func metaDetails(_ detail: SeriesDetail) -> [String] {
        var parts: [String] = []
        if let status = detail.status, !status.isEmpty { parts.append(MetaLine.whole(status)) }
        if let format = (detail.summary.format ?? series.format), format != .images { parts.append(MetaLine.whole(format.displayName)) }
        // "17 of 1242 read (1%)": the percentage sits with the count it
        // describes (John, 2026-11-29), when Show Percentage Read is on.
        // With one release picked, counts its chapters (gaps filled).
        let shown = shown(detail)
        var read = "\(shown.readCount) of \(shown.chapters.count) read"
        if model.browsePreferences.showsProgressPercent,
           let percent = PosterBadges.readPercent(detail: detail, summary: series) {
            read += " (\(percent))"
        }
        parts.append(MetaLine.whole(read))
        return parts
    }

    @ViewBuilder
    private var actions: some View {
        #if os(tvOS)
        HStack(spacing: 30) {
            continueButton
            favoriteButton
            sortButton
            moreMenu
        }
        #else
        // Touch: Continue, with the round download button beside it, like
        // Apple Music (John, 2026-12-04). Continue takes the rest of the
        // line on a phone. Favorite and "…" are in the top bar, the chapter
        // order on the Chapters line.
        HStack(spacing: Space.m) {
            continueButton
                .buttonStyle(SeriesPrimaryButtonStyle())
            if let detail, let downloads = model.downloads, downloads.canDownload {
                downloadButton(detail, downloads: downloads)
            }
        }
        #endif
    }

    @ViewBuilder
    private var continueButton: some View {
        if let action = detail.map(shown)?.continueAction {
            Button {
                open(action.chapter)
            } label: {
                Label(action.label, systemImage: "play.fill")
                    .lineLimit(1)
                    #if os(iOS)
                    .frame(maxWidth: sizeClass == .compact ? .infinity : nil)
                    #endif
            }
            .focused($focus, equals: .primary)
            #if os(iOS)
            // Offline, Continue opens only a downloaded chapter.
            .disabled(model.downloads.map { $0.isShowingSavedCopy(series.ref) && !$0.isDownloaded(action.chapter) } ?? false)
            #endif
            .accessibilityIdentifier("series.continue")
        }
    }

    private var favoriteButton: some View {
        let favorite = model.isFavorite(series.ref)
        return Button {
            model.toggleFavorite(summary)
        } label: {
            Label(favorite ? "Favorited" : "Favorite", systemImage: favorite ? "heart.fill" : "heart")
        }
        .accessibilityIdentifier("series.favorite")
        .accessibilityValue(favorite ? "on" : "off")
    }

    #if os(tvOS)
    @ViewBuilder
    private var sortButton: some View {
        if let detail, detail.chapters.count > 1 {
            Button {
                newestFirst.toggle()
            } label: {
                Label(newestFirst ? "Newest First" : "Oldest First", systemImage: "arrow.up.arrow.down")
            }
            .accessibilityIdentifier("series.sort")
        }
    }
    #else
    /// The chapter order, at the trailing end of the Chapters line: its
    /// glyph sits over the rows' download marks.
    @ViewBuilder
    private var sortMenu: some View {
        if let detail, detail.chapters.count > 1 {
            Menu {
                Picker("Chapter Order", selection: $newestFirst) {
                    Text("Oldest First").tag(false)
                    Text("Newest First").tag(true)
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.callout.weight(.semibold))
                    .frame(width: Size.icon, height: Size.minTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Chapter Order")
            .accessibilityValue(newestFirst ? "Newest First" : "Oldest First")
            .accessibilityIdentifier("series.sort")
        }
    }
    #endif

    @ViewBuilder
    private var moreMenu: some View {
        if let detail {
            Menu {
                Button {
                    markRead(detail.chapters.filter { !$0.isRead })
                } label: {
                    Label("Mark Series as Read", systemImage: "checkmark.circle")
                }
                .disabled(detail.chapters.allSatisfy(\.isRead))
                .accessibilityIdentifier("series.more.read")
                Button {
                    markUnread(nil)
                } label: {
                    Label("Mark Series as Unread", systemImage: "circle")
                }
                .disabled(!detail.hasProgress)
                .accessibilityIdentifier("series.more.unread")
                // Only with a tracker signed in (docs/TRACKERS.md).
                if model.showsTrackers && model.hasActiveTracker {
                    Button {
                        showsTracking = true
                    } label: {
                        Label("Tracking", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .accessibilityIdentifier("series.more.tracking")
                }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("series.more")
        }
    }

    /// The detail as the page shows it: only the picked release's chapters
    /// (docs/RELEASE_GROUPS.md), or all of them.
    private func shown(_ detail: SeriesDetail) -> SeriesDetail {
        detail.filtered(by: model.releaseChoice(for: series.ref))
    }

    /// Release: All Releases or one group's, with Fill Gaps from Other
    /// Releases. Only on a series with chapters from two or more groups.
    @ViewBuilder
    private func releaseMenu(_ detail: SeriesDetail) -> some View {
        let groups = detail.releaseGroups
        if !groups.isEmpty {
            let ref = series.ref
            let picked = ReleaseGroups.resolved(model.releaseChoice(for: ref), in: detail.chapters).group
            let fill = model.fillsReleaseGaps(for: ref)
            Menu {
                Picker("Release", selection: Binding(
                    get: { picked ?? "" },
                    set: { model.setReleaseGroup($0.isEmpty ? nil : $0, for: ref) })) {
                    Text("All Releases (\(detail.chapters.count))").tag("")
                    ForEach(groups) { group in
                        Text(group.menuTitle).tag(group.name)
                    }
                }
                .pickerStyle(.inline)
                .accessibilityIdentifier("series.release.picker")
                Section {
                    Toggle(isOn: Binding(get: { fill.value }, set: { model.setFillsReleaseGaps($0, for: ref) })) {
                        Text("Fill Gaps from Other Releases")
                        Text(fill.isOverride ? (fill.value ? "On" : "Off") : "Default (\(fill.profileDefault ? "On" : "Off"))")
                    }
                    .disabled(picked == nil)
                    .accessibilityIdentifier("series.release.fillGaps")
                    if fill.isOverride {
                        Button {
                            model.setFillsReleaseGaps(nil, for: ref)
                        } label: {
                            Label("Reset Fill Gaps", systemImage: "arrow.uturn.backward")
                        }
                        .accessibilityIdentifier("series.release.fillGaps.reset")
                    }
                }
            } label: {
                #if os(tvOS)
                // Its whole name: a cut-off "All Releas…" read as broken.
                Label(picked ?? "All Releases", systemImage: "person.2")
                    .lineLimit(1)
                    .fixedSize()
                #else
                // A quiet control on the Chapters header line: the group
                // name (truncated) and the up-down chevrons of a menu.
                HStack(spacing: Space.xxs) {
                    Text(picked ?? "All Releases")
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                }
                .font(.callout.weight(.semibold))
                .frame(minHeight: Size.minTarget)
                .contentShape(Rectangle())
                #endif
            }
            .accessibilityLabel("Release")
            .accessibilityValue(picked ?? "All Releases")
            .accessibilityIdentifier("series.release")
        }
    }

    @ViewBuilder
    private func chapterList(_ detail: SeriesDetail, all: SeriesDetail) -> some View {
        if detail.chapters.isEmpty {
            BrowseMessage(title: "No chapters", message: "This series has no chapters on the server yet.",
                          systemImage: "doc")
        } else {
            let chapters = detail.displayChapters(newestFirst: newestFirst)
            LazyVStack(alignment: .leading, spacing: platformValue(tv: 12, touch: 0)) {
                #if os(iOS)
                VStack(alignment: .leading, spacing: Space.xs) {
                    // Release sits at the header's trailing end, its text
                    // on the card's row inset like the header's.
                    HStack(alignment: .center, spacing: Space.m) {
                        RowCardHeader("Chapters")
                        Spacer(minLength: 0)
                        HStack(spacing: Space.m) {
                            releaseMenu(all)
                            sortMenu
                        }
                        .padding(.trailing, RowCardMetrics.inset)
                    }
                    if let downloads = model.downloads {
                        SeriesDownloadsLine(summary: downloads.summaryLine(for: series.ref),
                                            isOffline: downloads.isShowingSavedCopy(series.ref))
                    }
                }
                .padding(.bottom, Space.s)
                #else
                // Release at the header's trailing end, as on iPhone and
                // iPad: in the button row it squeezed "Start Reading".
                HStack(alignment: .center, spacing: Space.m) {
                    RowCardHeader("Chapters")
                    Spacer(minLength: 0)
                    releaseMenu(all)
                }
                #endif
                let showsGroups = all.showsChapterGroups
                ForEach(chapters) { chapter in
                    let earlier = detail.chapters(before: chapter)
                    ChapterRow(chapter: chapter, group: showsGroups ? ReleaseGroups.name(of: chapter) : nil,
                               seriesHasProgress: detail.hasProgress,
                               hasUnreadBefore: earlier.contains { !$0.isRead },
                               open: { open(chapter) },
                               markRead: { markRead([chapter]) },
                               markUnread: { markUnread([chapter]) },
                               markPreviousRead: { markRead(earlier.filter { !$0.isRead }) },
                               markSeriesUnread: { markUnread(nil) })
                        #if os(iOS)
                        .environment(\.chapterDownload, downloadContext(chapter, detail: detail))
                        #endif
                        .cardRow(first: chapter.id == chapters.first?.id, last: chapter.id == chapters.last?.id,
                                 separatorLeading: Size.icon + Space.m)
                }
            }
            .tvFocusSection()
        }
    }

    #if os(iOS)
    /// What the row needs for its download control.
    private func downloadContext(_ chapter: Chapter, detail: SeriesDetail) -> ChapterDownloadContext? {
        guard let downloads = model.downloads else { return nil }
        let offline = downloads.isShowingSavedCopy(series.ref)
        // Books download as one file, from servers that hand them out.
        let canDownload = downloads.canDownload && (!(chapter.format?.isText ?? false) || model.offersBookFiles(series.ref))
        return ChapterDownloadContext(
            state: downloads.rowState(for: chapter),
            canDownload: canDownload && !offline,
            // Offline only downloaded chapters open.
            isAvailable: !offline || downloads.isDownloaded(chapter),
            download: { downloads.download([chapter], of: detail) },
            delete: { downloads.delete([chapter]) },
            retry: { downloads.retry(chapter) })
    }

    private var deleteDownloadsTitle: String {
        let n = model.downloads?.entries(of: series.ref).count ?? 0
        return n == 1 ? "Delete 1 downloaded chapter?" : "Delete \(n) downloaded chapters?"
    }

    /// The round download button beside Continue. A tap downloads the next
    /// unread chapters (`SeriesDownloadState.tapChoice`); touch and hold
    /// for the choices, the series' download settings and Delete
    /// Downloads. With nothing for a tap to fetch (all on the device, or
    /// offline) a tap opens the choices instead.
    @ViewBuilder
    private func downloadButton(_ detail: SeriesDetail, downloads: DownloadManager) -> some View {
        let offline = downloads.isShowingSavedCopy(series.ref)
        let offersBooks = model.offersBookFiles(series.ref)
        let state = SeriesDownloadState(detail: detail, offline: offline,
                                        downloadable: { !($0.format?.isText ?? false) || offersBooks },
                                        rowState: downloads.rowState(for:))
        Group {
            if state == .ready {
                Menu {
                    downloadMenuItems(detail, downloads: downloads, offline: offline)
                } label: {
                    SeriesDownloadGlyph(state: state)
                } primaryAction: {
                    downloads.download(SeriesDownloadState.tapChoice, of: detail)
                }
            } else {
                Menu {
                    downloadMenuItems(detail, downloads: downloads, offline: offline)
                } label: {
                    SeriesDownloadGlyph(state: state)
                }
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Download")
        .accessibilityValue(state.accessibilityValue)
        .accessibilityHint(state == .ready
                           ? "Downloads the next unread chapters. Touch and hold for more choices."
                           : "Shows the download choices")
        .accessibilityIdentifier("series.download")
    }

    /// Next 5 / Next 10 Unread, Unread, All, the series' download settings,
    /// and Delete Downloads.
    @ViewBuilder
    private func downloadMenuItems(_ detail: SeriesDetail, downloads: DownloadManager, offline: Bool) -> some View {
        Section {
            ForEach(DownloadChoice.menu, id: \.self) { choice in
                let picked = choice.chapters(in: detail)
                Button {
                    downloads.download(choice, of: detail)
                } label: {
                    Label(choice.title, systemImage: "arrow.down.circle")
                }
                .disabled(offline || picked.allSatisfy { downloads.rowState(for: $0).isOnDevice })
                .accessibilityIdentifier("series.download.\(Self.identifier(choice))")
            }
        }
        Section {
            removeAfterReadingMenu
            keepNextUnreadMenu(detail)
            autoDownloadNewMenu(detail)
        }
        Section {
            Button(role: .destructive) {
                confirmsDeleteDownloads = true
            } label: {
                Label("Delete Downloads", systemImage: "trash")
            }
            .disabled(downloads.entries(of: series.ref).isEmpty)
            .accessibilityIdentifier("series.download.delete")
        }
    }

    /// "Remove After Reading: Default (Off)": the series' own choice or
    /// the profile default, with Reset to Default once it has its own.
    @ViewBuilder
    private var removeAfterReadingMenu: some View {
        let choice = model.removeAfterReading(for: series.ref)
        let ref = series.ref
        // A menu-style picker: a submenu whose title has the current value
        // under it ("Default (Off)").
        Picker(selection: Binding(get: { choice.isOverride ? Optional(choice.value) : nil },
                                  set: { model.setRemoveAfterReading($0, for: ref) })) {
            Text("Default (\(choice.profileDefault.title))").tag(RemoveAfterReading?.none)
            ForEach(RemoveAfterReading.allCases) { value in
                Text(value.title).tag(Optional(value))
            }
        } label: {
            Image(systemName: "clock.arrow.circlepath")
            Text("Remove After Reading")
            Text(choice.isOverride ? choice.value.title : "Default (\(choice.profileDefault.title))")
        }
        .pickerStyle(.menu)
        .accessibilityLabel(choice.menuTitle)
        .accessibilityIdentifier("series.download.removeAfterReading")
        if choice.isOverride {
            Button {
                model.setRemoveAfterReading(nil, for: ref)
            } label: {
                Label("Reset Remove After Reading", systemImage: "arrow.uturn.backward")
            }
            .accessibilityIdentifier("series.download.removeAfterReading.reset")
        }
    }

    /// "Keep Next Chapters Downloaded / Default (Off)": how many unread chapters this
    /// series keeps on the device, with Reset to Default once it has its own.
    @ViewBuilder
    private func keepNextUnreadMenu(_ detail: SeriesDetail) -> some View {
        let choice = model.keepNextUnread(for: series.ref)
        let ref = series.ref
        Picker(selection: Binding(get: { choice.isOverride ? Optional(choice.value) : nil },
                                  set: { model.setKeepNextUnread($0, for: ref, detail: detail) })) {
            Text("Default (\(KeepNextUnread.title(choice.profileDefault)))").tag(Int?.none)
            ForEach(KeepNextUnread.choices, id: \.self) { count in
                Text(KeepNextUnread.title(count)).tag(Optional(count))
            }
        } label: {
            Image(systemName: "arrow.down.to.line.circle")
            Text("Keep Next Chapters Downloaded")
            Text(choice.subtitle)
        }
        .pickerStyle(.menu)
        .accessibilityLabel("Keep Next Chapters Downloaded: \(choice.subtitle)")
        .accessibilityIdentifier("series.download.keepNextUnread")
        if choice.isOverride {
            Button {
                model.setKeepNextUnread(nil, for: ref, detail: detail)
            } label: {
                Label("Reset Keep Next Chapters Downloaded", systemImage: "arrow.uturn.backward")
            }
            .accessibilityIdentifier("series.download.keepNextUnread.reset")
        }
    }

    /// "Auto-Download New Chapters / Default (Off)": whether this favorite
    /// downloads chapters added from now on, with Reset to Default once it
    /// has its own. Only favorites take part; for others it's dimmed and
    /// says so.
    @ViewBuilder
    private func autoDownloadNewMenu(_ detail: SeriesDetail) -> some View {
        let choice = model.autoDownloadNew(for: series.ref)
        let ref = series.ref
        let favorite = model.isFavorite(ref)
        let subtitle = favorite ? choice.subtitle : "Favorites Only"
        Picker(selection: Binding(get: { choice.isOverride ? Optional(choice.value) : nil },
                                  set: { model.setAutoDownloadNew($0, for: ref, detail: detail) })) {
            Text("Default (\(AutoDownloadNew.title(choice.profileDefault)))").tag(Bool?.none)
            Text(AutoDownloadNew.title(true)).tag(Optional(true))
            Text(AutoDownloadNew.title(false)).tag(Optional(false))
        } label: {
            Image(systemName: "sparkles")
            Text("Auto-Download New Chapters")
            Text(subtitle)
        }
        .pickerStyle(.menu)
        .disabled(!favorite)
        .accessibilityLabel("Auto-Download New Chapters: \(subtitle)")
        .accessibilityIdentifier("series.download.autoNew")
        if favorite, choice.isOverride {
            Button {
                model.setAutoDownloadNew(nil, for: ref, detail: detail)
            } label: {
                Label("Reset Auto-Download New Chapters", systemImage: "arrow.uturn.backward")
            }
            .accessibilityIdentifier("series.download.autoNew.reset")
        }
    }

    private static func identifier(_ choice: DownloadChoice) -> String {
        switch choice {
        case .all: return "all"
        case .unread: return "unread"
        case .nextUnread(let n): return "next\(n)"
        }
    }
    #endif

    private func open(_ chapter: Chapter, page: Int? = nil) {
        guard let detail else { return }
        #if os(iOS)
        if let downloads = model.downloads, downloads.isShowingSavedCopy(series.ref), !downloads.isDownloaded(chapter) {
            return
        }
        #endif
        reader = ReaderRoute(series: summary, chapters: detail.chapters, start: chapter, startPage: page)
    }

    /// Shows the chapters as read right away, then saves and reloads.
    private func markRead(_ chapters: [Chapter]) {
        guard let detail, !chapters.isEmpty else { return }
        self.detail = detail.markingRead(Set(chapters.map(\.id)))
        Task {
            do {
                try await model.markRead(chapters, in: series.ref, libraryID: summary.libraryID)
            } catch {
                markError = MarkError(title: "Couldn't mark as read",
                                      message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
            await load()
        }
    }

    /// Shows the chapters (nil: the whole series) as unread right away,
    /// then saves and reloads from the server.
    private func markUnread(_ chapters: [Chapter]?) {
        guard let detail else { return }
        self.detail = detail.markingUnread(chapters.map { Set($0.map(\.id)) })
        Task {
            do {
                if let chapters {
                    try await model.markUnread(chapters, in: series.ref)
                } else {
                    try await model.markSeriesUnread(series.ref)
                }
            } catch {
                markError = MarkError(title: "Couldn't mark as unread",
                                      message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
            await load()
        }
    }

    private func load() async {
        do {
            let firstLoad = detail == nil
            let loaded = try await model.seriesDetail(series.ref)
            detail = loaded
            model.noteSeriesDetail(loaded, summary: summary)
            #if os(iOS)
            DownloadsDemo.seedStatesIfNeeded(loaded, model: model)
            #endif
            errorMessage = nil
            if firstLoad { focus = .primary }
            if let client = model.client(for: series.ref),
               let found = await client.placement(for: series, detail: loaded) {
                placement = found
            }
            await model.didLoadSeriesDetail(loaded)
        } catch {
            if detail == nil {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

enum SeriesPageMetrics {
    /// Tags shown before "+N" (the authors always show on Apple TV).
    static let collapsedTags = 3
    /// Synopsis lines before "more".
    static let synopsisLines = 3
}

#if os(iOS)
/// Continue / Start Reading: the page's one filled button, a capsule at
/// the 44 pt target height, the same height as the round download button
/// beside it.
struct SeriesPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ButtonBody(configuration: configuration)
    }

    private struct ButtonBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, Space.xl)
                .frame(minWidth: Size.buttonMinWidth, minHeight: Size.minTarget)
                .background(.tint, in: Capsule())
                .contentShape(Capsule())
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
        }
    }
}
#endif

private struct ChapterRow: View {
    let chapter: Chapter
    /// The release group, when the series has more than one.
    let group: String?
    let seriesHasProgress: Bool
    /// Some chapter before this one is unread.
    let hasUnreadBefore: Bool
    let open: () -> Void
    let markRead: () -> Void
    let markUnread: () -> Void
    let markPreviousRead: () -> Void
    let markSeriesUnread: () -> Void
    #if os(iOS)
    @Environment(\.chapterDownload) private var download
    /// When a swipe last moved this row (`ChapterSwipeAction`).
    @State private var lastSwipe = Date.distantPast
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        #if os(tvOS)
        HStack(spacing: Space.m) {
            openButton
            optionsMenu
        }
        #else
        // Touch: no "…" (John, 2026-12-01: the long-press menu has every
        // item, and the row was cramped). The download control takes the
        // trailing end instead, its target the whole trailing end of the
        // row, full height and out to the card's edge
        // (`RowCardMetrics.trailingTarget`), the glyph at the row inset.
        // A row with no download control gives the title the full width.
        if hasTrailingControl {
            openButton
                .padding(.trailing, RowCardMetrics.trailingTarget(sizeClass) - RowCardMetrics.inset)
                .overlay(alignment: .trailing) {
                    downloadControl
                        .padding(.trailing, -RowCardMetrics.inset)
                }
                .modifier(swipe)
        } else {
            openButton
                .modifier(swipe)
        }
        #endif
    }

    private var openButton: some View {
        Group {
            Button(action: tapped) {
                #if os(tvOS)
                HStack(spacing: 24) {
                    Image(systemName: icon)
                        .checkMarkStyle(!chapter.isRead)
                        .frame(width: 40)
                    Text(chapter.title)
                        .lineLimit(1)
                        .foregroundStyle(chapter.isRead ? Color.secondary : Color.primary)
                    Spacer()
                    if let badge = chapter.format?.badge {
                        FormatBadge(text: badge)
                    }
                    if let group {
                        Text(group)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityIdentifier("chapter.group")
                    }
                    Text(chapter.rowDetail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if let date = chapter.updatedAt {
                        Text(date, format: .dateTime.year().month().day())
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                #else
                // Touch: the details go under the title so long titles
                // keep their room on a phone.
                HStack(spacing: Space.m) {
                    Image(systemName: icon)
                        .checkMarkStyle(!chapter.isRead)
                        .frame(width: Size.icon)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        // One size down from body, so a long title fits
                        // more often on one line (John, 2026-12-01).
                        Text(chapter.title)
                            .font(.subheadline) // design-ok: touch-only branch, not the tvOS table
                            .lineLimit(2)
                            .foregroundStyle(chapter.isRead ? Color.secondary : Color.primary)
                        Text(touchDetail)
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let badge = chapter.format?.badge {
                        FormatBadge(text: badge)
                    }
                }
                // Room above the title and below the details, so the text
                // never sits on the separators.
                .padding(.vertical, Space.m)
                .frame(maxWidth: .infinity, minHeight: Size.minTarget)
                .contentShape(Rectangle())
                #endif
            }
            #if os(iOS)
            .buttonStyle(PressDimButtonStyle())
            // Offline, a chapter that isn't downloaded can't open.
            .disabled(download?.isAvailable == false)
            .opacity(download?.isAvailable == false ? 0.45 : 1)
            #endif
            .accessibilityIdentifier("chapter.\(chapter.id)")
            .accessibilityValue(chapter.readState == .read ? "read" : chapter.readState == .unread ? "unread" : "in progress")
            .contextMenu { items(prefix: "chapter.menu") }
        }
    }

    #if os(iOS)
    /// Whether the row has anything at its trailing end: the download
    /// control, or (offline) the empty slot that keeps the format badges in
    /// one column.
    private var hasTrailingControl: Bool {
        guard let download else { return false }
        return download.canDownload || download.state.isOnDevice || !download.isAvailable
    }

    /// The download control at the row's trailing end, its target the full
    /// trailing end (`RowCardMetrics.trailingTarget`, out to the card's
    /// edge).
    @ViewBuilder private var downloadControl: some View {
        let target = RowCardMetrics.trailingTarget(sizeClass)
        if let download, download.canDownload || download.state.isOnDevice {
            ChapterDownloadButton(chapter: chapter, state: download.state, download: download.download,
                                  delete: download.delete, retry: download.retry, target: target)
        } else if let download, !download.isAvailable {
            Color.clear
                .frame(width: target)
                .accessibilityHidden(true)
        }
    }

    /// Swipe left: Download, or Delete Download once it's on the device.
    private var swipe: ChapterSwipeAction {
        let onDevice = download?.state.isOnDevice ?? false
        return ChapterSwipeAction(title: onDevice ? "Delete Download" : "Download",
                                  systemImage: onDevice ? "trash" : "arrow.down.circle",
                                  tint: onDevice ? .red : .accentColor,
                                  isEnabled: download.map { onDevice || $0.canDownload } ?? false,
                                  lastSwipe: $lastSwipe,
                                  action: { onDevice ? download?.delete() : download?.download() })
    }

    private func tapped() {
        // The finger lifting at the end of a swipe isn't a tap. iOS 27 can
        // run the button's action before the swipe's own callbacks for the
        // same touch, so look a moment later, once they've run.
        let tappedAt = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            // A swipe moved the row shortly before this touch ended, or ends with it.
            guard lastSwipe < tappedAt.addingTimeInterval(-0.4) else { return }
            open()
        }
    }

    @ViewBuilder
    private func downloadItems(prefix: String) -> some View {
        if let download {
            switch download.state {
            case .none:
                if download.canDownload {
                    Button(action: download.download) { Label("Download", systemImage: "arrow.down.circle") }
                        .accessibilityIdentifier("\(prefix).download")
                }
            case .failed, .paused:
                Button(action: download.retry) { Label("Retry Download", systemImage: "arrow.clockwise") }
                    .accessibilityIdentifier("\(prefix).retryDownload")
                deleteDownloadItem(prefix: prefix, download: download)
            case .queued, .downloading, .downloaded:
                deleteDownloadItem(prefix: prefix, download: download)
            }
        }
    }

    private func deleteDownloadItem(prefix: String, download: ChapterDownloadContext) -> some View {
        Button(role: .destructive, action: download.delete) {
            Label(download.state == .downloaded ? "Delete Download" : "Stop Download", systemImage: "trash")
        }
        .accessibilityIdentifier("\(prefix).deleteDownload")
    }
    #endif

    #if os(tvOS)
    /// The same items without a long press: move right, then click. (Touch
    /// rows have only the long-press menu.)
    private var optionsMenu: some View {
        Menu {
            items(prefix: "chapter.actions")
        } label: {
            Label("Chapter Options", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .accessibilityIdentifier("chapterOptions.\(chapter.id)")
        .accessibilityLabel("Options for \(chapter.title)")
    }
    #endif

    @ViewBuilder
    private func items(prefix: String) -> some View {
        if chapter.readState != .read {
            Button(action: markRead) {
                Label("Mark as Read", systemImage: "checkmark.circle")
            }
            .accessibilityIdentifier("\(prefix).read")
        }
        if chapter.readState != .unread {
            Button(action: markUnread) {
                Label("Mark as Unread", systemImage: "circle")
            }
            .accessibilityIdentifier("\(prefix).unread")
        }
        if hasUnreadBefore {
            Button(action: markPreviousRead) {
                Label("Mark Previous as Read", systemImage: "text.badge.checkmark")
            }
            .accessibilityIdentifier("\(prefix).previousRead")
        }
        Button(action: markSeriesUnread) {
            Label("Mark Series as Unread", systemImage: "circle.dashed")
        }
        .disabled(!seriesHasProgress)
        .accessibilityIdentifier("\(prefix).seriesUnread")
        #if os(iOS)
        Section { downloadItems(prefix: prefix) }
        #endif
    }

    #if os(tvOS)
    private func tapped() { open() }
    #endif

    #if os(iOS)
    /// "Kizen Manga · 20 pages · Nov 15, 2023": the group first, when the
    /// series has more than one, so it's what stays when the line is cut.
    private var touchDetail: String {
        var parts = [group ?? "", chapter.rowDetail]
        if let date = chapter.updatedAt { parts.append(date.formatted(.dateTime.year().month().day())) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    #endif

    private var icon: String {
        switch chapter.readState {
        case .read: return "checkmark.circle.fill"
        case .inProgress: return "circle.lefthalf.filled"
        case .unread: return "circle"
        }
    }
}

#if os(iOS)
/// The title/author lookup choices, a popover whose arrow points at the
/// view this modifier is on, on iPhone and iPad alike. Always a popover
/// (John, 2026-12-01: a `confirmationDialog` sometimes came up as a
/// centered alert instead, which covers the page; the bubble is less in
/// the way). A tap outside closes it.
private struct LookupChoices: ViewModifier {
    @Binding var lookup: SeriesDetailContent.Lookup?
    let source: SeriesDetailContent.Lookup.Source
    let searchInApp: (String) -> Void
    let searchWeb: (String) -> Void

    func body(content: Content) -> some View {
        content.popover(
            isPresented: Binding(get: { lookup?.source == source }, set: { if !$0 { lookup = nil } }),
            arrowEdge: .top
        ) {
            if let item = lookup {
                VStack(spacing: Space.s) {
                    Text(Self.header(item.text))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.bottom, Space.xs)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("series.lookup.title")
                    choice("Search in App") { searchInApp(item.text) }
                    choice("Search the Web") { searchWeb(item.text) }
                }
                .padding(Space.l)
                .frame(width: 300)
                .presentationCompactAdaptation(.popover)
            }
        }
    }

    private func choice(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            lookup = nil
            action()
        } label: {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(.primary)
    }

    /// A long title as the header makes the popover too tall to fit under
    /// the title in iPhone landscape, so iOS turns it sideways over the page.
    static func header(_ text: String) -> String {
        let limit = 40
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
#endif
