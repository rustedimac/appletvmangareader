import Foundation

/// Content filters on Stump: the genres, tags and age ratings of a series
/// and of all its books.
extension StumpClient {
    /// Series read per request when collecting hidden ids. Each brings all
    /// its books' metadata, so fewer than Komga's.
    static let hiddenPageSize = 100
    /// Stops after this many pages (100,000 series) in case paging misbehaves.
    static let hiddenMaxPages = 1000

    private struct Overview: Decodable {
        struct Lists: Decodable { var genres: [String]; var writers: [String]; var pencillers: [String] }
        var mediaMetadataOverview: Lists
        var tags: [StumpTag]
    }

    private func overview() async throws -> Overview {
        try await graphQL("{ mediaMetadataOverview { genres writers pencillers } tags { name } }")
    }

    public func contentFacets() async throws -> ContentFacets {
        let lists = try await overview()
        return ContentFacets(genres: LibraryFilter.genreList(lists.mediaMetadataOverview.genres),
                             tags: LibraryFilter.genreList(lists.tags.map(\.name)), supportsAgeRating: true)
    }

    public func people() async throws -> [Person] {
        let lists = try await overview().mediaMetadataOverview
        return Person.merged([lists.writers.map { Person(name: $0, roles: [.writer]) },
                              lists.pencillers.map { Person(name: $0, roles: [.artist]) }])
    }

    /// Reads every series (all libraries, so favorites from a library
    /// switched off later are covered too) and returns the ids the filter
    /// hides.
    public func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        guard filter.isActive else { return [] }
        var hidden = Set<String>()
        for page in 1...Self.hiddenMaxPages {
            let result = try await seriesPage(.object([:]), order: "ID", page: page, pageSize: Self.hiddenPageSize, fields: """
                id tags { name } metadata { genres ageRating } media { tags { name } metadata { genres ageRating } }
                """)
            for series in result.nodes where filter.hides(genres: Self.genres(of: series), tags: Self.tags(of: series),
                                                          ageRating: Self.ageRating(of: series)) {
                hidden.insert(series.id)
            }
            if result.nodes.count < Self.hiddenPageSize { break }
        }
        return hidden
    }
}
