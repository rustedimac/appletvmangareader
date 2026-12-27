import Foundation

// Komga REST API shapes (verified against Komga 1.30.2). Only the fields the
// app reads are decoded; everything is optional where Komga may omit it.

/// Spring's `Page<T>` wrapper. `number` is zero-based.
struct KomgaPage<T: Decodable>: Decodable {
    var content: [T]
    var last: Bool?
    var number: Int?
    var totalElements: Int?
}

struct KomgaUserDTO: Decodable {
    var id: String
    var email: String?
    var roles: [String]?
}

struct KomgaActuatorInfoDTO: Decodable {
    struct Build: Decodable { var version: String? }
    var build: Build?
}

struct KomgaLibraryDTO: Decodable {
    var id: String
    var name: String
    var unavailable: Bool?
}

struct KomgaSeriesDTO: Decodable {
    struct Metadata: Decodable {
        var title: String?
        var summary: String?
        var status: String?
        var readingDirection: String?
        var genres: [String]?
        var tags: [String]?
        /// A language code ("en"), empty when not set.
        var language: String?
        /// Minimum age in years (Komga's "Age rating"), nil when not set.
        var ageRating: Int?
        struct Link: Decodable { var label: String?; var url: String? }
        var links: [Link]?
    }
    struct BooksMetadata: Decodable {
        var authors: [KomgaAuthorDTO]?
        var tags: [String]?
        var summary: String?
        /// The first book's, "1998-07-22".
        var releaseDate: String?
    }
    var id: String
    var libraryId: String?
    var name: String
    var booksCount: Int?
    var booksUnreadCount: Int?
    var booksInProgressCount: Int?
    var metadata: Metadata?
    var booksMetadata: BooksMetadata?
    var created: Date?
    var lastModified: Date?
    var deleted: Bool?
    var oneshot: Bool?
}

struct KomgaAuthorDTO: Decodable {
    var name: String
    var role: String?
}

struct KomgaBookDTO: Decodable {
    struct Media: Decodable {
        var status: String?
        var mediaType: String?
        var pagesCount: Int?
        /// DIVINA (images), PDF or EPUB.
        var mediaProfile: String?
        var epubDivinaCompatible: Bool?
    }
    struct Metadata: Decodable {
        var title: String?
        var number: String?
        var numberSort: Double?
        var authors: [KomgaAuthorDTO]?
    }
    struct ReadProgress: Decodable {
        /// One-based page.
        var page: Int
        var completed: Bool
        var readDate: Date?
        var lastModified: Date?
    }
    var id: String
    var seriesId: String
    var seriesTitle: String?
    var libraryId: String?
    var name: String
    var number: Double?
    var created: Date?
    var lastModified: Date?
    var media: Media?
    var metadata: Metadata?
    var readProgress: ReadProgress?
    var deleted: Bool?
    var oneshot: Bool?
}

struct KomgaPageDTO: Decodable {
    /// One-based.
    var number: Int
    var fileName: String?
    var mediaType: String?
    var width: Double?
    var height: Double?
}

/// Body of `PATCH api/v1/books/{id}/read-progress`. `page` is one-based.
struct KomgaReadProgressUpdate: Encodable {
    var page: Int?
    var completed: Bool?
}

/// A place in a text EPUB (`api/v1/books/{id}/positions` and `progression`):
/// the section's file inside the book and how far into it.
struct KomgaLocator: Codable {
    struct Locations: Codable {
        var progression: Double?
        /// How far into the book, 0...1.
        var totalProgression: Double?
    }
    var href: String?
    var type: String?
    var locations: Locations?
}

struct KomgaPositionsDTO: Decodable {
    var positions: [KomgaLocator]
}

/// `api/v1/books/{id}/progression`. Komga refuses one that isn't newer
/// than the one it has.
struct KomgaProgression: Codable {
    struct Device: Codable {
        var id: String
        var name: String
    }
    var modified: String?
    var device: Device?
    var locator: KomgaLocator
}

/// Body of `POST api/v1/series/list` and `api/v1/books/list` (Komga 1.19+).
struct KomgaSearch: Encodable {
    var condition: KomgaCondition?
    var fullTextSearch: String?
}

/// A Komga search condition, e.g. `{"libraryId": {"operator": "is", "value": "…"}}`,
/// combined with `anyOf` / `allOf`.
indirect enum KomgaCondition: Encodable, Equatable {
    case `is`(field: String, value: String)
    /// A part of the text.
    case contains(field: String, value: String)
    /// The series has none of `field` (genre, tag).
    case isNull(field: String)
    /// The release date is `after` or `before` an ISO 8601 time.
    case released(String, String)
    case anyOf([KomgaCondition])
    case allOf([KomgaCondition])

    /// Nil for no conditions, the condition itself for one, else `anyOf`.
    static func any(_ conditions: [KomgaCondition]) -> KomgaCondition? {
        conditions.count <= 1 ? conditions.first : .anyOf(conditions)
    }

    static func all(_ conditions: [KomgaCondition?]) -> KomgaCondition? {
        let present = conditions.compactMap { $0 }
        return present.count <= 1 ? present.first : .allOf(present)
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private struct Operator: Encodable {
        var `operator` = "is"
        var value: String
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .is(let field, let value): try c.encode(Operator(value: value), forKey: Key(field))
        case .contains(let field, let value): try c.encode(Operator(operator: "contains", value: value), forKey: Key(field))
        case .isNull(let field): try c.encode(["operator": "isNull"], forKey: Key(field))
        case .released(let op, let time): try c.encode(["operator": op, "dateTime": time], forKey: Key("releaseDate"))
        case .anyOf(let list): try c.encode(list, forKey: Key("anyOf"))
        case .allOf(let list): try c.encode(list, forKey: Key("allOf"))
        }
    }
}
