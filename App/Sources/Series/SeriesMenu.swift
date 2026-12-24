import SwiftUI
import MangaCore

// The one long-press menu for a series (John, 2026-12-20: "really need to
// keep the consistencies among context menus"). Every place a series can be
// held (Home rows and cards, Library grid and list, Collection, Search, See
// All, History, the On Deck bar) uses `.seriesMenu(...)`, in this order:
//
// 1. The whole title and lines, with Copy (`FullTextSection`, iPhone/iPad).
// 2. Select, where the page can select.
// 3. The place's own items (`extras`: Remove from Continue Reading, Remove
//    from Pick Up Again, Go to Series, Remove from History, ...).
// 4. Favorite, Add to List (and Move, Remove from List on a list's page).
// 5. Mark New Chapters as Read (a favorite with some, Collection >
//    Updates), Mark Series as Read, Mark Series as Unread: at once with Undo on
//    iPhone and iPad; Apple TV asks first (docs/CONTROLS.md).
// 6. Download (iPhone/iPad, not for guests): Next 5 Unread, Next 10 Unread,
//    Unread Chapters, All Chapters, then Delete Downloads, which is only
//    enabled once the series has downloaded chapters.
//
// `tools/check_series_menu.py` fails when a series menu is built anywhere
// else. Chapter menus stay separate (no whole-series marks there).

extension View {
    /// Adds the shared series long-press menu (see the top of this file).
    /// `title` is the menu's title lines (empty parts are left out);
    /// `listPrompt` hosts New List… elsewhere when this view can't (On Deck).
    func seriesMenu<Extras: View>(_ series: SeriesSummary, title: [String?], select: (() -> Void)? = nil,
                                  listPrompt: Binding<ListNamePrompt?>? = nil,
                                  @ViewBuilder extras: () -> Extras = { EmptyView() }) -> some View {
        modifier(SeriesMenu(series: series, title: title, select: select, externalPrompt: listPrompt,
                            extras: extras()))
    }
}

private struct SeriesMenu<Extras: View>: ViewModifier {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary
    let title: [String?]
    let select: (() -> Void)?
    let externalPrompt: Binding<ListNamePrompt?>?
    let extras: Extras
    @State private var ownPrompt: ListNamePrompt?
    /// Apple TV: the whole-series mark waiting for OK.
    @State private var confirmsMark: Bool?
    @State private var confirmsMarkNew = false
    @State private var confirmsDelete = false
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .contextMenu { items }
            .modifier(OwnPrompt(prompt: $ownPrompt, hosts: externalPrompt == nil))
            // An alert like the series page's own bulk marks (Apple TV only).
            .alert(confirmsMark == true ? "Mark the whole series as read?" : "Mark the whole series as unread?",
                   isPresented: Binding(get: { confirmsMark != nil }, set: { if !$0 { confirmsMark = nil } }),
                   presenting: confirmsMark) { read in
                Button(read ? "Mark as Read" : "Mark as Unread", role: .destructive) { mark(read: read) }
                    .accessibilityIdentifier("poster.menu.markConfirm")
                Button("Cancel", role: .cancel) {}
            } message: { read in
                Text(read ? "Every chapter shows as read."
                     : "Every chapter shows as unread and your place in the series is cleared.")
            }
            .confirmDestructive("Mark the new chapters as read?", isPresented: $confirmsMarkNew, action: "Mark as Read",
                                actionID: "poster.menu.markNewConfirm") { markNew() }
            .confirmDestructive(deleteTitle, isPresented: $confirmsDelete, action: "Delete Downloads",
                                actionID: "poster.menu.deleteDownloads.confirm", message: "They can be downloaded again.") {
                #if os(iOS)
                model.downloads?.deleteAll(of: series.ref)
                #endif
            }
            .alert("Something went wrong", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
    }

    @ViewBuilder
    private var items: some View {
        FullTextSection(lines: title)
        if let select {
            SelectMenuItem(identifier: "poster.menu.select", select: select)
        }
        extras
        CollectionMenuItems(series: series, prompt: externalPrompt ?? $ownPrompt)
        if newChapters != nil {
            Button {
                if Platform.isTV { confirmsMarkNew = true } else { markNew() }
            } label: {
                Label("Mark New Chapters as Read", panelImage: "checkmark.circle")
            }
            .accessibilityIdentifier("poster.menu.newRead")
        }
        Button {
            ask(read: true)
        } label: {
            Label("Mark Series as Read", panelImage: "checkmark.circle")
        }
        .accessibilityIdentifier("poster.menu.seriesRead")
        Button {
            ask(read: false)
        } label: {
            Label("Mark Series as Unread", panelImage: "circle")
        }
        .accessibilityIdentifier("poster.menu.seriesUnread")
        #if os(iOS)
        if let downloads = model.downloads, downloads.canDownload {
            let offline = downloads.isShowingSavedCopy(series.ref)
            Menu {
                ForEach(DownloadChoice.menu, id: \.self) { choice in
                    Button {
                        run { try await model.download(choice, of: series.ref) }
                    } label: {
                        Label(choice.title, panelImage: "arrow.down.circle")
                    }
                    .disabled(offline)
                    .accessibilityIdentifier("poster.menu.download.\(choice.selectionIdentifier)")
                }
                Divider()
                Button(role: .destructive) {
                    confirmsDelete = true
                } label: {
                    Label("Delete Downloads", panelImage: "trash")
                }
                .disabled(downloads.entries(of: series.ref).isEmpty)
                .accessibilityIdentifier("poster.menu.deleteDownloads")
            } label: {
                Label("Download", panelImage: "arrow.down.circle")
            }
            .accessibilityIdentifier("poster.menu.download")
        }
        #endif
    }

    private var deleteTitle: String {
        #if os(iOS)
        let n = model.downloads?.entries(of: series.ref).count ?? 0
        return n == 1 ? "Delete 1 downloaded chapter?" : "Delete \(n) downloaded chapters?"
        #else
        return ""
        #endif
    }

    private var newChapters: FavoriteUpdate? {
        model.isGuest ? nil : model.state.favoriteUpdate(of: series.ref, profile: model.activeProfile.id)
    }

    private func markNew() {
        guard let newChapters else { return }
        run { try await model.markNewChaptersRead([newChapters]) }
    }

    private func ask(read: Bool) {
        if Platform.isTV { confirmsMark = read } else { mark(read: read) }
    }

    private func mark(read: Bool) {
        run { try await model.markWholeSeries(series, read: read) }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                failure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

/// Hosts New List…'s prompt here unless the caller hosts it.
private struct OwnPrompt: ViewModifier {
    @Binding var prompt: ListNamePrompt?
    let hosts: Bool

    func body(content: Content) -> some View {
        if hosts { content.listNamePrompt($prompt) } else { content }
    }
}

extension AppModel {
    /// Mark Series as Read or Unread from a menu with no chapter list at
    /// hand: loads the series, marks every chapter, and offers Undo on
    /// iPhone and iPad, which puts the read marks and place back exactly.
    func markWholeSeries(_ series: SeriesSummary, read: Bool) async throws {
        let ref = series.ref
        let profile = activeProfile.id
        let detail: SeriesDetail
        do {
            detail = try await seriesDetail(ref)
        } catch where !read && activeProfile.id == profile && ProgressSync.waits(after: error) {
            // Queued without the chapters, which Undo would need.
            return try await markSeriesUnread(ref)
        }
        let changed = read ? detail.chapters.filter { !$0.isRead }
            : detail.chapters.filter { $0.isRead || $0.lastPageRead > 0 }
        guard !changed.isEmpty else { return }
        let libraryID = series.libraryID ?? detail.summary.libraryID
        let snapshot = progressSnapshot(ref)
        // Marked on this device first: Undo is offered even when only the
        // server call fails.
        var serverError: Error?
        do {
            if read { try await markRead(changed, in: ref, libraryID: libraryID) } else { try await markSeriesUnread(ref) }
        } catch {
            serverError = error
        }
        // Someone else is reading now: the notice would show to them.
        guard activeProfile.id == snapshot.profile else { return }
        offerUndo(read ? "Marked the series read" : "Marked the series unread") { [weak self] in
            Task { await self?.restoreReadState(snapshot, chapters: changed, libraryID: libraryID) }
        }
        if let serverError { throw serverError }
    }
}
