import UIKit
import MangaCore

/// A link on the page in view, as `BookWebSection` measured it: the line
/// boxes it covers in the web view, and what the page says about it.
struct BookWebLink: Hashable {
    /// In the web view's own coordinates (the viewport), one per line.
    var rects: [CGRect]
    /// The `href` as written, and as the page resolved it.
    var href: String
    var address: URL?
    /// Kavita's rewritten links name a page and part instead.
    var kavitaPage: Int?
    var kavitaPart: String?
    var isNote: Bool
    /// A note's own text, when it's on this page's section.
    var noteText: String
    /// The link's words, for VoiceOver.
    var label: String
    /// Its place among the page's pictures, links and text (VoiceOver).
    var order = 0
    /// The section it's on, and how far right its web view sits on screen
    /// (the right page of a fixed-layout spread); set when shown.
    var section = -1
    var stageX: CGFloat = 0

    func shown(in web: BookWebSection) -> BookWebLink {
        var link = self
        link.section = web.section
        link.stageX = web.webView.frame.minX
        return link
    }

    init?(_ info: [String: Any]) {
        func number(_ box: [String: Any], _ key: String) -> CGFloat {
            (box[key] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
        }
        rects = ((info["rects"] as? [[String: Any]]) ?? []).map {
            CGRect(x: number($0, "x"), y: number($0, "y"), width: number($0, "width"), height: number($0, "height"))
        }
        guard !rects.isEmpty else { return nil }
        href = info["href"] as? String ?? ""
        address = (info["address"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        kavitaPage = (info["page"] as? String).flatMap { Int($0) }
        kavitaPart = info["part"] as? String
        isNote = (info["note"] as? NSNumber)?.boolValue ?? false
        noteText = info["noteText"] as? String ?? ""
        label = info["label"] as? String ?? ""
        order = (info["order"] as? NSNumber)?.intValue ?? 0
    }

    /// Fingers are wider than a superscript "1": each box grows a little.
    func contains(_ point: CGPoint) -> Bool {
        rects.contains { $0.insetBy(dx: -10, dy: -8).contains(point) }
    }
}

extension BookReaderSession {
    /// The link under a point in `view`'s coordinates on the page in view,
    /// and where it goes (`BookLink.tapped`).
    func link(at point: CGPoint, in view: UIView) -> (BookWebLink, BookLink)? {
        // Both pages of a fixed-layout spread.
        for web in shownWebSections {
            let local = view.convert(point, to: web.webView)
            for found in web.links where found.contains(local) {
                if let goal = target(of: found, in: web) { return (found, goal) }
            }
        }
        return nil
    }

    /// Where a link on the page in view (or on `web`) goes, if anywhere
    /// the reader can follow.
    func target(of link: BookWebLink, in web: BookWebSection? = nil) -> BookLink? {
        guard let web = web ?? shownWebSection(link.section) else { return nil }
        return BookLink.tapped(href: link.href, address: link.address, kavitaPage: link.kavitaPage,
                               kavitaPart: link.kavitaPart, isNote: link.isNote, section: web.section,
                               sectionPaths: manifest?.sectionPaths ?? [])
    }

    /// A tap (or VoiceOver) on a link: a web address waits for a yes
    /// (`webLink`); a note opens over the page; a place in the book opens.
    func activate(_ link: BookWebLink, target: BookLink) async {
        if case .web(let url) = target.target {
            webLink = url
        } else {
            await follow(target, noteText: link.noteText)
        }
    }
}
