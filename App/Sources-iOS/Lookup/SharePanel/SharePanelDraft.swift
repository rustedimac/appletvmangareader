import CoreGraphics
import Foundation
import MangaCore

/// What Share Panel works from (docs/LOOKUP.md, "Share Panel"): the part of
/// the page the crop screen shows, the held bubble, and the words the card
/// can carry under the picture.
struct SharePanelDraft: Identifiable {
    let id = UUID()
    /// The part of the page shown on the crop screen (`SharePanelCrop.region`).
    let region: TextBox
    /// That part of the page as a picture.
    let regionPicture: CGImage
    let bubble: TextBox
    let pixelWidth: Int
    let pixelHeight: Int
    /// The bubble's sentence.
    let sentence: String
    /// The selected word: "猫（ねこ）cat; feline". Nil without a card.
    let word: String?
    /// "Series · Chapter · p. 8"; nil where the reader can't place the page.
    let source: String?
    /// Renders a rectangle of the page, in its pixels.
    let render: @Sendable (CGRect) -> CGImage?

    /// The first crop: the bubble with room around it.
    var initialCrop: TextBox {
        SharePanelCrop.initial(bubble: bubble, region: region, pixelWidth: Double(pixelWidth), pixelHeight: Double(pixelHeight))
    }

    /// The picture inside a crop, at the page's own resolution.
    func picture(_ crop: TextBox) -> CGImage? {
        let px = SharePanelCrop.pixels(crop, pixelWidth: pixelWidth, pixelHeight: pixelHeight)
        guard px.width > 0, px.height > 0 else { return nil }
        return render(CGRect(x: px.x, y: px.y, width: px.width, height: px.height))
    }
}

extension LookupSession {
    /// A Share Panel draft for the open bubble, from the page picture the
    /// reader keeps for it. Nil when the page isn't kept any more.
    func sharePanelDraft() -> SharePanelDraft? {
        guard let selection, let held = picture(of: selection.page) else { return nil }
        let (source, bubble) = joined(held, page: selection.page, bubble: selection.bubble.box)
        guard let size = source.pixelSize, size.width > 0, size.height > 0 else { return nil }
        let region = SharePanelCrop.region(bubble: bubble, pixelWidth: Double(size.width), pixelHeight: Double(size.height))
        let px = SharePanelCrop.pixels(region, pixelWidth: size.width, pixelHeight: size.height)
        guard let picture = source.render(CGRect(x: px.x, y: px.y, width: px.width, height: px.height)) else { return nil }
        return SharePanelDraft(region: region, regionPicture: picture, bubble: bubble,
                               pixelWidth: size.width, pixelHeight: size.height,
                               sentence: selection.bubble.text, word: shareWordLine, source: shareSourceLine,
                               render: { source.render($0) })
    }

    /// A vertical-reader page with the chapter's pages above and below it
    /// that are still kept, joined, and the bubble moved onto the joined
    /// picture. Any other page as it is.
    private func joined(_ held: Source, page: String, bubble: TextBox) -> (Source, TextBox) {
        guard case .strip = held, let near = stripNeighbours?(page) else { return (held, bubble) }
        func strip(_ page: String?) -> Source? {
            guard let page, let source = picture(of: page), case .strip = source, source.pixelSize != nil else { return nil }
            return source
        }
        let above = strip(near.above), below = strip(near.below)
        guard above != nil || below != nil, held.pixelSize != nil else { return (held, bubble) }
        let pages = [above, held, below].compactMap { $0 }
        let stack = SharePanelStack(sizes: pages.compactMap(\.pixelSize))
        return (.stack(pages, stack), stack.box(bubble, onPage: above == nil ? 0 : 1))
    }

    /// The selected word for the card: dictionary form, reading, first meanings.
    private var shareWordLine: String? {
        guard let card else { return nil }
        var line = card.word
        if let reading = card.reading, reading != card.word { line += "（\(reading)）" }
        if let glosses = card.senses.first?.glosses.prefix(3), !glosses.isEmpty {
            line += " " + glosses.joined(separator: "; ")
        }
        return line
    }

    /// "Series · Chapter · p. 8", as the Word List writes it.
    private var shareSourceLine: String? {
        guard let seen = appearance else { return nil }
        var parts = [seen.series.title]
        if !seen.chapterTitle.isEmpty { parts.append(seen.chapterTitle) }
        parts.append(seen.pageLabel)
        return parts.joined(separator: " · ")
    }
}
