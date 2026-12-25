import Foundation

/// What to write to a tracker after reading (docs/TRACKERS.md, "Pushing
/// progress"). Pure rules, no networking.
public enum TrackerProgress {
    /// The progress a series' finished chapters add up to.
    public struct Target: Codable, Hashable, Sendable {
        /// Highest whole chapter finished, when chapters are numbered.
        public var chapters: Int?
        /// Highest whole volume finished, when volumes are numbered.
        public var volumes: Int?
        /// The books finished, for a service that tracks books: their
        /// volume numbers, 0 for a book without one. Nil for the others.
        public var books: [Double]?
        /// A rating picked here and not sent yet (`TrackerSync.rate`).
        public var stars: Int?

        public init(chapters: Int? = nil, volumes: Int? = nil, books: [Double]? = nil, stars: Int? = nil) {
            self.chapters = chapters
            self.volumes = volumes
            self.books = books
            self.stars = stars
        }

        /// No progress in it.
        public var isEmpty: Bool { (chapters ?? 0) <= 0 && (volumes ?? 0) <= 0 && (books ?? []).isEmpty }

        private enum CodingKeys: String, CodingKey { case chapters, volumes, books, stars }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            chapters = c.tolerant(.chapters)
            volumes = c.tolerant(.volumes)
            books = c.tolerant(.books)
            stars = c.tolerant(.stars)
        }
    }

    /// The chapter and volume number a chapter's title gives, when it has
    /// them: "Chapter 12.5", "Ch. 12", "Vol. 3 Ch. 20", "Volume 3", "#7",
    /// "第12話", "제12화". Servers' `Chapter.number` is only a reading-order
    /// index, so the title is the number readers and trackers agree on.
    public struct Numbers: Equatable, Sendable {
        public var chapter: Double?
        public var volume: Double?
    }

    /// Read with the Folder file-name rules (`FolderChapterName`), the
    /// app's one chapter-number parser.
    public static func numbers(inTitle title: String) -> Numbers {
        let name = FolderChapterName(title, trailingNumber: false)
        return Numbers(chapter: name.chapter, volume: name.volume)
    }

    /// Highest finished chapter and volume. Chapters 10.5 counts as 10
    /// (trackers count whole chapters). Nil parts are unknown, never zero.
    public static func target(finished chapters: [Chapter]) -> Target {
        var target = Target()
        for chapter in chapters where chapter.isRead {
            let n = numbers(inTitle: chapter.title)
            // A title with no number in it ("The Storm", a folder's "c001")
            // falls back to the chapter's own number when the server knows
            // it (Folder servers read it from file names). 100,000 or more
            // isn't a chapter (`FolderChapterName` has the same limit).
            let own = chapter.chapterNumber.flatMap { (0..<100_000).contains($0) ? $0 : nil }, isVolume = chapter.isWholeVolume == true
            if let c = n.chapter ?? (isVolume ? nil : own), (0..<100_000).contains(c) {
                target.chapters = max(target.chapters ?? 0, Int(c.rounded(.down)))
            }
            if let v = n.volume ?? (isVolume ? own : nil) { target.volumes = max(target.volumes ?? 0, Int(v.rounded(.down))) }
        }
        if target.chapters == 0 { target.chapters = nil }
        if target.volumes == 0 { target.volumes = nil }
        return target
    }

    /// The finished books, for a service that tracks books: whole volumes
    /// and book files. A chapter, even one inside a volume, finishes none.
    public static func books(finished chapters: [Chapter]) -> [Double] {
        var books = Set<Double>()
        for chapter in chapters where chapter.isRead {
            let n = numbers(inTitle: chapter.title)
            let isBook = chapter.format == .epub || chapter.format == .text
            // Komga numbers whole volumes too, and says which they are; a
            // book file is one book either way.
            let isWholeVolume = isBook ? nil : chapter.isWholeVolume
            let volume = n.volume ?? chapter.volume ?? (isWholeVolume == true ? chapter.chapterNumber : nil)
            // Elsewhere a title with only a volume ("Vol. 3") is one. Not on
            // Suwayomi (the servers with a `sourceOrder`), where "Vol. 3
            // Epilogue" is a chapter.
            let isVolume = isWholeVolume ?? (n.volume != nil && n.chapter == nil && chapter.sourceOrder == nil)
            let number = n.chapter ?? (isVolume ? nil : chapter.chapterNumber)
            switch (volume, number) {
            case (let v?, nil): books.insert(v)
            // "Book 3.epub" numbers the book, "Chapter 3" of images doesn't.
            case (nil, let n?): if isBook { books.insert(n) }
            case (nil, nil): if isBook || chapter.format == .pdf { books.insert(0) }
            // "Harbor #4" at place 4 of its Calibre series.
            case (let v?, let n?): if isBook, v == n, chapter.chapterNumber == nil { books.insert(v) }
            }
        }
        return books.sorted()
    }

    /// The entry to write, or nil when the tracker already has as much (or
    /// the person paused, dropped or finished it there).
    ///
    /// - Never lowers chapters or volumes.
    /// - No entry or Plan to Read becomes Reading.
    /// - Completed once the known total is reached.
    /// - Paused, Dropped and Completed entries are left alone; Rereading
    ///   only gets its number raised.
    public static func update(current: TrackerEntry?, mediaID: Int, target: Target,
                              totalChapters: Int?, totalVolumes: Int?) -> TrackerEntry? {
        guard !target.isEmpty else { return nil }
        let entry = current ?? TrackerEntry(mediaID: mediaID, status: .planning)
        switch entry.status {
        case .paused, .dropped, .completed: return nil
        case .reading, .planning, .rereading: break
        }
        var next = entry
        if let c = target.chapters, c > next.progress { next.progress = c }
        if let v = target.volumes, v > next.progressVolumes { next.progressVolumes = v }
        if let total = totalChapters, total > 0 { next.progress = min(next.progress, max(total, entry.progress)) }
        if let total = totalVolumes, total > 0 { next.progressVolumes = min(next.progressVolumes, max(total, entry.progressVolumes)) }
        if next.status == .planning { next.status = .reading }
        let finishedChapters = totalChapters.map { $0 > 0 && next.progress >= $0 } ?? false
        let finishedVolumes = target.chapters == nil && (totalVolumes.map { $0 > 0 && next.progressVolumes >= $0 } ?? false)
        if next.status == .reading, finishedChapters || finishedVolumes { next.status = .completed }
        return next == current ? nil : next
    }

}

/// Tracker entries named by a server's own metadata: Kavita and Komga keep
/// web links such as `https://anilist.co/manga/30013/One-Piece`.
public enum TrackerWebLinks {
    public static func mediaIDs(in links: [URL]) -> [TrackerService: Int] {
        var result: [TrackerService: Int] = [:]
        for url in links {
            guard let host = url.host?.lowercased() else { continue }
            let parts = url.path.split(separator: "/").map(String.init)
            // mangaupdates.com/series/auem2hr/yotsuba-to: the id in base 36.
            if host == "mangaupdates.com" || host == "www.mangaupdates.com" {
                if parts.count >= 2, parts[0].lowercased() == "series", let id = Int(parts[1], radix: 36), id > 0 {
                    result[.mangaUpdates] = result[.mangaUpdates] ?? id
                }
                continue
            }
            guard parts.count >= 2, parts[0].lowercased() == "manga", let id = Int(parts[1]), id > 0 else { continue }
            if host == "anilist.co" || host == "www.anilist.co" {
                result[.aniList] = result[.aniList] ?? id
            } else if host == "myanimelist.net" || host == "www.myanimelist.net" {
                result[.myAnimeList] = result[.myAnimeList] ?? id
            } else if ["kitsu.app", "kitsu.io"].contains(host) {
                result[.kitsu] = result[.kitsu] ?? id
            }
        }
        return result
    }

    /// Kavita keeps its web links as one comma-separated string.
    public static func mediaIDs(inCommaSeparated text: String) -> [TrackerService: Int] {
        mediaIDs(in: text.split(separator: ",").compactMap {
            URL(string: $0.trimmingCharacters(in: .whitespaces))
        })
    }
}
