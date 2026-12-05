import XCTest
@testable import MangaCore

/// Speed and accuracy of Apple's on-device model picking a meaning
/// (docs/LOOKUP.md, "Meaning in context"). Runs only on a Mac with Apple
/// Intelligence on (macOS 26); skipped everywhere else, including CI
/// simulators, whose model fails every request. Made-up sentences; prints a
/// table (seconds per pick, cold and warm) for the benchmark notes.
final class ModelPickBenchmarkTests: XCTestCase {
    struct Case {
        var sentence: String
        var surface: String
        /// The kana (or kanji) the word is looked up by.
        var lookup: String
        /// The entry and the first gloss of the sense that fits.
        var word: String
        var gloss: String
    }

    static let cases: [Case] = [
        Case(sentence: "今日はあついね。外に出たくない", surface: "あつい", lookup: "あつい", word: "暑い", gloss: "hot"),
        Case(sentence: "このスープはあついから気をつけて", surface: "あつい", lookup: "あつい", word: "熱い", gloss: "hot (to the touch)"),
        Case(sentence: "この辞書はあつくて重い", surface: "あつくて", lookup: "あつくて", word: "厚い", gloss: "thick"),
        Case(sentence: "このケーキ結構おいしいね", surface: "結構", lookup: "結構", word: "結構", gloss: "rather"),
        Case(sentence: "お茶はもう結構です", surface: "結構", lookup: "結構", word: "結構", gloss: "not needing (any more of something)"),
        Case(sentence: "宿題を忘れた！大変だ", surface: "大変", lookup: "大変", word: "大変", gloss: "serious"),
        Case(sentence: "犬をかいたいな", surface: "かい", lookup: "かいたい", word: "飼う", gloss: "to keep (a pet or other animal)"),
        Case(sentence: "駅でパンをかった", surface: "かった", lookup: "かった", word: "買う", gloss: "to buy"),
        Case(sentence: "あめが降ってきた", surface: "あめ", lookup: "あめ", word: "雨", gloss: "rain"),
        Case(sentence: "子どもにあめをあげた", surface: "あめ", lookup: "あめ", word: "飴", gloss: "(hard) candy"),
    ]

    func testOnDeviceModelPicks() async throws {
        #if canImport(FoundationModels) && os(macOS)
        guard #available(macOS 26, *), OnDeviceSensePicker.isAvailable else {
            throw XCTSkip("Apple Intelligence isn't available on this Mac")
        }
        let finder = LookupTestDictionary.finder
        for style in OnDeviceSensePicker.Style.allCases {
            var right = 0, times: [Double] = []
            for (n, c) in Self.cases.enumerated() {
                // As the app does: the word as the splitter finds it in the sentence, with its usage.
                let token = finder.segment(c.sentence).first { $0.surface == c.surface && $0.match != nil }
                let matches = token.map { [$0.match!] + $0.alternatives } ?? finder.lookup(c.lookup)
                let usage = token?.usage
                var group = LookupCandidates.undecided(matches, usage: usage, translation: nil)
                if group.isEmpty { group = [0] }
                let options = ModelPick.options(matches, candidates: group, usage: usage)
                if options.count < 2 {
                    // The grammar alone settled it: no model needed.
                    let o = options.first
                    let ok = o.map { matches[$0.candidate].entry.headword == c.word && $0.glosses.first == c.gloss } ?? false
                    if ok { right += 1 }
                    print("MODELPICK \(style) \(n + 1) grammar \(ok ? "OK " : "BAD") \(c.sentence) -> \(o.map { $0.glosses.first ?? "" } ?? "-")")
                    continue
                }
                guard let result = await OnDeviceSensePicker.pick(sentence: c.sentence, surface: c.surface, options: options,
                                                                  style: style) else {
                    print("MODELPICK \(style) \(n + 1) \(c.sentence): no answer")
                    continue
                }
                let word = matches[result.option.candidate].entry.headword
                let gloss = result.option.glosses.first ?? ""
                let ok = word == c.word && gloss == c.gloss
                if ok { right += 1 }
                times.append(result.seconds)
                print(String(format: "MODELPICK %@ %2d %.2f s %@ %@ -> %@ %@ (%d options) [%@ | %@]", "\(style)", n + 1, result.seconds,
                             ok ? "OK " : "BAD", c.sentence, word, gloss, options.count, result.translation ?? "-", result.meaning ?? "-"))
            }
            let warm = times.dropFirst()
            print(String(format: "MODELPICK %@ %d of %d right; first %.2f s; warm mean %.2f s, max %.2f s", "\(style)", right,
                         Self.cases.count, times.first ?? 0, warm.isEmpty ? 0 : warm.reduce(0, +) / Double(warm.count), warm.max() ?? 0))
        }
        #else
        throw XCTSkip("The on-device model runs on macOS only in tests")
        #endif
    }
}
