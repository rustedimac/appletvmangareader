import SwiftUI
import MangaCore

/// The Library with more than one server: a card for each, with its
/// libraries and the books last read there, so a library or a book is one
/// press away (John, 2026-12-27). The cards show what Home already loaded
/// and keeps between launches (`AppModel.home`, `LibraryStatsStore`), so
/// they are there as soon as Home is.
struct ServerCardsView: View {
    @Environment(AppModel.self) private var model
    let servers: [ServerConfig]
    #if os(iOS)
    @State private var width: CGFloat = 0
    #endif

    var body: some View {
        ScrollView(.vertical) {
            #if os(tvOS)
            VStack(spacing: Space.m) { cards }
                .backScrollsToTop()
                .readableButtons()
            #else
            // Side by side where two fit (a 13-inch iPad, an iPad mini on its side).
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.l, alignment: .top), count: width < 900 ? 1 : 2),
                      spacing: Space.l) { cards }
                .padding(.vertical, Space.l)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            #endif
        }
        .screenMargins()
        // The Library opened before Home did (a shortcut).
        .task(id: model.contentKey) {
            if !model.home.isLoaded(model.contentKey) { await model.reloadHome() }
        }
    }

    private var cards: some View {
        ForEach(servers) { ServerCard(server: $0) }
    }
}

/// "Sign-in needed" and "Only John" on a card and in Settings > Servers. At
/// the largest text only the words show, as for the server's own icon: the
/// icons differ in width and hang out past the name's edge.
struct ServerStatusLabelStyle: LabelStyle {
    @Environment(\.dynamicTypeSize) private var textSize

    func makeBody(configuration: Configuration) -> some View {
        if Platform.isTV {
            Label(configuration).labelStyle(.titleAndIcon)
        } else {
            // Not a Label: in a list it sets the icon in a wide column.
            HStack(spacing: Space.s) {
                if !textSize.isAccessibilitySize { configuration.icon.accessibilityHidden(true) }
                configuration.title
            }
        }
    }
}

private struct ServerCard: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var cardWidth: CGFloat = 0
    #endif
    private static let inset = platformValue(tv: Space.m, touch: Space.l)

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            #if os(tvOS)
            HStack(spacing: 0) {
                header.padding(.leading, Self.inset)
                libraries
            }
            .tvFocusSection()
            #else
            header.padding(.horizontal, Self.inset)
            libraries
            #endif
            covers
        }
        .padding(.vertical, Self.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(radius: Radius.panel)
        #if os(iOS)
        .clipShape(RoundedRectangle(cornerRadius: Radius.panel))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library.card.\(server.name)")
        .task(id: model.libraryStatsTaskID(for: server)) { model.refreshLibraryStats(for: server) }
    }

    // MARK: The server

    private var header: some View {
        NavigationLink(value: server) {
            HStack(spacing: Space.m) {
                #if os(tvOS)
                Image(panelName: server.kind.symbolName)
                    .tvLargestText(.accessibility1)
                    .frame(width: 50)
                #else
                // The largest text needs its room, or words break.
                if !textSize.isAccessibilitySize {
                    Image(panelName: server.kind.symbolName)
                        .foregroundStyle(Color.accentColor)
                        .iconColumn()
                }
                #endif
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(server.name).font(AppFont.ui(.body, weight: .semibold)).fullTextOnFocus(1)
                    if let issue = model.serverIssue(for: server) {
                        ServerIssueLabel(issue: issue)
                    } else {
                        Text(model.serverCaption(server))
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                    }
                    ServerScopeBadge(server: server)
                }
                .labelStyle(ServerStatusLabelStyle())
                #if os(tvOS)
                Spacer(minLength: 0)
                Image(panelName: "chevron.right").foregroundStyle(.secondary) // row-ok: the TV layout
                #endif
            }
            .rowChevron()
            #if os(tvOS)
            .frame(width: 440)
            #endif
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("library.server.\(server.name)")
        .fullTextMenu(server.name)
        .accessibilityValue([model.serverIssue(for: server)?.title, model.serverCaption(server)]
            .compactMap { $0 }.joined(separator: ", "))
    }

    // MARK: Its libraries

    @ViewBuilder
    private var libraries: some View {
        let stats = model.libraryStats(for: server)
        let libraries = stats?.libraries ?? []
        if !libraries.isEmpty || (stats == nil && model.serverIssue(for: server) == nil) {
            ScrollView(.horizontal) {
                HStack(spacing: platformValue(tv: Space.m, touch: Space.s)) {
                    ForEach(libraries) { library in
                        NavigationLink(value: ServerLibraryRoute(serverID: server.id, category: library.id)) {
                            CategoryButtonLabel(name: library.name, count: stats?.seriesCount(in: library.id),
                                                isSelected: false)
                        }
                        .chipStyle()
                        .accessibilityIdentifier("library.card.\(server.name).\(library.id)")
                    }
                }
                // The row keeps its height while a new server's libraries load.
                .frame(minHeight: Size.minTarget)
                .tvPadding(.vertical, Space.m)
            }
            .scrollIndicators(.never)
            .contentMargins(.horizontal, Self.inset, for: .scrollContent)
            // Room for a focused button to grow, not more height.
            .tvPadding(.vertical, -Space.m)
        }
    }

    // MARK: Its books

    /// The books last read here, newest first; a server nothing was read on
    /// shows its newest books instead.
    private var books: [SeriesSummary] {
        let rows = model.home.sections(for: model.contentKey).first { $0.id == server.id }?.rows ?? []
        let feeds = [HomeFeed.continueReading, .recentlyUpdated, .newlyAdded].map { feed in
            let series = rows.first { $0.feed == feed }?.series ?? []
            return feed == .continueReading ? model.filterContinueReading(series) : series
        }
        return feeds.first { !$0.isEmpty } ?? []
    }

    @ViewBuilder
    private var covers: some View {
        let books = books
        if !books.isEmpty {
            #if os(tvOS)
            // As many as fill the card, so none is cut at its edge.
            HStack(spacing: Space.m) {
                ForEach(books.prefix(8)) { SeriesPoster(series: $0, coverOnly: true) }
            }
            .padding(.horizontal, Self.inset)
            .environment(\.posterWidth, coverWidth)
            .tvFocusSection()
            #else
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.m) {
                    ForEach(books) { SeriesPoster(series: $0, coverOnly: true) }
                }
                // Lazy stacks can keep cells at their old size; rebuild.
                .id(coverWidth)
                .environment(\.posterWidth, coverWidth)
            }
            .scrollIndicators(.never)
            .contentMargins(.horizontal, Self.inset, for: .scrollContent)
            #endif
        } else if !model.home.isLoaded(model.contentKey) {
            Color.clear.frame(height: coverWidth * 1.5)
        }
    }

    private var coverWidth: CGFloat {
        #if os(tvOS)
        ((Layout.safeWidth - 2 * Self.inset - 7 * Space.m) / 8).rounded(.down)
        #else
        // The row ends in half a cover, so it reads as one that scrolls.
        CGFloat(IPadShellLayout.shelfFit(available: cardWidth, leadingMargin: Self.inset, spacing: Space.m,
                                         preferred: sizeClass == .regular ? IPadShell.shelfPoster : 100).posterWidth)
        #endif
    }
}
