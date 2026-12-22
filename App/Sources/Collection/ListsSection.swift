import SwiftUI
import MangaCore

/// Collection > Lists: the profile's own lists of series, like playlists.
/// New List sits above the rows; each row shows a cover from the list, its
/// name and how many series it holds, and opens the list's page. Holding
/// select (long press on iPhone and iPad) offers Rename, Duplicate and
/// Delete. Lives inside `CollectionView`'s scroll view and navigation
/// stack, whose path the rows push onto.
struct ListsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    @Binding var path: NavigationPath
    @State private var prompt: ListNamePrompt?
    @State private var deleting: ReadingList?

    var body: some View {
        let lists = model.readingLists
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.s)) {
            newListButton
                // Not beside the delete alert below: two alerts on one view
                // can leave one of them unable to show.
                .listNamePrompt($prompt) { list in
                    // A new smart list opens on its rules, with its page
                    // underneath to come back to.
                    guard list.isSmart else { return }
                    path.append(ReadingListRoute(id: list.id))
                    path.append(SmartListEditorRoute(id: list.id))
                }
            if lists.isEmpty {
                BrowseMessage(title: "No lists yet",
                              message: "Make a list for anything you want to find fast, then add series to it from a series page or by holding a poster.",
                              systemImage: "list.bullet.rectangle")
            } else {
                RowCard(tvSpacing: 12, separatorLeading: ListRowMetrics.coverWidth + Space.m) {
                    ForEach(lists) { row($0) }
                }
                .tvFocusSection()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("lists.rows")
            }
        }
        // On the screen margin line with the section tabs; the button sits
        // about where Favorites' sort row does.
        .padding(.top, platformValue(tv: Space.s, touch: Space.s))
        .padding(.bottom, platformValue(tv: 30, touch: Space.l))
        .alert("Delete \u{201C}\(deleting?.name ?? "")\u{201D}?",
               isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { list in
            Button("Delete List", role: .destructive) { model.deleteList(list.id) }
                .accessibilityIdentifier("lists.delete.confirm")
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The series stay in your libraries and in Favorites.")
        }
    }

    private var newListButton: some View {
        HStack(spacing: Space.l) {
            Button {
                prompt = .new(adding: nil)
            } label: {
                Label("New List", panelImage: "plus")
                    .font(AppFont.ui(.callout))
                    .lineLimit(1) // full-text: fixed label
            }
            .accessibilityIdentifier("lists.new")
            // Behind the smartLists gate: when locked, smart lists already
            // made still open and show their series, but none can be made
            // or edited.
            if featureAccess.isUnlocked(.smartLists) {
                Button {
                    prompt = .newSmart
                } label: {
                    Label("New Smart List", panelImage: "line.3.horizontal.decrease.circle")
                        .font(AppFont.ui(.callout))
                        .lineLimit(1) // full-text: fixed label
                }
                .accessibilityIdentifier("lists.newSmart")
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: platformValue(tv: 0, touch: Size.minTarget))
        #if os(iOS)
        // In line with the row text below.
        .padding(.horizontal, RowCardMetrics.inset)
        #else
        .padding(.vertical, 20)
        .tvFocusSection()
        #endif
    }

    private func row(_ list: ReadingList) -> some View {
        let count = model.listCount(list.id)
        let cover = model.listCover(list.id)
        return Button {
            path.append(ReadingListRoute(id: list.id))
        } label: {
            HStack(spacing: Space.m) {
                ListCover(series: cover, smart: list.isSmart)
                SmartListName(name: list.name, smart: list.isSmart)
                    .fullTextOnFocus(ListRowMetrics.nameLines)
                    .layoutPriority(1)
                Spacer(minLength: Space.s)
                Text(count == 1 ? "1 series" : "\(count) series")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
                    .fixedSize()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, platformValue(tv: 0, touch: Space.xs))
            .rowChevron()
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("lists.list.\(list.name)")
        .accessibilityLabel(list.isSmart ? "\(list.name), smart list" : list.name)
        .accessibilityValue(count == 1 ? "1 series" : "\(count) series")
        .contextMenu {
            // The whole name, which the row can cut.
            FullTextSection(list.name)
            Button {
                prompt = .rename(list.id)
            } label: {
                Label("Rename", panelImage: "pencil")
            }
            .accessibilityIdentifier("lists.menu.rename")
            Button {
                model.duplicateList(list.id)
            } label: {
                Label("Duplicate", panelImage: "plus.square.on.square")
            }
            .accessibilityIdentifier("lists.menu.duplicate")
            Button(role: .destructive) {
                deleting = list
            } label: {
                Label("Delete List", panelImage: "trash")
            }
            .accessibilityIdentifier("lists.menu.delete")
        }
    }
}

enum ListRowMetrics {
    /// Cover thumbnail width (2:3 covers), as in History.
    static let coverWidth: CGFloat = HistoryMetrics.coverWidth
    #if os(tvOS)
    static let nameLines = 1
    #else
    static let nameLines = 2
    #endif
}

/// A list's name, and after a smart list's the smart list symbol (the one
/// on New Smart List) in the secondary colour, on the name's last line, so
/// a smart list reads as one wherever its name shows (John, 2026-12-15).
/// VoiceOver hears the name alone; the row says "smart list".
struct SmartListName: View {
    let name: String
    let smart: Bool

    var body: some View {
        if smart {
            Text("\(name) \(Text(Image(panelName: "line.3.horizontal.decrease.circle")).foregroundStyle(.secondary))")
                .accessibilityLabel(name)
                .accessibilityValue("Smart list")
        } else {
            Text(name)
        }
    }
}

/// The small cover that stands for a list: the first series the profile
/// may see unblurred, or a plain list symbol while the list is empty.
private struct ListCover: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary?
    var smart = false

    var body: some View {
        Group {
            if let series {
                PosterImage(url: series.coverURL, server: model.client(for: series.ref), title: "")
            } else {
                ZStack {
                    Color.secondary.opacity(0.18)
                    Image(panelName: smart ? "line.3.horizontal.decrease.circle" : "list.bullet")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: ListRowMetrics.coverWidth, height: ListRowMetrics.coverWidth * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
        .accessibilityHidden(true)
    }
}

/// One list's page: its name and count, Start Reading, the sort row with
/// Shuffle, and the series as posters (or rows, following the profile's
/// layout). Blurred series are drawn blurred; Hidden ones aren't here at
/// all. Holding a poster offers Move (in List Order) and Remove from List;
/// on iPhone and iPad, More > Reorder lists the series to drag. A smart
/// list shows its rules under the count instead, and its series are the
/// Favorites that match, so it has none of those.
struct ListPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var prompt: ListNamePrompt?
    @State private var confirmsDelete = false
    @State private var starting: PlayRequest?
    @State private var reordering = false
    @State private var editingRules = false

    var body: some View {
        ScrollView(.vertical) {
            if let list = model.readingList(id) {
                VStack(alignment: .leading, spacing: 0) {
                    let series = model.listSeries(id)
                    #if os(iOS)
                    // Like a library: the name, Shuffle, Sort and More in the
                    // bar; under it the count (and a smart list's rules)
                    // with Read, the Home card's play capsule (John,
                    // 2026-12-15).
                    summaryRow(list, canRead: !series.isEmpty)
                    #else
                    header(list)
                    #endif
                    if series.isEmpty {
                        emptyMessage(list)
                            .emptyStateFocus()
                    } else {
                        #if os(tvOS)
                        startRow
                        ListSortBar(id: id)
                        #endif
                        ListGrid(id: id, series: series)
                    }
                }
                .padding(.bottom, Space.xl)
            }
        }
        .screenMargins()
        .listNamePrompt($prompt)
        #if os(iOS)
        .browseBar(model.readingList(id)?.name ?? "", titled: true, actionCount: 3) {
            ListBarActions(id: id) { moreItems }
        }
        #endif
        .task(id: model.contentFilterKey) { await model.refreshHiddenSeries() }
        // Newly Updated and Newly Added need fresh server dates.
        .task(id: model.listSort(id).key) { await model.refreshListDates(id) }
        .fullScreenCover(item: $starting) { request in
            PlayReaderView(series: request.series, queue: request.queue)
                .opened(from: request.id)
                // Dark like the reader it opens; black, because tvOS gives
                // a full-screen cover no background of its own.
                .background(Color.black.ignoresSafeArea())
                .environment(\.colorScheme, .dark)
        }
        #if os(iOS)
        .navigationDestination(isPresented: $reordering) { ListReorderPage(id: id) }
        #endif
        .navigationDestination(isPresented: $editingRules) { SmartListEditor(id: id) }
        .alert("Delete \u{201C}\(model.readingList(id)?.name ?? "")\u{201D}?", isPresented: $confirmsDelete) {
            Button("Delete List", role: .destructive) {
                dismiss()
                model.deleteList(id)
            }
            .accessibilityIdentifier("list.delete.confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The series stay in your libraries and in Favorites.")
        }
    }

    @ViewBuilder private func emptyMessage(_ list: ReadingList) -> some View {
        if let rules = list.rules, !rules.rules.contains(where: \.isComplete) {
            BrowseMessage(title: "No rules yet",
                          message: "Choose Edit Rules in the More menu to pick which favorites this list shows.",
                          systemImage: "line.3.horizontal.decrease.circle")
        } else if list.isSmart && !model.smartListHasMatches(id) {
            BrowseMessage(title: "No favorites match",
                          message: "This smart list shows your favorites that match its rules. A new favorite joins once its series page has loaded.",
                          systemImage: "list.bullet.rectangle")
        } else if !list.isSmart && list.items.isEmpty {
            BrowseMessage(title: "Nothing in this list yet",
                          message: "Open a series and choose Add to List, or hold a poster anywhere in the app.",
                          systemImage: "list.bullet.rectangle")
        } else {
            BrowseMessage(title: "Nothing to show",
                          message: "The series in this list are hidden for this profile.",
                          systemImage: "list.bullet.rectangle")
        }
    }

    #if os(tvOS)
    /// Start Reading: the first series in the list's sort, at the chapter
    /// its Continue button would open, like a playlist's Play.
    @ViewBuilder private var startRow: some View {
        if let queue = model.listPlayQueue(id) {
            let first = queue.first
            ActionRow {
                Button {
                    // The order as it is now, kept for the whole session.
                    let now = model.listPlayQueue(id) ?? queue
                    starting = PlayRequest(series: now.first, queue: now)
                } label: {
                    Label("Start Reading", panelImage: "play.fill")
                        .actionButtonSizing()
                }
                .accessibilityIdentifier("list.start")
                .accessibilityValue(first.ref.seriesID)
            }
            .padding(.top, Space.m)
        }
    }

    private func header(_ list: ReadingList) -> some View {
        let count = model.listCount(id)
        return HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                SmartListName(name: list.name, smart: list.isSmart)
                    .font(AppFont.ui(.title3, weight: .bold))
                    .fullTextWraps(2)
                    .fullTextMenu(list.name)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("list.title")
                Text(count == 1 ? "1 series" : "\(count) series")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
                    .accessibilityIdentifier("list.count")
                if let rules = list.rules {
                    Text(rules.summary)
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .fullTextWraps(2)
                        .fullTextMenu(rules.summary)
                        .accessibilityIdentifier("list.rules")
                }
            }
            Spacer(minLength: Space.s)
            Menu {
                moreItems
            } label: {
                Label("More", panelImage: "ellipsis")
            }
            .accessibilityIdentifier("list.more")
        }
        .padding(.top, 20)
        .tvFocusSection()
    }
    #endif

    /// The list's More menu: in the bar on iPhone and iPad, beside the
    /// name on Apple TV.
    @ViewBuilder private var moreItems: some View {
        if let list = model.readingList(id) {
            Button {
                prompt = .rename(id)
            } label: {
                Label("Rename", panelImage: "pencil")
            }
            .accessibilityIdentifier("list.more.rename")
            Button {
                model.duplicateList(id)
            } label: {
                Label("Duplicate", panelImage: "plus.square.on.square")
            }
            .accessibilityIdentifier("list.more.duplicate")
            if list.isSmart && featureAccess.isUnlocked(.smartLists) {
                Button {
                    editingRules = true
                } label: {
                    Label("Edit Rules", panelImage: "line.3.horizontal.decrease.circle")
                }
                .accessibilityIdentifier("list.more.rules")
            }
            startReadingPicker
            moveOnPicker
            #if os(iOS)
            // Apple TV moves series from their hold menu.
            if !list.items.isEmpty {
                Button {
                    reordering = true
                } label: {
                    Label("Reorder", panelImage: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("list.more.reorder")
            }
            #endif
            Button(role: .destructive) {
                confirmsDelete = true
            } label: {
                Label("Delete List", panelImage: "trash")
            }
            .accessibilityIdentifier("list.more.delete")
        }
    }

    #if os(iOS)
    /// Under the bar: how many series (and a smart list's rules), and Read,
    /// which starts the list as Start Reading does.
    private func summaryRow(_ list: ReadingList, canRead: Bool) -> some View {
        let count = model.listCount(id)
        return HStack(alignment: .center, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                if list.isSmart {
                    // The bar's title is plain text: the mark goes here.
                    Label("Smart List", panelImage: "line.3.horizontal.decrease.circle")
                        .font(TextStyle.detail(weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: fixed label
                        .accessibilityIdentifier("list.smart")
                }
                Text(count == 1 ? "1 series" : "\(count) series")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
                    .accessibilityIdentifier("list.count")
                if let rules = list.rules {
                    Text(rules.summary)
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .fullTextWraps(2)
                        .fullTextMenu(rules.summary)
                        .accessibilityIdentifier("list.rules")
                }
            }
            Spacer(minLength: Space.s)
            if canRead, let queue = model.listPlayQueue(id) {
                Button {
                    // The order as it is now, kept for the whole session.
                    let now = model.listPlayQueue(id) ?? queue
                    starting = PlayRequest(series: now.first, queue: now)
                } label: {
                    ActionCapsule(title: "Read")
                        // The capsule is 32 pt; the button reaches 44.
                        .padding(.vertical, (Size.minTarget - ContinueCardMetrics.actionHeight) / 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDimButtonStyle())
                .accessibilityLabel("Start Reading")
                .accessibilityIdentifier("list.start")
                .accessibilityValue(queue.first.ref.seriesID)
            }
        }
        .frame(minHeight: Size.minTarget)
        .padding(.top, Space.s)
        .padding(.bottom, Space.s)
    }
    #endif

    /// More > Start Reading: whether Start Reading passes over finished
    /// series on this list, or follows Settings > Lists (Use Default, which
    /// says what the default is).
    private var startReadingPicker: some View {
        Picker(selection: Binding(get: { model.listOwnSkipsFinished(id) },
                                  set: { skips in
                                      let model = self.model, id = self.id
                                      Task { @MainActor in model.setListSkipsFinished(skips, list: id) }
                                  })) {
            Text("Use Default (\(model.listDefaultSkipsFinished ? "Skip" : "Include"))").tag(Bool?.none)
            Text("Skip Finished Series").tag(Bool?.some(true))
            Text("Include Finished Series").tag(Bool?.some(false))
        } label: {
            Label("Start Reading", panelImage: "play.fill")
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("list.more.startReading")
    }

    /// More > Move to Next Series: after the series' last chapter, or after
    /// a number of chapters (the reader's Keep Reading stays), or Settings >
    /// Lists (Use Default, which says what the default is).
    private var moveOnPicker: some View {
        Picker(selection: Binding(get: { model.listOwnMoveOnAfter(id) },
                                  set: { after in
                                      let model = self.model, id = self.id
                                      Task { @MainActor in model.setListMoveOnAfter(after, list: id) }
                                  })) {
            Text("Use Default (\(ListMoveOn.label(model.listDefaultMoveOnAfter)))").tag(Int?.none)
            ForEach([ListMoveOn.afterLastChapter] + ListMoveOn.choices, id: \.self) {
                Text(ListMoveOn.label($0)).tag(Int?.some($0))
            }
        } label: {
            Label("Move to Next Series", panelImage: "forward.end")
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("list.more.moveOnAfter")
    }
}

/// The list's series in its order. Its own view, so the sort it depends on
/// is read here (see `FavoritesGrid`).
private struct ListGrid: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    let series: [SeriesSummary]

    var body: some View {
        let sort = model.listSort(id)
        SeriesGrid(series: series, showsServer: model.servers.count > 1)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("list.grid")
            .accessibilityValue(series.map(\.ref.seriesID).joined(separator: ","))
            .environment(\.currentReadingList, id)
            // A smart list holds only favorites: the heart would say
            // nothing (as on Favorites).
            .environment(\.hidesFavoriteMark, model.readingList(id)?.isSmart ?? false)
            // Rebuild on a new order: LazyVGrid can keep stale cell
            // positions when every item moves at once.
            .id(sort)
    }
}

/// Sort row above a list's posters, the same on iPhone, iPad and Apple TV:
/// a "Sort: Title" menu, the direction button (not for Random) and Shuffle,
/// which switches to Random and deals a new order each press. The choice is
/// saved with the list; Use Default in the menu goes back to the profile's
/// default sort for lists.
struct ListSortBar: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        let sort = model.listSort(id)
        let smart = model.readingList(id)?.isSmart ?? false
        HStack(spacing: platformValue(tv: Space.l, touch: Space.m)) {
            Menu {
                Picker("Sort", selection: Binding(get: { sort.key },
                                                  set: { key in change { $0.key == key ? $0 : $0.selecting(key) } })) {
                    ForEach(ReadingListSortKey.offered(smart: smart)) { key in
                        Text(key.title(smart: smart)).tag(key)
                    }
                }
                if model.listHasOwnSort(id) {
                    Button {
                        let model = self.model, id = self.id
                        Task { @MainActor in model.setListSort(nil, list: id) }
                    } label: {
                        Label("Use Default", panelImage: "arrow.uturn.backward")
                    }
                    .accessibilityIdentifier("list.sort.default")
                }
            } label: {
                Label("Sort: \(sort.key.title(smart: smart))", panelImage: "chevron.up.chevron.down")
                    .font(AppFont.ui(.callout))
                    .lineLimit(1) // full-text: fixed label
            }
            .accessibilityIdentifier("list.sort.menu")
            .accessibilityValue(sort.key.rawValue)
            if let direction = sort.directionLabel {
                Button {
                    change { $0.reversed() }
                } label: {
                    Label(direction, panelImage: sort.ascending ? "arrow.up" : "arrow.down")
                        .font(AppFont.ui(.callout))
                        .lineLimit(1) // full-text: fixed label
                }
                .accessibilityIdentifier("list.sort.direction")
                .accessibilityValue(sort.ascending ? "ascending" : "descending")
            }
            Button {
                let model = self.model, id = self.id
                Task { @MainActor in model.shuffleList(id) }
            } label: {
                Label("Shuffle", panelImage: "shuffle")
                    .font(AppFont.ui(.callout))
                    .lineLimit(1) // full-text: fixed label
            }
            .accessibilityIdentifier("list.shuffle")
            .accessibilityValue(sort.seed.map(String.init) ?? "")
            Spacer(minLength: 0)
        }
        #if os(tvOS)
        .padding(.vertical, 20)
        .tvFocusSection()
        #else
        .frame(minHeight: Size.minTarget)
        .padding(.vertical, Space.s)
        #endif
    }

    /// Writes the new sort after the press's own update pass, reading the
    /// current sort then, so quick presses build on each other (see
    /// `FavoritesSortBar.changeSort`).
    private func change(_ change: @escaping (ReadingListSort) -> ReadingListSort) {
        let model = self.model, id = self.id
        Task { @MainActor in model.setListSort(change(model.listSort(id)), list: id) }
    }
}

#if os(iOS)
/// A list page's bar icons, as on a library (John, 2026-12-15): Shuffle
/// (Random with a new order), Sort (the sort, its order, Use Default) and
/// More.
struct ListBarActions<More: View>: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @ViewBuilder let more: () -> More

    var body: some View {
        let sort = model.listSort(id)
        let smart = model.readingList(id)?.isSmart ?? false
        Button {
            let model = self.model, id = self.id
            Task { @MainActor in model.shuffleList(id) }
        } label: {
            Label(sort.key == .random ? "Shuffle Again" : "Shuffle", panelImage: "shuffle")
        }
        .help("Shuffle")
        .accessibilityIdentifier("list.shuffle")
        .accessibilityValue(sort.seed.map(String.init) ?? "")
        Menu {
            Picker("Sort", selection: Binding(get: { sort.key },
                                              set: { key in change { $0.key == key ? $0 : $0.selecting(key) } })) {
                ForEach(ReadingListSortKey.offered(smart: smart)) { key in
                    Text(key.title(smart: smart)).tag(key)
                }
            }
            .pickerStyle(.inline)
            if sort.directionLabel != nil {
                Picker("Order", selection: Binding(get: { sort.ascending },
                                                   set: { up in change { $0.ascending == up ? $0 : $0.reversed() } })) {
                    ForEach([true, false], id: \.self) { up in
                        Text(ReadingListSort(key: sort.key, ascending: up).directionLabel ?? "").tag(up)
                    }
                }
                .pickerStyle(.inline)
                .accessibilityIdentifier("list.sort.direction")
            }
            if model.listHasOwnSort(id) {
                Button {
                    let model = self.model, id = self.id
                    Task { @MainActor in model.setListSort(nil, list: id) }
                } label: {
                    Label("Use Default", panelImage: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("list.sort.default")
            }
        } label: {
            Label("Sort: \(sort.key.title(smart: smart))", panelImage: "line.3.horizontal.decrease")
        }
        .help("Sort")
        .accessibilityIdentifier("list.sort.menu")
        .accessibilityValue(sort.key.rawValue)
        Menu {
            more()
        } label: {
            Label("More", panelImage: "ellipsis")
        }
        .accessibilityIdentifier("list.more")
    }

    /// As `ListSortBar.change`: built on the sort current when it runs.
    private func change(_ change: @escaping (ReadingListSort) -> ReadingListSort) {
        let model = self.model, id = self.id
        Task { @MainActor in model.setListSort(change(model.listSort(id)), list: id) }
    }
}

/// More > Reorder on a list's page (iPhone and iPad): the list's series as
/// rows to drag, in List Order the way the list shows it. A move puts the
/// list in List Order. Series the profile can't see aren't listed and keep
/// their places.
struct ListReorderPage: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        let rows = model.listReorderRows(id)
        List {
            Section {
                ForEach(rows.series, id: \.ref) { series in
                    Text(series.title)
                        .accessibilityIdentifier("list.reorder.row.\(series.ref.seriesID)")
                }
                .onMove { from, to in
                    guard let from = from.first else { return }
                    model.dragInList(id, from: from, to: to)
                }
            } footer: {
                SettingsFooter(LocalizedStringKey(rows.ascending
                    ? "Drag to change the order. The list shows it with Sort set to List Order."
                    : "Drag to change the order. The list shows it last to first, with Sort set to List Order."))
            }
        }
        .environment(\.editMode, .constant(.active))
        .accessibilityIdentifier("list.reorder")
        .accessibilityValue(rows.series.map(\.ref.seriesID).joined(separator: ","))
        .navigationTitle("Reorder") // pinned-header-ok: iOS title lives in the bar
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
