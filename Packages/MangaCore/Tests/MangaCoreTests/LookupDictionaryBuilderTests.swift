import XCTest
@testable import MangaCore

#if os(macOS)
/// Runs tools/learner-dict/build.py on its small test inputs and reads the
/// result with the app's reader, installer included: the Python builder and
/// the Swift reader must agree on one schema.
final class LookupDictionaryBuilderTests: XCTestCase {
    func testTheBuilderWritesWhatTheAppReads() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tool = repo.appendingPathComponent("tools/learner-dict")
        let data = tool.appendingPathComponent("testdata")
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("learner-dict-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", tool.appendingPathComponent("build.py").path,
                             "--jmdict", data.appendingPathComponent("jmdict-eng.json").path,
                             "--kanjidic", data.appendingPathComponent("kanjidic2-all.json").path,
                             "--pitch", data.appendingPathComponent("accents.txt").path,
                             "--jlpt", data.appendingPathComponent("jlpt").path,
                             "--out", out.path, "--version", "20261129",
                             "--jmdict-all", data.appendingPathComponent("jmdict-all.json").path,
                             "--krdict", data.appendingPathComponent("krdict.json").path]
        let pipe = Pipe()
        process.standardOutput = pipe; process.standardError = pipe
        do { try process.run() } catch { throw XCTSkip("python3 isn't available: \(error)") }
        process.waitUntilExit()
        let log = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, log)

        // index.py lists every pack just built, each with its credit; the app finds its manifests there.
        let indexer = Process()
        indexer.executableURL = process.executableURL
        indexer.arguments = ["python3", tool.appendingPathComponent("index.py").path, out.path]
        try indexer.run()
        indexer.waitUntilExit()
        XCTAssertEqual(indexer.terminationStatus, 0)
        let index = try JSONDecoder().decode(LookupPackIndex.self, from: Data(contentsOf: out.appendingPathComponent("learner-index.json")))
        XCTAssertEqual(index.schema, LookupPackIndex.version, "bump INDEX_SCHEMA in index.py together with LookupPackIndex.version")
        let databases = try FileManager.default.contentsOfDirectory(atPath: out.path).filter { $0.hasSuffix(".sqlite.gz") }
        XCTAssertEqual(Set(index.packs.map(\.id)), Set(databases))
        func pack(_ kind: LookupDictionaryFiles.Kind) throws -> LookupDictionaryManifest {
            try index.manifest(for: LookupDictionaryFiles(directory: out, kind: kind))
        }

        // The gzip installs.
        let manifest = try pack(.dictionary)
        XCTAssertEqual(manifest.schema, LookupDictionarySchema.version, "bump SCHEMA in build.py together with LookupDictionarySchema.version")
        XCTAssertEqual(manifest.version, "20261129")
        XCTAssertEqual(manifest.file, "learner-dict.sqlite.gz")
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("NOTICE.md").path))
        let files = LookupDictionaryFiles(directory: out.appendingPathComponent("installed"))
        try files.install(compressed: out.appendingPathComponent(manifest.file), manifest: manifest)

        let dictionary = try LookupDictionary(path: files.database.path)
        XCTAssertEqual(dictionary.meta("built"), "20261129")
        XCTAssertTrue(dictionary.meta("licence")?.contains("CC BY-SA 4.0") ?? false)
        let finder = WordFinder(dictionary: dictionary)
        let match = try XCTUnwrap(finder.lookup("集めてる").first)
        XCTAssertEqual(match.lemma, "集める")
        let card = LookupCard(match: match, dictionary: dictionary)
        XCTAssertEqual(card.reading, "あつめる")
        XCTAssertEqual(card.formDescription, "集めてる = 集める + て-form + progressive (てる)")
        XCTAssertEqual(card.jlpt, 4)
        XCTAssertEqual(card.pitch.first?.accent, 3)
        XCTAssertEqual(card.kanji.first?.strokes, 12)
        XCTAssertTrue(card.senses[0].partsOfSpeech.contains("ichidan verb"))
        XCTAssertEqual(dictionary.kanji("猫")?.meanings, ["cat"])
        // KANJIDIC2's French, Spanish and Portuguese meanings ride along; other languages fall back to English.
        XCTAssertEqual(dictionary.kanji("猫")?.meanings(in: "fr-FR"), ["chat"])
        XCTAssertEqual(dictionary.kanji("食")?.meanings(in: "es"), ["alimento", "comida", "eclipse", "comer"])
        XCTAssertEqual(dictionary.kanji("日")?.meanings(in: "pt-BR"), ["dia", "sol", "Japão"])
        XCTAssertEqual(dictionary.kanji("猫")?.meanings(in: "de"), ["cat"])
        XCTAssertEqual(dictionary.kanji("猫")?.hasMeanings(in: "fr"), true)
        XCTAssertEqual(dictionary.kanji("猫")?.hasMeanings(in: "de"), false)
        let ashita = try XCTUnwrap(finder.lookup("明日").first)
        XCTAssertEqual(ashita.entry.readings.map(\.text).prefix(2), ["あした", "あす"])

        // German meanings: their own file, which installs and fills the card.
        let germanManifest = try pack(.glosses("ger"))
        XCTAssertEqual(germanManifest.file, "learner-gloss-ger.sqlite.gz")
        XCTAssertEqual(germanManifest.entries, 2)
        let germanFiles = LookupDictionaryFiles(directory: out.appendingPathComponent("installed"), kind: .glosses("ger"))
        try germanFiles.install(compressed: out.appendingPathComponent(germanManifest.file), manifest: germanManifest)
        let german = try LookupGlossDictionary(path: germanFiles.database.path)
        let germanCard = LookupCard(match: match, dictionary: dictionary, meaningLanguage: "ger", glosses: german)
        XCTAssertEqual(germanCard.meaningSource, .target)
        XCTAssertEqual(germanCard.senses.first?.glosses, ["sammeln", "versammeln"])
        // No sense of its own carries parts of speech: the English ones all agree, so they're borrowed.
        XCTAssertTrue(germanCard.senses[0].partsOfSpeech.contains("ichidan verb"))
        // Korean meanings from KRDict (testdata/krdict.json): its Korean words name these entries as their
        // Japanese equivalents; one sense per Korean word, KRDict's Korean explanations under it.
        let koreanManifest = try pack(.glosses("kor"))
        XCTAssertEqual(koreanManifest.file, "learner-gloss-kor.sqlite.gz")
        XCTAssertEqual(koreanManifest.entries, 4)
        let koreanFiles = LookupDictionaryFiles(directory: out.appendingPathComponent("installed"), kind: .glosses("kor"))
        try koreanFiles.install(compressed: out.appendingPathComponent(koreanManifest.file), manifest: koreanManifest)
        let korean = try LookupGlossDictionary(path: koreanFiles.database.path)
        XCTAssertEqual(korean.language, "kor")
        let koreanCard = LookupCard(match: match, dictionary: dictionary, meaningLanguage: LookupLanguage.jmdictCode(for: "ko") ?? "",
                                    glosses: korean)
        XCTAssertEqual(koreanCard.meaningSource, .target)
        XCTAssertEqual(koreanCard.senses.map(\.glosses), [["모으다"]])
        XCTAssertEqual(koreanCard.senses.first?.explanations, ["따로 있는 것을 한데 합치다.", "특별한 물건을 구하여 갖추어 가지다."])
        // 明日 is named with three readings: one sense, the explanations of all three KRDict senses.
        XCTAssertEqual(korean.senses(ashita.entry.id)?.first?.explanations?.count, 3)
        // A reading alone that fits two entries is left out, not guessed: 猫 (ねこ) is matched by its kanji
        // and reading, so the other 猫 entry (ねこま) gets nothing.
        XCTAssertNil(korean.senses(2698030))
        // Vietnamese through Korean: KRDict's Vietnamese for the same Korean word, which each sense names.
        let vietnameseManifest = try pack(.glosses("vie"))
        XCTAssertEqual(vietnameseManifest.entries, 4)
        let vietnameseFiles = LookupDictionaryFiles(directory: out.appendingPathComponent("installed"), kind: .glosses("vie"))
        try vietnameseFiles.install(compressed: out.appendingPathComponent(vietnameseManifest.file), manifest: vietnameseManifest)
        let vietnamese = try LookupGlossDictionary(path: vietnameseFiles.database.path)
        let vietnameseCard = LookupCard(match: match, dictionary: dictionary, meaningLanguage: LookupLanguage.jmdictCode(for: "vi") ?? "",
                                        glosses: vietnamese)
        XCTAssertEqual(vietnameseCard.meaningSource, .target)
        XCTAssertEqual(vietnameseCard.senses.map(\.glosses), [["gom", "gộp", "chắp", "chụm"], ["sưu tập", "gom góp"]])
        XCTAssertEqual(vietnameseCard.senses.map(\.via), ["모으다", "모으다"])
        XCTAssertEqual(vietnameseCard.senses.first?.explanations, ["Gộp cái riêng lẻ lại một chỗ."])
        // Arabic splits on the Arabic comma: "قط، هر" is two meanings.
        let arabicManifest = try pack(.glosses("ara"))
        let arabicFiles = LookupDictionaryFiles(directory: out.appendingPathComponent("installed"), kind: .glosses("ara"))
        try arabicFiles.install(compressed: out.appendingPathComponent(arabicManifest.file), manifest: arabicManifest)
        let arabic = try LookupGlossDictionary(path: arabicFiles.database.path)
        XCTAssertEqual(arabic.senses(1467640)?.first?.glosses, ["قط", "هر"])
        // The Korean dictionary's files are built too (read by no app code yet): base ko1, one kg1 file per language.
        let koreanBase = try JSONSerialization.jsonObject(with: Data(contentsOf: out.appendingPathComponent("learner-ko.json"))) as? [String: Any]
        XCTAssertEqual(koreanBase?["schema"] as? String, "ko1")
        XCTAssertEqual(koreanBase?["entries"] as? Int, 12)
        let koreanEnglish = try JSONSerialization.jsonObject(with: Data(contentsOf: out.appendingPathComponent("learner-ko-eng.json"))) as? [String: Any]
        XCTAssertEqual(koreanEnglish?["schema"] as? String, "kg1")
        // MangaCore reads them: 추웠다 (not one of KRDict's listed forms) finds 춥다; 학교 is "school".
        let koreanDictionary = try KoreanDictionary(path: out.appendingPathComponent("learner-ko.sqlite").path)
        let cold = try XCTUnwrap(KoreanWordFinder(dictionary: koreanDictionary).lookup("추웠다").first)
        XCTAssertEqual(cold.entry.word, "춥다")
        XCTAssertEqual(cold.entry.level, .beginner)
        let school = try XCTUnwrap(KoreanWordFinder(dictionary: koreanDictionary).lookup("학교에서").first)
        XCTAssertEqual(school.entry.origin, "學校")
        let koreanMeanings = try KoreanGlossDictionary(path: out.appendingPathComponent("learner-ko-eng.sqlite").path)
        XCTAssertEqual(koreanMeanings.senses(school.entry.id)?.first??.glosses, ["school"])

        // Languages with no meanings in the input get no file.
        XCTAssertThrowsError(try pack(.glosses("swe"))) { XCTAssertEqual($0 as? LookupDictionaryInstallError, .notPublished) }

        // Stroke order (testdata/kanjivg.xml, next to the JMdict input): its own file, strokes in writing order, no variants.
        let strokeManifest = try pack(.strokes)
        XCTAssertEqual(strokeManifest.file, "learner-strokes.sqlite.gz")
        XCTAssertEqual(strokeManifest.entries, 2)
        let strokeFiles = LookupDictionaryFiles(directory: out.appendingPathComponent("installed"), kind: .strokes)
        try strokeFiles.install(compressed: out.appendingPathComponent(strokeManifest.file), manifest: strokeManifest)
        let strokes = try LookupStrokeDictionary(path: strokeFiles.database.path)
        XCTAssertEqual(strokes.strokes("二"), ["M30,30 L80,29", "M20,60c20,-1 50,-1 70,-2"])
        XCTAssertEqual(strokes.strokes("一")?.count, 1)
        XCTAssertNil(strokes.strokes("猫"))
    }
}
#endif
