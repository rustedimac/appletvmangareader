import SwiftUI
import UIKit
import MangaCore

/// A block of text on the page in view (a paragraph, heading, list item…),
/// as `BookWebSection` measured it, for VoiceOver.
struct BookWebBlock: Hashable {
    var text: String
    /// In the web view's own coordinates (the viewport).
    var frame: CGRect
    var isHeading: Bool
    /// Its place among the page's pictures, links and text.
    var order: Int

    init?(_ info: [String: Any]) {
        func number(_ key: String) -> CGFloat { (info[key] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0 }
        text = info["text"] as? String ?? ""
        frame = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
        guard !text.isEmpty, frame.width > 0, frame.height > 0 else { return nil }
        isHeading = (info["heading"] as? NSNumber)?.boolValue ?? false
        order = Int(number("order"))
    }

    /// The block `dx` points to the right (the right page of a spread).
    func moved(by dx: CGFloat) -> BookWebBlock {
        var block = self
        block.frame = frame.offsetBy(dx: dx, dy: 0)
        return block
    }
}

/// The WebKit page as VoiceOver reads it (docs/BOOKS-AND-PDF.md,
/// "VoiceOver"): its text blocks (headings in the Headings rotor), links
/// and pictures in the book's order. A three-finger swipe turns the page
/// and says "Page 4 of 12, 35 percent"; Read All (two-finger swipe down)
/// turns on by itself. While Read Aloud reads this book the page is
/// silent, so the two never talk over each other. The web view's own
/// accessibility stays hidden: it holds the whole section in columns.
final class BookAccessibilityPage: UIView {
    var turn: ((UIAccessibilityScrollDirection) -> Void)?
    var openPicture: ((BookWebPicture) -> Void)?
    var openLink: ((BookWebLink) -> Void)?
    var magicTap: (() -> Void)?
    /// Said after a turn VoiceOver asked for.
    var announcement = ""
    private var key: [AnyHashable] = []
    /// A turn VoiceOver asked for is said if the page changes within 3 s;
    /// a swipe that turned nothing (first page, Read Aloud on) is forgotten.
    private var announceUntil = Date.distantPast

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "book.page"
        // Touches go to the reader underneath; VoiceOver still finds the
        // elements, as it finds a label's.
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(blocks: [BookWebBlock], pictures: [BookWebPicture], links: [(BookWebLink, Bool)], silent: Bool) {
        let newKey: [AnyHashable] = [blocks, pictures, links.map(\.0), silent]
        guard newKey != key else { return }
        key = newKey
        var items: [(Int, UIAccessibilityElement)] = []
        for (index, block) in blocks.enumerated() {
            let element = BookAccessibilityElement(accessibilityContainer: self)
            element.accessibilityLabel = block.text
            element.accessibilityTraits = block.isHeading ? .header : .staticText
            element.accessibilityFrameInContainerSpace = block.frame
            element.accessibilityIdentifier = "book.block.\(index)"
            items.append((block.order, element))
        }
        for (index, picture) in pictures.enumerated() {
            let element = BookAccessibilityElement(accessibilityContainer: self)
            element.accessibilityLabel = picture.description.isEmpty
                ? (pictures.count > 1 ? "Picture \(index + 1)" : "Picture") : picture.description
            element.accessibilityTraits = .image
            element.accessibilityHint = "Opens the picture"
            element.accessibilityFrameInContainerSpace = picture.frame.offsetBy(dx: picture.stageX, dy: 0)
            element.accessibilityIdentifier = "book.picture.\(index)"
            element.activate = { [weak self] in self?.openPicture?(picture) }
            items.append((picture.order, element))
        }
        for (index, (link, followable)) in links.enumerated() where followable {
            let element = BookAccessibilityElement(accessibilityContainer: self)
            element.accessibilityLabel = link.label.isEmpty ? "Link" : link.label
            element.accessibilityTraits = .link
            element.accessibilityHint = link.isNote ? "Shows the note" : nil
            element.accessibilityFrameInContainerSpace = link.rects.reduce(link.rects[0]) { $0.union($1) }
                .offsetBy(dx: link.stageX, dy: 0)
            element.accessibilityIdentifier = "book.link.\(index)"
            element.activate = { [weak self] in self?.openLink?(link) }
            items.append((link.order, element))
        }
        let elements = items.sorted { $0.0 < $1.0 }.map(\.1)
        // Read All turns the page after the last thing on it.
        elements.last?.accessibilityTraits.insert(.causesPageTurn)
        accessibilityElements = silent ? [] : elements
        accessibilityCustomRotors = [pictureRotor(elements.filter { $0.accessibilityTraits.contains(.image) })]
        if announceUntil > .now, !silent, !elements.isEmpty {
            announceUntil = .distantPast
            UIAccessibility.post(notification: .pageScrolled, argument: announcement)
        }
    }

    /// VoiceOver's own rotor for pictures; Headings and Links come from the traits.
    private func pictureRotor(_ pictures: [UIAccessibilityElement]) -> UIAccessibilityCustomRotor {
        UIAccessibilityCustomRotor(systemType: .image) { predicate in
            let current = pictures.firstIndex { $0 === predicate.currentItem.targetElement }
            let next: Int
            switch (predicate.searchDirection, current) {
            case (.next, let index?): next = index + 1
            case (.previous, let index?): next = index - 1
            case (.next, nil): next = 0
            default: next = pictures.count - 1
            }
            guard pictures.indices.contains(next) else { return nil }
            return UIAccessibilityCustomRotorItemResult(targetElement: pictures[next], targetRange: nil)
        }
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        guard [.left, .right, .next, .previous].contains(direction), let turn else { return false }
        announceUntil = .now + 3
        turn(direction)
        return true
    }

    override func accessibilityPerformMagicTap() -> Bool {
        guard let magicTap else { return false }
        magicTap()
        return true
    }
}

/// An element that runs its own action; a text block instead taps the
/// middle of the screen, which shows or hides the bars as a tap there does.
private final class BookAccessibilityElement: UIAccessibilityElement {
    var activate: (() -> Void)?

    override func accessibilityActivate() -> Bool {
        guard let activate else { return false }
        activate()
        return true
    }

    override var accessibilityActivationPoint: CGPoint {
        get {
            guard activate == nil, let view = accessibilityContainer as? UIView else { return super.accessibilityActivationPoint }
            return UIAccessibility.convertToScreenCoordinates(CGRect(origin: CGPoint(x: view.bounds.midX, y: view.bounds.midY),
                                                                     size: .zero), in: view).origin
        }
        set { super.accessibilityActivationPoint = newValue }
    }
}

/// The page's VoiceOver layer in SwiftUI, over the web stage. What it
/// shows is read here, in the body, so SwiftUI updates it when it changes.
struct BookAccessibilityPageView: View {
    let session: BookReaderSession

    var body: some View {
        let readAloud = BookReadAloud.shared
        let page = min(session.cursor.page, max(0, session.pageCount - 1))
        BookAccessibilityPageLayer(
            session: session,
            blocks: session.webBlocks,
            pictures: session.webPictures,
            links: session.webLinks.map { ($0, session.target(of: $0) != nil) },
            silent: readAloud.isPlaying(chapter: session.chapter, series: session.series.ref),
            // "section.page", one-based, as UI tests read it.
            value: "\(session.cursor.section + 1).\(page + 1)",
            announcement: "Page \(page + 1) of \(session.pageCount), \(BookScrubber.percent(session.bookPosition)) percent")
    }
}

private struct BookAccessibilityPageLayer: UIViewRepresentable {
    let session: BookReaderSession
    let blocks: [BookWebBlock]
    let pictures: [BookWebPicture]
    let links: [(BookWebLink, Bool)]
    let silent: Bool
    let value: String
    let announcement: String

    func makeUIView(context: Context) -> BookAccessibilityPage {
        let view = BookAccessibilityPage()
        let session = session
        view.turn = { direction in
            Task {
                switch direction {
                // The fingers' way, as a swipe: left goes on in a left-to-right book.
                case .left: await session.turn(toward: .right)
                case .right: await session.turn(toward: .left)
                default: await session.turn(forward: direction == .next)
                }
            }
        }
        view.openPicture = { session.openPicture?($0) }
        view.openLink = { link in
            guard let target = session.target(of: link) else { return }
            Task { await session.activate(link, target: target) }
        }
        view.magicTap = {
            let readAloud = BookReadAloud.shared
            if readAloud.isPlaying(chapter: session.chapter, series: session.series.ref) {
                readAloud.pause()
            } else {
                readAloud.play(from: session)
            }
        }
        return view
    }

    func updateUIView(_ view: BookAccessibilityPage, context: Context) {
        view.accessibilityValue = value
        view.announcement = announcement
        view.update(blocks: blocks, pictures: pictures, links: links, silent: silent)
    }
}
