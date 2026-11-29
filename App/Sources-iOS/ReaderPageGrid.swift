import SwiftUI
import MangaCore

/// The reader's Pages view on iPhone and iPad: every page of the chapter
/// as a thumbnail grid filling the space between the chrome's bars, opened
/// at the current page (John, 2026-11-29: the TV's bottom strip was
/// cropped under the top bar with empty space below). Rows follow the
/// reading direction, so right-to-left manga starts at the top right. Tap
/// a page to open it; the X closes the grid.
struct ReaderPageGrid: View {
    let session: ReaderSession

    @Environment(\.imagePipeline) private var pipeline
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Width over height of a cell's picture: a typical manga page.
    static let aspect: CGFloat = 0.7

    private var minWidth: CGFloat { sizeClass == .compact ? 96 : 140 }

    var body: some View {
        let count = session.pageCount
        let current = min(max(0, session.currentPage), max(0, count - 1))
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: Space.s, alignment: .top)],
                          spacing: Space.m) {
                    ForEach(0..<count, id: \.self) { page in
                        cell(page).id(page)
                    }
                }
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.m)
                .environment(\.layoutDirection,
                             session.settings.direction == .rightToLeft ? .rightToLeft : .leftToRight)
            }
            .background(.regularMaterial)
            .onAppear { proxy.scrollTo(current, anchor: .center) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.scrubber")
    }

    private func cell(_ page: Int) -> some View {
        let isCurrent = session.visiblePages.contains(page)
        let decode = CGSize(width: minWidth * 1.6 * displayScale,
                            height: minWidth * 1.6 / Self.aspect * displayScale)
        return Button {
            session.jump(toPage: page)
        } label: {
            VStack(spacing: Space.xs) {
                Color.clear
                    .aspectRatio(Self.aspect, contentMode: .fit)
                    .overlay {
                        ScrubberThumbnail(session: session, page: page, pipeline: pipeline, targetSize: decode)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: Radius.small)
                                .strokeBorder(Color.accentColor, lineWidth: 3)
                        }
                    }
                Text(isCurrent ? "\(page + 1) · Now" : "\(page + 1)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(isCurrent ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Page \(page + 1)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("reader.scrubber.page.\(page)")
    }
}
