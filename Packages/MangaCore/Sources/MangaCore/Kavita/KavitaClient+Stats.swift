import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Library counts. Kavita's list endpoints send the total in a
/// `Pagination` header (`{"currentPage":1,"itemsPerPage":1,"totalItems":42,
/// "totalPages":42}`), so one series per library is enough to count it.
extension KavitaClient {
    public func seriesCount(in category: MangaCategory) async throws -> Int? {
        var filter = KavitaFilterV2()
        filter.statements = [.init(comparison: KavitaFilterV2.Comparison.equal,
                                   field: KavitaFilterV2.Field.libraries, value: category.id)]
        let response: HTTPURLResponse = try await withAuth { http in
            let request = try http.request("POST", "api/Series/v2",
                                           query: ["libraryId": category.id, "pageNumber": "1", "pageSize": "1"],
                                           body: HTTPClient.encoder.encode(filter))
            return try await http.sendReturningResponse(request).1
        }
        if let total = Self.paginationTotal(response.value(forHTTPHeaderField: "Pagination")) { return total }
        // An older server or a proxy that drops the header: count by listing.
        return try await listSeriesIDs(in: category)?.count
    }

    /// `totalItems` from a `Pagination` header, whatever the key's case.
    static func paginationTotal(_ header: String?) -> Int? {
        guard let data = header?.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let value = object.first { $0.key.lowercased() == "totalitems" }?.value
        if let number = value as? NSNumber { return max(0, number.intValue) }
        if let string = value as? String { return Int(string).map { max(0, $0) } }
        return nil
    }
}
