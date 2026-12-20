import SwiftUI
import UIKit

/// TEST ONLY (Ask Siri probe): turns off the enclosing list's drag support
/// and strips any drag interaction under it.
struct NoListDrag: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Probe() }
    func updateUIView(_ view: UIView, context: Context) {}

    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.apply() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.apply() }
        }
        private func apply() {
            var v: UIView? = superview
            while let s = v, !(s is UICollectionView) { v = s.superview }
            guard let list = v as? UICollectionView else { return }
            list.dragInteractionEnabled = false
            strip(list)
        }
        private func strip(_ view: UIView) {
            for i in view.interactions where i is UIDragInteraction { view.removeInteraction(i) }
            view.subviews.forEach(strip)
        }
    }
}
