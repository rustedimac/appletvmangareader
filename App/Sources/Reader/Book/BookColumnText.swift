import UIKit

/// A section's text cut into page columns by one of the text engines.
/// `BookSectionLayout` answers everything about places in the text from
/// `breaks`; only drawing and rectangles need the engine.
@MainActor
protocol BookColumnText {
    /// The character each column starts at, and the text's end last.
    var breaks: [Int] { get }
    /// Where `characters` are drawn in a column, one rectangle a line.
    func rects(of characters: NSRange, inColumn column: Int) -> [CGRect]
    /// Draws a column into the current graphics context.
    func draw(column: Int, at origin: CGPoint)
}

/// TextKit 2 (Apple TV): the text in one endless column, cut where a line
/// would cross a page column's bottom. Long chapters open 6 to 8 times
/// faster than with TextKit 1 (docs/BOOK_ENGINE_BENCH.md).
@MainActor
final class BookTextKit2Columns: BookColumnText {
    private(set) var breaks = [0]
    /// Where each break is in the endless column.
    private var edges: [CGFloat] = [0]
    private let width: CGFloat
    private let content = NSTextContentStorage()
    private let manager = NSTextLayoutManager()

    init(_ storage: NSTextStorage, columnSize: CGSize) {
        width = columnSize.width
        // Height 0: no limit.
        let container = NSTextContainer(size: CGSize(width: columnSize.width, height: 0))
        container.lineFragmentPadding = 0
        manager.textContainer = container
        content.addTextLayoutManager(manager)
        content.textStorage = storage
        var bottom: CGFloat = 0
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: .ensuresLayout) { fragment in
            let frame = fragment.layoutFragmentFrame
            let start = content.offset(from: manager.documentRange.location, to: fragment.rangeInElement.location)
            for line in fragment.textLineFragments {
                let bounds = line.typographicBounds.offsetBy(dx: 0, dy: frame.minY)
                let first = start + line.characterRange.location
                if bounds.maxY - edges.last! > columnSize.height, first > breaks.last!, first < storage.length {
                    breaks.append(first)
                    edges.append(bounds.minY)
                }
            }
            bottom = frame.maxY
            return true
        }
        breaks.append(storage.length)
        edges.append(bottom)
    }

    func rects(of characters: NSRange, inColumn column: Int) -> [CGRect] {
        let part = NSIntersectionRange(characters, NSRange(location: breaks[column], length: breaks[column + 1] - breaks[column]))
        guard part.length > 0, let start = content.location(manager.documentRange.location, offsetBy: part.location),
              let end = content.location(start, offsetBy: part.length),
              let range = NSTextRange(location: start, end: end) else { return [] }
        var rects: [CGRect] = []
        manager.enumerateTextSegments(in: range, type: .standard, options: .rangeNotRequired) { _, frame, _, _ in
            // The space a line ends with hangs past the column.
            let shown = frame.intersection(CGRect(x: 0, y: frame.minY, width: width, height: frame.height))
            if shown.width > 0 { rects.append(shown.offsetBy(dx: 0, dy: -edges[column])) }
            return true
        }
        return rects
    }

    func draw(column: Int, at origin: CGPoint) {
        guard breaks[column + 1] > breaks[column], let context = UIGraphicsGetCurrentContext(),
              let start = content.location(manager.documentRange.location, offsetBy: breaks[column]) else { return }
        let top = edges[column], bottom = edges[column + 1]
        manager.enumerateTextLayoutFragments(from: start, options: .ensuresLayout) { fragment in
            let frame = fragment.layoutFragmentFrame
            guard frame.minY < bottom else { return false }
            context.saveGState()
            // A paragraph that goes on across a page break is one fragment:
            // only its lines in this column show. A point less at the top:
            // descenders of the line before reach just past its bounds.
            if frame.minY < top || frame.maxY > bottom {
                let trim: CGFloat = frame.minY < top ? 1 : 0
                context.clip(to: CGRect(x: origin.x - width, y: origin.y + trim, width: width * 3, height: bottom - top - trim))
            }
            fragment.draw(at: CGPoint(x: origin.x + frame.minX, y: origin.y + frame.minY - top), in: context)
            context.restoreGState()
            return true
        }
    }
}

/// TextKit 1: a chain of column-sized containers. iPhone and iPad's plain
/// text, and Apple TV with `-bookTextKit1 YES` until TextKit 2 has run on
/// a real one.
@MainActor
final class BookTextKit1Columns: BookColumnText {
    /// Upper bound on columns for one section, so a pathological section
    /// can't loop forever.
    private static let maxContainers = 4000

    private(set) var breaks = [0]
    private let storage: NSTextStorage
    private let manager = NSLayoutManager()
    private var containers: [NSTextContainer] = []

    init(_ storage: NSTextStorage, columnSize: CGSize) {
        self.storage = storage
        storage.addLayoutManager(manager)
        var emptyInARow = 0
        while containers.count < Self.maxContainers {
            let container = NSTextContainer(size: columnSize)
            container.lineFragmentPadding = 0
            manager.addTextContainer(container)
            containers.append(container)
            let glyphs = manager.glyphRange(for: container)
            breaks.append(NSMaxRange(manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)))
            if NSMaxRange(glyphs) >= manager.numberOfGlyphs { break }
            // Something that can never fit (shouldn't happen: images are
            // sized to the column). Stop rather than spin.
            emptyInARow = glyphs.length == 0 ? emptyInARow + 1 : 0
            if emptyInARow >= 3 { break }
        }
    }

    func rects(of characters: NSRange, inColumn column: Int) -> [CGRect] {
        let glyphs = manager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
        let part = NSIntersectionRange(glyphs, manager.glyphRange(for: containers[column]))
        guard part.length > 0 else { return [] }
        var rects: [CGRect] = []
        manager.enumerateEnclosingRects(forGlyphRange: part,
                                        withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                        in: containers[column]) { rect, _ in rects.append(rect) }
        return rects
    }

    func draw(column: Int, at origin: CGPoint) {
        manager.drawGlyphs(forGlyphRange: manager.glyphRange(for: containers[column]), at: origin)
    }
}
