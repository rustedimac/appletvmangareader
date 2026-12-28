import Foundation

/// The stars of `SeriesRating` on each tracker's own scale. AniList counts
/// to 100, Kitsu to 20, MyAnimeList and MangaUpdates to 10. Hardcover rates single books,
/// not a series, so nothing goes there (`TrackerClient`'s defaults).
public extension TrackerClient {
    func stars(mediaID: Int) async throws -> Int? { nil }
    func saveStars(_ stars: Int, mediaID: Int) async throws {}

    /// Writes only when the tracker's score isn't already worth as many
    /// stars, so a finer 85 of 100 stays with four stars here.
    func rate(_ stars: Int, mediaID: Int) async throws {
        guard try await self.stars(mediaID: mediaID) != stars else { return }
        try await saveStars(stars, mediaID: mediaID)
    }

    /// A score sits on a list entry: a series on no list goes on Reading.
    internal func list(_ mediaID: Int) async throws {
        guard try await entry(mediaID: mediaID) == nil else { return }
        try await save(TrackerEntry(mediaID: mediaID, status: .reading))
    }
}

extension SeriesRating {
    /// Nil for no score, which trackers send as 0.
    static func stars(_ score: Double?, outOf top: Double) -> Int? {
        guard let score, score > 0 else { return nil }
        return min(max(Int((score / top * 5).rounded()), choices.lowerBound), choices.upperBound)
    }
}

extension AniListClient {
    public func stars(mediaID: Int) async throws -> Int? {
        struct R: Decodable { struct E: Decodable { var score: Double? }; var MediaList: E? }
        let uid: Int
        if let userID { uid = userID } else { uid = try await currentUser().userID }
        do {
            let r: R = try await query(
                "query($mediaId: Int, $userId: Int) { MediaList(mediaId: $mediaId, userId: $userId) { score(format: POINT_100) } }",
                variables: ["mediaId": .int(mediaID), "userId": .int(uid)])
            return SeriesRating.stars(r.MediaList?.score, outOf: 100)
        } catch MangaError.notFound { return nil }
    }

    public func saveStars(_ stars: Int, mediaID: Int) async throws {
        struct R: Decodable { struct E: Decodable { var id: Int }; var SaveMediaListEntry: E? }
        try await list(mediaID)
        let _: R = try await query(
            "mutation($mediaId: Int, $score: Int) { SaveMediaListEntry(mediaId: $mediaId, scoreRaw: $score) { id } }",
            variables: ["mediaId": .int(mediaID), "score": .int(stars * 20)])
    }
}

extension MyAnimeListClient {
    public func stars(mediaID: Int) async throws -> Int? {
        struct R: Decodable { struct S: Decodable { var score: Double? }; var my_list_status: S? }
        let r: R = try await get("/manga/\(mediaID)", query: ["fields": "my_list_status{score}"])
        return SeriesRating.stars(r.my_list_status?.score, outOf: 10)
    }

    public func saveStars(_ stars: Int, mediaID: Int) async throws {
        try await list(mediaID)
        try await patch(mediaID, [("score", String(stars * 2))])
    }
}

extension MangaUpdatesClient {
    private struct Rating: Decodable { var rating: Double? }

    public func stars(mediaID: Int) async throws -> Int? {
        do {
            let r: Rating = try await decode(Self.request("GET", "/series/\(mediaID)/rating"))
            return SeriesRating.stars(r.rating, outOf: 10)
        } catch MangaError.notFound { return nil }
    }

    /// Rated on the series itself, on a list or not.
    public func saveStars(_ stars: Int, mediaID: Int) async throws {
        _ = try await http.send(Self.request("PUT", "/series/\(mediaID)/rating", body: ["rating": stars * 2]))
    }
}
