import SwiftUI
import UIKit

/// The picture Collection > Stats shares (docs/COLLECTION.md, "Share"):
/// the open range's days, its reading time between the logo's 「 」
/// brackets, the range's other tiles, and the ato。 mark. Numbers only: no
/// series, covers or servers. `ShareCard`'s size and fixed brand colours.
struct StatsShareCard: View {
    struct Number: Hashable {
        let value: String
        let label: String
    }

    /// "Nov 16, 2026 – Dec 15, 2026".
    let span: String
    let headline: Number
    let numbers: [Number]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text(span)
                .font(AppFont.shared(.callout))
                .foregroundStyle(ShareCard.ivory.opacity(0.72))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(headline.value)
                    .font(AppFont.shared(.largeTitle, weight: .semibold, digits: true))
                    .foregroundStyle(ShareCard.ivory)
                Text(headline.label)
                    .font(AppFont.shared(.title3))
                    .foregroundStyle(ShareCard.ivory.opacity(0.78))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(ShareCard.frameInset + Space.xs)
            .overlay(alignment: .topLeading) {
                ShareCardBracket(closing: false).frame(width: ShareCard.bracket, height: ShareCard.bracket)
            }
            .overlay(alignment: .bottomTrailing) {
                ShareCardBracket(closing: true).frame(width: ShareCard.bracket, height: ShareCard.bracket)
            }
            // Two to a row. Not a lazy grid: the card is drawn off screen.
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(Array(stride(from: 0, to: numbers.count, by: 2)), id: \.self) { start in
                    HStack(alignment: .top, spacing: Space.m) {
                        ForEach(numbers[start..<min(start + 2, numbers.count)], id: \.self) { number in
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(number.value)
                                    .font(AppFont.shared(.title2, weight: .semibold, digits: true))
                                    .foregroundStyle(ShareCard.ivory)
                                Text(number.label)
                                    .font(AppFont.shared(.caption))
                                    .foregroundStyle(ShareCard.ivory.opacity(0.72))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            HStack {
                Spacer(minLength: 0)
                AtoMark()
                    .frame(width: AtoMark.aspect * 15, height: 15)
                    .accessibilityLabel("ato。")
            }
        }
        .padding(Space.xl)
        .frame(width: ShareCard.width)
        .background(ShareCard.midnight)
        .environment(\.colorScheme, .dark)
    }

    /// The card as a PNG file to share, at a fixed text size so every card
    /// looks the same.
    @MainActor
    func file() -> URL? {
        let renderer = ImageRenderer(content: environment(\.dynamicTypeSize, .large))
        renderer.scale = ShareCard.renderScale
        renderer.isOpaque = true
        return ShareCard.write(renderer.uiImage, folder: "StatsShare", name: "Reading.png")
    }
}

/// Share, under the range's tiles: makes the card and opens the system
/// share sheet.
struct StatsShareButton: View {
    let card: StatsShareCard
    @State private var shared: StatsShareFile?

    var body: some View {
        Button {
            shared = card.file().map { StatsShareFile(url: $0) }
        } label: {
            Label("Share", panelImage: "square.and.arrow.up")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("stats.share")
        .statsShareSheet($shared)
    }
}

/// A share card's image file, to share.
struct StatsShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

extension View {
    /// The share sheet for a card's file. UI tests only
    /// (`-statsShareCardPreview`): the card on screen instead, which
    /// screenshots can capture and the share sheet they can't.
    func statsShareSheet(_ file: Binding<StatsShareFile?>) -> some View {
        modifier(StatsShareSheet(file: file))
    }
}

private struct StatsShareSheet: ViewModifier {
    @Binding var file: StatsShareFile?
    private static let showsCardPreview = ProcessInfo.processInfo.arguments.contains("-statsShareCardPreview")

    func body(content: Content) -> some View {
        content
            .sheet(item: Self.showsCardPreview ? .constant(nil) : $file) { file in
                SharePanelActivity(items: [file.url]) { _ in self.file = nil }
                    .ignoresSafeArea()
            }
            .fullScreenCover(item: Self.showsCardPreview ? $file : .constant(nil)) { file in
                ZStack {
                    Color.black.ignoresSafeArea()
                    if let image = UIImage(contentsOfFile: file.url.path) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(Space.xl)
                            .accessibilityIdentifier("stats.shareCard")
                    }
                }
                .onTapGesture { self.file = nil }
            }
    }
}
