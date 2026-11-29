import Foundation
import XCTest
@testable import MangaCore

/// Builds the small dictionary the Look Up tests use from
/// `Fixtures/LookupDictionary/fixture.json` (CC BY-SA 4.0, see the NOTICE
/// next to it), once per test run.
enum LookupTestDictionary {
    private struct Fixture: Decodable {
        var source: String
        var entries: [LookupEntry]
        var kanji: [KanjiInfo]
        var pitch: [[String]]
        var jlpt: [[Int]]
    }

    static let path: String = {
        let url = Bundle.module.url(forResource: "fixture", withExtension: "json", subdirectory: "Fixtures/LookupDictionary")!
        let fixture = try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let path = NSTemporaryDirectory() + "lookup-fixture-\(ProcessInfo.processInfo.processIdentifier).sqlite"
        let writer = try! LookupDictionaryWriter(path: path)
        try! writer.setMeta("jmdict.version", fixture.source)
        for e in fixture.entries { try! writer.add(e) }
        for k in fixture.kanji { try! writer.add(k) }
        for p in fixture.pitch { try! writer.addPitch(text: p[0], reading: p[1], accents: p[2].split(separator: ",").compactMap { Int($0) }) }
        for j in fixture.jlpt { try! writer.addJLPT(entry: j[0], level: j[1]) }
        try! writer.finish()
        return path
    }()

    static let dictionary = try! LookupDictionary(path: path)
    static let finder = WordFinder(dictionary: dictionary)
}
