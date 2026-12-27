#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

extension EnvironmentValues {
    /// Sort and Filter carry their word: the title row has the room.
    @Entry var macBarWords = false
}

/// The Filter button of a library: a menu, where iPhone and iPad have a sheet
/// (docs/MAC.md, "Filter"). Only on a server that can filter.
struct MacFilterMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.macBarWords) private var hasWord
    let server: ServerConfig
    /// Nil until the server has named its libraries.
    let category: MangaCategory?
    @State private var genres: [String] = []
    @State private var picksGenres = false

    /// Genres in the menu; more are behind All Genres.
    private static let genreLimit = 25

    var body: some View {
        let support = model.client(for: server).libraryFilterSupport
        let filter = category.map { model.resolvedLibraryOptions(server, $0).activeFilter.limited(to: support) } ?? .empty
        Menu {
            if support.contains(.readProgress) {
                Picker("Read Progress", selection: Binding(get: { filter.readProgress }, set: { read in change { $0.readProgress = read } })) {
                    ForEach(ReadProgressFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            }
            if support.contains(.status) {
                Menu("Status") { ForEach(PublicationStatus.allCases) { toggle(.status($0), filter) } }
            }
            if support.contains(.genres) {
                Menu("Genre") {
                    let first = Array(GenreVocabulary.chipOrder(genres).prefix(Self.genreLimit))
                    ForEach(first, id: \.self) { toggle(.genre($0), filter) }
                    if genres.count > first.count {
                        Divider()
                        Button("All Genres…") { picksGenres = true }
                    }
                }
                .disabled(genres.isEmpty)
            }
            Divider()
            Button("Clear Filters") { change { $0 = .empty } }
                .disabled(filter.isEmpty)
            if let category, model.libraryOptions(server, category).filter != nil {
                Button("Use Library Defaults") { model.updateLibraryOptions(server, category) { $0.filter = nil } }
            }
        } label: {
            MacBarLabel(title: "Filter", image: "line.3.horizontal.decrease", hasWord: hasWord)
                .foregroundStyle(filter.isEmpty ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
        }
        .help("Filter")
        .accessibilityLabel("Filter")
        .accessibilityValue(filter.isEmpty ? "" : filter.summary)
        .accessibilityIdentifier("library.filter")
        .popover(isPresented: $picksGenres, arrowEdge: .top) {
            MacGenrePicker(genres: genres, isOn: filter.includes) { genre in change { $0.toggle(genre: genre) } }
        }
        .disabled(category == nil)
        .task(id: "\(model.contentKey(for: server))|\(category?.id ?? "")") {
            guard let category, support.contains(.genres) else { return }
            genres = (try? await model.client(for: server).filterGenres(in: category)) ?? []
        }
    }

    private func toggle(_ token: FilterToken, _ filter: LibraryFilter) -> some View {
        let isOn = filter.tokens.contains(token)
        return Toggle(token.title, isOn: Binding(get: { isOn }, set: { _ in change { $0.toggle(token) } }))
    }

    private func change(_ change: @escaping (inout LibraryFilter) -> Void) {
        if let category { model.changeFilter(server, category, change) }
    }
}

extension AppModel {
    /// Changes what a library shows; it has a filter of its own then.
    func changeFilter(_ server: ServerConfig, _ category: MangaCategory, _ change: (inout LibraryFilter) -> Void) {
        updateLibraryOptions(server, category) { options in
            var filter = options.filter ?? libraryDefaults.filter
            change(&filter)
            options.filter = filter
        }
    }
}

/// A group of the title row's icons, or its field. The system's glass is as
/// white as the page in Light, so each stands on a tile of its own.
struct MacBarItem<Content: View>: ToolbarContent {
    @ViewBuilder let content: Content

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            BarActionGroup(actions: content, isSingle: false)
                .frame(height: BrowseBarMetrics.actionWidth)
                .fixedSize() // the bar squeezed the field
                .background { Capsule().fill(Color(uiColor: .tertiarySystemFill)).background(Color(uiColor: .systemBackground), in: Capsule()) }
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

/// An icon of the title row, with its word where there's room.
struct MacBarLabel: View {
    let title: String
    let image: String
    let hasWord: Bool

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(panelName: image)
            if hasWord { Text(title).font(AppFont.ui(.body)).fixedSize() }
        }
        .padding(.horizontal, hasWord ? Space.s : 0)
    }

    /// What the word adds to the icon.
    static func wordWidth(_ title: String) -> CGFloat { BrowseBarMetrics.textWidth(title) + Space.xs + Space.l }
}

/// Every genre of the library, to tick, with a field to find one.
private struct MacGenrePicker: View {
    let genres: [String]
    let isOn: (String) -> Bool
    let toggle: (String) -> Void
    @State private var query = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        let shown = genres.filter { ListSearch.matches(query, in: [$0]) }
        VStack(spacing: 0) {
            TextField("Find a genre", text: $query)
                .textFieldStyle(.plain)
                .font(SettingsFieldFont.text)
                .characterLimit(.search, text: $query)
                .focused($isFocused)
                .padding(Space.m)
                .accessibilityIdentifier("genreFilter.find")
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(shown, id: \.self) { genre in
                        Button { toggle(genre) } label: {
                            HStack(spacing: Space.s) {
                                Image(panelName: "checkmark").opacity(isOn(genre) ? 1 : 0)
                                Text(genre).lineLimit(1) // full-text: tooltip
                                Spacer(minLength: 0)
                            }
                            .font(AppFont.ui(.body))
                            .padding(.horizontal, Space.m)
                            .frame(minHeight: MacWindowMetrics.sidebarRow)
                            .contentShape(Rectangle())
                            .hoverFill()
                        }
                        .buttonStyle(.plain)
                        .help(genre)
                        .accessibilityAddTraits(isOn(genre) ? .isSelected : [])
                        .accessibilityIdentifier("genreFilter.\(genre)")
                    }
                    if shown.isEmpty {
                        Text("No genre has \u{201C}\(query)\u{201D} in its name.")
                            .foregroundStyle(.secondary)
                            .padding(Space.m)
                    }
                }
                .padding(.vertical, Space.xs)
            }
        }
        .frame(width: 260, height: 360)
        .onAppear { isFocused = true }
    }
}

/// Under the title row while a filter is on: what is on, each with a cross, and
/// how many there are.
struct MacFilterLine: View {
    @Environment(\.macSeriesPage) private var page
    let tokens: [FilterToken]
    let remove: (FilterToken) -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(tokens, id: \.self) { token in
                        Button { remove(token) } label: {
                            HStack(spacing: Space.xs) {
                                Text(token.title)
                                Image(panelName: "xmark").imageScale(.small)
                            }
                            .font(TextStyle.detail)
                            .foregroundStyle(AppColor.onTintSoft)
                            .padding(.horizontal, Space.s)
                            .frame(minHeight: MacFilterLine.token)
                            .background(AppColor.tintSoft, in: Capsule())
                            .hoverFill(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Remove \(token.title)")
                        .accessibilityLabel("Remove \(token.title)")
                        .accessibilityIdentifier("filter.token.\(token.title)")
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            if let page { MacFoundCount(page: page) }
        }
        .frame(height: MacFilterLine.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("filter.line")
    }

    static let height: CGFloat = 36
    static let token: CGFloat = 24
}

/// "37 found". A view of its own: it follows every page that loads.
private struct MacFoundCount: View {
    let page: MacSeriesPage

    var body: some View {
        Text("\(page.total.formatted())\(page.hasMore ? "+" : "") found")
            .font(TextStyle.detail)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityIdentifier("filter.found")
    }
}
#endif
