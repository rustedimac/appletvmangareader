import SwiftUI
import MangaCore

/// Collection > Word List (단어장, docs/WORD_LIST.md): words and phrases
/// saved from Look Up, newest first. All / Words / Phrases chips and a
/// search box narrow it; a row opens its dictionary card in Look Up
/// (`WordLookupSheet`), and its ⋯ menu offers Open Page, Speak, Copy, Add
/// Note, Go to Series and Remove.
/// Lives inside `CollectionView`'s scroll view and navigation stack.
struct WordListSection: View {
    @Environment(AppModel.self) private var model
    @Binding var path: NavigationPath
    @State private var words = WordListModel.shared
    @State private var kind: WordListEntry.Kind?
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

    var body: some View {
        Group {
            if words.list.isEmpty {
                BrowseMessage(title: "No saved words yet",
                              message: "While reading, hold a finger on Japanese text to look it up, then tap Save Word or Save Phrase.",
                              systemImage: "character.book.closed")
            } else {
                let shown = words.list.filtered(kind, query: query)
                LazyVStack(alignment: .leading, spacing: Space.l) {
                    BookmarkSearchField(query: $query, identifier: "wordList.search",
                                        prompt: "Search words, meanings and series")
                    kindChips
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
                                row(entry)
                                    .cardRow(first: entry.id == shown.first?.id, last: entry.id == shown.last?.id)
                            }
                        }
                        .accessibilityIdentifier("wordList.rows")
                    }
                }
                // On the screen margin line with the section tabs, like Bookmarks.
                .padding(.vertical, Space.l)
            }
        }
        .task(id: model.activeProfile.id) { words.bind(model) }
        .fullScreenCover(item: $reader) { ReaderHost(route: $0) }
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
            .slideUpSheet()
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

    private var emptyKindMessage: String {
        kind == .phrase ? "No saved phrases yet." : "No saved words yet."
    }

    // MARK: Filter

    private var kindChips: some View {
        HStack(spacing: Space.s) {
            chip("All", nil)
            chip("Words", .word)
            chip("Phrases", .phrase)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wordList.kinds")
    }

    private func chip(_ title: String, _ value: WordListEntry.Kind?) -> some View {
        Button(title) { kind = value }
            .chipStyle(selected: kind == value)
            .accessibilityAddTraits(kind == value ? .isSelected : [])
            .accessibilityIdentifier("wordList.kind.\(value?.rawValue ?? "all")")
    }

    // MARK: Rows

    private func row(_ entry: WordListEntry) -> some View {
        HStack(alignment: .center, spacing: Space.s) {
            Button {
                lookingUp = entry
            } label: {
                WordListRow(entry: entry, opening: opening == entry.id)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .listRowButtonStyle()
            .accessibilityHint("Shows it in the dictionary")
            .accessibilityIdentifier("wordList.entry.\(entry.id)")
            .contextMenu {
                // The whole word, reading, meaning and source, which the
                // row can cut.
                FullTextSection(lines: WordListRow(entry: entry).fullTextLines)
                menuItems(entry)
            }
            Menu {
                menuItems(entry)
            } label: {
                Image(panelName: "ellipsis")
                    .frame(minWidth: Size.minTarget, minHeight: Size.minTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("wordList.menu.\(entry.id)")
        }
    }

    @ViewBuilder
    private func menuItems(_ entry: WordListEntry) -> some View {
        if entry.latest != nil {
            Button {
                Task { await open(entry) }
            } label: {
                Label("Open Page", panelImage: "book")
            }
        }
        if LookupSession.canSpeak {
            Button {
                speak(entry)
            } label: {
                Label("Speak", panelImage: speakingSymbol(entry))
            }
        }
        Button {
            UIPasteboard.general.string = entry.text
        } label: {
            Label("Copy", panelImage: "doc.on.doc")
        }
        Button {
            noting = entry
        } label: {
            Label(entry.note == nil ? "Add Note" : "Edit Note", panelImage: entry.note == nil ? "square.and.pencil" : "note.text")
        }
        if let series = entry.latest?.series {
            Button {
                path.append(series)
            } label: {
                Label("Go to Series", panelImage: "books.vertical")
            }
        }
        Divider()
        Button(role: .destructive) {
            words.remove(entry.id)
            model.offerUndo("Removed \u{201C}\(entry.text)\u{201D}") { words.restore(entry) }
        } label: {
            Label("Remove", panelImage: "trash")
        }
    }

    private func speak(_ entry: WordListEntry) {
        let speaker = self.speaker ?? LookupSession(isGuest: model.isGuest)
        self.speaker = speaker
        speaker.speak(entry.reading ?? entry.text, key: entry.id)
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
            reader = ReaderRoute(series: series, chapters: detail.chapters, start: chapter, startPage: seen.page)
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

    var body: some View {
        HStack(alignment: .center, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(entry.text)
                        .font(entry.kind == .word ? AppFont.ui(.title3, weight: .semibold) : AppFont.ui(.body))
                        .lineLimit(entry.kind == .word ? 1 : 3) // full-text: long-press menu
                    if let pitch = entry.pitch {
                        // The reading with its pitch lines, as on the Look Up card.
                        PitchAccentView(pitch: pitch, showsName: false)
                            .foregroundStyle(.secondary)
                    } else if let reading = entry.reading {
                        Text(reading)
                            .font(AppFont.ui(.subheadline))
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: long-press menu
                    }
                }
                if let summary = entry.summary, !summary.isEmpty {
                    Text(summary)
                        .font(AppFont.ui(.subheadline))
                        .foregroundStyle(.secondary)
                        .lineLimit(2) // full-text: long-press menu
                }
                if let source {
                    Text(source)
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1) // full-text: long-press menu
                }
                BookmarkNoteLine(note: entry.note ?? "")
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if opening { ProgressView() }
        }
        .padding(.vertical, Space.xs)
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
        if entry.timesSeen > 1 { parts.append("seen \(entry.timesSeen) times") }
        return parts.joined(separator: " · ")
    }
}
