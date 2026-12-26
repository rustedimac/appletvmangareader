import Foundation

/// Fixed-layout EPUB pages (`rendition:layout` `pre-paginated`): each
/// section is one page drawn at the size it was designed for and scaled to
/// fit the screen, two side by side where the book allows a spread
/// (docs/EPUB3.md). Picture books, comics and manga are made this way.
public enum BookFixedLayout {
    /// One fixed section, as the package describes it.
    public struct Page: Hashable, Sendable {
        /// The size the page was designed at; nil when it doesn't say (it
        /// then fills the space it gets).
        public var width: Double?
        public var height: Double?
        public var spread: EPUBDetails.Spread
        public var side: EPUBDetails.PageSide?

        public init(width: Double? = nil, height: Double? = nil, spread: EPUBDetails.Spread = .auto,
                    side: EPUBDetails.PageSide? = nil) {
            self.width = width
            self.height = height
            self.spread = spread
            self.side = side
        }

        func allowsSpread(landscape: Bool) -> Bool {
            side != .center && (spread == .both || (landscape && spread != .none))
        }
    }

    /// The sections on screen together with `section`, in reading order:
    /// two for a spread, else just `section`. `pages[s]` is nil for a
    /// reflowable section. Spreads are counted from the book's first page,
    /// so a section always lands in the same pair. In a left-to-right book
    /// a spread is a left page then a right page; right to left, the other
    /// way round. A page that must sit on the other side starts a new spread.
    public static func screen(of section: Int, pages: [Page?], landscape: Bool, rightToLeft: Bool) -> [Int] {
        guard pages.indices.contains(section), pages[section] != nil else { return [section] }
        let first: EPUBDetails.PageSide = rightToLeft ? .right : .left
        let second: EPUBDetails.PageSide = rightToLeft ? .left : .right
        var index = 0
        while index <= section {
            if index + 1 < pages.count, let a = pages[index], let b = pages[index + 1],
               a.allowsSpread(landscape: landscape), b.allowsSpread(landscape: landscape),
               a.side == nil || a.side == first, b.side == nil || b.side == second {
                if section <= index + 1 { return [index, index + 1] }
                index += 2
            } else {
                index += 1
            }
        }
        return [section]
    }

    /// Where a page sits in its box: alone, or the left or right half of a
    /// spread (pushed against the middle so the two pages meet).
    public enum Slot: Hashable, Sendable {
        case alone, left, right
    }

    /// The slot of each section on a screen from `screen(of:)`.
    public static func slots(of screen: [Int], rightToLeft: Bool) -> [Int: Slot] {
        guard screen.count == 2 else { return Dictionary(uniqueKeysWithValues: screen.map { ($0, .alone) }) }
        return rightToLeft ? [screen[0]: .right, screen[1]: .left] : [screen[0]: .left, screen[1]: .right]
    }

    /// A page's place on screen: its box (a screen of `width` × `height`,
    /// or half of it), and inside the box the page's top-left corner and
    /// the scale that fits it whole.
    public struct Placement: Hashable, Sendable {
        public var boxX: Double
        public var boxWidth: Double
        public var boxHeight: Double
        public var x: Double
        public var y: Double
        public var scale: Double
        /// The page size the scale applies to.
        public var pageWidth: Double
        public var pageHeight: Double
    }

    public static func placement(of page: Page, slot: Slot, width: Double, height: Double) -> Placement {
        let boxWidth = slot == .alone ? width : width / 2
        let boxX = slot == .right ? width / 2 : 0
        let pageWidth = page.width ?? boxWidth
        let pageHeight = page.height ?? height
        let scale = min(boxWidth / pageWidth, height / pageHeight)
        let drawnWidth = pageWidth * scale
        let x: Double
        switch slot {
        case .alone: x = (boxWidth - drawnWidth) / 2
        case .left: x = boxWidth - drawnWidth
        case .right: x = 0
        }
        return Placement(boxX: boxX, boxWidth: boxWidth, boxHeight: height, x: x, y: (height - pageHeight * scale) / 2,
                         scale: scale, pageWidth: pageWidth, pageHeight: pageHeight)
    }
}

extension EPUBPackage {
    /// Each section's fixed page, nil for a reflowable one; empty when the
    /// book has no fixed pages.
    public var fixedPages: [BookFixedLayout.Page?] {
        guard details.hasFixedPages else { return [] }
        return sections.indices.map { index in
            guard details.spine.indices.contains(index), details.spine[index].layout == .fixed else { return nil }
            let item = details.spine[index]
            let size = pageSize(ofSection: index)
            return BookFixedLayout.Page(width: size?.width, height: size?.height, spread: item.spread, side: item.side)
        }
    }
}
