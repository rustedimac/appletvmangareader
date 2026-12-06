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

/// A reading tint over every page: warm cream paper or sepia, for long
/// or night reading. Unlike `PictureTone` (which only changes old scans
/// with yellowed paper) it shows on every page, in both readers, as a
/// live view effect: grayscale for sepia, then each channel multiplied.
public enum PageTint: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The page's own colors.
    case original
    /// White paper turns a soft cream; colors stay.
    case warm
    /// Brown and cream, like an old print (pages turn black and white
    /// first, then take the tone).
    case sepia

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .original: return "Original"
        case .warm: return "Warm"
        case .sepia: return "Sepia"
        }
    }

    /// Whether the page turns black and white before the tint.
    public var desaturates: Bool { self == .sepia }

    /// Red, green and blue multipliers (0...1). White paper becomes this
    /// color; black stays black.
    public var multiplier: [Double] {
        switch self {
        case .original: return [1, 1, 1]
        case .warm: return [1, 0.94, 0.82]
        case .sepia: return [1, 0.89, 0.70]
        }
    }

    /// What an sRGB-encoded color becomes, the same arithmetic as the
    /// view effect (SwiftUI `grayscale` then `colorMultiply`).
    public func apply(_ rgb: [Double]) -> [Double] {
        let base = desaturates ? Array(repeating: PageToneAnalysis.luma(rgb), count: 3) : rgb
        return (0..<3).map { min(1, max(0, base[$0] * multiplier[$0])) }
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

/// How one page's tones are corrected. Values are sRGB-encoded, 0...1.
///
/// Two steps, so a page's paper turns white without tinting what is
/// already neutral:
/// 1. The paper's tint (`paper` less its own brightness) is taken out of
///    each pixel in proportion to how much of that tint the pixel carries.
///    Paper carries all of it; a screentone that is half paper, half ink
///    carries half; neutral gray and black carry none, so they keep their
///    color. (Dividing each channel by the paper color instead turned a
///    neutral gray blue.)
/// 2. One brightness stretch for all three channels: `black` maps to 0,
///    `white` to 1, and `gamma` above 1 darkens the tones in between.
public struct ToneLevels: Hashable, Sendable {
    /// The paper's color; neutral (all channels equal) means no tint.
    public var paper: [Double]
    public var black: Double
    public var white: Double
    public var gamma: Double

    public init(paper: [Double] = [1, 1, 1], black: Double = 0, white: Double = 1, gamma: Double = 1) {
        self.paper = paper
        self.black = black
        self.white = white
        self.gamma = gamma
    }

    public static let identity = ToneLevels()
    public var isIdentity: Bool { self == .identity || (tintStrength == 0 && black == 0 && white == 1 && gamma == 1) }

    /// The paper's tint: its color less its brightness.
    public var tint: [Double] {
        let l = PageToneAnalysis.luma(paper)
        return paper.map { $0 - l }
    }

    private var tintStrength: Double { tint.reduce(0) { $0 + $1 * $1 } }

    /// How much of the paper's tint `rgb` carries, 0...1: its own tint
    /// measured along the paper's, and only as far as it points the same
    /// way. A mix of paper and gray ink points exactly the paper's way; a
    /// red or a skin tone only partly does, so it keeps most of its color
    /// (taking the full share off turned red pink).
    public func tintShare(_ rgb: [Double]) -> Double {
        let strength = tintStrength
        guard strength > 1e-6 else { return 0 }
        let l = PageToneAnalysis.luma(rgb)
        let t = tint
        let own = rgb.map { $0 - l }
        let along = (0..<3).reduce(0.0) { $0 + own[$1] * t[$1] }
        guard along > 0 else { return 0 }
        let ownStrength = own.reduce(0) { $0 + $1 * $1 }
        let alignment = along * along / (ownStrength * strength)  // cos² of the angle
        return min(1, along / strength) * alignment * alignment
    }

    /// What a color becomes, each channel clamped to 0...1.
    public func apply(_ rgb: [Double]) -> [Double] {
        let share = tintShare(rgb)
        let t = tint
        let range = max(0.01, white - black)
        return (0..<3).map { c in
            let untinted = rgb[c] - share * t[c]
            let leveled = min(1, max(0, (untinted - black) / range))
            return gamma == 1 ? leveled : pow(leveled, gamma)
        }
    }

    /// A Core Image color cube (RGBA floats, red changing fastest) holding
    /// `apply` for sRGB-encoded input.
    public func cube(dimension n: Int) -> [Float] {
        var data = [Float]()
        data.reserveCapacity(n * n * n * 4)
        let step = 1 / Double(n - 1)
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let out = apply([Double(r) * step, Double(g) * step, Double(b) * step])
                    data += [Float(out[0]), Float(out[1]), Float(out[2]), 1]
                }
            }
        }
        return data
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
    /// Ink lighter than this counts as faded.
    static let fadedInk = 0.12
    /// A pixel this far from neutral (after the paper's own tint, scaled
    /// to the pixel's brightness, is taken out) counts as colored.
    static let colorfulDistance = 0.12
    /// A page with more colored pixels than this is color art, not a
    /// faded black-and-white scan: Restore Faded Scan leaves its ink
    /// alone (pulling a color page's darkest tones down to black crushed
    /// skies and skin; measured on Pepper&Carrot pages at 0.14 to 0.75,
    /// manga and old scans at 0.00).
    static let colorfulPageShare = 0.10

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

        var levels = ToneLevels(paper: paper, white: min(1, max(0.5, luma(paper) * paperHeadroom)))
        if paper.allSatisfy({ $0 >= alreadyWhite }) {
            levels.paper = [1, 1, 1]
            levels.white = 1
        }
        if tone == .restoreFaded, colorfulShare(rgba: rgba, width: width, height: height, stride: stride,
                                                paper: paper) <= colorfulPageShare {
            // Ink: the darkest few percent, less the very darkest specks,
            // with the paper's tint taken out as for every pixel. One
            // neutral level, so a color page's darkest pixels (a blue sky,
            // red clothes) can't tint the page.
            let ink = bandAverage(0.005, 0.04)
            let share = levels.tintShare(ink)
            let tint = levels.tint
            let inkLuma = luma((0..<3).map { ink[$0] - share * tint[$0] })
            levels.black = min(maximumBlack, inkLuma)
            // No real contrast between ink and paper: a blank or washed-out
            // page, which levels would turn into noise. Measured on
            // brightness, not per channel: yellowed paper has little blue.
            if levels.white - levels.black < 0.25 {
                levels.black = 0
            }
            // Ink that is already black needs no help with the mid tones
            // (screentones would only get heavier).
            levels.gamma = levels.black > fadedInk ? fadedGamma : 1
        }
        // Tiny changes aren't worth re-rendering the page for. Paper that
        // is already white (most digital releases) comes out here: Whiten
        // Paper has nothing to do on such pages.
        let change = max(abs(1 - levels.white), levels.black, levels.tint.map(abs).max() ?? 0)
        return change < 0.01 && levels.gamma == 1 ? .identity : levels
    }

    /// The share of pixels with real color: their own tint, less the
    /// paper's tint scaled to their brightness (so paper and gray ink on
    /// yellowed paper count as neutral), is over `colorfulDistance`.
    static func colorfulShare(rgba: [UInt8], width: Int, height: Int, stride: Int, paper: [Double]) -> Double {
        let paperLuma = max(0.01, luma(paper))
        let tint = paper.map { $0 - paperLuma }
        var colored = 0
        for y in 0..<height {
            var i = y * stride
            for _ in 0..<width {
                let c = [Double(rgba[i]) / 255, Double(rgba[i + 1]) / 255, Double(rgba[i + 2]) / 255]
                let l = luma(c)
                let scale = l / paperLuma
                let distance = (0..<3).map { abs((c[$0] - l) - tint[$0] * scale) }.max() ?? 0
                if distance > colorfulDistance { colored += 1 }
                i += 4
            }
        }
        return Double(colored) / Double(max(1, width * height))
    }
}
