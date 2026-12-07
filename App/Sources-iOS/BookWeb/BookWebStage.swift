import SwiftUI
import UIKit

/// Holds the book's web pages (`BookWebSection`), one per nearby section,
/// and shows the one being read. The others stay loaded and hidden behind
/// it, so turning into the next section is instant.
final class BookWebStage: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func add(_ page: UIView) {
        page.isHidden = true
        insertSubview(page, at: 0)
    }

    func show(_ page: UIView) {
        if page.superview !== self { addSubview(page) }
        bringSubviewToFront(page)
        page.isHidden = false
        for other in subviews where other !== page { other.isHidden = true }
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
        view.isHidden = !visible
    }
}
