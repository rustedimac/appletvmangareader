import Foundation

public extension SeriesDetail {
    /// Where Continue opens, under a cover on the Mac's Home: "Chapter 3, page
    /// 14 of 20", a book "The Pool of Tears, 50%", or only the next chapter's
    /// title. Nil without chapters. `server`: named too, then without the page,
    /// which would push it out of the line.
    func placeLine(server: String? = nil) -> String? {
        guard let chapter = continueChapter else { return nil }
        // A book in one file is named as its series.
        let title = chapter.title == summary.title ? nil : chapter.title
        if let server { return [title, server].compactMap { $0 }.joined(separator: " · ") }
        guard case .inProgress = chapter.readState else { return title ?? "" }
        let label = chapter.readLabel
        let place = chapter.format?.isText == true && chapter.pageCount > 0
            ? "\(Int((Double(chapter.lastPageRead) / Double(chapter.pageCount) * 100).rounded()))%"
            : label.prefix(1).lowercased() + label.dropFirst()
        return [title, place].compactMap { $0 }.joined(separator: ", ")
    }
}

public extension [SeriesSummary] {
    /// Another server's series with the same title is here too: only then the
    /// server is worth a word.
    func hasTwin(of series: SeriesSummary) -> Bool {
        contains { $0.title == series.title && $0.ref.serverID != series.ref.serverID }
    }
}
