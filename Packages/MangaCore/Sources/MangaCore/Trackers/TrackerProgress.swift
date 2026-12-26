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

        public init(chapters: Int? = nil, volumes: Int? = nil) {
            self.chapters = chapters
            self.volumes = volumes
        }

        public var isEmpty: Bool { (chapters ?? 0) <= 0 && (volumes ?? 0) <= 0 }

        private enum CodingKeys: String, CodingKey { case chapters, volumes }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            chapters = c.tolerant(.chapters)
            volumes = c.tolerant(.volumes)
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

    public static func numbers(inTitle title: String) -> Numbers {
        let t = title.lowercased()
        var result = Numbers()
        result.volume = firstNumber(in: t, after: ["volume", "vol.", "vol ", "v."])
            ?? firstNumber(in: t, between: "第", and: ["巻"])
            ?? firstNumber(in: t, between: "", and: ["권"])
        result.chapter = firstNumber(in: t, after: ["chapter", "ch.", "ch ", "chap.", "episode", "ep.", "#"])
            ?? firstNumber(in: t, between: "第", and: ["話", "话", "章"])
            ?? firstNumber(in: t, between: "", and: ["화", "話"])
        // A title that is only a number ("12", "12.5") is a chapter.
        if result.chapter == nil, result.volume == nil,
           let n = Double(t.trimmingCharacters(in: .whitespaces)), n >= 0 {
            result.chapter = n
        }
        return result
    }

    /// Highest finished chapter and volume. Chapters 10.5 counts as 10
    /// (trackers count whole chapters). Nil parts are unknown, never zero.
    public static func target(finished chapters: [Chapter]) -> Target {
        var target = Target()
        for chapter in chapters where chapter.isRead {
            let n = numbers(inTitle: chapter.title)
            // A title with no number in it ("The Storm", a folder's "c001")
            // falls back to the chapter's own number when the server knows
            // it (Folder servers read it from file names).
            if let c = n.chapter ?? chapter.chapterNumber { target.chapters = max(target.chapters ?? 0, Int(c.rounded(.down))) }
            if let v = n.volume { target.volumes = max(target.volumes ?? 0, Int(v.rounded(.down))) }
        }
        if target.chapters == 0 { target.chapters = nil }
        if target.volumes == 0 { target.volumes = nil }
        return target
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

    // MARK: Parsing

    private static func firstNumber(in text: String, after markers: [String]) -> Double? {
        for marker in markers {
            var search = text.startIndex..<text.endIndex
            while let r = text.range(of: marker, range: search) {
                // A whole word: "much 5" has no chapter in it.
                let startsWord = r.lowerBound == text.startIndex || !text[text.index(before: r.lowerBound)].isLetter
                if startsWord, let n = leadingNumber(text[r.upperBound...]) { return n }
                search = r.upperBound..<text.endIndex
            }
        }
        return nil
    }

    /// A number written as prefix+number+suffix ("第12話"); an empty prefix
    /// takes the number right before the suffix ("12화").
    private static func firstNumber(in text: String, between prefix: String, and suffixes: [String]) -> Double? {
        for suffix in suffixes {
            guard let r = text.range(of: suffix) else { continue }
            let before = text[..<r.lowerBound]
            let digits = before.reversed().prefix { $0.isNumber || $0 == "." }
            guard !digits.isEmpty else { continue }
            let start = before.index(before.endIndex, offsetBy: -digits.count)
            if !prefix.isEmpty, !before[..<start].hasSuffix(prefix) { continue }
            if let n = Double(String(digits.reversed())) ?? Self.fullWidth(String(digits.reversed())) { return n }
        }
        return nil
    }

    private static func leadingNumber(_ s: Substring) -> Double? {
        let trimmed = s.drop { $0 == " " || $0 == "." || $0 == ":" || $0 == "-" }
        var digits = ""
        for ch in trimmed {
            if ch.isNumber { digits.append(ch) }
            else if ch == ".", !digits.isEmpty, !digits.contains(".") { digits.append(ch) }
            else { break }
        }
        while digits.hasSuffix(".") { digits.removeLast() }
        guard !digits.isEmpty else { return nil }
        return Double(digits) ?? fullWidth(digits)
    }

    /// "１２" (full-width digits) as 12.
    private static func fullWidth(_ s: String) -> Double? {
        let mapped = String(s.unicodeScalars.map { scalar -> Character in
            if (0xFF10...0xFF19).contains(scalar.value), let ascii = Unicode.Scalar(scalar.value - 0xFF10 + 0x30) {
                return Character(ascii)
            }
            return Character(scalar)
        })
        return Double(mapped)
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
            guard parts.count >= 2, parts[0].lowercased() == "manga", let id = Int(parts[1]), id > 0 else { continue }
            if host == "anilist.co" || host == "www.anilist.co" {
                result[.aniList] = result[.aniList] ?? id
            } else if host == "myanimelist.net" || host == "www.myanimelist.net" {
                result[.myAnimeList] = result[.myAnimeList] ?? id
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
