import SwiftUI

/// The bottom Undo notice (`UndoCenter`) on iPhone and iPad: a short line
/// and an Undo button on a material plate, just above the tab bar (or the
/// iPad menu), the reader's page bar, or the bottom of the screen. It takes
/// touches only on itself, goes by itself after a few seconds, and a swipe
/// down puts it away. Hosted by `IOSMainTabs` and the reader.
struct UndoBar: View {
    /// Extra room below the notice: the iPad menu row, which floats over
    /// the safe area instead of shrinking it.
    var clearance: CGFloat = 0
    /// Between the notice and what is under it.
    static let gap: CGFloat = Space.s
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let center = model.undoCenter
        VStack {
            Spacer(minLength: 0)
            if let notice = center.notice {
                HStack(spacing: Space.m) {
                    Image(panelName: notice.systemImage)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(notice.text)
                        .font(AppFont.ui(.subheadline))
                        .lineLimit(2) // full-text: long-press menu
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("undo.text")
                        .fullTextMenu(notice.text)
                    Button("Undo") { center.undo() }
                        .font(AppFont.ui(.subheadline, weight: .semibold))
                        .frame(minWidth: Size.minTarget, minHeight: Size.minTarget)
                        .contentShape(Rectangle())
                        .accessibilityIdentifier("undo.button")
                }
                // Clear of the capsule's curve with two lines of text.
                .padding(.leading, Space.xl)
                .padding(.trailing, Space.s)
                .padding(.vertical, Space.xxs)
                .frame(maxWidth: 480)
                .glassChrome(in: Capsule())
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { center.barHeight = $0 }
                .padding(.horizontal, Space.l)
                .padding(.bottom, Self.gap + clearance)
                .gesture(DragGesture(minimumDistance: 12).onEnded { value in
                    if value.translation.height > 16 { center.dismiss() }
                })
                .transition(reduceMotion ? AnyTransition.opacity
                                          : AnyTransition.move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("undo.bar")
            }
        }
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0), value: center.notice)
    }
}

extension View {
    /// Shows the Undo notice at the bottom of this view's safe area.
    func undoBar(clearance: CGFloat = 0) -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(MacPageNotice()) // Edit > Undo; a line only says what happened
        #else
        overlay(alignment: .bottom) { UndoBar(clearance: clearance).onTabsHalf() }
        #endif
    }
}
