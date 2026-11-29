import Foundation
import CoreGraphics
import SpikeKit

// ocr-bench: run one OCR engine configuration over a list of page images and write one JSON per page.
//
//   ocr-bench --engine vnA|vnF|swA|swF|doc|live --lang ja-JP [--auto] [--nocorr] [--chars]
//             --variant native|down:<px wide>|up:<factor>|tiled|crops [--crops crops.json]
//             --tag <name> --out <dir> [--repeat 3] <image> ...
//
// One process = one configuration, so the peak phys_footprint reported belongs to that configuration.

struct PageResult: Codable {
    var page: String
    var tag: String
    var engine: String
    var variant: String
    var languages: [String]
    var autoDetect: Bool
    var languageCorrection: Bool
    var imageSize: [Int]
    var processedSize: [Int]
    var pieces: Int
    var firstMs: Double          // first run on this page in this process (the very first page includes model load = cold)
    var warmMs: [Double]
    var warmMedianMs: Double
    var isFirstInProcess: Bool
    var peakFootprintMB: Double
    var footprintAfterMB: Double
    var lines: [OCRLine]
    var transcript: String?
    var error: String?
}

let args = Args()
var opt = OCROptions()
opt.engine = args["engine"] ?? "vnA"
opt.languages = (args["lang"] ?? "").split(separator: ",").map(String.init)
opt.autoDetect = args.has("auto")
opt.languageCorrection = !args.has("nocorr")
opt.wantChars = args.has("chars")
let variant = args["variant"] ?? "native"
let tag = args["tag"] ?? "\(opt.engine)_\(variant)"
let outDir = args["out"] ?? "."
let repeatCount = Int(args["repeat"] ?? "3") ?? 3
let cropMap: [String: [[Double]]] = args["crops"].map { readJSON([String: [[Double]]].self, $0) } ?? [:]
let files = args.rest
let fixedOpt = opt

runMain {
    var first = true
    for f in files {
        guard let full = loadImage(f) else { print("cannot load \(f)"); continue }
        let name = URL(fileURLWithPath: f).deletingPathExtension().lastPathComponent
        // Build the list of pieces to recognise: (image, pixel rect in the full page).
        var pieces: [(CGImage, CGRect)] = []
        var processed = [full.width, full.height]
        let fullRect = CGRect(x: 0, y: 0, width: full.width, height: full.height)
        if variant == "native" {
            pieces = [(full, fullRect)]
        } else if variant.hasPrefix("down:") || variant.hasPrefix("up:") {
            let v = Double(variant.split(separator: ":")[1])!
            let scale = variant.hasPrefix("down:") ? min(1, v / Double(full.width)) : v
            let img = resized(full, scale: scale)
            processed = [img.width, img.height]
            pieces = [(img, fullRect)]
        } else if variant.hasPrefix("tiled") {
            // Tiles about 1.5 phone screens tall (screen ~ 9:19.5), 20% overlap. Optional "tiled:<px wide>" downsizes first.
            let tileH = Int(Double(full.width) * 19.5 / 9.0 * 1.5)
            let step = Int(Double(tileH) * 0.8)
            var y = 0
            while y < full.height {
                let h = min(tileH, full.height - y)
                let r = CGRect(x: 0, y: y, width: full.width, height: h)
                pieces.append((cropped(full, r), r))
                if y + h >= full.height { break }
                y += step
            }
            processed = [full.width, tileH]
        } else if variant == "crops" {
            for b in cropMap[name] ?? [] {
                // pad the ground-truth bubble box by 25% of its size (min 12 px)
                let w = (b[2] - b[0]) * Double(full.width), h = (b[3] - b[1]) * Double(full.height)
                let px = max(12, w * 0.25), py = max(12, h * 0.25)
                let r = CGRect(x: b[0] * Double(full.width) - px, y: b[1] * Double(full.height) - py, width: w + 2 * px, height: h + 2 * py)
                    .integral.intersection(fullRect)
                if r.width > 4, r.height > 4 { pieces.append((cropped(full, r), r)) }
            }
        }
        var lines: [OCRLine] = []
        var transcript: String? = nil
        var err: String? = nil
        var times: [Double] = []
        for rep in 0...(repeatCount) {
            let t0 = nowMs()
            var l: [OCRLine] = []
            var ts: [String] = []
            do {
                for (i, (img, r)) in pieces.enumerated() {
                    let res = try await recognize(img, fixedOpt)
                    l += res.lines.map { remap($0, from: r, pageW: full.width, pageH: full.height, tile: pieces.count > 1 ? i : nil) }
                    if let t = res.transcript { ts.append(t) }
                }
            } catch { err = "\(error)" }
            times.append(nowMs() - t0)
            if rep == 0 { lines = variant.hasPrefix("tiled") ? dedupe(l) : l; transcript = ts.isEmpty ? nil : ts.joined(separator: "\n") }
            if err != nil { break }
        }
        let warm = Array(times.dropFirst())
        let r = PageResult(page: name, tag: tag, engine: fixedOpt.engine, variant: variant, languages: fixedOpt.languages, autoDetect: fixedOpt.autoDetect,
                           languageCorrection: fixedOpt.languageCorrection, imageSize: [full.width, full.height], processedSize: processed, pieces: pieces.count,
                           firstMs: times[0], warmMs: warm, warmMedianMs: median(warm), isFirstInProcess: first,
                           peakFootprintMB: peakFootprintMB(), footprintAfterMB: currentFootprintMB(), lines: lines, transcript: transcript, error: err)
        writeJSON(r, to: "\(outDir)/\(tag)/\(name).json")
        print(String(format: "%@ %@ lines=%d first=%.0fms warm=%.0fms peak=%.0fMB%@", tag, name, lines.count, times[0], median(warm), peakFootprintMB(), err.map { " ERR " + $0 } ?? ""))
        first = false
    }
}
