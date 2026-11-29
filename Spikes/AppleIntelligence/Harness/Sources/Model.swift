import SwiftUI
import AVFoundation
import Translation
import FoundationModels
import VisionKit
#if canImport(LearnerKit)
import LearnerKit   // when built as a package; in the harness the sources are compiled into the app
#endif

// Throwaway harness model: page -> OCR bubbles -> tap -> words -> entry card.

struct Report: Codable {
    var device = ""
    var os = ""
    var page = ""
    var ocrOK = false
    var ocrError: String?
    var ocrMs = 0.0
    var lines = 0
    var bubbles = 0
    var liveTextSupported = false
    var translationStatus = ""
    var translationResult: String?
    var translationError: String?
    var translationMs: Double?
    var foundationModels = ""
    var jaVoices: [String] = []
    var dictionaryOK = false
    var selectedSentence: String?
    var selectedWord: String?
    var segmentMs: Double?
    var ankiURLBytes: Int?
    var canOpenAnki: Bool?
}

@MainActor
final class Model: ObservableObject {
    @Published var image: CGImage?
    @Published var bubbles: [Bubble] = []
    @Published var selected: Bubble?
    @Published var tokens: [Token] = []
    @Published var tokenIndex: Int?
    @Published var card: EntryCard?
    @Published var ruby: [RubySpan] = []
    @Published var translation: String?
    @Published var translating = false
    @Published var status = "Loading…"
    @Published var saved: [SavedWord] = []
    @Published var lastAnkiURL: URL?
    @Published var showBoxes = true
    @Published var liveText = false
    @Published var report = Report()

    var finder: WordFinder?
    var posNames: [String: String] = [:]
    let speech = AVSpeechSynthesizer()
    let args = UserDefaults.standard
    var pagePath: String { args.string(forKey: "page") ?? "" }
    var pageTitle: String { args.string(forKey: "title") ?? "Sample page" }

    func start() async {
        #if os(iOS)
        report.device = UIDevice.current.name + " / " + UIDevice.current.model
        #else
        report.device = "Mac"
        #endif
        report.os = ProcessInfo.processInfo.operatingSystemVersionString
        report.page = (pagePath as NSString).lastPathComponent
        if let dictPath = args.string(forKey: "dict"), let d = try? JapaneseDictionary(path: dictPath) {
            finder = WordFinder(dict: d); report.dictionaryOK = true
        }
        report.liveTextSupported = ImageAnalyzer.isSupported
        report.foundationModels = "\(SystemLanguageModel.default.availability)"
        report.jaVoices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ja") }.map { "\($0.name) q\($0.quality.rawValue)" }
        let st = await LanguageAvailability(preferredStrategy: .highFidelity).status(from: .init(identifier: "ja"), to: .init(identifier: "en"))
        let st2 = await LanguageAvailability(preferredStrategy: .lowLatency).status(from: .init(identifier: "ja"), to: .init(identifier: "en"))
        report.translationStatus = "highFidelity: \(st), lowLatency: \(st2)"
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: pagePath) as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            status = "Cannot load page \(pagePath)"; writeReport(); return
        }
        image = cg
        do {
            let r = try await BubbleOCR.recognize(cg)
            bubbles = r.bubbles; report.ocrOK = true; report.ocrMs = r.ms; report.lines = r.lineCount; report.bubbles = r.bubbles.count
            status = String(format: "OCR %.0f ms · %d lines · %d bubbles", r.ms, r.lineCount, r.bubbles.count)
        } catch {
            report.ocrError = "\(error)"; status = "OCR failed: \(error.localizedDescription)"
        }
        // scripted tap for screenshots: -tapX 0.4 -tapY 0.85 [-word 集めてる] [-autoTranslate YES]
        if args.object(forKey: "tapX") != nil {
            tap(CGPoint(x: args.double(forKey: "tapX"), y: args.double(forKey: "tapY")))
            if let w = args.string(forKey: "word"), let i = tokens.firstIndex(where: { $0.surface == w }) { select(i) }
            if args.bool(forKey: "autoTranslate") { await translate() }
            if args.bool(forKey: "autoSave") { saveWord() }
        }
        writeReport()
    }

    func writeReport() {
        guard let p = args.string(forKey: "report") else { return }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try? e.encode(report).write(to: URL(fileURLWithPath: p))
    }

    /// Tap at a normalised page point: pick the bubble, then the word under the finger.
    func tap(_ p: CGPoint) {
        let hit = bubbles.first { $0.box.insetBy(dx: -0.012, dy: -0.012).contains(p) }
            ?? bubbles.min { dist($0.box, p) < dist($1.box, p) }.flatMap { dist($0.box, p) < 0.05 ? $0 : nil }
        guard let b = hit else { selected = nil; return }
        selected = b; translation = nil
        let text = b.text
        let t0 = Date()
        tokens = finder?.segment(text) ?? []
        report.segmentMs = Date().timeIntervalSince(t0) * 1000
        ruby = finder?.furigana(text) ?? [RubySpan(text: text, ruby: nil)]
        report.selectedSentence = text
        // character under the finger -> token
        let chars = b.chars
        var best: (Int, CGFloat)? = nil
        for (i, c) in chars.enumerated() where !c.box.isNull {
            let d = c.box.contains(p) ? 0 : hypot(c.box.midX - p.x, c.box.midY - p.y)
            if best == nil || d < best!.1 { best = (i, d) }
        }
        if let (ci, _) = best, let ti = tokens.firstIndex(where: { $0.range.contains(ci) && $0.match != nil }) { select(ti) }
        else if let ti = tokens.firstIndex(where: { $0.match != nil && Kana.hasKanji($0.surface) }) ?? tokens.firstIndex(where: { $0.match != nil }) { select(ti) }
        else { tokenIndex = nil; card = nil }
    }

    func dist(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }

    func select(_ i: Int) {
        guard tokens.indices.contains(i), let sel = selected else { return }
        tokenIndex = i
        card = finder?.card(for: tokens[i], in: sel.text, posNames: posNames)
        report.selectedWord = card?.word
    }

    func translate() async {
        guard let s = selected?.text else { return }
        translating = true; defer { translating = false }
        let t0 = Date()
        do {
            let session = TranslationSession(installedSource: .init(identifier: "ja"), target: .init(identifier: "en"), preferredStrategy: .highFidelity)
            let r = try await session.translate(s)
            translation = r.targetText
            report.translationResult = r.targetText; report.translationMs = Date().timeIntervalSince(t0) * 1000
        } catch {
            translation = "Translation unavailable here: \(error.localizedDescription)"
            report.translationError = "\(error)"
        }
        writeReport()
    }

    func speak(_ text: String) {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "ja-JP"); u.rate = 0.42
        speech.speak(u)
    }

    func saveWord() {
        guard let c = card else { return }
        saved.insert(SavedWord(card: c, seriesTitle: pageTitle, chapter: "—", page: 1, bubbleBox: selected.map { [$0.box.minX, $0.box.minY, $0.box.maxX, $0.box.maxY].map(Double.init) }), at: 0)
        let url = AnkiExport.addNoteURL(noteType: "Manga Vocab", deck: "Manga::Mined", fields: AnkiExport.fields(for: c, source: pageTitle), tags: ["manga"], xSuccess: "learnerharness://added")
        lastAnkiURL = url
        report.ankiURLBytes = url?.absoluteString.utf8.count
        #if os(iOS)
        if let url { report.canOpenAnki = UIApplication.shared.canOpenURL(url) }
        #endif
        writeReport()
    }
}
