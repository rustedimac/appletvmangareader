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
                .padding(.leading, Space.l)
                .padding(.trailing, Space.s)
                .padding(.vertical, Space.xxs)
                .frame(maxWidth: 480)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.s + clearance)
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
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: center.notice)
    }
}

extension View {
    /// Shows the Undo notice at the bottom of this view's safe area.
    func undoBar(clearance: CGFloat = 0) -> some View {
        overlay(alignment: .bottom) { UndoBar(clearance: clearance) }
    }
}
