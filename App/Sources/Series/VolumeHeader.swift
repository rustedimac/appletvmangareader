import SwiftUI
import MangaCore

#if os(iOS)
/// The line above a volume's card on a series page (Group by Volume):
/// "Volume 2" on the card's text inset, and how much of it is read at the
/// trailing end. Touch and hold to mark the whole volume read or unread.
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
            .disabled(section.chapters.allSatisfy(\.isRead))
            Button {
                markUnread()
            } label: {
                Label("Mark Volume as Unread", panelImage: "circle")
            }
            .disabled(section.chapters.allSatisfy { $0.readState == .unread })
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("series.volume.\(section.id)")
    }
}
#endif
