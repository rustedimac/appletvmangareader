import Foundation

/// Clean-up for old scans: yellowed or gray paper and faded ink.
public enum PictureTone: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The page as scanned.
    case original
    /// Yellowed, brown or gray paper turns white. Ink and art keep their
    /// colors relative to the paper.
    case whitenPaper
    /// Whitens the paper and also darkens faded, gray ink back to black.
    case restoreFaded

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .original: return "Original"
        case .whitenPaper: return "Whiten Paper"
        case .restoreFaded: return "Restore Faded Scan"
        }
    }
}

/// Smoothing for scan grain and JPEG blocks on old or heavily compressed
/// scans (Core Image noise reduction).
public enum PictureDenoise: String, Codable, CaseIterable, Sendable, Identifiable {
    case off
    case low
    case high

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: return "Off"
        case .low: return "Low"
        case .high: return "High"
        }
    }

    /// `CINoiseReduction` noise level: how much small variation is smoothed.
    /// Its sharpness stays 0: on drawn test pages any sharpness (0.4 to 0.6
    /// were tried) put the grain back and left it worse than Off. From
    /// 0.06 thin ink lines soften a little, so High trades a little
    /// line crispness for smooth paper.
    public var noiseLevel: Double {
        switch self {
        case .off: return 0
        case .low: return 0.04
        case .high: return 0.08
        }
    }
}

/// Per-channel levels for one page: `black` maps to 0, `white` to 1, and
/// `gamma` above 1 darkens the tones in between. Values are sRGB-encoded,
/// 0...1, red, green, blue.
public struct ToneLevels: Hashable, Sendable {
    public var black: [Double]
    public var white: [Double]
    public var gamma: Double

    public init(black: [Double], white: [Double], gamma: Double = 1) {
        self.black = black
        self.white = white
        self.gamma = gamma
    }

    public static let identity = ToneLevels(black: [0, 0, 0], white: [1, 1, 1])
    public var isIdentity: Bool { self == .identity }

    /// Multiplier for each channel (`value * scale + bias`).
    public var scale: [Double] { (0..<3).map { 1 / max(0.01, white[$0] - black[$0]) } }
    /// Offset for each channel (`value * scale + bias`).
    public var bias: [Double] { (0..<3).map { -black[$0] * scale[$0] } }

    /// What a channel value becomes, clamped to 0...1.
    public func apply(_ value: Double, channel: Int) -> Double {
        let leveled = min(1, max(0, value * scale[channel] + bias[channel]))
        return gamma == 1 ? leveled : pow(leveled, gamma)
    }
}

/// Finds the paper and ink colors of a scanned page so `PictureTone` can
/// whiten the paper and restore faded ink. Pure arithmetic on a small
/// RGBA copy of the page, so it runs on the device in a millisecond or two
/// and is unit tested with drawn patterns.
public enum PageToneAnalysis {
    /// Paper is never darker than this.
    static let minimumPaper = 0.45
    /// At least this much of the page must be paper: a mostly black page
    /// or a night scene has none to whiten.
    static let minimumPaperShare = 0.25
    /// Paper already this white everywhere needs nothing.
    static let alreadyWhite = 0.975
    /// The paper color maps a little past white, so the grain around it
    /// clips to white too instead of staying speckled gray.
    static let paperHeadroom = 0.96
    /// Faded ink is never pulled up from brighter than this, so a light
    /// page with no real black (a pencil sketch) isn't crushed.
    static let maximumBlack = 0.5
    /// Darkens the mid tones a little after a faded scan's levels.
    static let fadedGamma = 1.15
    /// How far the black point may differ from neutral in each channel.
    static let maximumInkTint = 0.03
    /// Ink lighter than this counts as faded.
    static let fadedInk = 0.12

    /// Rec. 601 brightness of a 0...1 color.
    static func luma(_ c: [Double]) -> Double { c[0] * 0.299 + c[1] * 0.587 + c[2] * 0.114 }

    /// Levels for `tone` from 8-bit RGBA pixels (`bytesPerRow` may pad
    /// rows). Alpha is ignored. Returns `.identity` when the page has no
    /// paper to fix or nothing would change.
    public static func levels(for tone: PictureTone, rgba: [UInt8], width: Int, height: Int,
                              bytesPerRow: Int? = nil) -> ToneLevels {
        guard tone != .original, width > 0, height > 0 else { return .identity }
        let stride = bytesPerRow ?? width * 4
        guard stride >= width * 4, rgba.count >= stride * (height - 1) + width * 4 else { return .identity }

        // Luma histogram (0...255) and the summed color in each bin.
        var count = [Int](repeating: 0, count: 256)
        var sums = [[Double]](repeating: [0, 0, 0], count: 256)
        for y in 0..<height {
            var i = y * stride
            for _ in 0..<width {
                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2])
                // Rec. 601 weights in integers.
                let luma = (r * 299 + g * 587 + b * 114) / 1000
                count[luma] += 1
                sums[luma][0] += Double(r)
                sums[luma][1] += Double(g)
                sums[luma][2] += Double(b)
                i += 4
            }
        }
        let total = width * height

        /// Average color of the pixels whose luma rank falls between the
        /// two fractions (0 darkest ... 1 brightest).
        func bandAverage(_ from: Double, _ to: Double) -> [Double] {
            let lo = Int((Double(total) * from).rounded(.down))
            let hi = max(lo + 1, Int((Double(total) * to).rounded(.up)))
            var seen = 0
            var taken = 0
            var sum = [0.0, 0.0, 0.0]
            for bin in 0..<256 where count[bin] > 0 {
                let start = seen
                seen += count[bin]
                let overlap = min(seen, hi) - max(start, lo)
                guard overlap > 0 else { continue }
                // Pixels in one bin are averaged, so a partial bin adds its
                // mean color times the pixels inside the band.
                let share = Double(overlap) / Double(count[bin])
                for c in 0..<3 { sum[c] += sums[bin][c] * share }
                taken += overlap
                if seen >= hi { break }
            }
            guard taken > 0 else { return [0, 0, 0] }
            return sum.map { $0 / Double(taken) / 255 }
        }

        // Paper: the most common bright tone (manga and comic pages are
        // mostly paper), averaged over a window wide enough for grain.
        // Too little of it (a night scene with a few light lines) means
        // there's no paper to fix.
        let window = 8
        var bestBin = -1
        var bestCount = 0
        for bin in Int(minimumPaper * 255)..<256 {
            let n = count[max(0, bin - window)...min(255, bin + window)].reduce(0, +)
            if n >= bestCount { bestCount = n; bestBin = bin }
        }
        guard bestBin >= 0, Double(bestCount) >= Double(total) * minimumPaperShare else { return .identity }
        var paperSum = [0.0, 0.0, 0.0]
        for bin in max(0, bestBin - window)...min(255, bestBin + window) {
            for c in 0..<3 { paperSum[c] += sums[bin][c] }
        }
        let paper = paperSum.map { $0 / Double(bestCount) / 255 }

        var white = paper.map { min(1, max(0.5, $0 * paperHeadroom)) }
        var black = [0.0, 0.0, 0.0]
        var gamma = 1.0
        if tone == .restoreFaded {
            // Ink: the darkest few percent, less the very darkest specks.
            // Nearly neutral: faded ink keeps its slight paper tint (so a
            // screentone between ink and paper comes out gray), but a
            // black point taken from the darkest pixels of a color page
            // (a blue sky, red clothes) no longer tints the whole page.
            let ink = bandAverage(0.005, 0.04)
            let inkLuma = luma(ink)
            black = ink.map { min(maximumBlack, inkLuma + min(maximumInkTint, max(-maximumInkTint, $0 - inkLuma))) }
            // No real contrast between ink and paper: a blank or washed-out
            // page, which levels would turn into noise. Measured on
            // brightness, not per channel: yellowed paper has little blue,
            // so a per-channel check skipped exactly the faded yellow scans
            // this is for.
            if luma(white) - luma(black) < 0.25 {
                black = [0, 0, 0]
            }
            // Ink that is already black needs no help with the mid tones
            // (screentones would only get heavier).
            gamma = (black.max() ?? 0) > fadedInk ? fadedGamma : 1
        }
        if paper.allSatisfy({ $0 >= alreadyWhite }) {
            white = [1, 1, 1]
        }
        // Tiny changes aren't worth re-rendering the page for.
        let levels = ToneLevels(black: black, white: white, gamma: gamma)
        let change = (0..<3).map { abs(1 - white[$0]) + black[$0] }.max() ?? 0
        return change < 0.01 && gamma == 1 ? .identity : levels
    }
}
