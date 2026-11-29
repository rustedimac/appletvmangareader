import Foundation

/// Library counts: a one-item page of the library's series carries
/// `totalElements`.
extension KomgaClient {
    public func seriesCount(in category: MangaCategory) async throws -> Int? {
        let search = KomgaSearch(condition: Self.condition(library: category.id, filter: .empty))
        let result: KomgaPage<KomgaSeriesDTO> = try await http.post(
            "api/v1/series/list", query: ["page": "0", "size": "1"], body: search)
        if let total = result.totalElements { return max(0, total) }
        return try await listSeriesIDs(in: category)?.count
    }
}
