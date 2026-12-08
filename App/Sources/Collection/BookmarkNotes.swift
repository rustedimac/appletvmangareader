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
    /// Presents the note editor: a sheet on iPhone and iPad, full screen on
    /// Apple TV, where a sheet is too narrow for the settings page's icon
    /// and form columns (the field came out 0 pt wide and couldn't type).
    func bookmarkNoteEditor(item: Binding<BookmarkNoteTarget?>) -> some View {
        #if os(tvOS)
        fullScreenCover(item: item) { target in
            // Opaque, so the list or the reader options don't show through.
            BookmarkNoteEditor(bookmark: target.bookmark)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
        }
        #else
        sheet(item: item) { BookmarkNoteEditor(bookmark: $0.bookmark).outsideTabMenu() }
        #endif
    }
}

/// Adds or edits a bookmark's note. What's typed applies as it's typed
/// (after a short pause, and again when the sheet closes), so there is no
/// Save button.
struct BookmarkNoteEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let bookmark: Bookmark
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
                        .characterLimit(.bookmarkNote, text: $text, identifier: "bookmarkNote.field")
                        .accessibilityIdentifier("bookmarkNote.field")
                } header: {
                    SettingsHeader(bookmark.series.title)
                } footer: {
                    SettingsFooter("\(bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle) · \(bookmark.pageLabel). Notes stay in this app; they're searchable in Bookmarks.")
                }
            }
            .settingsPage(bookmark.note.isEmpty ? "Add Note" : "Edit Note", systemImage: "note.text")
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close", systemImage: "xmark")
                    }
                    .accessibilityIdentifier("bookmarkNote.close")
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

/// The search box above a list of bookmarks: matches notes, chapter names,
/// series titles and page numbers (`Bookmark.matches`).
struct BookmarkSearchField: View {
    @Binding var query: String
    let identifier: String
    var prompt = "Search notes and chapters"

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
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
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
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

/// A bookmark's note under its row, two lines at most.
struct BookmarkNoteLine: View {
    let note: String

    var body: some View {
        if !note.isEmpty {
            Text(note)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2) // full-text: Edit Note (long-press menu) opens the whole note
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
