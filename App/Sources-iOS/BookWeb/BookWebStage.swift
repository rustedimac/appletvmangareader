import SwiftUI
import UIKit

/// Holds the book's web pages (`BookWebSection`), one per nearby section,
/// and shows the one being read. The others stay loaded behind it, so
/// turning into the next section is instant. Pages are faded out, never
/// `isHidden`: WebKit throttles a hidden page's timers and font loads,
/// which held a long chapter's first page back for seconds.
final class BookWebStage: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func add(_ page: UIView) {
        page.alpha = 0
        insertSubview(page, at: 0)
    }

    /// Shows `page`, and `others` beside it (the other half of a
    /// fixed-layout spread).
    func show(_ page: UIView, beside others: [UIView] = []) {
        let shown = [page] + others
        for view in subviews { view.transform = .identity }
        for view in shown {
            if view.superview !== self { addSubview(view) }
            bringSubviewToFront(view)
            view.alpha = 1
        }
        for other in subviews where !shown.contains(other) { other.alpha = 0 }
    }

    /// Moves `page` sideways by `dx`, with `next` (another section's page)
    /// against its left or right edge; nil: nothing beside it.
    func slide(_ page: UIView, by dx: CGFloat, next: UIView? = nil, onRight: Bool = true) {
        for other in subviews where other !== page && other !== next { other.alpha = 0 }
        page.transform = CGAffineTransform(translationX: dx, y: 0)
        next?.transform = CGAffineTransform(translationX: dx + (onRight ? bounds.width : -bounds.width), y: 0)
        next?.alpha = 1
    }

    func removeAll() {
        for page in subviews { page.removeFromSuperview() }
    }
}

/// The stage in SwiftUI. It stays in the reader while the book is open
/// (hidden on the start and end cards), so pages keep loading behind.
struct BookWebStageView: UIViewRepresentable {
    let stage: BookWebStage
    let visible: Bool

    func makeUIView(context: Context) -> BookWebStage { stage }

    func updateUIView(_ view: BookWebStage, context: Context) {
        view.alpha = visible ? 1 : 0
    }
}
