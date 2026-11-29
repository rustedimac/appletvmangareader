import Foundation
import Vision
import CoreGraphics
#if canImport(LearnerKit)
import LearnerKit   // when built as a package; in the harness the sources are compiled into the app
#endif

// On-device OCR of a page into speech-bubble blocks, with per-character boxes for tap mapping.

struct OCRChar { var ch: Character; var box: CGRect }          // normalised, origin top-left
struct OCRLineBox { var text: String; var box: CGRect; var chars: [OCRChar]; var vertical: Bool }
struct Bubble: Identifiable {
    let id = UUID()
    var lines: [OCRLineBox]            // in reading order
    var box: CGRect
    var text: String { lines.map(\.text).joined() }
    /// character offset in `text` and its box
    var chars: [OCRChar] { lines.flatMap(\.chars) }
}

enum BubbleOCR {
    static func recognize(_ image: CGImage) async throws -> (bubbles: [Bubble], ms: Double, lineCount: Int) {
        let t0 = Date()
        var req = RecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = [Locale.Language(identifier: "ja-JP")]
        req.usesLanguageCorrection = true
        let obs = try await req.perform(on: image)
        var lines: [OCRLineBox] = []
        for o in obs {
            guard let c = o.topCandidates(1).first, !c.string.isEmpty else { continue }
            let pts = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft]
            let xs = pts.map { CGFloat($0.x) }, ys = pts.map { CGFloat(1 - $0.y) }
            let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            var chars: [OCRChar] = []
            var i = c.string.startIndex
            while i < c.string.endIndex {
                let j = c.string.index(after: i)
                var b = CGRect.null
                if let r = c.boundingBox(for: i..<j) {
                    let p = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]
                    let px = p.map { CGFloat($0.x) }, py = p.map { CGFloat(1 - $0.y) }
                    b = CGRect(x: px.min()!, y: py.min()!, width: px.max()! - px.min()!, height: py.max()! - py.min()!)
                }
                chars.append(OCRChar(ch: c.string[i], box: b)); i = j
            }
            // pixel aspect matters for "vertical": compare in image pixels
            let wpx = box.width * CGFloat(image.width), hpx = box.height * CGFloat(image.height)
            lines.append(OCRLineBox(text: c.string, box: box, chars: chars, vertical: hpx > wpx * 1.2))
        }
        let bubbles = cluster(lines, aspect: CGFloat(image.width) / CGFloat(image.height))
        return (bubbles, Date().timeIntervalSince(t0) * 1000, lines.count)
    }

    /// Union neighbouring lines: vertical columns side by side, horizontal lines stacked.
    static func cluster(_ lines: [OCRLineBox], aspect: CGFloat) -> [Bubble] {
        let n = lines.count
        var parent = Array(0..<n)
        func find(_ a: Int) -> Int { var a = a; while parent[a] != a { parent[a] = parent[parent[a]]; a = parent[a] }; return a }
        for i in 0..<n {
            for j in (i + 1)..<max(i + 1, n) {
                let a = lines[i], b = lines[j]
                // work in a square-pixel space
                let ar = CGRect(x: a.box.minX * aspect, y: a.box.minY, width: a.box.width * aspect, height: a.box.height)
                let br = CGRect(x: b.box.minX * aspect, y: b.box.minY, width: b.box.width * aspect, height: b.box.height)
                if a.vertical && b.vertical {
                    let gap = max(ar.minX, br.minX) - min(ar.maxX, br.maxX), ov = min(ar.maxY, br.maxY) - max(ar.minY, br.minY)
                    if gap < 0.9 * min(ar.width, br.width), ov > -0.3 * min(ar.height, br.height) { parent[find(i)] = find(j) }
                } else if !a.vertical && !b.vertical {
                    let gap = max(ar.minY, br.minY) - min(ar.maxY, br.maxY), ov = min(ar.maxX, br.maxX) - max(ar.minX, br.minX)
                    if gap < 0.9 * min(ar.height, br.height), ov > 0.2 * min(ar.width, br.width) { parent[find(i)] = find(j) }
                }
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in 0..<n { groups[find(i), default: []].append(i) }
        return groups.values.map { g in
            let vertical = g.filter { lines[$0].vertical }.count * 2 >= g.count
            let sorted = g.sorted { vertical ? lines[$0].box.minX > lines[$1].box.minX : lines[$0].box.minY < lines[$1].box.minY }
            let box = sorted.reduce(CGRect.null) { $0.union(lines[$1].box) }
            return Bubble(lines: sorted.map { lines[$0] }, box: box)
        }.sorted { ($0.box.minY, -$0.box.minX) < ($1.box.minY, -$1.box.minX) }
    }
}
