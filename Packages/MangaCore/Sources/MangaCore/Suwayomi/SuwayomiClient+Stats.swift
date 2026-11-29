import Foundation

/// Category counts. A category comes back whole (and is cached for the
/// grid), so counting it lists its library manga. One manga can be in
/// several categories, so the server total is the union of their ids.
extension SuwayomiClient {
    public var categoriesShareSeries: Bool { true }

    public func seriesIDs(in category: MangaCategory) async throws -> [String]? {
        guard let id = Int(category.id) else { throw MangaError.notFound }
        let all: [SuwayomiGridManga]
        if let cached = await gridCache.get(categoryID: id) {
            all = cached
        } else {
            all = try await fetchGrid(categoryID: id)
            await gridCache.set(all, categoryID: id)
        }
        var seen = Set<String>()
        return all.filter { $0.manga.inLibrary != false }
            .map { summary($0).ref.seriesID }
            .filter { seen.insert($0).inserted }
    }
}
