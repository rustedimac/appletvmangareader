import Foundation
import MangaCore

/// Bookmarks and Favorites sorting for the active profile.
///
/// Bookmarks are always saved locally. When the profile syncs to the
/// series' server (`syncsProgress(to:)`) and the client supports it
/// (`BookmarkSyncing`), they are also written to the server and merged
/// back from it: Kavita keeps page bookmarks per Kavita user, Suwayomi
/// bookmarks whole chapters.
extension AppModel {
    // MARK: Bookmarks

    /// Every bookmark of the active profile, newest first.
    var bookmarks: [Bookmark] { state.bookmarks(profile: activeProfile.id) }

    func bookmarks(for ref: SeriesRef) -> [Bookmark] {
        state.bookmarks(for: ref, profile: activeProfile.id)
    }

    func isBookmarked(_ ref: SeriesRef, chapterID: String, page: Int) -> Bool {
        state.isBookmarked(ref, chapterID: chapterID, page: page, profile: activeProfile.id)
    }

    func addBookmark(series: SeriesSummary, chapter: Chapter, page: Int) {
        let bookmark = Bookmark(series: series, chapter: chapter, page: page)
        let profile = activeProfile.id
        guard !isBookmarked(series.ref, chapterID: chapter.id, page: page) else { return }
        let existing = bookmarks(for: series.ref)
        update { $0.setBookmark(bookmark, true, profile: profile) }
        guard let client = bookmarkClient(for: series.ref) else { return }
        guard BookmarkSync.shouldSendAddition(of: bookmark, existing: existing, granularity: client.bookmarkGranularity) else {
            update { $0.markBookmarksUploaded([bookmark.id], profile: profile) }
            return
        }
        Task {
            do {
                try await client.setBookmark(true, bookmark)
                update { $0.markBookmarksUploaded([bookmark.id], profile: profile) }
            } catch {
                // Stays marked for upload; the next sync retries it.
            }
        }
    }

    /// Bookmarks a place in a book (`Bookmark.bookOffset`). Kept in the
    /// app only: no server stores a place in a book's text.
    func addBookBookmark(series: SeriesSummary, chapter: Chapter, section: Int, offset: Int, excerpt: String) {
        var bookmark = Bookmark(series: series, chapter: chapter, page: section)
        bookmark.bookOffset = offset
        bookmark.excerpt = excerpt
        bookmark.needsUpload = false
        let profile = activeProfile.id
        update { $0.setBookmark(bookmark, true, profile: profile) }
    }

    /// Removes a bookmark (its note goes with it). `undoable` offers Undo,
    /// for the Remove Bookmark menu items; the reader's bookmark button has
    /// it on the Mac only (`removeBookmarks`).
    func removeBookmark(_ bookmark: Bookmark, undoable: Bool = false) {
        let profile = activeProfile.id
        update { $0.setBookmark(bookmark, false, profile: profile) }
        var removal: Task<Void, Never>?
        if !bookmark.needsUpload, let client = bookmarkClient(for: bookmark.series.ref),
           BookmarkSync.shouldSendRemoval(of: bookmark, remaining: bookmarks(for: bookmark.series.ref),
                                          granularity: client.bookmarkGranularity) {
            removal = Task { try? await client.setBookmark(false, bookmark) }
        }
        if undoable {
            let isThere: @MainActor () -> Bool? = { [weak self] in
                self?.state.bookmarks(profile: profile).contains { $0.id == bookmark.id }
            }
            let again: @MainActor (Bool?) -> Void = { [weak self] _ in self?.removeBookmark(bookmark, undoable: true) }
            // Sent to a server, what's there now can't be told.
            offerUndo("Removed the bookmark", as: "Remove Bookmark", while: removal == nil ? isThere : nil,
                      redo: bookmarkClient(for: bookmark.series.ref) == nil ? again : nil) { [weak self] in
                self?.restoreBookmark(bookmark, profile: profile, after: removal)
            }
        }
    }

    /// The reader's bookmark button, for all on screen. On the Mac with one Undo.
    func removeBookmarks(_ bookmarks: [Bookmark]) {
        #if targetEnvironment(macCatalyst)
        if bookmarks.count > 1 {
            return undoCenter.asOne("Removed \(bookmarks.count) bookmarks", as: "Remove Bookmarks") {
                for bookmark in bookmarks { removeBookmark(bookmark, undoable: true) }
            }
        }
        #endif
        for bookmark in bookmarks { removeBookmark(bookmark, undoable: Platform.isMac) }
    }

    /// Undo for Remove Bookmark: it comes back with its note, and goes to
    /// the server again once the removal sent there has finished (so the
    /// two can't cross).
    private func restoreBookmark(_ bookmark: Bookmark, profile: UUID, after removal: Task<Void, Never>?) {
        var restored = bookmark
        let client = profile == activeProfile.id && bookmark.bookOffset == nil ? bookmarkClient(for: bookmark.series.ref) : nil
        if client != nil { restored.needsUpload = true }
        update { $0.setBookmark(restored, true, profile: profile) }
        guard let client else { return }
        Task {
            await removal?.value
            await uploadPending([restored], client: client)
        }
    }

    /// The client to sync a series' bookmarks with, or nil to keep them local.
    func bookmarkClient(for ref: SeriesRef) -> BookmarkSyncing? {
        guard syncsProgress(to: ref.serverID) else { return nil }
        return client(for: ref)?.unfiltered as? BookmarkSyncing
    }

    /// Merges one series' bookmarks with the server and uploads any that
    /// are waiting.
    func syncBookmarks(for detail: SeriesDetail) async {
        let ref = detail.summary.ref
        let profile = activeProfile.id
        guard let client = bookmarkClient(for: ref),
              let remote = try? await client.bookmarks(seriesID: ref.seriesID),
              // Switched profile while waiting: these are the old profile's
              // server bookmarks, and the local ones read below the new one's.
              activeProfile.id == profile else { return }
        let merged = BookmarkSync.merge(local: bookmarks(for: ref), server: remote,
                                        granularity: client.bookmarkGranularity,
                                        series: { $0 == ref.seriesID ? detail.summary : nil })
        update {
            $0.replaceBookmarks(where: { $0.series.ref == ref }, with: merged, profile: profile)
            $0.updateBookmarkChapters(from: detail, profile: profile)
        }
        await uploadPending(merged, client: client)
    }

    /// Merges every server's bookmarks (for the Bookmarks tab).
    func syncAllBookmarks() async {
        let profile = activeProfile.id
        for server in servers {
            let probe = SeriesRef(serverID: server.id, seriesID: "")
            guard let client = bookmarkClient(for: probe),
                  let remote = try? await client.allBookmarks() else { continue }
            guard activeProfile.id == profile else { return } // switched profile while waiting
            let local = bookmarks.filter { $0.series.ref.serverID == server.id }
            let favorites = Dictionary(favoriteSeries(on: server.id).map { ($0.series.ref.seriesID, $0.series) },
                                       uniquingKeysWith: { a, _ in a })
            let merged = BookmarkSync.merge(local: local, server: remote, granularity: client.bookmarkGranularity,
                                            series: { favorites[$0] })
            update { $0.replaceBookmarks(where: { $0.series.ref.serverID == server.id }, with: merged, profile: profile) }
            await uploadPending(merged, client: client)
        }
    }

    private func uploadPending(_ bookmarks: [Bookmark], client: BookmarkSyncing) async {
        let profile = activeProfile.id
        var done = Set<String>()
        var chaptersSent = Set<String>()
        for b in bookmarks where b.needsUpload && b.bookOffset == nil {
            // Chapter servers need one call per chapter.
            if client.bookmarkGranularity == .chapter {
                let key = "\(b.series.ref.seriesID)|\(b.chapterID)"
                if chaptersSent.contains(key) || bookmarks.contains(where: {
                    !$0.needsUpload && $0.series.ref == b.series.ref && $0.chapterID == b.chapterID
                }) {
                    done.insert(b.id)
                    continue
                }
                chaptersSent.insert(key)
            }
            if (try? await client.setBookmark(true, b)) != nil { done.insert(b.id) }
        }
        guard !done.isEmpty else { return }
        update { $0.markBookmarksUploaded(done, profile: profile) }
    }

    private func favoriteSeries(on serverID: UUID) -> [Favorite] {
        state.favorites(profile: activeProfile.id).filter { $0.series.ref.serverID == serverID }
    }

    // MARK: Series detail

    /// Call when series detail loads: refreshes the favorite's sort data,
    /// fills in bookmark chapter names and syncs bookmarks.
    func didLoadSeriesDetail(_ detail: SeriesDetail) async {
        let profile = activeProfile.id
        update {
            $0.updateFavorite(from: detail, profile: profile)
            $0.updateBookmarkChapters(from: detail, profile: profile)
        }
        await syncBookmarks(for: detail)
        // Series whose server names their AniList/MyAnimeList page.
        await autoLinkTrackers(detail)
    }

    // MARK: Favorites sort

    var favoritesSort: FavoritesSort { state.favoritesSort(profile: activeProfile.id) }

    func setFavoritesSort(_ sort: FavoritesSort) {
        let profile = activeProfile.id
        update { $0.setFavoritesSort(sort, profile: profile) }
    }

    /// Shuffle: Random order with a new seed. iPhone and iPad offer Undo,
    /// which brings back the order before it (Apple TV has no Undo bar; a
    /// shuffle there is put back by picking the sort again).
    func shuffleFavorites() {
        let profile = activeProfile.id
        let before = favoritesSort
        update { $0.shuffleFavorites(profile: profile) }
        guard !Platform.isTV else { return }
        offerUndo("Favorites shuffled", as: "Shuffle", while: { [weak self] in self?.favoritesSort },
                  redo: { [weak self] sort in if let sort { self?.setFavoritesSort(sort) } }) { [weak self] in
            self?.setFavoritesSort(before)
        }
    }

    /// The Favorites tab's series in the profile's chosen order.
    var sortedFavorites: [Favorite] {
        state.sorted(favorites, profile: activeProfile.id)
    }

    /// Reloads series detail for favorites whose Last Updated, Date Added and Unread
    /// values are missing or more than an hour old, four at a time.
    func refreshStaleFavorites(maxAge: TimeInterval = 3600) async {
        let profile = activeProfile.id
        #if targetEnvironment(macCatalyst)
        // The sidebar and the page open at launch both ask: the second waits,
        // and then has little left to do.
        while MacSavedCovers.refreshing.contains(profile), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        guard activeProfile.id == profile, MacSavedCovers.refreshing.insert(profile).inserted else { return }
        defer { MacSavedCovers.refreshing.remove(profile) }
        #endif
        let stale = state.favoritesNeedingRefresh(profile: profile, maxAge: maxAge)
        guard !stale.isEmpty else { return }
        let (details, tried) = await loadDetails(stale.map(\.series.ref))
        // Someone else is reading now: these load again when this person is back.
        guard activeProfile.id == profile else { return }
        // Series that failed to load still count as refreshed for a while,
        // so an offline server isn't asked again on every visit, and a
        // background check that ran out of time goes on with the others.
        update { s in
            for detail in details { s.updateFavorite(from: detail, profile: profile) }
            for f in s.favoritesNeedingRefresh(profile: profile, maxAge: maxAge) where tried.contains(f.series.ref) {
                s.markFavoriteRefreshed(f.series.ref, profile: profile)
            }
        }
        #if os(iOS)
        ChapterNotifier.shared.update(from: self)
        #endif
    }

    /// Reloads series detail for a list's series that aren't favorites
    /// (favorites refresh with `refreshStaleFavorites`) and weren't
    /// reloaded in the last hour, while the list is sorted by Last
    /// Updated or Date Added: their saved dates come from when they were
    /// added or last opened, and a new chapter since would sort wrong.
    func refreshListDates(_ id: UUID, maxAge: TimeInterval = 3600, now: Date = Date()) async {
        guard [.latestChapter, .serverAdded].contains(listSort(id).key) else { return }
        await refreshStaleFavorites(maxAge: maxAge)
        let profile = activeProfile.id
        let refs = state.visibleReadingListEntries(id, profile: profile).map(\.series.ref).filter { ref in
            !isFavorite(ref) && (listedSeriesRefreshedAt[ref].map { now.timeIntervalSince($0) > maxAge } ?? true)
        }
        guard !refs.isEmpty else { return }
        // Asked once an hour even when a server doesn't answer.
        for ref in refs { listedSeriesRefreshedAt[ref] = now }
        let details = await loadDetails(refs).loaded
        guard !details.isEmpty else { return }
        update { s in
            for detail in details { s.refreshListedSeriesDates(from: detail, profile: profile) }
        }
    }

    /// Series detail for `refs`, four at a time; ones that fail are left
    /// out. When cancelled, or once someone else is reading, it starts no
    /// more: `tried` are the ones it began.
    private func loadDetails(_ refs: [SeriesRef]) async -> (loaded: [SeriesDetail], tried: Set<SeriesRef>) {
        let profile = activeProfile.id
        return await withTaskGroup(of: SeriesDetail?.self, returning: ([SeriesDetail], Set<SeriesRef>).self) { group in
            var nextIndex = 0
            while nextIndex < min(4, refs.count) {
                let ref = refs[nextIndex]
                group.addTask { [weak self] in try? await self?.seriesDetail(ref) }
                nextIndex += 1
            }
            var loaded: [SeriesDetail] = []
            while let detail = await group.next() {
                if let detail {
                    loaded.append(detail)
                    #if targetEnvironment(macCatalyst)
                    // Its cover, at once: it may be read while the others load.
                    if activeProfile.id == profile { noteProgress(of: detail, for: detail.summary.ref) }
                    #endif
                }
                if nextIndex < refs.count, !Task.isCancelled, activeProfile.id == profile {
                    let ref = refs[nextIndex]
                    group.addTask { [weak self] in try? await self?.seriesDetail(ref) }
                    nextIndex += 1
                }
            }
            return (loaded, Set(refs.prefix(nextIndex)))
        }
    }
}
