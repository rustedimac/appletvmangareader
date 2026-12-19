import SwiftUI
import MangaCore

extension AppModel {
    /// Sets a bookmark's note for the active profile. Notes stay in the
    /// app (servers only keep the page or chapter); they travel with
    /// iCloud sync and backups as part of the bookmark.
    func setBookmarkNote(_ note: String, for bookmark: Bookmark) {
        let profile = activeProfile.id
        update { $0.setBookmarkNote(note, bookmarkID: bookmark.id, profile: profile) }
    }

    /// The active profile's current copy of a bookmark (its note may have
    /// changed since a list was drawn).
    func bookmark(id: String) -> Bookmark? {
        state.bookmarks(profile: activeProfile.id).first { $0.id == id }
    }
}

/// The bookmark being given a note, for `.sheet(item:)`.
struct BookmarkNoteTarget: Identifiable {
    let bookmark: Bookmark
    var id: String { bookmark.id }
}

extension View {
    /// Presents the note editor as a sheet on iPhone and iPad. Apple TV
    /// never edits notes (John, 2026-12-08): it only shows the ones written
    /// on iPhone or iPad, so nothing is presented there.
    @ViewBuilder func bookmarkNoteEditor(item: Binding<BookmarkNoteTarget?>) -> some View {
        #if os(tvOS)
        self
        #else
        sheet(item: item) { BookmarkNoteEditor(bookmark: $0.bookmark).outsideTabMenu() }
        #endif
    }
}

/// Whether this platform adds and edits bookmark notes. Apple TV shows
/// notes read-only (John, 2026-12-08): typing with the remote was clumsy,
/// the dictation button wiped the text, and a long note was cut off in its
/// field.
enum BookmarkNotes {
    static let canEdit = !Platform.isTV
}

#if !os(tvOS)
/// Adds or edits a bookmark's note (`NoteEditor`).
struct BookmarkNoteEditor: View {
    @Environment(AppModel.self) private var model
    let bookmark: Bookmark

    var body: some View {
        NoteEditor(isNew: bookmark.note.isEmpty, header: bookmark.series.title,
                   footer: "\(bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle) · \(bookmark.pageLabel). Notes stay in this app; they're searchable in Bookmarks.",
                   identifier: "bookmarkNote",
                   current: { model.bookmark(id: bookmark.id)?.note ?? bookmark.note },
                   write: { model.setBookmarkNote($0, for: bookmark) })
    }
}

/// Adds or edits a note (a bookmark's, a saved word's). What's typed
/// applies as it's typed (after a short pause, and again when the sheet
/// closes), so there is no Save button. At most `TextLimit.bookmarkNote`.
struct NoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    let header: String
    let footer: String
    /// Prefix of the field's and Close's accessibility identifiers.
    let identifier: String
    /// The note as saved now.
    let current: () -> String
    let write: (String) -> Void
    @State private var text = ""
    @State private var loaded = false
    @State private var pendingWrite: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Add a note", text: $text, axis: .vertical)
                        .lineLimit(3...8) // full-text: editable field, scrolls
                        .font(SettingsFieldFont.text)
                        .characterLimit(.bookmarkNote, text: $text, identifier: "\(identifier).field")
                        .accessibilityIdentifier("\(identifier).field")
                } header: {
                    SettingsHeader(header)
                } footer: {
                    SettingsFooter(footer)
                }
            }
            .settingsPage(isNew ? "Add Note" : "Edit Note", systemImage: "note.text")
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close", panelImage: "xmark")
                    }
                    .accessibilityIdentifier("\(identifier).close")
                }
            }
            #endif
        }
        .onChange(of: text) { _, _ in
            guard loaded else { return }
            pendingWrite?.cancel()
            pendingWrite = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                save()
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            text = current()
        }
        .onDisappear {
            pendingWrite?.cancel()
            save()
        }
    }

    private func save() {
        if text != current() { write(text) }
    }
}
#endif
        }
        .onChange(of: text) { _, _ in
            guard loaded else { return }
            pendingWrite?.cancel()
            pendingWrite = Task {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                write()
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            text = model.bookmark(id: bookmark.id)?.note ?? bookmark.note
        }
        .onDisappear {
            pendingWrite?.cancel()
            write()
        }
    }

    private func write() {
        if text != (model.bookmark(id: bookmark.id)?.note ?? "") { model.setBookmarkNote(text, for: bookmark) }
    }
}
#endif

/// The search box above a list of bookmarks: matches notes, chapter names,
/// series titles and page numbers (`Bookmark.matches`).
struct BookmarkSearchField: View {
    @Binding var query: String
    let identifier: String
    var prompt = "Search notes and chapters"

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(panelName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $query)
                .font(SettingsFieldFont.text)
                .characterLimit(.search, text: $query)
                .autocorrectionDisabled()
                .accessibilityIdentifier(identifier)
            #if os(iOS)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(panelName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
                .accessibilityIdentifier("\(identifier).clear")
            }
            #endif
        }
        #if os(iOS)
        .padding(.horizontal, Space.s)
        .frame(minHeight: Size.minTarget)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: Radius.small))
        #endif
    }
}

/// A bookmark's note under its row, two lines at most. On Apple TV, where
/// notes can't be opened in an editor, the focused row shows the whole note
/// (500 characters at most, about six lines), growing downward only.
struct BookmarkNoteLine: View {
    let note: String
    #if os(tvOS)
    @Environment(\.isFocused) private var isFocused
    #endif

    var body: some View {
        if !note.isEmpty {
            Text(note)
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .lineLimit(lineLimit) // full-text: Edit Note opens the whole note; Apple TV: whole while focused
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var lineLimit: Int? {
        #if os(tvOS)
        isFocused ? nil : 2
        #else
        2
        #endif
    }
}
