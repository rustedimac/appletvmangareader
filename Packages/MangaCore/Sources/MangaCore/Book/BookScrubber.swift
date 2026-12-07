import Foundation

/// The book reader's position slider (iPhone and iPad bottom bar). A book
/// is paginated one section at a time, so its total page count isn't known;
/// the slider runs over the whole book by section, with the place inside
/// the current section as a fraction, the same measure the position line's
/// percentage uses.
public enum BookScrubber {
    /// Where the reader is in the whole book, 0...1.
    public static func position(section: Int, fraction: Double, sectionCount: Int) -> Double {
        guard sectionCount > 0 else { return 0 }
        let within = min(max(fraction, 0), 1)
        return min(1, max(0, (Double(min(max(section, 0), sectionCount - 1)) + within) / Double(sectionCount)))
    }

    /// The section a slider position opens, and how far into it.
    public static func target(position: Double, sectionCount: Int) -> (section: Int, fraction: Double) {
        guard sectionCount > 0 else { return (0, 0) }
        let scaled = min(max(position, 0), 1) * Double(sectionCount)
        let section = min(sectionCount - 1, Int(scaled.rounded(.down)))
        // The far end is the last page of the last section, not past it.
        return (section, min(max(scaled - Double(section), 0), 1))
    }

    /// "35%": whole percent, never 100 before the end and never 0 after
    /// the start has been left.
    public static func percent(_ position: Double) -> Int {
        let p = min(max(position, 0), 1)
        if p >= 1 { return 100 }
        if p <= 0 { return 0 }
        return min(99, max(1, Int((p * 100).rounded())))
    }

    /// The chapter (Contents row) a section belongs to: the last row that
    /// starts at or before it. For the label shown while the slider moves.
    public static func stop(in stops: [BookChapterStop], section: Int) -> BookChapterStop? {
        BookChapterNav.ordered(stops).last { $0.entry.section <= section } ?? BookChapterNav.ordered(stops).first
    }
}

/// One picture in a book, for the Images gallery: where it is (section and
/// block, so the reader can open its page) and what the book says it shows.
public struct BookImageRef: Hashable, Sendable, Identifiable {
    public var section: Int
    public var block: Int
    public var url: URL
    public var alt: String?

    public init(section: Int, block: Int, url: URL, alt: String? = nil) {
        self.section = section
        self.block = block
        self.url = url
        self.alt = alt
    }

    public var id: String { "\(section).\(block)" }
}

public extension BookSection {
    /// The section's pictures in reading order.
    var imageRefs: [BookImageRef] {
        blocks.enumerated().compactMap { index, block in
            if case .image(let url, let alt) = block {
                return BookImageRef(section: self.index, block: index, url: url, alt: alt?.isEmpty == false ? alt : nil)
            }
            return nil
        }
    }
}

public enum BookGallery {
    /// The gallery shows illustrations, not ornaments: a picture this small
    /// on either side (in pixels) is a scene break, a drop cap or a logo.
    public static let smallestSide = 160.0

    public static func isIllustration(width: Double, height: Double) -> Bool {
        min(width, height) >= smallestSide
    }

    /// A book repeats some pictures (the same ornament before every
    /// chapter): keep the first place each file appears.
    public static func unique(_ refs: [BookImageRef]) -> [BookImageRef] {
        var seen = Set<URL>()
        return refs.filter { seen.insert($0.url).inserted }
    }
}
