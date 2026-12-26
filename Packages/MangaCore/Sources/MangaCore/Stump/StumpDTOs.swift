import Foundation

// Replies of Stump's GraphQL API, checked against 0.1.14 and 0.1.16. Each
// query asks for a different part of a type, so nearly everything is optional.

struct StumpPage<T: Decodable>: Decodable {
    struct Info: Decodable { var totalPages: Int?; var totalItems: Int? }
    var nodes: [T]
    var pageInfo: Info?
}

struct StumpTag: Decodable { var name: String }

struct StumpLibrary: Decodable {
    struct Config: Decodable { var defaultReadingDir: String?; var defaultReadingMode: String? }
    var id: String?
    var name: String?
    var config: Config?
}

/// The metadata of a series or of a book; the two share most names.
struct StumpMetadata: Decodable {
    var summary: String?
    var genres: [String]?
    var writers: [String]?
    var pencillers: [String]?
    var links: [String]?
    var status: String?
    var ageRating: Int?
    var language: String?
    /// A decimal, sent as a string.
    var number: FlexibleNumber?
}

struct StumpSeries: Decodable {
    var id: String
    var resolvedName: String?
    var resolvedDescription: String?
    var libraryId: String?
    var createdAt: Date?
    var updatedAt: Date?
    var mediaCount: Int?
    var unreadCount: Int?
    var metadata: StumpMetadata?
    var tags: [StumpTag]?
    var library: StumpLibrary?
    var media: [StumpMedia]?
}

struct StumpMedia: Decodable {
    struct Progress: Decodable {
        struct Locator: Decodable {
            struct Locations: Decodable { var fragments: [String]? }
            var locations: Locations?
        }
        var page: Int?
        var updatedAt: Date?
        var locator: Locator?
    }
    struct Finished: Decodable { var completedAt: Date?; var dnf: Bool? }
    struct Analysis: Decodable {
        struct Size: Decodable { var width: Int; var height: Int }
        var dimensions: [Size]?
    }
    var id: String?
    var resolvedName: String?
    var `extension`: String?
    var pages: Int?
    var status: String?
    var seriesPosition: Int?
    var updatedAt: Date?
    var createdAt: Date?
    var metadata: StumpMetadata?
    var tags: [StumpTag]?
    var readProgress: Progress?
    var readHistory: [Finished]?
    var analysisData: Analysis?
    var series: StumpSeries?
}
