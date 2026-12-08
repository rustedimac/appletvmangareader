import SwiftUI

/// Long text (a series synopsis) cut to a few lines, the last one fading
/// out, with a chevron under it that opens the rest, like Suwayomi's web
/// UI (John, 2026-11-29). Tapping the text does the same. Text that fits
/// shows whole, with no chevron.
struct ExpandableText: View {
    let text: String
    var collapsedLines = 2
    let identifier: String

    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0

    private var truncates: Bool { fullHeight > collapsedHeight + 1 }

    var body: some View {
        #if os(tvOS)
        tvBody
        #else
        touchBody
        #endif
    }

    #if os(tvOS)
    /// tvOS: the whole block is one focusable button (text can't take focus
    /// on its own), with "More" under the faded line; a click opens the rest
    /// in place and "Less" closes it. Text that fits stays plain text.
    @ViewBuilder
    private var tvBody: some View {
        if truncates {
            Button(action: toggle) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(text)
                        .lineLimit(expanded ? nil : collapsedLines) // full-text: ExpandableText
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .mask { fade }
                    Text(expanded ? "Less" : "More")
                        .font(TextStyle.detail.weight(.bold))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .buttonStyle(LookupTextStyle())
            .background { measurements }
            .accessibilityLabel(text)
            .accessibilityValue(expanded ? "expanded" : "collapsed")
            .accessibilityHint(expanded ? "Shows less" : "Shows the whole description")
            .accessibilityIdentifier(identifier)
        } else {
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { measurements }
                .accessibilityIdentifier(identifier)
        }
    }
    #endif

    private var touchBody: some View {
        VStack(spacing: 0) {
            Text(text)
                .lineLimit(expanded ? nil : collapsedLines) // full-text: ExpandableText
                .frame(maxWidth: .infinity, alignment: .leading)
                .mask { fade }
                .background { measurements }
                .accessibilityIdentifier(identifier)
            if truncates {
                Button(action: toggle) {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: Size.minTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel(expanded ? "Show Less" : "Show More")
                .accessibilityIdentifier("\(identifier).more")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if truncates { toggle() } }
    }

    private func toggle() {
        withAnimation(.easeInOut(duration: 0.25)) { expanded.toggle() }
    }

    /// The last collapsed line fades out, so it reads as "there's more"
    /// rather than an ellipsis cut mid-word.
    @ViewBuilder
    private var fade: some View {
        if truncates, !expanded {
            let solid = 1 - 1 / Double(max(1, collapsedLines))
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: solid),
                                   .init(color: .black.opacity(0.15), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        } else {
            Rectangle()
        }
    }

    /// The text's whole height and its collapsed height at this width.
    private var measurements: some View {
        ZStack {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { fullHeight = $0 }
            Text(text)
                .lineLimit(collapsedLines) // full-text: ExpandableText
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { collapsedHeight = $0 }
        }
        .hidden()
        .accessibilityHidden(true)
    }
}
