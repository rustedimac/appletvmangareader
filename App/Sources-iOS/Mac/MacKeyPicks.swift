#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Keys for tiles and rows that a click opens: the arrows and letters go to one,
/// Return opens it. On the page that has them, `macPicked` on each.
struct MacKeyPicks<ID: Hashable & Sendable>: ViewModifier {
    let selection: MacSelection<ID>
    let items: [(id: ID, title: String)]
    var columns = 1
    let open: (ID) -> Void
    @Environment(\.macSeriesPage) private var page
    @State private var typed = TypedWord()

    func body(content: Content) -> some View {
        content
            .background {
                MacPageKeys(step: { input, _, view in
                    let step: PointerSelection<ID>.Step = switch input {
                    case UIKeyCommand.inputUpArrow: .up
                    case UIKeyCommand.inputDownArrow: .down
                    case UIKeyCommand.inputLeftArrow: .previous
                    default: .next
                    }
                    selection.move(step, extending: false, in: view)
                }, read: { if let lead = selection.selected.first { open(lead) } },
                            clear: { if !(selection.isEmpty && MacSearch.endInFront()) { selection.clear() } }, selectAll: {}, delete: {},
                            type: { letters, view in
                    guard let isNew = typed.type(letters, at: CACurrentMediaTime()) else { return }
                    selection.type(typed.text, isNew: isNew, titles: items.map { ($0.id, $0.title) }, in: view)
                }, secondary: { _, _ in }, hasCovers: { !items.isEmpty && page?.isCovered != true }, turns: 0)
                    .accessibilityHidden(true)
            }
            .onChange(of: items.map(\.id), initial: true) { place() }
            .onChange(of: columns) { place() }
    }

    private func place() {
        let ids = items.map(\.id), columns = columns
        selection.blocks = { [.init(ids: ids, columns: columns)] }
        selection.keepShown()
    }
}

extension View {
    /// The pointer's light in the shape and size of a picked one's.
    func macPlateHover() -> some View {
        let edge = -MacTableMetrics.plate
        return hoverFill(RoundedRectangle(cornerRadius: Radius.cover + MacTableMetrics.plate), edge: EdgeInsets(top: edge, leading: edge, bottom: edge, trailing: edge))
    }

    /// The ground of the one the keys are on, `edge` past its sides.
    func macPicked<ID: Hashable & Sendable>(_ id: ID, _ selection: MacSelection<ID>, edge: CGFloat = MacTableMetrics.plate) -> some View {
        background {
            if selection.isSelected(id) {
                RoundedRectangle(cornerRadius: Radius.cover + MacTableMetrics.plate).fill(AppColor.tintSoft).padding(-edge)
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { selection.frames[id] = $0 }
        .onDisappear { selection.frames[id] = nil }
    }
}
#endif
