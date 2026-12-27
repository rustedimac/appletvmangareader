import Foundation

extension KavitaFilterV2.Sort {
    /// Kavita's `SortField.ReadProgress`: most recently read first when descending.
    static let readProgress = 7
}

extension KavitaClient {
    /// Kavita sorts library grids on the server (FilterV2 `sortOptions`).
    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: sort, filter: .empty)
    }

    /// Kavita filters on the server too (FilterV2 statements, combined with And).
    public var libraryFilterSupport: LibraryFilterSupport { LibraryFilterSupport.all.union([.publishers, .formats, .missingNames, .years, .languages, .authors]) }

    public var filtersTitles: Bool { true }

    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort,
                       filter libraryFilter: LibraryFilter) async throws -> Paged<SeriesSummary> {
        await loadLibraryTypes()
        var filter = KavitaFilterV2()
        filter.statements = [.init(comparison: KavitaFilterV2.Comparison.equal,
                                   field: KavitaFilterV2.Field.libraries,
                                   value: category.id)]
        let wanted = libraryFilter.limited(to: libraryFilterSupport)
        // Kavita has no plain text: a filter for only that matches nothing.
        if !wanted.formats.isEmpty, wanted.formats.allSatisfy(\.kavitaValues.isEmpty) { return Paged(items: [], hasMore: false) }
        var genreIDs: [Int] = []
        var tagIDs: [Int] = []
        if !wanted.genres.isEmpty {
            genreIDs = Self.genreIDs(for: wanted.genres, in: try await genreTags(in: category))
            // Not a Kavita genre: try Kavita's tags of that name, because the app
            // shows genres and tags as one chip list (GenreVocabulary) and a tag
            // chip opens its series through this filter. Only when no name is a
            // genre, since FilterV2 joins statements with And.
            if genreIDs.isEmpty, let tags = try? await metadataTags(in: category) {
                tagIDs = Self.genreIDs(for: wanted.genres, in: tags)
            }
            // None of the picked names is in this library: nothing matches.
            if genreIDs.isEmpty && tagIDs.isEmpty { return Paged(items: [], hasMore: false) }
        }
        var publisherIDs: [Int] = []
        if !wanted.publishers.isEmpty {
            let names = Set(wanted.publishers.map(LibraryFilter.fold))
            publisherIDs = try await publisherRefs(libraryIDs: Int(category.id).map { [$0] })
                .filter { names.contains(LibraryFilter.fold($0.name)) }.map(\.id).sorted()
            if publisherIDs.isEmpty { return Paged(items: [], hasMore: false) }
        }
        filter.statements += Self.statements(for: wanted, genreIDs: genreIDs, tagIDs: tagIDs, publisherIDs: publisherIDs)
        if !wanted.authors.isEmpty {
            let names = Set(wanted.authors.map(LibraryFilter.fold))
            let ids = try await libraryWriters(category).filter { names.contains(LibraryFilter.fold($0.name)) }.map(\.id).sorted()
            if ids.isEmpty { return Paged(items: [], hasMore: false) }
            filter.statements.append(.init(comparison: KavitaFilterV2.Comparison.contains, field: KavitaFilterV2.Field.writers,
                                           value: ids.map(String.init).joined(separator: ",")))
        }
        filter.sortOptions = Self.sortOptions(sort)
        guard sort == .oldestRead else {
            return try await seriesPage(filter, in: category, page: page, pageSize: pageSize)
        }
        // Kavita puts series never read first when the oldest read come
        // first. Ask for the started ones, then the rest by title.
        let base = filter.statements
        filter.statements = base + [.init(comparison: KavitaFilterV2.Comparison.greaterThan,
                                          field: KavitaFilterV2.Field.readProgress, value: "0")]
        // shortcut: every page loads the started series again; keep them if people read thousands.
        var started: [SeriesSummary] = []
        var next = 1
        while true {
            let part = try await seriesPage(filter, in: category, page: next, pageSize: 200)
            started += part.items
            next += 1
            if !part.hasMore { break }
        }
        let startedPages = (started.count + pageSize - 1) / pageSize
        if page <= startedPages {
            return Paged(items: Array(started.dropFirst((page - 1) * pageSize).prefix(pageSize)), hasMore: true)
        }
        filter.statements = base + [.init(comparison: KavitaFilterV2.Comparison.equal,
                                          field: KavitaFilterV2.Field.readProgress, value: "0")]
        filter.sortOptions = Self.sortOptions(.titleAscending)
        return try await seriesPage(filter, in: category, page: page - startedPages, pageSize: pageSize)
    }

    private func seriesPage(_ filter: KavitaFilterV2, in category: MangaCategory, page: Int,
                            pageSize: Int) async throws -> Paged<SeriesSummary> {
        let items: [KavitaSeriesDTO] = try await withAuth {
            try await $0.post("api/Series/v2",
                              query: ["libraryId": category.id, "pageNumber": String(page), "pageSize": String(pageSize)],
                              body: filter)
        }
        return Paged(items: items.map(summary), hasMore: items.count >= pageSize)
    }

    public func filterGenres(in category: MangaCategory) async throws -> [String] {
        LibraryFilter.genreList(try await genreTags(in: category).map(\.title))
    }

    func genreTags(in category: MangaCategory) async throws -> [KavitaGenreDTO] {
        try await withAuth { try await $0.get("api/Metadata/genres", query: ["libraryIds": category.id]) }
    }

    /// Kavita's tags (not genres) in one library.
    func metadataTags(in category: MangaCategory) async throws -> [KavitaGenreDTO] {
        try await withAuth { try await $0.get("api/Metadata/tags", query: ["libraryIds": category.id]) }
    }

    /// Ids of the tags whose names match `names` (case and accents ignored).
    static func genreIDs(for names: Set<String>, in tags: [KavitaGenreDTO]) -> [Int] {
        let wanted = Set(names.map(LibraryFilter.fold))
        return tags.filter { wanted.contains(LibraryFilter.fold($0.title)) }.compactMap(\.id).sorted()
    }

    /// FilterV2 statements for a library filter. Contains is an Or within
    /// one statement; statements are combined with And. ReadProgress is
    /// the percentage of pages read (0...100).
    static func statements(for filter: LibraryFilter, genreIDs: [Int], tagIDs: [Int] = [],
                           publisherIDs: [Int] = []) -> [KavitaFilterV2.Statement] {
        typealias F = KavitaFilterV2.Field
        typealias C = KavitaFilterV2.Comparison
        var out: [KavitaFilterV2.Statement] = []
        if !filter.statuses.isEmpty {
            let values = filter.statuses.flatMap(\.kavitaValues).sorted()
            out.append(.init(comparison: C.contains, field: F.publicationStatus,
                             value: values.map(String.init).joined(separator: ",")))
        }
        switch filter.readProgress {
        case .any: break
        case .unread: out.append(.init(comparison: C.equal, field: F.readProgress, value: "0"))
        case .inProgress:
            out.append(.init(comparison: C.greaterThan, field: F.readProgress, value: "0"))
            out.append(.init(comparison: C.lessThan, field: F.readProgress, value: "100"))
        case .unfinished: out.append(.init(comparison: C.lessThan, field: F.readProgress, value: "100"))
        case .read: out.append(.init(comparison: C.equal, field: F.readProgress, value: "100"))
        }
        if !genreIDs.isEmpty {
            out.append(.init(comparison: C.contains, field: F.genres,
                             value: genreIDs.map(String.init).joined(separator: ",")))
        }
        if !tagIDs.isEmpty {
            out.append(.init(comparison: C.contains, field: F.tags,
                             value: tagIDs.map(String.init).joined(separator: ",")))
        }
        if !publisherIDs.isEmpty {
            out.append(.init(comparison: C.contains, field: F.publisher,
                             value: publisherIDs.map(String.init).joined(separator: ",")))
        }
        for kind in filter.missing.sorted(by: { $0.rawValue < $1.rawValue }) {
            out.append(.init(comparison: C.isEmpty, field: kind == .genre ? F.genres : F.tags, value: ""))
        }
        let formats = filter.formats.flatMap(\.kavitaValues).sorted()
        if !formats.isEmpty {
            out.append(.init(comparison: C.contains, field: F.formats, value: formats.map(String.init).joined(separator: ",")))
        }
        if !filter.languages.isEmpty {
            out.append(.init(comparison: C.contains, field: F.languages, value: filter.languages.sorted().joined(separator: ",")))
        }
        out += filter.titleWords.map { .init(comparison: C.matches, field: F.seriesName, value: $0) }
        // Contains isn't allowed for the year.
        if let years = filter.years {
            out.append(.init(comparison: C.greaterThanEqual, field: F.releaseYear, value: String(years.lowerBound)))
            out.append(.init(comparison: C.lessThanEqual, field: F.releaseYear, value: String(years.upperBound)))
        }
        return out
    }

    static func sortOptions(_ sort: LibrarySort) -> KavitaFilterV2.SortOptions {
        // Random and Author load in title order and are ordered locally.
        if sort.isLocalOrder { return .init(sortField: KavitaFilterV2.Sort.sortName, isAscending: true) }
        let field: Int
        switch sort.field {
        case .recentlyAdded: field = KavitaFilterV2.Sort.createdDate
        case .recentlyUpdated: field = KavitaFilterV2.Sort.lastChapterAdded
        case .recentlyRead: field = KavitaFilterV2.Sort.readProgress
        default: field = KavitaFilterV2.Sort.sortName
        }
        return .init(sortField: field, isAscending: sort.ascending)
    }
}
