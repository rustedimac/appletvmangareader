import Foundation
import XCTest
@testable import MangaCore

/// Builds the small dictionary the Look Up tests use from
/// `Fixtures/LookupDictionary/fixture.json` (CC BY-SA 4.0, see the NOTICE
/// next to it), once per test run.
enum LookupTestDictionary {
    static let path: String = {
        let url = Bundle.module.url(forResource: "fixture", withExtension: "json", subdirectory: "Fixtures/LookupDictionary")!
        let path = NSTemporaryDirectory() + "lookup-fixture-\(ProcessInfo.processInfo.processIdentifier).sqlite"
        try! LookupDictionaryWriter.write(fixtureJSON: Data(contentsOf: url), to: path)
        return path
    }()

    static let dictionary = try! LookupDictionary(path: path)
    static let finder = WordFinder(dictionary: dictionary)
}
