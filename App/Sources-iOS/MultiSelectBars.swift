import SwiftUI
import MangaCore

// While a selection is on (docs/IOS.md, "Selecting several"), the tab bar
// gives its place to an action bar at the bottom of the screen, the way
// Photos and Files do it: Download, Favorite, Add to List and More in a
// library; Download and More in a series' chapters. Every action works on
// the picked items and then ends the selection.

/// Tells the tab's bottom chrome to make way while `isActive` (the tab
/// root then hides the iPhone tab bar, `IOSMainTabs`; the iPad menu and On
/// Deck step aside), and ends the selection when the screen goes.
private struct SelectionChromeLink: ViewModifier {
    @Environment(\.selectionChrome) private var chrome
    /// The iPad menu's screens hide the system tab bar already; this
    /// keeps saying so when not selecting.
    @Environment(\.usesIPadTabMenu) private var usesIPadTabMenu
    let isActive: Bool
    let end: @MainActor () -> Void

    func body(content: Content) -> some View {
        content
            .toolbar(isActive || usesIPadTabMenu ? .hidden : .automatic, for: .tabBar)
            // No back button while selecting, which also turns off the
            // back swipe (on iOS 26, from anywhere on the page), so a
            // sideways slide picks items instead of going back. Done is
            // the way out (docs/CONTROLS.md, "Closing and going back").
            .navigationBarBackButtonHidden(isActive)
            .onChange(of: isActive, initial: true) { _, now in chrome?.isSelecting = now }
            .onDisappear {
                end()
                chrome?.isSelecting = false
            }
    }
}

/// A library's action bar: Download (a menu of how much), Favorite or
/// Unfavorite, Add to List, and More (Mark as Unread, Delete Downloads).
struct LibrarySelectionBar: ViewModifier {
    @Environment(AppModel.self) private var model
    let session: SelectionSession<SeriesSummary>
    /// New List… from Add to List.
    @State private var listPrompt: ListNamePrompt?
    @State private var confirmsUnread = false
    @State private var confirmsDelete = false
    /// The series an action works on, kept while its alert asks.
    @State private var pending: [SeriesSummary] = []
    @State private var failure: SelectionFailure?

    func body(content: Content) -> some View {
        content
            .toolbar {
                if session.isActive {
                    ToolbarItemGroup(placement: .bottomBar) { bar }
                }
            }
            .modifier(SelectionChromeLink(isActive: session.isActive) { session.end() })
            .listNamePrompt($listPrompt) { list in
                model.addSeries(pending, toList: list.id)
                session.end()
            }
            .confirmDestructive(pending.count == 1 ? "Mark 1 series as unread?" : "Mark \(pending.count.formatted()) series as unread?",
                                isPresented: $confirmsUnread, action: "Mark as Unread",
                                actionID: "select.unread.confirm",
                                message: "Every chapter shows as unread and your place in each series is cleared.") {
                markUnread(pending)
            }
            .confirmDestructive(deleteTitle, isPresented: $confirmsDelete, action: "Delete Downloads",
                                actionID: "select.deleteDownloads.confirm",
                                message: "They can be downloaded again.") {
                for series in pending { model.downloads?.deleteAll(of: series.ref) }
                session.end()
            }
            .selectionFailureAlert($failure)
    }

    @ViewBuilder
    private var bar: some View {
        let picked = session.selectedItems
        let none = picked.isEmpty
        if let downloads = model.downloads, downloads.canDownload {
            Menu {
                ForEach(DownloadChoice.menu, id: \.self) { choice in
                    Button {
                        download(choice, picked)
                    } label: {
                        Label(choice.title, panelImage: "arrow.down.circle")
                    }
                    .accessibilityIdentifier("select.download.\(choice.selectionIdentifier)")
                }
            } label: {
                Label("Download", panelImage: "arrow.down.circle")
            }
            .disabled(none)
            .accessibilityIdentifier("select.download")
            Spacer()
        }
        // Unfavorite only when every picked series is a favorite already.
        let unfavorites = !none && picked.allSatisfy { model.isFavorite($0.ref) }
        Button {
            model.setFavorites(picked, !unfavorites)
            session.end()
        } label: {
            Label(unfavorites ? "Unfavorite" : "Favorite", panelImage: unfavorites ? "heart.slash" : "heart")
        }
        .disabled(none)
        .accessibilityIdentifier("select.favorite")
        Spacer()
        Menu {
            ForEach(model.readingLists.filter { !$0.isSmart }) { list in
                Button(list.name) {
                    model.addSeries(picked, toList: list.id)
                    session.end()
                }
                .accessibilityIdentifier("select.list.\(list.name)")
            }
            Button {
                pending = picked
                listPrompt = .new(adding: nil)
            } label: {
                Label("New List…", panelImage: "plus")
            }
            .accessibilityIdentifier("select.list.new")
        } label: {
            Label("Add to List", panelImage: "text.badge.plus")
        }
        .disabled(none)
        .accessibilityIdentifier("select.addToList")
        Spacer()
        Menu {
            Button {
                pending = picked
                confirmsUnread = true
            } label: {
                Label("Mark as Unread", panelImage: "circle")
            }
            .accessibilityIdentifier("select.unread")
            if let downloads = model.downloads, picked.contains(where: { !downloads.entries(of: $0.ref).isEmpty }) {
                Button(role: .destructive) {
                    pending = picked
                    confirmsDelete = true
                } label: {
                    Label("Delete Downloads", panelImage: "trash")
                }
                .accessibilityIdentifier("select.deleteDownloads")
            }
        } label: {
            Label("More", panelImage: "ellipsis")
        }
        .disabled(none)
        .accessibilityIdentifier("select.more")
    }

    private var deleteTitle: String {
        let n = pending.reduce(0) { $0 + (model.downloads?.entries(of: $1.ref).count ?? 0) }
        return n == 1 ? "Delete 1 downloaded chapter?" : "Delete \(n) downloaded chapters?"
    }

    /// Queues `choice` of each series; a series whose page won't load is
    /// reported once the rest are queued.
    private func download(_ choice: DownloadChoice, _ picked: [SeriesSummary]) {
        session.end()
        let profile = model.activeProfile.id
        Task {
            var failed: [String] = []
            var reason: String?
            for series in picked {
                // Someone else is reading now: the rest would be changed for them.
                guard model.activeProfile.id == profile else { return }
                do {
                    try await model.download(choice, of: series.ref)
                } catch {
                    failed.append(series.title)
                    reason = reason ?? SelectionFailure.text(error)
                }
            }
            if !failed.isEmpty {
                failure = SelectionFailure(title: "Couldn't download \(SelectionFailure.names(failed))", message: reason ?? "")
            }
        }
    }

    private func markUnread(_ picked: [SeriesSummary]) {
        session.end()
        let profile = model.activeProfile.id
        Task {
            var failed: [String] = []
            var reason: String?
            for series in picked {
                // Someone else is reading now: the rest would be changed for them.
                guard model.activeProfile.id == profile else { return }
                do {
                    try await model.markSeriesUnread(series.ref)
                } catch {
                    failed.append(series.title)
                    reason = reason ?? SelectionFailure.text(error)
                }
            }
            if !failed.isEmpty {
                failure = SelectionFailure(title: "Couldn't mark \(SelectionFailure.names(failed)) as unread", message: reason ?? "")
            }
        }
    }
}

#if targetEnvironment(macCatalyst)
extension EnvironmentValues {
    /// While chapters are being selected: a right-click on one of them.
    @Entry var pickedChaptersMenu: (() -> AnyView)?
}
#endif

/// A series page's action bar: Download, and More (Mark as Read, Mark as
/// Unread, Delete Downloads). The page does the marking, so it keeps its
/// Undo.
struct ChapterSelectionBar: ViewModifier {
    @Environment(AppModel.self) private var model
    let session: SelectionSession<Chapter>
    /// Nil until the page has loaded.
    let detail: SeriesDetail?
    /// Off while the page shows its saved copy: nothing new downloads.
    let isOffline: Bool
    /// False for a series in Books: its books are already on the device.
    var offersDownload: Bool = true
    let mark: @MainActor ([Chapter], _ read: Bool) -> Void
    @State private var confirmsDelete = false
    @State private var pending: [Chapter] = []

    func body(content: Content) -> some View {
        content
            #if targetEnvironment(macCatalyst)
            .environment(\.pickedChaptersMenu, session.isActive ? { AnyView(Group { download(session.selectedItems); marks(session.selectedItems) }) } : nil)
            #endif
            .toolbar {
                if session.isActive {
                    ToolbarItemGroup(placement: .bottomBar) { bar }
                }
            }
            .modifier(SelectionChromeLink(isActive: session.isActive) { session.end() })
            .confirmDestructive(pending.count == 1 ? "Delete 1 downloaded chapter?" : "Delete \(pending.count) downloaded chapters?",
                                isPresented: $confirmsDelete, action: "Delete Downloads",
                                actionID: "select.deleteDownloads.confirm",
                                message: "They can be downloaded again.") {
                model.downloads?.delete(pending)
                session.end()
            }
    }

    @ViewBuilder
    private var bar: some View {
        let picked = session.selectedItems
        let none = picked.isEmpty
        download(picked)
        Spacer()
        Menu {
            marks(picked)
        } label: {
            Label("More", panelImage: "ellipsis")
        }
        .disabled(none)
        .accessibilityIdentifier("select.more")
    }

    @ViewBuilder private func download(_ picked: [Chapter]) -> some View {
        if let downloads = model.downloads, downloads.canDownload, offersDownload {
            Button {
                if let detail { downloads.download(picked, of: detail) }
                session.end()
            } label: {
                Label("Download", panelImage: "arrow.down.circle")
            }
            // Nothing to do when every picked chapter is on the device or queued.
            .disabled(picked.isEmpty || isOffline || detail == nil || picked.allSatisfy { downloads.rowState(for: $0).isOnDevice })
            .accessibilityIdentifier("select.download")
        }
    }

    @ViewBuilder private func marks(_ picked: [Chapter]) -> some View {
        Button {
            mark(picked, true)
            session.end()
        } label: {
            Label("Mark as Read", panelImage: "checkmark.circle")
        }
        .disabled(picked.allSatisfy(\.isRead))
        .accessibilityIdentifier("select.read")
        Button {
            mark(picked, false)
            session.end()
        } label: {
            Label("Mark as Unread", panelImage: "circle")
        }
        .disabled(picked.allSatisfy { !$0.isRead && $0.lastPageRead == 0 })
        .accessibilityIdentifier("select.unread")
        if let downloads = model.downloads {
            let onDevice = picked.filter { downloads.rowState(for: $0).isOnDevice }
            if !onDevice.isEmpty {
                Button(role: .destructive) {
                    pending = onDevice
                    confirmsDelete = true
                } label: {
                    Label("Delete Downloads", panelImage: "trash")
                }
                .accessibilityIdentifier("select.deleteDownloads")
            }
        }
    }
}

/// What a selection action couldn't do, for its alert.
struct SelectionFailure: Equatable {
    let title: String
    let message: String

    static func text(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    /// "Blue Lock", "Blue Lock and 2 more".
    static func names(_ titles: [String]) -> String {
        guard let first = titles.first else { return "" }
        return titles.count == 1 ? "\u{201C}\(first)\u{201D}" : "\u{201C}\(first)\u{201D} and \(titles.count - 1) more"
    }
}

extension View {
    func selectionFailureAlert(_ failure: Binding<SelectionFailure?>) -> some View {
        alert(failure.wrappedValue?.title ?? "",
              isPresented: Binding(get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure.wrappedValue?.message ?? "")
        }
    }
}

extension DownloadChoice {
    /// The end of a selection Download menu item's identifier.
    var selectionIdentifier: String {
        switch self {
        case .all: return "all"
        case .unread: return "unread"
        case .nextUnread(let n): return "next\(n)"
        }
    }
}

extension AppModel {
    /// Favorites or unfavorites many series at once. Unfavoriting offers
    /// one Undo for all of them, as `toggleFavorite` does for one.
    func setFavorites(_ series: [SeriesSummary], _ favorite: Bool) {
        let profile = activeProfile.id
        let changing = series.filter { isFavorite($0.ref) != favorite }
        guard !changing.isEmpty else { return }
        let refs = Set(changing.map(\.ref))
        let old = state.favorites(profile: profile).filter { refs.contains($0.series.ref) }
        update { state in
            for item in changing { state.setFavorite(item, favorite, profile: profile) }
        }
        Haptics.stateChanged()
        if !favorite, !old.isEmpty {
            let text = old.count == 1 ? "Removed from Favorites" : "Removed \(old.count) from Favorites"
            offerUndo(text, as: "Remove from Favorites",
                      while: { [weak self] in old.map { self?.state.isFavorite($0.series.ref, profile: profile) } },
                      redo: { [weak self] _ in self?.setFavorites(changing, false) }) { [weak self] in
                self?.update { state in
                    for item in old { state.restoreFavorite(item, profile: profile) }
                }
                if let self { Task { await self.checkFavoritesForNewChapters() } }
            }
        }
        // New favorites record their chapters now (when they auto-download),
        // so the next ones download; old ones forget them.
        if favorite {
            offerAutoDownloadIfDue()
            Task { await checkFavoritesForNewChapters() }
        } else {
            for item in changing { forgetAutoDownload(item.ref) }
        }
        NewChaptersRefresh.schedule(model: self)
    }

    /// Adds the series a list doesn't hold yet. Never removes any.
    func addSeries(_ series: [SeriesSummary], toList id: UUID, offersFavorites: Bool = true) {
        let profile = activeProfile.id
        guard let list = readingList(id) else { return }
        let adding = series.filter { !list.contains($0.ref) }
        guard !adding.isEmpty else { return }
        update { state in
            for item in adding { state.setSeries(item, inReadingList: id, true, profile: profile) }
        }
        Haptics.stateChanged()
        if offersFavorites { offerFavoritesIfDue(adding) }
    }

    /// Queues `choice` of a series from its page, as the series page's own
    /// Download menu does.
    func download(_ choice: DownloadChoice, of ref: SeriesRef) async throws {
        guard let downloads, downloads.canDownload else { return }
        let detail = try await seriesDetail(ref)
        downloads.download(choice, of: detail)
    }
}
