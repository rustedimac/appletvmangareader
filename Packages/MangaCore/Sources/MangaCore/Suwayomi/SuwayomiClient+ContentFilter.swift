import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Suwayomi has genres (from the source) but no tags or age ratings. The
/// filter matches on `MangaType.genre`, and an age limit hides manga from
/// sources Suwayomi marks NSFW (`SourceType.isNsfw`), as if rated X18+.
extension SuwayomiClient {
    struct GenreNode: Decodable {
        struct Source: Decodable { var isNsfw: Bool? }
        var id: Int
        var genre: [String]?
        var categories: Nodes<SuwayomiMangaDTO.CategoryRef>?
        var source: Source?

        /// What the age limit sees: X18+ for an NSFW source, otherwise no
        /// rating, which an age limit doesn't hide here (Suwayomi rates
        /// nothing, so "hide unrated" would hide everything).
        var isNSFW: Bool { source?.isNsfw == true }
    }

    /// Every library manga's genres and categories. One small query; a
    /// library of a thousand manga is a few tens of kilobytes.
    func libraryGenres() async throws -> [GenreNode] {
        struct Response: Decodable { var mangas: Nodes<GenreNode> }
        let r: Response = try await graphQL(
            "query { mangas(condition: {inLibrary: true}) { nodes { id genre categories { nodes { id } } source { isNsfw } } } }")
        return r.mangas.nodes
    }

    /// Genres of the manga in the categories this profile imports, so the
    /// checklist doesn't offer genres only found in categories that are
    /// switched off. (Hiding still checks every manga, below.)
    public func contentFacets() async throws -> ContentFacets {
        if case .nothing = scopeFilter { return ContentFacets(tags: [], supportsAgeRating: true) }
        let settings = ProfileServerSettings(selectedCategoryIDs: categoryScope)
        var seen = Set<String>()
        var genres: [String] = []
        for node in try await libraryGenres() where settings.includes(categories: Self.categoryIDs(node.categories)) {
            for g in node.genre ?? [] {
                let name = g.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty, seen.insert(ContentFilter.normalize(name)).inserted { genres.append(name) }
            }
        }
        // The age limit applies through NSFW sources.
        return ContentFacets(genres: genres.sorted { $0.localizedStandardCompare($1) == .orderedAscending },
                             tags: [], supportsAgeRating: true)
    }

    public func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        // Tags have nothing to match; genres and the age limit (NSFW) do.
        guard !filter.hiddenGenres.isEmpty || filter.maxAgeRating != nil else { return [] }
        if filter.isUnreadable { throw MangaError.contentFilterUnsupported }
        return Set(try await libraryGenres()
            .filter { node in
                filter.hides(genres: node.genre ?? [], supportsAgeRating: false)
                    || (node.isNSFW && filter.hidesRating(.x18Plus))
            }
            .map { String($0.id) })
    }
}

extension SuwayomiClient {
    /// The `author` and `artist` lines of the library manga in the
    /// categories this profile imports, split into names.
    public func people() async throws -> [Person] {
        if case .nothing = scopeFilter { return [] }
        struct Node: Decodable {
            var author: String?
            var artist: String?
            var categories: Nodes<SuwayomiMangaDTO.CategoryRef>?
        }
        struct Response: Decodable { var mangas: Nodes<Node> }
        let r: Response = try await graphQL(
            "query { mangas(condition: {inLibrary: true}) { nodes { author artist categories { nodes { id } } } } }")
        let settings = ProfileServerSettings(selectedCategoryIDs: categoryScope)
        let shown = r.mangas.nodes.filter { settings.includes(categories: Self.categoryIDs($0.categories)) }
        return Person.merged([
            shown.flatMap { Person.names(inCredit: $0.author).map { Person(name: $0, roles: [.writer]) } },
            shown.flatMap { Person.names(inCredit: $0.artist).map { Person(name: $0, roles: [.artist]) } },
        ])
    }
}
