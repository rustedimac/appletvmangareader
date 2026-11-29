import Foundation
import Translation
import SpikeKit

// translate-bench: on-device Translation framework from the command line (no UI, no downloads).
//   translate-bench --from ja --to en [--strategy high|low|default] --in items.json --out result.json
// items.json: [{"id": "...", "text": "..."}]
// Uses TranslationSession(installedSource:target:) (macOS/iOS 26+), which never asks for a download:
// if the pair is not installed the error is recorded verbatim.

struct Item: Codable { var id: String; var text: String }
struct OutItem: Codable { var id: String; var source: String; var target: String?; var ms: Double?; var error: String? }
struct Result: Codable {
    var from: String, to: String, strategy: String
    var statusBefore: String
    var isReady: Bool?
    var canRequestDownloads: Bool?
    var prepareMs: Double?
    var prepareError: String?
    var sequentialTotalMs: Double
    var sequentialMedianMs: Double
    var firstItemMs: Double?
    var batchMs: [Double]
    var batchMedianMs: Double
    var batchError: String?
    var chars: Int
    var peakFootprintMB: Double
    var items: [OutItem]
}

let args = Args()
let from = args["from"] ?? "ja", to = args["to"] ?? "en"
let strategyName = args["strategy"] ?? "high"
let items = readJSON([Item].self, args["in"]!)
let outPath = args["out"]!

runMain {
    let src = Locale.Language(identifier: from), dst = Locale.Language(identifier: to)
    let strategy: TranslationSession.Strategy? = strategyName == "high" ? .highFidelity : (strategyName == "low" ? .lowLatency : nil)
    let avail = strategy.map { LanguageAvailability(preferredStrategy: $0) } ?? LanguageAvailability()
    let status = await avail.status(from: src, to: dst)
    let session = strategy.map { TranslationSession(installedSource: src, target: dst, preferredStrategy: $0) } ?? TranslationSession(installedSource: src, target: dst)
    var res = Result(from: from, to: to, strategy: strategyName, statusBefore: "\(status)", isReady: await session.isReady, canRequestDownloads: session.canRequestDownloads,
                     prepareMs: nil, prepareError: nil, sequentialTotalMs: 0, sequentialMedianMs: 0, firstItemMs: nil, batchMs: [], batchMedianMs: 0, batchError: nil,
                     chars: items.reduce(0) { $0 + $1.text.count }, peakFootprintMB: 0, items: [])
    print("status \(status) isReady \(String(describing: res.isReady)) canRequestDownloads \(String(describing: res.canRequestDownloads))")
    if status == .installed {
        let t0 = nowMs()
        do { try await session.prepareTranslation(); res.prepareMs = nowMs() - t0 } catch { res.prepareError = "\(error)" }
    }
    var times: [Double] = []
    for it in items {
        let t = nowMs()
        do {
            let r = try await session.translate(it.text)
            let ms = nowMs() - t; times.append(ms)
            res.items.append(OutItem(id: it.id, source: it.text, target: r.targetText, ms: ms, error: nil))
        } catch {
            res.items.append(OutItem(id: it.id, source: it.text, target: nil, ms: nil, error: "\(error) | \(error.localizedDescription)"))
            if res.items.count >= 3 && times.isEmpty { break }   // nothing works: stop early
        }
    }
    res.firstItemMs = times.first
    res.sequentialTotalMs = times.reduce(0, +); res.sequentialMedianMs = median(times)
    if !times.isEmpty {
        for _ in 0..<3 {
            let t = nowMs()
            do {
                _ = try await session.translations(from: items.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: $0.id) })
                res.batchMs.append(nowMs() - t)
            } catch { res.batchError = "\(error)"; break }
        }
        res.batchMedianMs = median(res.batchMs)
    }
    res.peakFootprintMB = peakFootprintMB()
    writeJSON(res, to: outPath)
    print(String(format: "%@→%@ [%@] items=%d ok=%d seqTotal=%.0fms median=%.0fms batch=%.0fms peak=%.0fMB", from, to, strategyName, items.count, times.count, res.sequentialTotalMs, res.sequentialMedianMs, res.batchMedianMs, res.peakFootprintMB))
    for i in res.items.prefix(6) { print("  \(i.source.replacingOccurrences(of: "\n", with: " ")) => \(i.target ?? i.error ?? "")") }
}
