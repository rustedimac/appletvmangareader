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
    /// Held open wide on an iPhone Duo: the list shown on the right half,
    /// and what a tap on a row does instead of opening its page.
    var pickedID: UUID?
    var pick: ((UUID) -> Void)?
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
                    open(list)
                    path.append(SmartListEditorRoute(id: list.id))
                }
            if lists.isEmpty {
                BrowseMessage(title: "No lists yet",
                              message: "Make a list for anything you want to find fast, then add series to it from a series page or by \(Platform.isMac ? "right-clicking" : "holding") a poster.",
                              systemImage: "list.bullet.rectangle")
            } else {
                RowCard(tvSpacing: 12, separatorLeading: ListRowMetrics.coverWidth + Space.m) {
                    ForEach(lists) { row($0).pickedRow($0.id == pickedID) }
                }
                .tvFocusSection()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("lists.rows")
            }
        }
        .task(id: model.contentKey) {
            for list in lists { await model.loadSmartList(list.id, recounts: false) }
        }
        // On the screen margin line with the section tabs; the button sits
        // about where Favorites' sort row does.
        .padding(.top, platformValue(tv: Space.s, touch: Space.s))
        .padding(.bottom, platformValue(tv: 30, touch: Space.l))
        .deleteListAlert($deleting)
    }

    private var newListButton: some View {
        ValueRowStack(spacing: Space.l) {
            Button {
                prompt = .new(adding: nil)
            } label: {
                Label("New List", panelImage: "plus")
                    .font(AppFont.ui(.callout))
                    .rowLines()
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
                        .rowLines()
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

    private func open(_ list: ReadingList) {
        if let pick { pick(list.id) } else { path.append(ReadingListRoute(id: list.id)) }
    }

    private func row(_ list: ReadingList) -> some View {
        let count = model.listCount(list.id)
        let label = count == 0 && model.smartListIsCounting(list.id) ? "Counting\u{2026}" : LibraryStats.seriesLabel(count)
        let cover = model.listCover(list.id)
        return Button {
            open(list)
        } label: {
            HStack(spacing: Space.m) {
                ListCover(series: cover, smart: list.isSmart)
                ValueRowStack {
                    SmartListName(name: list.name, smart: list.isSmart)
                        .fullTextOnFocus(ListRowMetrics.nameLines)
                        .layoutPriority(1)
                    Spacer(minLength: Space.s)
                    Text(label)
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: fixed label
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, platformValue(tv: 0, touch: Space.xs))
            .rowChevron()
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("lists.list.\(list.name)")
        .accessibilityLabel(list.isSmart ? "\(list.name), smart list" : list.name)
        .accessibilityValue(label)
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
/// ones that match, so it has none of those. Held open wide on an iPhone
/// Duo it is beside the lists (`isPane`), its name and icons over the count.
struct ListPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    /// The tab's own path. Edit Rules and Reorder open through it: with
    /// `navigationDestination(isPresented:)` here SwiftUI rebuilt the Rules
    /// page without end on an iPad, and the app froze.
    @Binding var path: NavigationPath
    var isPane = false
    @State private var prompt: ListNamePrompt?
    @State private var confirmsDelete = false
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSeriesPage) private var page
    #endif
    #if os(tvOS)
    @State private var starting: PlayRequest?
    #else
    /// Shown by `CollectionView`: this page goes away as an iPhone Duo turns
    /// or folds, and the reader must stay.
    @Binding var starting: PlayRequest?
    #endif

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
                    if isPane { paneTitle(list) }
                    // The Mac has the count under the covers, and Read in the bar.
                    if !Platform.isMac || list.isSmart { summaryRow(list, canRead: !series.isEmpty && !Platform.isMac) }
                    #else
                    header(list)
                    #endif
                    if series.isEmpty && model.smartListIsCounting(id) {
                        ProgressView().frame(maxWidth: .infinity).padding(80)
                            .emptyStateFocus()
                    } else if series.isEmpty {
                        emptyMessage(list)
                            .emptyStateFocus()
                    } else {
                        #if os(tvOS)
                        startRow
                        ListSortControl(id: id)
                        #endif
                        ListGrid(id: id, series: series)
                    }
                }
                .padding(.bottom, Space.xl)
            }
        }
        .readableButtons()
        #if targetEnvironment(macCatalyst)
        .contextMenu {
            Group {
                MacPageItems(page: page)
                Divider()
                moreItems
            }.menuInk()
        }
        #endif
        #if os(iOS)
        .modifier(ListPageFrame(isPane: isPane, title: model.readingList(id)?.name ?? "",
                                actions: Group {
                                    #if targetEnvironment(macCatalyst)
                                    readButton
                                    #endif
                                    ListBarActions(id: id) { moreItems }
                                }))
        #endif
        .listNamePrompt($prompt)
        .task(id: model.contentFilterKey) { await model.refreshHiddenSeries() }
        .task(id: model.smartListTaskID(id)) { await model.loadSmartList(id) }
        // Last Updated and Date Added need fresh server dates.
        .task(id: model.listSort(id).key) { await model.refreshListDates(id) }
        #if os(tvOS)
        .listReader($starting)
        #endif
        .alert("Delete \u{201C}\(model.readingList(id)?.name ?? "")\u{201D}?", isPresented: $confirmsDelete) {
            Button("Delete List", role: .destructive) {
                // On the Mac it's the window's page: the sidebar goes on.
                if !isPane, !Platform.isMac { dismiss() }
                model.deleteList(id)
            }
            .accessibilityIdentifier("list.delete.confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The series stay in your libraries and in Favorites.")
        }
        .returnCancels(confirmsDelete)
    }

    @ViewBuilder private func emptyMessage(_ list: ReadingList) -> some View {
        if let rules = list.rules, !rules.rules.contains(where: \.isComplete) {
            BrowseMessage(title: "No rules yet",
                          message: Platform.isMac ? "Rules pick which series this list shows."
                              : "Choose Edit Rules in the More menu to pick which series this list shows.",
                          systemImage: "line.3.horizontal.decrease.circle",
                          link: Platform.isMac ? AnyView(Button("Add Rule") { path.append(SmartListEditorRoute(id: id)) }) : nil)
        } else if list.rules?.onlyFavorites == false && !model.smartListHasMatches(id) {
            BrowseMessage(title: "No series match",
                          message: "Nothing in your libraries matches this list's rules.",
                          systemImage: "list.bullet.rectangle")
        } else if list.isSmart && !model.smartListHasMatches(id) {
            BrowseMessage(title: "No favorites match",
                          message: "This smart list shows your favorites that match its rules. A new favorite joins once its series page has loaded.",
                          systemImage: "list.bullet.rectangle")
        } else if !list.isSmart && list.items.isEmpty {
            BrowseMessage(title: "Nothing in this list yet",
                          message: "Open a series and choose Add to List, or \(Platform.isMac ? "right-click a cover" : "hold a poster") anywhere in the app.",
                          systemImage: "list.bullet.rectangle")
        } else {
            BrowseMessage(title: "Nothing to show",
                          message: "The series in this list are hidden for this profile.",
                          systemImage: "list.bullet.rectangle")
        }
    }

    /// A smart list's rules in one line, and the servers it couldn't ask.
    @ViewBuilder private func rulesText(_ rules: SmartListRules) -> some View {
        // The Mac's empty page says it has none.
        if !Platform.isMac || rules.rules.contains(where: \.isComplete) {
            Text(rules.summary)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .fullTextWraps(2)
                .fullTextMenu(rules.summary)
                .accessibilityIdentifier("list.rules")
        }
        if let leftOut = model.smartListLeftOut(id) {
            Text(leftOut)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .fullTextWraps(2)
                .fullTextMenu(leftOut)
                .accessibilityIdentifier("list.leftOut")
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
                .uiTestValue(first.ref.seriesID)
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
                Text(LibraryStats.seriesLabel(count))
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
                    .accessibilityIdentifier("list.count")
                if let rules = list.rules { rulesText(rules) }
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
    private var moreItems: some View {
        ListMenuItems(id: id, rename: { prompt = .rename(id) }, open: { path.append($0) }, delete: { confirmsDelete = true })
    }

    #if targetEnvironment(macCatalyst)
    @ViewBuilder private var readButton: some View {
        if let queue = model.listPlayQueue(id) {
            Button {
                // Asked again: page turns change the order without a redraw.
                let now = model.listPlayQueue(id) ?? queue
                starting = PlayRequest(series: now.first, queue: now)
            } label: { Label("Read", panelImage: "play.fill") }
                .help("Read the list")
                .accessibilityIdentifier("list.start")
        }
    }
    #endif

    #if os(iOS)
    /// Beside the lists: the name, and the icons the page has in its bar.
    private func paneTitle(_ list: ReadingList) -> some View {
        HStack(spacing: 0) {
            Text(list.name)
                .font(AppFont.ui(.title3, weight: .bold))
                .fullTextWraps(2)
                .fullTextMenu(list.name)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("list.title")
            Spacer(minLength: Space.s)
            Group { ListBarActions(id: id) { moreItems } }
                .labelStyle(.iconOnly)
                .imageScale(.large)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .tint(.primary)
                .frame(minWidth: Size.minTarget, minHeight: Size.minTarget)
                .contentShape(Rectangle())
        }
        // The last icon, not its 44 pt target, ends at the margin.
        .padding(.trailing, -Space.m)
        .padding(.top, Space.s)
    }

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
                if !Platform.isMac {
                    Text(LibraryStats.seriesLabel(count))
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: fixed label
                        .accessibilityIdentifier("list.count")
                }
                if let rules = list.rules { rulesText(rules) }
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
                .uiTestValue(queue.first.ref.seriesID)
            }
        }
        .frame(minHeight: Size.minTarget)
        .padding(.top, Space.s)
        .padding(.bottom, Space.s)
    }
    #endif
}

/// A list's menu: More on its page, and a right-click on its row in the Mac's
/// sidebar.
struct ListMenuItems: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    let id: UUID
    let rename: () -> Void
    /// Opens one of the list's pages (Edit Rules, Reorder).
    let open: (any Hashable) -> Void
    let delete: () -> Void

    var body: some View {
        if let list = model.readingList(id) {
            Button {
                rename()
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
                    open(SmartListEditorRoute(id: id))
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
                    open(ReadingListReorderRoute(id: id))
                } label: {
                    Label("Reorder", panelImage: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("list.more.reorder")
            }
            #endif
            Button(role: .destructive) {
                delete()
            } label: {
                Label("Delete List", panelImage: "trash")
            }
            .accessibilityIdentifier("list.more.delete")
        }
    }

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

    /// More > Next Series After: after the series' last chapter, or after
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
            Label("Next Series After", panelImage: "forward.end")
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("list.more.moveOnAfter")
    }
}

extension View {
    func deleteListAlert(_ deleting: Binding<ReadingList?>) -> some View { modifier(DeleteListAlert(deleting: deleting)) }
}

private struct DeleteListAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var deleting: ReadingList?

    func body(content: Content) -> some View {
        content.alert("Delete \u{201C}\(deleting?.name ?? "")\u{201D}?",
                      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                      presenting: deleting) { list in
            Button("Delete List", role: .destructive) { model.deleteList(list.id) }
                .accessibilityIdentifier("lists.delete.confirm")
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The series stay in your libraries and in Favorites.")
        }
        .returnCancels(deleting != nil)
    }
}

extension View {
    /// A list's own pages, for a stack that has one.
    func listNavigation(path: Binding<NavigationPath>) -> some View {
        navigationDestination(for: SmartListEditorRoute.self) { SmartListEditor(id: $0.id, path: path) }
            .navigationDestination(for: SmartRuleRoute.self) { SmartRuleEditor(list: $0.list, ruleID: $0.rule) }
            #if os(iOS)
            .navigationDestination(for: ReadingListReorderRoute.self) { ListReorderPage(id: $0.id) }
            #endif
    }

    /// The reader a list's Start Reading opens.
    func listReader(_ starting: Binding<PlayRequest?>) -> some View {
        readerCover(item: starting) { request in
            PlayReaderView(series: request.series, queue: request.queue)
                .opened(from: request.id)
                // Dark like the reader it opens; black, because tvOS gives
                // a full-screen cover no background of its own.
                .background(Color.black.ignoresSafeArea())
                .environment(\.colorScheme, .dark)
        }
    }
}

/// The list's series in its order. Its own view, so the sort it depends on
/// is read here (see `FavoritesGrid`).
private struct ListGrid: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    let series: [SeriesSummary]

    #if targetEnvironment(macCatalyst)
    @Environment(\.macSearch) private var search
    #endif

    var body: some View {
        let sort = model.listSort(id)
        #if targetEnvironment(macCatalyst)
        let series = search?.narrowed(self.series) ?? self.series
        if series.isEmpty { MacNoMatch(place: model.readingList(id)?.name ?? "this list") }
        #endif
        SeriesGrid(series: series, showsServer: model.servers.count > 1)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("list.grid")
            .accessibilityValue(series.map(\.ref.seriesID).joined(separator: ","))
            .environment(\.currentReadingList, id)
            // A smart list of favorites: the heart would say nothing (as
            // on Favorites).
            .environment(\.hidesFavoriteMark, model.readingList(id)?.rules?.onlyFavorites ?? false)
            // Rebuild on a new order: LazyVGrid can keep stale cell
            // positions when every item moves at once.
            .id(sort)
            #if targetEnvironment(macCatalyst)
            .environment(\.macTable, table(sort))
            .environment(\.macCoversAreSaved, true)
            #endif
    }

    #if targetEnvironment(macCatalyst)
    private func table(_ sort: ReadingListSort) -> MacTablePlace {
        let keys: [MacColumn: ReadingListSortKey] = [.number: .listOrder, .title: .title, .unread: .unread, .lastRead: .lastRead,
                                                        .added: .serverAdded]
        let sorted = keys.first { $0.value == sort.key }?.key
        return MacTablePlace(id: id.uuidString, sorted: sorted, ascending: sort.ascending, sortable: Set(keys.keys),
                             unread: Dictionary(model.listEntries(id).compactMap { e in
                                 // Not the server's owner's.
                                 model.hidesServerProgress(e.series.ref.serverID) ? nil : e.unreadChapters.map { (e.series.ref, $0) }
                             }, uniquingKeysWith: { a, _ in a }),
                             numbers: Dictionary(series.enumerated().map { ($1.ref, sort.ascending ? $0 + 1 : series.count - $0) }, uniquingKeysWith: { a, _ in a })) { [model, id] column in
            if let key = keys[column] { model.setListSort(column == sorted ? sort.reversed() : sort.selecting(key), list: id) }
        }
    }
    #endif
}

/// A list's sort (`ReadingListSort`): the row above the posters on Apple TV,
/// the bar's Sort icon on iPhone and iPad. The choice is saved with the
/// list; Use Default goes back to the profile's default sort for lists.
struct ListSortControl: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        let sort = model.listSort(id)
        let smart = model.readingList(id)?.isSmart ?? false
        SortControl(identifier: "list.sort", fields: ReadingListSortKey.offered(smart: smart, library: model.readingList(id)?.rules?.onlyFavorites == false),
                    title: { $0.title(smart: smart) }, selected: sort.key, order: sort.directionLabel,
                    ascending: sort.ascending, random: .random, seed: sort.seed,
                    own: model.listHasOwnSort(id) ? (page: "list", useDefault: useDefault) : nil,
                    pick: { key in if key == .random { shuffle() } else { change { $0.selecting(key) } } },
                    flip: { change { $0.reversed() } })
            .sortRow()
    }

    /// Random with a new order, and Undo on iPhone and iPad.
    private func shuffle() {
        let model = self.model, id = self.id
        Task { @MainActor in model.shuffleList(id) }
    }

    private func useDefault() {
        let model = self.model, id = self.id
        Task { @MainActor in model.setListSort(nil, list: id) }
    }

    /// Writes the new sort after the press's own update pass, reading the
    /// current sort then, so quick presses build on each other (see
    /// `FavoritesSortControl.change`).
    private func change(_ change: @escaping (ReadingListSort) -> ReadingListSort) {
        let model = self.model, id = self.id
        Task { @MainActor in model.setListSort(change(model.listSort(id)), list: id) }
    }
}

#if os(iOS)
/// A list's page has the screen's margins and its name and icons in the bar;
/// beside the lists, `CollectionView` gives the margins and the bar is its own.
private struct ListPageFrame<Actions: View>: ViewModifier {
    let isPane: Bool
    let title: String
    let actions: Actions

    func body(content: Content) -> some View {
        if isPane {
            content
        } else {
            content.screenMargins().browseBar(title, titled: true, actionCount: Platform.isMac ? 4 : 3, largeTitle: Platform.isMac) { actions }
        }
    }
}

/// A list page's bar icons, as on a library (John, 2026-12-15): Shuffle
/// (Random with a new order), Sort (`ListSortControl`) and
/// More.
struct ListBarActions<More: View>: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @ViewBuilder let more: () -> More

    var body: some View {
        let sort = model.listSort(id)
        Button {
            let model = self.model, id = self.id
            Task { @MainActor in model.shuffleList(id) }
        } label: {
            Label(sort.key == .random ? "Shuffle Again" : "Shuffle", panelImage: "shuffle")
        }
        .help("Shuffle")
        .accessibilityIdentifier("list.shuffle")
        .uiTestValue(sort.seed.map(String.init) ?? "")
        ListSortControl(id: id)
        Menu {
            more()
        } label: {
            Label("More", panelImage: "ellipsis")
        }
        .accessibilityIdentifier("list.more")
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
