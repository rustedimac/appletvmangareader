import XCTest
@testable import MangaCore

final class LookupDictionaryTests: XCTestCase {
    private let dictionary = LookupTestDictionary.dictionary

    func testFormsEntriesKanjiPitchAndLevels() {
        let hits = dictionary.hits("猫").filter { $0.common }
        XCTAssertEqual(hits.count, 1)
        XCTAssertFalse(hits[0].isKana)
        let entry = dictionary.entry(hits[0].entry)
        XCTAssertEqual(entry?.headword, "猫")
        XCTAssertEqual(entry?.reading(for: "猫"), "ねこ")
        XCTAssertTrue(entry?.isCommon ?? false)
        XCTAssertTrue(dictionary.hits("ねこ").contains { $0.entry == hits[0].entry && $0.isKana })
        XCTAssertEqual(dictionary.kanji("猫")?.meanings, ["cat"])
        XCTAssertEqual(dictionary.pitch("猫", reading: "ねこ"), [1])
        XCTAssertEqual(dictionary.jlpt(hits[0].entry), 5)
        XCTAssertTrue(dictionary.hits("存在しない言葉").isEmpty)
        XCTAssertNil(dictionary.entry(-5))
        XCTAssertNil(dictionary.kanji("龘"))
        XCTAssertEqual(dictionary.pitch("猫", reading: "びょう"), [])
    }

    func testCommonWordsWrittenWithAKanji() {
        let words = dictionary.words(containing: "大").map(\.text)
        XCTAssertEqual(words, ["大分", "大変", "大きい", "大丈夫"])
        XCTAssertFalse(words.contains("大へん"), "Only common spellings")
        XCTAssertEqual(dictionary.words(containing: "大", limit: 2).count, 2)
        XCTAssertTrue(dictionary.words(containing: "龘").isEmpty)
    }

    func testMeta() {
        XCTAssertEqual(dictionary.meta("schema"), LookupDictionarySchema.version)
        XCTAssertTrue(dictionary.meta("jmdict.version")?.contains("3.6.2") ?? false)
        XCTAssertNil(dictionary.meta("nothing"))
    }

    func testAFileFromAnotherSchemaIsRefused() throws {
        let path = NSTemporaryDirectory() + "lookup-old-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let writer = try LookupDictionaryWriter(path: path)
        try writer.setMeta("schema", "0")
        try writer.finish()
        XCTAssertThrowsError(try LookupDictionary(path: path)) {
            XCTAssertEqual($0 as? LookupDictionaryError, .wrongSchema(found: "0"))
        }
    }

    func testAFileThatIsNotADatabaseIsRefused() throws {
        let path = NSTemporaryDirectory() + "lookup-junk-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        try Data("not a database, a 404 page perhaps".utf8).write(to: URL(fileURLWithPath: path))
        XCTAssertThrowsError(try LookupDictionary(path: path))
        XCTAssertThrowsError(try LookupDictionary(path: path + ".missing"))
    }

    func testEntryJSONUsesTheShortKeysTheBuilderWrites() throws {
        let entry = LookupEntry(id: 7, kanji: [LookupForm(text: "猫", common: true)],
                                readings: [LookupForm(text: "ねこ", common: true, appliesTo: ["猫"])],
                                senses: [LookupSense(partsOfSpeech: ["n"], glosses: ["cat"], misc: ["uk"])])
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(entry), as: UTF8.self),
                       #"{"id":7,"k":[{"c":true,"t":"猫"}],"r":[{"a":["猫"],"c":true,"t":"ねこ"}],"s":[{"g":["cat"],"m":["uk"],"p":["n"]}]}"#)
        XCTAssertEqual(try JSONDecoder().decode(LookupEntry.self, from: encoder.encode(entry)), entry)
        // Extra keys from a newer builder are ignored.
        let kanji = try JSONDecoder().decode(KanjiInfo.self, from: Data(#"{"literal":"猫","meanings":["cat"],"on":["ビョウ"],"kun":["ねこ"],"freq":1702}"#.utf8))
        XCTAssertEqual(kanji.on, ["ビョウ"])
        XCTAssertNil(kanji.grade)
    }

    func testReadingForOneWrittenForm() {
        let entry = LookupEntry(id: 1, kanji: [LookupForm(text: "明日")],
                                readings: [LookupForm(text: "あした"), LookupForm(text: "あす"), LookupForm(text: "みょうにち")], senses: [])
        XCTAssertEqual(entry.reading(for: "明日"), "あした")
        XCTAssertEqual(entry.reading(for: "あす"), "あす")
        let restricted = LookupEntry(id: 2, kanji: [LookupForm(text: "A"), LookupForm(text: "B")],
                                     readings: [LookupForm(text: "えー", appliesTo: ["A"]), LookupForm(text: "びー", appliesTo: ["B"])], senses: [])
        XCTAssertEqual(restricted.reading(for: "B"), "びー")
    }

    func testLookupsFromManyThreads() {
        let finder = LookupTestDictionary.finder
        DispatchQueue.concurrentPerform(iterations: 64) { i in
            let word = ["食べられなかった", "集めてる", "猫", "高くない"][i % 4]
            XCTAssertNotNil(finder.lookup(word).first)
        }
    }
}
