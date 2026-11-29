import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision
import VisionKit

// Shared helpers for the throwaway spike tools. Not product code.

// MARK: - Images

public func loadImage(_ path: String) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

public func resized(_ image: CGImage, scale: CGFloat) -> CGImage {
    let w = max(1, Int((CGFloat(image.width) * scale).rounded())), h = max(1, Int((CGFloat(image.height) * scale).rounded()))
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

/// Crop with a rect in pixel coordinates, origin top-left.
public func cropped(_ image: CGImage, _ r: CGRect) -> CGImage {
    let rr = r.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return image.cropping(to: rr)!
}

public func save(_ image: CGImage, to path: String, quality: Double = 0.85) {
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let type: UTType = path.lowercased().hasSuffix(".png") ? .png : .jpeg
    guard let d = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    CGImageDestinationFinalize(d)
}

// MARK: - Process stats

public func peakFootprintMB() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    guard kr == KERN_SUCCESS else { return -1 }
    return Double(info.ledger_phys_footprint_peak) / 1_048_576
}

public func currentFootprintMB() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    guard kr == KERN_SUCCESS else { return -1 }
    return Double(info.phys_footprint) / 1_048_576
}

public func nowMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

public func median(_ v: [Double]) -> Double {
    guard !v.isEmpty else { return 0 }
    let s = v.sorted(); return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
}

// MARK: - OCR model

/// One recognised line. All geometry is normalised to the full page, origin top-left.
public struct OCRLine: Codable {
    public var text: String
    public var conf: Float
    public var box: [Double]          // x0, y0, x1, y1
    public var quad: [Double]         // tl, tr, br, bl (x, y pairs)
    public var dir: String?           // "ttb", "ltr", "rtl" when the API reports it
    public var para: Int?             // paragraph index (RecognizeDocumentsRequest only)
    public var chars: [[Double]]?     // per-character boxes, when requested
    public var tile: Int?
    public init(text: String, conf: Float, box: [Double], quad: [Double], dir: String? = nil, para: Int? = nil, chars: [[Double]]? = nil, tile: Int? = nil) {
        self.text = text; self.conf = conf; self.box = box; self.quad = quad; self.dir = dir; self.para = para; self.chars = chars; self.tile = tile
    }
}

public struct OCROptions {
    public var engine = "vnA"          // vnA, vnF, swA, swF, doc, live
    public var languages: [String] = []
    public var autoDetect = false
    public var languageCorrection = true
    public var wantChars = false
    public init() {}
}

func flipBox(_ r: CGRect) -> [Double] { [Double(r.minX), Double(1 - r.maxY), Double(r.maxX), Double(1 - r.minY)] }

/// Runs one engine on one image. Returns lines (normalised to this image) and, for Live Text, the transcript.
public func recognize(_ image: CGImage, _ o: OCROptions) async throws -> (lines: [OCRLine], transcript: String?) {
    switch o.engine {
    case "vnA", "vnF":
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = o.engine == "vnA" ? .accurate : .fast
        if !o.languages.isEmpty { req.recognitionLanguages = o.languages }
        req.automaticallyDetectsLanguage = o.autoDetect
        req.usesLanguageCorrection = o.languageCorrection
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([req])
        var out: [OCRLine] = []
        for obs in req.results ?? [] {
            guard let c = obs.topCandidates(1).first else { continue }
            var chars: [[Double]]? = nil
            if o.wantChars {
                chars = []
                var i = c.string.startIndex
                while i < c.string.endIndex {
                    let j = c.string.index(after: i)
                    if let b = try? c.boundingBox(for: i..<j) { chars!.append(flipBox(b.boundingBox)) } else { chars!.append([]) }
                    i = j
                }
            }
            let q = [obs.topLeft, obs.topRight, obs.bottomRight, obs.bottomLeft].flatMap { [Double($0.x), Double(1 - $0.y)] }
            out.append(OCRLine(text: c.string, conf: c.confidence, box: flipBox(obs.boundingBox), quad: q, chars: chars))
        }
        return (out, nil)
    case "swA", "swF":
        var req = RecognizeTextRequest()
        req.recognitionLevel = o.engine == "swA" ? .accurate : .fast
        if !o.languages.isEmpty { req.recognitionLanguages = o.languages.map { Locale.Language(identifier: $0) } }
        req.automaticallyDetectsLanguage = o.autoDetect
        req.usesLanguageCorrection = o.languageCorrection
        let res = try await req.perform(on: image)
        return (res.map { line(from: $0, para: nil, wantChars: o.wantChars) }, nil)
    case "doc":
        var req = RecognizeDocumentsRequest()
        if !o.languages.isEmpty { req.textRecognitionOptions.recognitionLanguages = o.languages.map { Locale.Language(identifier: $0) } }
        req.textRecognitionOptions.automaticallyDetectLanguage = o.autoDetect
        req.textRecognitionOptions.useLanguageCorrection = o.languageCorrection
        let res = try await req.perform(on: image)
        var out: [OCRLine] = []
        var p = 0
        for d in res {
            for para in d.document.paragraphs {
                for l in para.lines { out.append(line(from: l, para: p, wantChars: o.wantChars)) }
                p += 1
            }
        }
        return (out, res.map { $0.document.text.transcript }.joined(separator: "\n"))
    case "live":
        var cfg = ImageAnalyzer.Configuration([.text])
        if !o.languages.isEmpty { cfg.locales = o.languages }
        let analysis = try await ImageAnalyzer().analyze(image, orientation: .up, configuration: cfg)
        return ([], analysis.transcript)
    default:
        fatalError("unknown engine \(o.engine)")
    }
}

func line(from obs: RecognizedTextObservation, para: Int?, wantChars: Bool) -> OCRLine {
    let c = obs.topCandidates(1).first
    let pts = [obs.topLeft, obs.topRight, obs.bottomRight, obs.bottomLeft]
    let q = pts.flatMap { [Double($0.x), Double(1 - $0.y)] }
    let xs = pts.map { Double($0.x) }, ys = pts.map { Double(1 - $0.y) }
    var dir: String? = nil
    switch obs.textDirection {
    case .some(.topToBottom): dir = "ttb"
    case .some(.leftToRight): dir = "ltr"
    case .some(.rightToLeft): dir = "rtl"
    default: dir = nil
    }
    var chars: [[Double]]? = nil
    if wantChars, let c {
        chars = []
        var i = c.string.startIndex
        while i < c.string.endIndex {
            let j = c.string.index(after: i)
            if let b = c.boundingBox(for: i..<j) {
                let p = [b.topLeft, b.topRight, b.bottomRight, b.bottomLeft]
                chars!.append([p.map { Double($0.x) }.min()!, p.map { Double(1 - $0.y) }.min()!, p.map { Double($0.x) }.max()!, p.map { Double(1 - $0.y) }.max()!])
            } else { chars!.append([]) }
            i = j
        }
    }
    return OCRLine(text: c?.string ?? "", conf: c?.confidence ?? 0, box: [xs.min()!, ys.min()!, xs.max()!, ys.max()!], quad: q, dir: dir, para: para, chars: chars)
}

/// Maps a line recognised inside a sub-rectangle (pixel rect, top-left origin) back to full-page normalised coords.
public func remap(_ l: OCRLine, from r: CGRect, pageW: Int, pageH: Int, tile: Int? = nil) -> OCRLine {
    func mx(_ x: Double) -> Double { (Double(r.minX) + x * Double(r.width)) / Double(pageW) }
    func my(_ y: Double) -> Double { (Double(r.minY) + y * Double(r.height)) / Double(pageH) }
    var o = l
    o.box = [mx(l.box[0]), my(l.box[1]), mx(l.box[2]), my(l.box[3])]
    o.quad = stride(from: 0, to: 8, by: 2).flatMap { [mx(l.quad[$0]), my(l.quad[$0 + 1])] }
    o.chars = l.chars?.map { $0.count == 4 ? [mx($0[0]), my($0[1]), mx($0[2]), my($0[3])] : [] }
    o.tile = tile
    return o
}

public func iou(_ a: [Double], _ b: [Double]) -> Double {
    let ix = max(0, min(a[2], b[2]) - max(a[0], b[0])), iy = max(0, min(a[3], b[3]) - max(a[1], b[1]))
    let inter = ix * iy
    let ua = (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter
    return ua > 0 ? inter / ua : 0
}

/// Drops duplicates produced by overlapping tiles: of two strongly overlapping lines keep the more confident / longer one.
public func dedupe(_ lines: [OCRLine]) -> [OCRLine] {
    var keep: [OCRLine] = []
    for l in lines.sorted(by: { ($0.conf, $0.text.count) > ($1.conf, $1.text.count) }) {
        if keep.contains(where: { $0.tile != l.tile && iou($0.box, l.box) > 0.4 }) { continue }
        keep.append(l)
    }
    return keep.sorted { ($0.box[1], $0.box[0]) < ($1.box[1], $1.box[0]) }
}

// MARK: - Args / JSON

public struct Args {
    public var flags: [String: String] = [:]
    public var rest: [String] = []
    public init(_ argv: [String] = Array(CommandLine.arguments.dropFirst())) {
        var i = 0
        while i < argv.count {
            let a = argv[i]
            if a.hasPrefix("--") {
                let k = String(a.dropFirst(2))
                if i + 1 < argv.count, !argv[i + 1].hasPrefix("--") { flags[k] = argv[i + 1]; i += 2 } else { flags[k] = "1"; i += 1 }
            } else { rest.append(a); i += 1 }
        }
    }
    public subscript(_ k: String) -> String? { flags[k] }
    public func has(_ k: String) -> Bool { flags[k] != nil }
}

public func writeJSON<T: Encodable>(_ v: T, to path: String) {
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! e.encode(v).write(to: url)
}

public func readJSON<T: Decodable>(_ type: T.Type, _ path: String) -> T {
    try! JSONDecoder().decode(T.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
}

/// Runs an async body from a command-line tool without blocking the main thread
/// (several of these frameworks hop to the main queue internally).
public func runMain(_ body: @escaping @Sendable () async throws -> Void) -> Never {
    setvbuf(stdout, nil, _IONBF, 0)
    Task {
        do { try await body() } catch { print("ERROR: \(error)"); exit(1) }
        exit(0)
    }
    dispatchMain()
}
