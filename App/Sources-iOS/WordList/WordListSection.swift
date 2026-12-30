import SwiftUI
import MangaCore
import UniformTypeIdentifiers

/// Collection > Word List (단어장, docs/WORD_LIST.md): words and phrases
/// saved from Look Up, newest first. All / Words / Phrases chips and a
/// search box narrow it; a row opens its dictionary card in Look Up
/// (`WordLookupSheet`), and a hold opens its menu: Open Page, Speak, Copy, Add
/// Note, Add to Playlist, Send to Anki, Go to Series and Remove; Export shares what it shows
/// as CSV or TSV.
/// Lives inside `CollectionView`'s scroll view and navigation stack.
struct WordListSection: View {
    @Environment(AppModel.self) private var model
    @Binding var path: NavigationPath
    @State private var words = WordListModel.shared
    @State private var kind: WordListEntry.Kind?
    /// Showing Recently Looked Up instead of the saved list.
    @State private var showsRecent = false
    // Organizing (gate studyOrganize, docs/WORD_LIST.md "Organize").
    @Environment(\.featureAccess) private var featureAccess
    @Environment(\.openURL) private var openURL
    @State private var selectedTags: Set<String> = []
    @State private var sort = WordListSort.newest
    /// The order button turned `sort` around.
    @State private var sortReversed = false
    @State private var notSavedOnly = false
    @State private var tagging: WordListEntry?
    @State private var renaming: WordTag?
    @State private var newName = ""
    /// The open playlist (gate studyPlaylists); nil is the whole list.
    @State private var playlist: UUID?
    @State private var naming: PlaylistNaming?
    @State private var playlistName = ""
    @State private var query = ""
    @State private var reader: ReaderRoute?
    @State private var opening: String?
    @State private var errorMessage: String?
    /// The entry whose dictionary card is showing.
    @State private var lookingUp: WordListEntry?
    @State private var openAfterLookUp: WordListEntry?
    /// The entry whose note is being edited.
    @State private var noting: WordListEntry?
    /// Speaks entries with the Look Up voice; its speaker fills while talking.
    @State private var speaker: LookupSession?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    #if targetEnvironment(macCatalyst)
    /// The corner field's words.
    var macQuery = ""
    @Environment(\.macSearch) private var macSearch
    @Environment(\.macFieldWidth) private var macFieldWidth
    @Environment(\.macSeriesPage) private var macSeriesPage
    @State private var selection = MacSelection<String>()
    /// Goes up when the rows should have the keys again.
    @State private var keyTurns = 0
    @State private var typed = TypedWord()
    @State private var beforeSearch: Set<WordListEntry.ID> = []
    @State private var choosesPicture = false
    @State private var picture: MacPicture?
    @State private var pictureAction = MacPictureAction()
    @State private var exporting: CSVDocument?
    @State private var exportFormat = WordListExport.Format.csv

    private struct MacPicture: Identifiable {
        let id = UUID()
        let data: Data
    }
    #endif

    private var searched: String {
        #if targetEnvironment(macCatalyst)
        macQuery
        #else
        query
        #endif
    }

    var body: some View {
        Group {
            #if targetEnvironment(macCatalyst)
            // Out here, so that the first word saved doesn't close the picture.
            VStack(spacing: 0) { macPage }
                .modifier(MacPictures(isOn: featureAccess.isUnlocked(.cameraLookUp), chooses: $choosesPicture, action: pictureAction) { picture = MacPicture(data: $0) })
                .fullScreenCover(item: $picture) { picture in CameraLookupView(picture: picture.data) { self.picture = nil } }
            #else
            if words.list.isEmpty, words.recent.isEmpty {
                BrowseMessage(title: "No saved words yet",
                              message: DeviceName.words("While reading, hold a finger on Japanese text to look it up, then tap Save Word or Save Phrase."),
                              systemImage: "character.book.closed")
            } else {
                let shown = shownEntries
                LazyVStack(alignment: .leading, spacing: Space.l) {
                    HStack(spacing: 0) {
                        BookmarkSearchField(query: $query, identifier: "wordList.search",
                                            prompt: "Search Words")
                        if !showsRecent, !words.list.isEmpty {
                            if organizes, openPlaylist == nil { sortMenu }
                            exportMenu(shown)
                                // The icon, not its touch room, ends on the margin.
                                .padding(.trailing, -Space.m)
                        }
                    }
                    kindChips
                    if makesPlaylists, !showsRecent, !words.list.isEmpty { playlistChips }
                    // The tags to narrow by (all picked ones must match).
                    if organizes, !showsRecent, !words.list.isEmpty { tagChips }
                    if showsRecent, !words.recent.isEmpty { recentHeader }
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("wordList.error")
                    }
                    if shown.isEmpty {
                        Text(query.isEmpty ? emptyKindMessage : "Nothing matches \u{201C}\(query)\u{201D}.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("wordList.noMatch")
                    } else {
                        // Drawn row by row: a list can hold thousands.
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(shown) { entry in
                                row(entry, recent: showsRecent)
                                    .cardRow(last: entry.id == shown.last?.id)
                            }
                        }
                        .accessibilityIdentifier("wordList.rows")
                    }
                }
                // On the screen margin line with the section tabs, like Bookmarks.
                .padding(.vertical, Space.l)
            }
            #endif
        }
        .task(id: model.activeProfile.id) { words.bind(model) }
        // "Words from This Series": that tag alone, whatever was picked before.
        .onChange(of: ShortcutRouter.shared.collectionRequest, initial: true) { _, request in
            guard let tag = request?.wordTag else { return }
            kind = nil
            showsRecent = false
            playlist = nil
            query = ""
            #if targetEnvironment(macCatalyst)
            macSearch?.text = ""
            #endif
            selectedTags = [tag]
        }
        .readerCover(item: $reader) { ChapterReader(route: $0) }
        // Open Page in the sheet waits for it to close: a cover can't
        // come up while the sheet is still going down.
        .sheet(item: $lookingUp, onDismiss: {
            guard let entry = openAfterLookUp else { return }
            openAfterLookUp = nil
            Task { await open(entry) }
        }) { entry in
            WordLookupSheet(entry: entry, openPage: entry.latest == nil ? nil : {
                openAfterLookUp = entry
                lookingUp = nil
            })
            // Look Up has its own ✕.
            .slideUpSheet(closeButton: false)
        }
        .sheet(item: $tagging) { entry in
            WordTagEditor(id: entry.id, words: words)
                .outsideTabMenu()
        }
        .alert(naming?.id == nil ? "New Playlist" : "Rename Playlist",
               isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $playlistName) // design-ok: a system alert field
                .accessibilityIdentifier("wordList.playlist.nameField")
            Button(naming?.id == nil ? "Create" : "Rename") { namePlaylist() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Tag", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName) // design-ok: a system alert field
                .accessibilityIdentifier("wordList.tag.renameField")
            Button("Rename") {
                guard let tag = renaming else { return }
                let old = words.list
                words.renameTag(tag, to: newName)
                model.offerUndo("Renamed \u{201C}\(tag.name)\u{201D}", as: "Rename Tag", while: { words.list }, redo: words.setList) { words.setList(old) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Renames the tag on every word.")
        }
        .sheet(item: $noting) { entry in
            NoteEditor(isNew: entry.note == nil, header: entry.text,
                       footer: "Notes stay in this app; they're searchable in Word List.",
                       identifier: "wordNote",
                       current: { words.entry(entry.id)?.note ?? "" },
                       write: { words.setNote($0, for: entry.id) })
                .outsideTabMenu()
        }
        .onDisappear { speaker?.stopSpeaking() }
    }

    private var organizes: Bool { featureAccess.isUnlocked(.studyOrganize) }
    private var makesPlaylists: Bool { featureAccess.isUnlocked(.studyPlaylists) }
    /// The open playlist, while it exists and the gate is open.
    private var openPlaylist: UUID? {
        guard makesPlaylists, let playlist, words.list.playlist(playlist) != nil else { return nil }
        return playlist
    }

    /// The rows: the list or Recent, searched, then (when organizing is
    /// open) narrowed to the picked tags and sorted.
    private var shownEntries: [WordListEntry] { entries(searched) }

    private func entries(_ query: String) -> [WordListEntry] {
        if showsRecent {
            let found = words.recent.filtered(nil, query: query)
            guard organizes, notSavedOnly else { return found }
            return found.filter { !words.list.contains($0.id) }.sorted { $0.timesSeen > $1.timesSeen }
        }
        var found = words.list.filtered(kind, query: query)
        if let open = openPlaylist {
            let kept = Set(found.map(\.id))
            found = words.list.entries(in: open).filter { kept.contains($0.id) }
        }
        guard organizes else { return found }
        // A playlist keeps its own order.
        let ordered = words.list.organized(found, tags: selectedTags, sort: openPlaylist == nil ? sort : .newest,
                                           lookups: words.lookups)
        return sortReversed && openPlaylist == nil ? ordered.reversed() : ordered
    }

    #if targetEnvironment(macCatalyst)
    // MARK: The Mac's table

    /// Recent's, a playlist's, and the menu's orders that no column has.
    private var isInOrderOfItsOwn: Bool { keepsOrder || ![.newest, .kana].contains(sort) }
    private var keepsOrder: Bool { showsRecent || openPlaylist != nil }

    private var place: MacTablePlace {
        let kept = MacTables.shared.place("words", first: .added, sortable: [.word, .reading, .meaning, .from, .added])
        guard isInOrderOfItsOwn else { return kept }
        return MacTablePlace(id: kept.id, sorted: nil, ascending: true, sortable: keepsOrder ? [] : kept.sortable) { column in
            sort = .newest
            MacTables.shared.sort("words", by: column, ascending: column.startsAscending)
        }
    }

    @ViewBuilder private var macPage: some View {
        if words.list.isEmpty, words.recent.isEmpty {
            MacEmptyPage(title: "No saved words yet",
                         message: "While reading, right-click a word and choose Look Up, then Save Word or Save Phrase.", image: "character.book.closed")
                .toolbar {
                    MacBarItem(isOff: macSearch?.showsAll == true) { pictureButton }
                    MacSearchItem(search: macSearch, width: macFieldWidth)
                }
        } else {
            let place = place
            let shown = shownEntries.sorted(by: place.sorted, ascending: place.ascending)
            let whole = macQuery.isEmpty ? shown.count : entries("").count
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.s) {
                            kindChipRow
                            if !showsRecent, !words.list.isEmpty {
                                if makesPlaylists { Divider().frame(height: Space.l); playlistRow }
                                if organizes { Divider().frame(height: Space.l); tagRow(words.list.allTags(lookups: words.lookups)) }
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, Space.s)
                    if showsRecent, !words.recent.isEmpty { recentHeader.padding(.bottom, Space.s) }
                    if let errorMessage { Text(errorMessage).foregroundStyle(.secondary).accessibilityIdentifier("wordList.error") }
                    if shown.isEmpty, !macQuery.isEmpty {
                        MacNoMatch(place: "Word List")
                    } else if shown.isEmpty {
                        Text(emptyKindMessage)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, Space.m)
                            .accessibilityIdentifier("wordList.noMatch")
                    } else {
                        MacTable(columns: [.word, .reading, .meaning, .from, showsRecent ? .arrived : .added], place: place, lines: TableLine.make(shown)) { macRow($0, $1) }
                    }
                }
            }
            .background {
                WithSelected(selection: selection) { ids in
                    Color.clear.accessibilityHidden(true).onChange(of: shown.count.formatted() + (macQuery.isEmpty ? "" : " of \(whole.formatted())") + (whole == 1 ? " word" : " words")
                        + (ids.isEmpty ? "" : ", \(ids.count.formatted()) selected"), initial: true) { _, text in macSeriesPage?.countText = text }
                }
            }
            .onDisappear { macSeriesPage?.countText = nil }
            .gesture(MacPress { at, keys in
                UIResponder.endTyping()
                if macSeriesPage?.isOnHeader(at) != true, !selection.frames.values.contains(where: { $0.contains(at) }), keys.isDisjoint(with: [.command, .shift]) { selection.clear() }
            })
            .background {
                MacPageKeys(step: { input, extending, view in
                    selection.move(input == UIKeyCommand.inputUpArrow || input == UIKeyCommand.inputLeftArrow ? .up : .down, extending: extending, in: view)
                }, read: {
                    let picked = shown.filter { selection.isSelected($0.id) }
                    lookingUp = picked.first { $0.id == selection.rules.lead } ?? picked.first
                }, clear: { if !(selection.isEmpty && MacSearch.endInFront()) { selection.clear() } },
                            selectAll: selection.selectAll, delete: { if !showsRecent { remove(shown.filter { selection.isSelected($0.id) }) } },
                            type: { letters, view in
                    guard let isNew = typed.type(letters, at: CACurrentMediaTime()) else { return }
                    selection.type(typed.text, isNew: isNew, titles: shown.map { ($0.id, $0.text) }, in: view)
                }, secondary: { at, isOnPage in
                    if isOnPage, macSeriesPage?.isCovered != true, macSeriesPage?.isOnHeader(at) != true, let id = selection.frames.first(where: { $0.value.contains(at) })?.key { selection.press(id, [], isSecondary: true) }
                }, hasCovers: { !shown.isEmpty && macSeriesPage?.isCovered != true }, turns: keyTurns)
                    .accessibilityHidden(true)
            }
            // What was selected before a search, back after it. Before the rows it
            // hides are let go of.
            .onChange(of: macQuery.isEmpty) {
                if $1 { Task { selection.box(beforeSearch, adding: []); selection.keepShown() } } else { beforeSearch = selection.selected }
            }
            .onChange(of: shown.map(\.id), initial: true) { _, ids in
                selection.blocks = { [.init(ids: ids, columns: 1)] }
                selection.keepShown()
            }
            .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }), document: exporting,
                          contentType: exportFormat == .tsv ? .tabSeparatedText : .commaSeparatedText,
                          defaultFilename: "\(AppName.written) Word List \(Date().formatted(.iso8601.year().month().day()))") { outcome in
                if case .failure(let error) = outcome { errorMessage = "Couldn't export: \(error.localizedDescription)" }
            }
            .onAppear {
                selection.topRoom = MacTableMetrics.header
                selection.tookKeys = { [$keyTurns] in $keyTurns.wrappedValue += 1 }
                selection.tookKeys()
            }
            .toolbar {
                MacBarItem(isOff: macSearch?.showsAll == true) {
                    pictureButton
                    if organizes, !showsRecent, openPlaylist == nil { macSortMenu }
                    if !shown.isEmpty {
                        WithSelected(selection: selection) { ids in
                            Menu {
                                ForEach(WordListExport.Format.allCases, id: \.self) { format in
                                    Button("Export as \(format.title)…") {
                                        exportFormat = format
                                        exporting = CSVDocument(text: WordListExport.table(ids.isEmpty ? shown : shown.filter { ids.contains($0.id) }, format: format))
                                    }
                                }
                            } label: {
                                Label("Export", panelImage: "square.and.arrow.up")
                            }
                            .help(ids.isEmpty ? "Export the words shown" : "Export the selected words")
                            .accessibilityIdentifier("wordList.export")
                        }
                    }
                }
                // After them: the bar's own would come first.
                MacSearchItem(search: macSearch, width: macFieldWidth)
            }
        }
    }

    @ViewBuilder private var pictureButton: some View {
        if featureAccess.isUnlocked(.cameraLookUp) {
            Button { choosesPicture = true } label: { Label("Add from Picture", panelImage: "photo.on.rectangle") }
                .help("Add from Picture…")
                .accessibilityIdentifier("wordList.addFromPicture")
        }
    }

    /// The headers' orders, and the ones without a column.
    private var macSortMenu: some View {
        let place = place
        let field: WordListSort? = isInOrderOfItsOwn ? sort : place.sorted == .reading ? .kana : place.sorted == .added ? .newest : nil
        let isReversed = isInOrderOfItsOwn ? sortReversed : place.ascending == (field == .newest)
        return SortControl(identifier: "wordList.sort", fields: WordListSort.allCases, title: \.title, selected: field,
                    order: field?.directionLabel(reversed: isReversed), ascending: isInOrderOfItsOwn ? sortReversed : place.ascending,
                    pick: { field in
                        sort = field
                        sortReversed = false
                        if field == .newest { MacTables.shared.sort("words", by: .added, ascending: false) }
                        if field == .kana { MacTables.shared.sort("words", by: .reading, ascending: true) }
                    }, flip: {
                        if isInOrderOfItsOwn { sortReversed.toggle() } else if let column = place.sorted { place.sort(column) }
                    })
    }

    private func macRow(_ entry: WordListEntry, _ columns: [(column: MacColumn, width: CGFloat)]) -> some View {
        let isSelected = selection.isSelected(entry.id), family = AppFont.family(forText: entry.language)
        return MacTableCells(columns: columns, height: MacTableMetrics.row, isSelected: isSelected) { column in
            switch column {
            case .word:
                Text(entry.text).font(AppFont.ui(.body, family: family))
                    .foregroundStyle(isSelected ? AppColor.onTintFill : Color.primary)
            case .reading: Text(entry.reading ?? "").font(AppFont.ui(.body, family: family))
            case .meaning: Text(entry.summary ?? "")
            case .from: Text(entry.latestPlace)
            case .added, .arrived: Text(day(entry))
            default: EmptyView()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.text)
        .accessibilityValue([entry.reading, entry.summary, entry.latestPlace, day(entry)].compactMap(\.self)
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("wordList.entry.\(entry.id)")
        .contextMenu {
            if selection.isSelected(entry.id), selection.selected.count > 1, !showsRecent {
                Button(role: .destructive) { remove(shownEntries.filter { selection.selected.contains($0.id) }) } label: {
                    Label("Remove \(selection.selected.count) Words\(openPlaylist == nil ? "" : " from Playlist")", panelImage: "trash")
                }
            } else {
                Button { lookingUp = entry } label: { Label("Look Up", panelImage: "character.book.closed") }
                menuItems(entry, recent: showsRecent).menuInk()
            }
        }
        .modifier(MacSelectable(selection: selection, id: entry.id, isRow: true, fill: AppColor.tintFill) { lookingUp = entry })
        .help(WordListRow(entry: entry).fullTextLines.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    /// Added, or in Recent looked up last.
    private func day(_ entry: WordListEntry) -> String { TableDay.text(showsRecent ? entry.updatedAt : entry.createdAt) }

    /// Saved once, with one Undo for all. In a playlist only out of it.
    private func remove(_ entries: [WordListEntry]) {
        guard !entries.isEmpty else { return }
        if let old = openPlaylist.flatMap(words.list.playlist) {
            words.change { list in entries.forEach { list.setEntry($0.id, in: old.id, false) } }
            return model.offerUndo("Removed \(entries.count == 1 ? "\u{201C}\(entries[0].text)\u{201D}" : "\(entries.count.formatted()) words") from the playlist", as: "Remove from Playlist", while: { words.list }, redo: words.setList) {
                words.change { $0.putBack(Set(entries.map(\.id)), in: old) }
            }
        }
        words.change { list in entries.forEach { list.remove($0.id) } }
        model.offerUndo(entries.count == 1 ? "Removed \u{201C}\(entries[0].text)\u{201D}" : "Removed \(entries.count.formatted()) words",
                        as: entries.count == 1 ? "Remove Word" : "Remove Words", while: { words.list }, redo: words.setList) { words.restore(entries) }
    }
    #endif

    /// Exports what the list shows now (kind, search, tags and sort).
    private func exportMenu(_ shown: [WordListEntry]) -> some View {
        Menu {
            ForEach(WordListExport.Format.allCases, id: \.self) { format in
                ShareLink(item: WordListFile(entries: shown, format: format),
                          preview: SharePreview(WordListFile.name(format))) {
                    Label("Export as \(format.title)", panelImage: "doc.text")
                }
                .accessibilityIdentifier("wordList.export.\(format.rawValue)")
            }
        } label: {
            searchIcon("Export", "square.and.arrow.up")
        }
        .disabled(shown.isEmpty)
        .accessibilityIdentifier("wordList.export")
    }

    private var sortMenu: some View {
        SortControl(identifier: "wordList.sort", fields: WordListSort.allCases, title: \.title, selected: sort,
                    order: sort.directionLabel(reversed: sortReversed), ascending: (sort == .kana) != sortReversed,
                    pick: { if $0 != sort { sort = $0; sortReversed = false } }, flip: { sortReversed.toggle() })
    }

    /// Sort and Export, beside the search field.
    private func searchIcon(_ title: String, _ image: String) -> some View {
        Label(title, panelImage: image)
            .labelStyle(.iconOnly)
            .imageScale(.large)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: Size.minTarget, height: Size.minTarget)
            .contentShape(Rectangle())
    }

    @ViewBuilder private var tagChips: some View {
        let tags = words.list.allTags(lookups: words.lookups)
        if !tags.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s) { tagRow(tags) }
                }
                .accessibilityIdentifier("wordList.tags")
                // The series' chip can sit past the edge.
                .onChange(of: ShortcutRouter.shared.collectionRequest, initial: true) { _, request in
                    if let tag = request?.wordTag { proxy.scrollTo(tag) }
                }
            }
        }
    }

    private func tagRow(_ tags: [WordTag]) -> some View {
        ForEach(tags) { tag in
            let on = selectedTags.contains(tag.key)
            Button(tag.name) {
                if on { selectedTags.remove(tag.key) } else { selectedTags.insert(tag.key) }
            }
            .chipStyle(selected: on)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityHint(tag.isAutomatic ? "Automatic tag" : "Your tag")
            .accessibilityIdentifier("wordList.tag.\(tag.key)")
            .contextMenu {
                Button {
                    newName = tag.name
                    renaming = tag
                } label: {
                    Label("Rename Tag", panelImage: "pencil")
                }
            }
        }
    }

    private var emptyKindMessage: String {
        if showsRecent {
            return LookupRecents.isOn ? "Words you look up while reading show here."
                : "Keep Recently Looked Up is off (Settings > \(Platform.isMac ? "Reader" : "Default Reader Settings") > All Readers > \(Platform.lookUpGroup))."
        }
        if openPlaylist != nil { return Platform.isMac ? "Nothing here yet. Right-click a word and choose Add to Playlist."
            : "Nothing here yet. Add words from a row\u{2019}s \u{22EF} menu > Add to Playlist." }
        return kind == .phrase ? "No saved phrases yet." : "No saved words yet."
    }

    /// How many words Recent holds, and Clear (with Undo).
    private var recentHeader: some View {
        HStack(spacing: Space.s) {
            Text(words.recent.entries.count == 1 ? "1 word" : "\(words.recent.entries.count) words")
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
            if organizes {
                Button("Not Saved Yet") { notSavedOnly.toggle() }
                    .chipStyle(selected: notSavedOnly)
                    .accessibilityAddTraits(notSavedOnly ? .isSelected : [])
                    .accessibilityIdentifier("wordList.recent.notSaved")
            }
            Spacer(minLength: 0)
            Button("Clear", role: .destructive) {
                let old = words.clearRecent()
                model.offerUndo("Cleared Recently Looked Up and Its Stats", as: "Clear Recently Looked Up", while: { words.recent }, redo: words.setRecent) { words.setRecent(old) }
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("wordList.recent.clear")
        }
    }

    // MARK: Playlists (gate studyPlaylists)

    /// The person's playlists: a tap opens one (again closes it), a long
    /// press renames or deletes it; New Playlist at the end.
    private var playlistChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) { playlistRow }
        }
        .accessibilityIdentifier("wordList.playlists")
    }

    @ViewBuilder private var playlistRow: some View {
        ForEach(words.list.playlists ?? []) { list in
            let on = openPlaylist == list.id
            Button(list.name) { playlist = on ? nil : list.id }
                .chipStyle(selected: on)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("wordList.playlist.\(list.name)")
                .contextMenu {
                    Button {
                        playlistName = list.name
                        naming = PlaylistNaming(id: list.id)
                    } label: {
                        Label("Rename Playlist", panelImage: "pencil")
                    }
                    Button(role: .destructive) {
                        let old = words.list
                        words.change { $0.removePlaylist(list.id) }
                        model.offerUndo("Deleted \u{201C}\(list.name)\u{201D}", as: "Delete Playlist", while: { words.list }, redo: words.setList) { words.setList(old) }
                    } label: {
                        Label("Delete Playlist", panelImage: "trash")
                    }
                }
        }
        Button {
            playlistName = ""
            naming = PlaylistNaming()
        } label: {
            Label("New Playlist", panelImage: "plus")
        }
        .chipStyle()
        .accessibilityIdentifier("wordList.playlist.new")
    }

    /// Creates (and opens, or adds the row's word to) a playlist, or renames one.
    private func namePlaylist() {
        guard let naming else { return }
        let name = String(playlistName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TextLimit.layerName.max))
        guard !name.isEmpty else { return }
        if let id = naming.id {
            let old = words.list
            words.change { $0.renamePlaylist(id, to: name) }
            model.offerUndo("Renamed \u{201C}\(name)\u{201D}", as: "Rename Playlist", while: { words.list }, redo: words.setList) { words.setList(old) }
            return
        }
        var made: UUID?
        words.change { list in
            let id = list.addPlaylist(name)
            if let entry = naming.entry { list.setEntry(entry, in: id, true) }
            made = id
        }
        if naming.entry == nil { playlist = made }
    }

    @ViewBuilder private func playlistItems(_ entry: WordListEntry) -> some View {
        Menu {
            ForEach(words.list.playlists ?? []) { list in
                let isIn = list.entryIDs.contains(entry.id)
                Button {
                    words.change { $0.setEntry(entry.id, in: list.id, !isIn) }
                    if isIn { model.offerUndo("Took \u{201C}\(entry.text)\u{201D} out of \(list.name)", as: "Remove from Playlist", while: { words.list }, redo: words.setList) { words.change { $0.putBack([entry.id], in: list) } } }
                } label: {
                    if isIn { Label(list.name, panelImage: "checkmark") } else { Text(list.name) }
                }
            }
            Button {
                playlistName = ""
                naming = PlaylistNaming(entry: entry.id)
            } label: {
                Label("New Playlist", panelImage: "plus")
            }
        } label: {
            Label("Add to Playlist", panelImage: "text.badge.plus")
        }
        if let open = openPlaylist {
            Button {
                words.change { $0.move(entry.id, in: open, by: -1) }
            } label: {
                Label("Move Up", panelImage: "arrow.up")
            }
            Button {
                words.change { $0.move(entry.id, in: open, by: 1) }
            } label: {
                Label("Move Down", panelImage: "arrow.down")
            }
        }
    }

    // MARK: Filter

    /// Scrolls only where the names don't fit (large text), so a swipe on
    /// it still turns Collection's pages.
    private var kindChips: some View {
        ViewThatFits(in: .horizontal) {
            kindChipRow
            ScrollView(.horizontal, showsIndicators: false) { kindChipRow }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wordList.kinds")
    }

    private var kindChipRow: some View {
        HStack(spacing: Space.s) {
            chip("All", nil)
            chip("Words", .word)
            chip("Phrases", .phrase)
            Button("Recent") { showsRecent = true }
                .chipStyle(selected: showsRecent)
                .accessibilityAddTraits(showsRecent ? .isSelected : [])
                .accessibilityIdentifier("wordList.kind.recent")
        }
    }

    private func chip(_ title: String, _ value: WordListEntry.Kind?) -> some View {
        let selected = !showsRecent && kind == value
        return Button(title) {
            kind = value
            showsRecent = false
        }
        .chipStyle(selected: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("wordList.kind.\(value?.rawValue ?? "all")")
    }

    // MARK: Rows

    /// A tap opens the word's card; a hold opens its menu. No ⋯ on every
    /// row (Look update, John 2026-12-07).
    private func row(_ entry: WordListEntry, recent: Bool) -> some View {
        Button {
            lookingUp = entry
        } label: {
            WordListRow(entry: entry, opening: opening == entry.id, countVerb: recent ? "looked up" : "seen")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .listRowButtonStyle()
        .accessibilityHint("Shows it in the dictionary")
        .accessibilityIdentifier("wordList.entry.\(entry.id)")
        .contextMenu {
            // The whole word, reading, meaning and source, which the
            // row can cut.
            FullTextSection(lines: WordListRow(entry: entry).fullTextLines)
            menuItems(entry, recent: recent)
        }
    }

    @ViewBuilder
    private func menuItems(_ entry: WordListEntry, recent: Bool) -> some View {
        if recent, !words.list.contains(entry.id) {
            Button {
                words.save(entry, at: entry.latest)
            } label: {
                Label("Save Word", panelImage: "character.book.closed")
            }
        }
        if entry.latest != nil {
            Button {
                Task { await open(entry) }
            } label: {
                Label("Open Page", panelImage: "book")
            }
        }
        if LookupSession.canSpeak(LookupVoices.language(of: entry)) {
            Button {
                speak(entry)
            } label: {
                Label("Speak", panelImage: speakingSymbol(entry))
            }
        }
        Button {
            UIPasteboard.general.string = entry.text
        } label: {
            Label("Copy Word", panelImage: "doc.on.doc")
        }
        if !recent, organizes {
            Menu {
                Picker("Status", selection: Binding(get: { entry.status ?? .new }, set: { status in
                    let old = words.list
                    words.setStatus(status, for: entry.id)
                    model.offerUndo("Marked \u{201C}\(entry.text)\u{201D} \(status.title)", as: "Mark as \(status.title)", while: { words.list }, redo: words.setList) { words.setList(old) }
                })) {
                    ForEach(WordStatus.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Status: \((entry.status ?? .new).title)", panelImage: "checklist")
            }
            Button {
                tagging = entry
            } label: {
                Label("Tags", panelImage: "tag")
            }
        }
        if !recent, makesPlaylists { playlistItems(entry) }
        if !recent, !Platform.isMac, featureAccess.isUnlocked(.studyAnki), let url = WordListExport.ankiURL(entry) {
            Button {
                openURL(url) { sent in
                    if sent {
                        words.markSentToAnki(entry.id)
                    } else {
                        errorMessage = "Send to Anki needs AnkiMobile on this device."
                    }
                }
            } label: {
                Label("Send to Anki", panelImage: "rectangle.stack")
            }
        }
        if !recent {
            Button {
                noting = entry
            } label: {
                Label(entry.note == nil ? "Add Note" : "Edit Note", panelImage: entry.note == nil ? "square.and.pencil" : "note.text")
            }
        }
        if let series = entry.latest?.series {
            Button {
                path.append(series)
            } label: {
                Label("Go to Series", panelImage: "books.vertical")
            }
        }
        if !recent {
            Divider()
            Button(role: .destructive) {
                words.remove(entry.id)
                model.offerUndo("Removed \u{201C}\(entry.text)\u{201D}", as: "Remove Word", while: { words.list }, redo: words.setList) { words.restore([entry]) }
            } label: {
                Label("Remove", panelImage: "trash")
            }
        }
    }

    private func speak(_ entry: WordListEntry) {
        let speaker = self.speaker ?? LookupSession(isGuest: model.isGuest)
        self.speaker = speaker
        // A Korean word is spoken as written: the voice knows how it sounds.
        let korean = entry.language == "ko"
        speaker.speak(korean ? entry.text : (entry.reading ?? entry.text), language: LookupVoices.language(of: entry), key: entry.id)
    }

    private func speakingSymbol(_ entry: WordListEntry) -> String {
        speaker?.speakerSymbol(entry.id) ?? "speaker.wave.2"
    }

    /// Loads the series' chapters, then opens the reader on the page the
    /// entry was last saved from (the way a bookmark opens).
    private func open(_ entry: WordListEntry) async {
        guard opening == nil, let seen = entry.latest else { return }
        opening = entry.id
        defer { opening = nil }
        do {
            let detail = try await model.seriesDetail(seen.series.ref)
            guard let chapter = detail.chapters.first(where: { $0.id == seen.chapterID }) else {
                errorMessage = "\(seen.chapterTitle.isEmpty ? "That chapter" : seen.chapterTitle) is no longer on the server."
                return
            }
            errorMessage = nil
            var series = seen.series
            series.libraryID = series.libraryID ?? detail.summary.libraryID
            reader = ReaderRoute(series: series, chapters: detail.chapters, start: chapter, startPage: seen.page,
                                 tags: detail.genres + (detail.tags ?? []))
            await model.didLoadSeriesDetail(detail)
        } catch {
            errorMessage = "Couldn't open \(seen.series.title): \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
        }
    }
}

/// One Word List row: the word and its reading, the first meaning (or a
/// phrase's translation), then where it was last seen.
struct WordListRow: View {
    let entry: WordListEntry
    var opening = false
    /// "seen 4 times" in the Word List, "looked up 4 times" in Recent.
    var countVerb = "seen"

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(entry.text)
                        .font(entry.kind == .word ? AppFont.ui(.title3, weight: .semibold, family: AppFont.family(forText: entry.language))
                              : AppFont.ui(.body, family: AppFont.family(forText: entry.language)))
                        .lineLimit(entry.kind == .word ? 1 : 3) // full-text: long-press menu
                    if let pitch = entry.pitch {
                        // The reading with its pitch lines, as on the Look Up card.
                        PitchAccentView(pitch: pitch, showsName: false)
                            .foregroundStyle(.secondary)
                    } else if let reading = entry.reading {
                        Text(reading)
                            .font(AppFont.ui(.subheadline, family: AppFont.family(forText: entry.language)))
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: long-press menu
                    }
                }
                // The meaning in the label colour, the source under it in
                // the secondary one (the Look's Word List frame).
                if let summary = entry.summary, !summary.isEmpty {
                    Text(summary)
                        .font(AppFont.ui(.subheadline))
                        .lineLimit(2) // full-text: long-press menu
                }
                if let source {
                    Text(source)
                        .font(AppFont.ui(.footnote))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: long-press menu
                }
                BookmarkNoteLine(note: entry.note ?? "")
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if opening { ProgressView() }
        }
        .padding(.vertical, Platform.isMac ? Space.s : Space.xs)
        .accessibilityElement(children: .combine)
    }

    /// Every line the row shows, whole, for its long-press menu.
    var fullTextLines: [String?] {
        [[entry.text, entry.reading].compactMap { $0 }.joined(separator: " "), entry.summary, source, entry.note]
    }

    /// "Series · Chapter 3 · p. 8 · seen 4 times".
    private var source: String? {
        guard let seen = entry.latest else { return nil }
        var parts = [seen.series.title]
        if !seen.chapterTitle.isEmpty { parts.append(seen.chapterTitle) }
        parts.append(seen.pageLabel)
        if entry.timesSeen > 1 { parts.append("\(countVerb) \(entry.timesSeen) times") }
        if let status = entry.status { parts.append(status.title) }
        return parts.joined(separator: " · ")
    }
}

/// A Word List entry's tags (gate studyOrganize): its automatic tags, each
/// with a switch to take it off or put it back, the person's own tags from
/// the whole list to add or remove, and a field for a new one. Applies as
/// it's changed; no Save.
struct WordTagEditor: View {
    let id: String
    let words: WordListModel
    @Environment(\.dismiss) private var dismiss
    @State private var newTag = ""

    var body: some View {
        NavigationStack {
            Form {
                if let entry = words.entry(id) {
                    let lookups = words.lookups(entry)
                    let removed = Set(entry.removedTags ?? [])
                    let automatic = WordList.automaticTagKeys(entry, lookups: lookups)
                    Section {
                        ForEach(automatic, id: \.self) { key in
                            Toggle(words.list.renamedTags?[key] ?? key, isOn: Binding(
                                get: { !removed.contains(key) },
                                set: { words.setTag(key, on: $0, automatic: true, for: id) }))
                            .accessibilityIdentifier("wordTags.auto.\(key)")
                        }
                    } header: {
                        SettingsHeader("Automatic")
                    } footer: {
                        SettingsFooter("From the word itself: series, JLPT level, word type, status, and Keeps coming up after 3 lookups.")
                    }
                    Section {
                        let own = Set(entry.tags ?? [])
                        ForEach(yourTags(entry), id: \.self) { key in
                            Toggle(words.list.renamedTags?[key] ?? key, isOn: Binding(
                                get: { own.contains(key) },
                                set: { words.setTag(key, on: $0, automatic: false, for: id) }))
                            .accessibilityIdentifier("wordTags.own.\(key)")
                        }
                        TextField("New Tag", text: $newTag)
                            .font(SettingsFieldFont.text)
                            .characterLimit(.layerName, text: $newTag)
                            .submitLabel(.done)
                            .onSubmit(addTag)
                            .accessibilityIdentifier("wordTags.new")
                    } header: {
                        SettingsHeader("Your Tags")
                    }
                }
            }
            .settingsPage(words.entry(id)?.text ?? "Tags", systemImage: "tag")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close", panelImage: "xmark")
                    }
                    .accessibilityIdentifier("wordTags.close")
                }
            }
        }
    }

    /// Every tag of the person's on the list, then this entry's.
    private func yourTags(_ entry: WordListEntry) -> [String] {
        let all = words.list.allTags(lookups: words.lookups).filter { !$0.isAutomatic }.map(\.key)
        return all + (entry.tags ?? []).filter { !all.contains($0) }
    }

    private func addTag() {
        let tag = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { return }
        words.setTag(tag, on: true, automatic: false, for: id)
        newTag = ""
    }
}

/// The shown Word List as a CSV or TSV file for the share sheet.
struct WordListFile: Transferable, Sendable {
    let entries: [WordListEntry]
    let format: WordListExport.Format

    static func name(_ format: WordListExport.Format) -> String { "Word List.\(format.rawValue)" }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { try $0.write() }
            .exportingCondition { $0.format == .csv }
        FileRepresentation(exportedContentType: .tabSeparatedText) { try $0.write() }
            .exportingCondition { $0.format == .tsv }
    }

    private func write() throws -> SentTransferredFile {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Self.name(format))
        try WordListExport.table(entries, format: format).write(to: url, atomically: true, encoding: .utf8)
        return SentTransferredFile(url)
    }
}

/// The playlist name alert: a new playlist (for a row's word, or opened
/// when made from the chip row) or a rename.
struct PlaylistNaming {
    var id: UUID?
    var entry: String?
}

#if targetEnvironment(macCatalyst)
/// What follows the whole selection, apart, so that the page isn't sorted again
/// at every step through it.
private struct WithSelected<Content: View>: View {
    let selection: MacSelection<String>
    @ViewBuilder let content: (Set<String>) -> Content

    var body: some View { content(selection.selected) }
}

/// Pictures with words in them, chosen or dropped on the page.
private struct MacPictures: ViewModifier {
    let isOn: Bool
    @Binding var chooses: Bool
    let action: MacPictureAction
    /// Without data for a file that can't be read: the picture's page says so.
    let use: (Data) -> Void

    func body(content: Content) -> some View {
        content
            .macPage(isOn ? action : nil)
            .onAppear { action.run = { [$chooses] in $chooses.wrappedValue = true } }
            .fileImporter(isPresented: $chooses, allowedContentTypes: [.image]) { result in
                guard let url = try? result.get() else { return }
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                use((try? Data(contentsOf: url)) ?? Data())
            }
            .onDrop(of: isOn ? [.image] : [], isTargeted: nil) { providers in
                guard let provider = providers.first else { return false }
                _ = provider.loadDataRepresentation(for: .image) { data, _ in
                    Task { @MainActor in use(data ?? Data()) }
                }
                return true
            }
    }
}
#endif
