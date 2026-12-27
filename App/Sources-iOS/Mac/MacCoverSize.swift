#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// One size for the covers of every page, on this Mac only (docs/MAC.md, "Cover
/// size"). Until it's set, the size the profile picked.
enum MacCoverSize {
    static let range: ClosedRange<Double> = 82...190
    private static let key = "mac.coverSize"
    static var saved: Double? {
        get { UserDefaults.standard.object(forKey: key) as? Double }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

extension MacSeriesPage {
    /// A grid of the page says how wide it is, and the profile's size.
    func gridIs(_ width: CGFloat, start: CGFloat, gap: CGFloat) {
        columns = CoverColumns(width: width, gap: gap)
        startSize = min(max(start, MacCoverSize.range.lowerBound), MacCoverSize.range.upperBound)
        measureCovers()
        layOutCovers()
    }

    func measureCovers() {
        guard let columns else { return }
        let narrow = columns.width(columns.count(size: laidOutSize ?? startSize)) < 110
        if narrow != isNarrow { isNarrow = narrow }
    }

    func resizeCovers(to size: Double) {
        MacCoverSize.saved = size
        layOutCovers()
    }

    /// One column fewer, or more.
    func stepCovers(bigger: Bool) {
        if let size = columns?.size(from: MacCoverSize.saved ?? startSize, by: bigger ? -1 : 1, in: MacCoverSize.range) { resizeCovers(to: size) }
    }

    /// The covers at the size set, at once and only where that's another number
    /// of columns. A selected cover in view stays in its place, or else the
    /// middle one.
    func layOutCovers() {
        // Under a search's results: once they're gone.
        guard !isCovered, let columns else { return }
        let size = MacCoverSize.saved ?? startSize
        if size != coverSize { coverSize = size }
        let grows = columns.size(from: size, by: -1, in: MacCoverSize.range) != nil
        if grows != canGrow { canGrow = grows }
        let shrinks = columns.size(from: size, by: 1, in: MacCoverSize.range) != nil
        if shrinks != canShrink { canShrink = shrinks }
        let (old, new) = (columns.count(size: laidOutSize ?? startSize), columns.count(size: size))
        guard old != new else { return }
        guard let window = MacCommands.mainScene?.keyWindow, let scroll = MacScroll.page(in: window) else { return laidOutSize = size }
        let view = scroll.convert(scroll.bounds, to: nil).inset(by: scroll.adjustedContentInset)
        let inView = selection.frames.filter { view.contains(CGPoint(x: $0.value.midX, y: $0.value.midY)) }
        func off(_ frame: CGRect) -> CGFloat { hypot(frame.midX - view.midX, frame.midY - view.midY) }
        let kept = inView.filter { selection.selected.contains($0.key) }.min { off($0.value) < off($1.value) } ?? inView.min { off($0.value) < off($1.value) }
        laidOutSize = size
        guard let kept else { return }
        let height = kept.value.height + CGFloat(columns.width(new) - columns.width(old)) * 1.5
        // The point that is at the same height of the cover and of the page.
        let part = (kept.value.midY - height / 2 - view.minY) / max(1, view.height - height)
        let place = UnitPoint(x: 0, y: min(max(part, 0), 1))
        window.layoutIfNeeded()
        // To an estimated place first, where rows above were never drawn; exact
        // once the cover is there.
        scrollTo(kept.key.ref, place)
        window.layoutIfNeeded()
        keeping?.cancel()
        keeping = Task {
            for _ in 0..<20 {
                // Not drawn yet: it needs a frame.
                if selection.frames[kept.key] == nil { try? await Task.sleep(for: .milliseconds(10)) } else { await Task.yield() }
                if Task.isCancelled { return }
                if let now = selection.frames[kept.key] {
                    let top = -scroll.adjustedContentInset.top
                    let end = max(top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
                    let to = min(max(scroll.contentOffset.y + now.midY - kept.value.midY, top), end)
                    if abs(to - scroll.contentOffset.y) < 1 { return }
                    scroll.contentOffset.y = to
                } else {
                    // After a long way the grid can stay blank until it's
                    // scrolled again, and the same place is no scroll.
                    scroll.contentOffset.y += 1
                    window.layoutIfNeeded()
                    scrollTo(kept.key.ref, place)
                }
                window.layoutIfNeeded()
            }
        }
    }
}

/// At the end of the line under the covers. The knob follows the pointer; the
/// covers wait until it rests, or is let go: 2,000 of them take a moment.
struct MacCoverSlider: View {
    let page: MacSeriesPage
    @State private var dragged: Double?
    @State private var rest: Task<Void, Never>?

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(panelName: "square.grid.3x3").imageScale(.small)
            Slider(value: Binding(get: { dragged ?? page.coverSize ?? 150 }, set: drag), in: MacCoverSize.range) { isDragging in
                if !isDragging, let size = dragged { apply(size) }
            }
            .controlSize(.mini)
            // The system's knob is white on the white page: an edge of 3:1.
            .shadow(color: .black, radius: 0.5)
            .shadow(color: .black.opacity(0.4), radius: 0.5)
            .frame(width: 110)
            .accessibilityLabel("Cover Size")
            .accessibilityIdentifier("mac.coverSize")
            Image(panelName: "square.grid.2x2").imageScale(.small)
        }
        .foregroundStyle(.secondary)
        .help("Cover Size")
    }

    private func drag(_ size: Double) {
        dragged = size
        rest?.cancel()
        rest = Task {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { apply(size) }
        }
    }

    private func apply(_ size: Double) {
        rest?.cancel()
        dragged = nil
        page.resizeCovers(to: size)
    }
}
#endif
