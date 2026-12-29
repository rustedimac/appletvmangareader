import SwiftUI
import MangaCore

/// The line above a volume's card on a series page (Group by Volume):
/// "Volume 2" on the rows' text line, and how much of it is read at the
/// trailing end. On iPhone and iPad, touch and hold to mark the whole
/// volume read or unread; on Apple TV it's information text, never
/// focusable (each chapter's own menu marks it).
struct VolumeHeader: View {
    let section: VolumeSection
    /// The first header sits right under the Chapters header; the others
    /// keep a gap from the card above.
    let isFirst: Bool
    let markRead: () -> Void
    let markUnread: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(section.title)
                .font(TextStyle.detail(weight: .semibold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Text(section.progressLine)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        #if os(tvOS)
        .padding(.horizontal, RowMetrics.textLeading)
        .padding(.top, isFirst ? 0 : Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        #else
        .padding(.horizontal, RowCardMetrics.inset)
        .padding(.top, isFirst ? 0 : Space.l)
        .padding(.bottom, Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                markRead()
            } label: {
                Label("Mark Volume as Read", panelImage: "checkmark.circle")
            }
            .menuInk()
            .disabled(section.chapters.allSatisfy(\.isRead))
            Button {
                markUnread()
            } label: {
                Label("Mark Volume as Unread", panelImage: "circle")
            }
            .menuInk()
            .disabled(section.chapters.allSatisfy { $0.readState == .unread })
        }
        #endif
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("series.volume.\(section.id)")
    }
}
