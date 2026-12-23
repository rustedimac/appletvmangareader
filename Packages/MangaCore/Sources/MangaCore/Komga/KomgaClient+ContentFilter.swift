import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Content filters on Komga: genres, tags (the series' own and its books')
/// and Komga's age rating, which is a minimum age in years.
extension KomgaClient {
    /// Series read per request when collecting hidden ids.
    static let hiddenPageSize = 500
    /// Stops after this many pages (100,000 series) in case paging misbehaves.
    static let hiddenMaxPages = 200

    /// Komga's age in years on the Kavita-style scale the age limit uses.
    /// Nil (no rating) stays nil, which the filter treats as unrated.
    static func ageRating(years: Int?) -> AgeRating? {
        guard let years else { return nil }
        switch years {
        case ..<0: return nil
        case 0...3: return .earlyChildhood
        case 4...9: return .everyone
        case 10...12: return .everyone10Plus
        case 13...14: return .teen
        case 15...16: return .mature15Plus
        case 17: return .mature17Plus
        default: return .adultsOnly
        }
    }

    /// Genres and tags of the libraries this profile imports. Komga rates
    /// series by age, so the age limit applies.
    public func contentFacets() async throws -> ContentFacets {
        if scopedLibraryIDs?.isEmpty == true { return ContentFacets(supportsAgeRating: true) }
        let query: [String: String?] = ["library_id": scopedLibraryIDs?.joined(separator: ",")]
        async let genres: [String] = http.get("api/v1/genres", query: query)
        async let tags: [String] = http.get("api/v1/tags", query: query)
        return ContentFacets(genres: LibraryFilter.genreList(try await genres.map(Self.displayGenre)),
                             tags: LibraryFilter.genreList(try await tags), supportsAgeRating: true)
    }

    /// Reads every series' metadata (all libraries, so favorites from a
    /// library switched off later are covered too) and returns the ids the
    /// filter hides.
    public func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        guard filter.isActive else { return [] }
        var hidden = Set<String>()
        for page in 0..<Self.hiddenMaxPages {
            let result: KomgaPage<KomgaSeriesDTO> = try await http.post(
                "api/v1/series/list",
                query: ["page": String(page), "size": String(Self.hiddenPageSize)],
                body: KomgaSearch(condition: nil))
            for dto in result.content {
                let tags = (dto.metadata?.tags ?? []) + (dto.booksMetadata?.tags ?? [])
                if filter.hides(genres: dto.metadata?.genres ?? [], tags: tags,
                                ageRating: Self.ageRating(years: dto.metadata?.ageRating)) {
                    hidden.insert(dto.id)
                }
            }
            let last = result.last ?? (result.content.count < Self.hiddenPageSize)
            if last || result.content.isEmpty { break }
        }
        return hidden
    }
}

extension KomgaClient {
    /// Publishers in the libraries the profile uses.
    public func publishers() async throws -> [String] {
        if scopedLibraryIDs?.isEmpty == true { return [] }
        return try await http.get("api/v1/publishers", query: ["library_id": scopedLibraryIDs?.joined(separator: ",")])
    }

    /// Languages in the libraries the profile uses.
    public func languages() async throws -> [String] {
        if scopedLibraryIDs?.isEmpty == true { return [] }
        return try await http.get("api/v1/languages", query: ["library_id": scopedLibraryIDs?.joined(separator: ",")])
    }

    /// Writers and artists (pencillers) of the libraries this profile
    /// imports, from one unpaged `api/v2/authors` call.
    public func people() async throws -> [Person] {
        if scopedLibraryIDs?.isEmpty == true { return [] }
        let page: KomgaPage<KomgaAuthorDTO> = try await http.get(
            "api/v2/authors", query: ["unpaged": "true", "library_id": scopedLibraryIDs?.joined(separator: ",")])
        return Person.merged([page.content.compactMap { author in
            switch author.role?.lowercased() {
            case "writer": return Person(name: author.name, roles: [.writer])
            case "penciller", "artist": return Person(name: author.name, roles: [.artist])
            default: return nil
            }
        }])
    }
}
