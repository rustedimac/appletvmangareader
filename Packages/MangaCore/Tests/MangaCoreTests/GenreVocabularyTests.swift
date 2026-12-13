import XCTest
@testable import MangaCore

final class GenreVocabularyTests: XCTestCase {
    func testKnownGenresAliasesAndTranslations() {
        XCTAssertEqual(GenreVocabulary.kind(of: "Romance"), .genre)
        XCTAssertEqual(GenreVocabulary.kind(of: " romance "), .genre)
        XCTAssertEqual(GenreVocabulary.displayName("Science Fiction"), "Sci-Fi")
        XCTAssertEqual(GenreVocabulary.displayName("sci fi"), "Sci-Fi")
        XCTAssertEqual(GenreVocabulary.displayName("SCI-FI"), "Sci-Fi")
        XCTAssertEqual(GenreVocabulary.displayName("恋愛"), "Romance")
        XCTAssertEqual(GenreVocabulary.displayName("로맨스"), "Romance")
        XCTAssertEqual(GenreVocabulary.displayName("Shonen"), "Shounen")
        XCTAssertEqual(GenreVocabulary.kind(of: "Shonen"), .demographic)
    }

    func testEverythingElseIsATag() {
        XCTAssertEqual(GenreVocabulary.kind(of: "Office Workers"), .tag)
        XCTAssertEqual(GenreVocabulary.kind(of: "Time Travel"), .tag)
        XCTAssertNil(GenreVocabulary.entry(for: ""))
        XCTAssertEqual(GenreVocabulary.displayName("  Cats "), "Cats")
    }

    func testEveryNameAndAliasIsUnique() {
        var seen: [String: String] = [:]
        for entry in GenreVocabulary.entries {
            for name in [entry.name] + entry.aliases {
                let key = GenreVocabulary.key(name)
                XCTAssertNil(seen[key].flatMap { $0 == entry.name ? nil : $0 }, "\(name) also belongs to \(seen[key] ?? "")")
                seen[key] = entry.name
            }
        }
    }

    func testChipOrderPutsGenresFirstAndDropsDuplicates() {
        // Suwayomi-style mixed list: tags and genres in the source site's order.
        let chips = GenreVocabulary.chipOrder(["Office Workers", "Romance", "Seinen", "romance", "Comedy", "Cats", "Humor", " "])
        XCTAssertEqual(chips, ["Romance", "Comedy", "Seinen", "Office Workers", "Cats"],
                       "genres, then demographics, then tags; 'Humor' is Comedy again")
    }
}
