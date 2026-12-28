import MangaCore
import SwiftUI

/// "Download new chapters of your favorites automatically?" (docs/DOWNLOADS.md
/// §6e): a small sheet the first time a profile favorites a series while
/// Auto-Download New Chapters is off. Asked once; Not Now, or swiping it
/// away, never asks again. Hosted by `IOSMainTabs`.
struct AutoDownloadOfferSheet: View {
    @Environment(AppModel.self) private var model
    @State private var height: CGFloat = 300

    var body: some View {
        VStack(spacing: Space.l) {
            Image(panelName: "sparkles")
                .font(AppFont.ui(.title, weight: .semibold))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(spacing: Space.s) {
                Text("Download new chapters of your favorites automatically?")
                    .font(AppFont.ui(.title3, weight: .semibold))
                Text("New chapters download as they come out, so they're ready offline. You can change this in Settings > \(Platform.isMac ? "Files > " : "")Downloads, or for one series in its Download menu.")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: Space.xs) {
                Button {
                    model.answerAutoDownloadOffer(turnOn: true)
                } label: {
                    Text("Turn On").frame(maxWidth: .infinity, minHeight: Size.minTarget)
                }
                .filledButtonStyle()
                .accessibilityIdentifier("autoDownloadOffer.turnOn")
                Button {
                    model.answerAutoDownloadOffer(turnOn: false)
                } label: {
                    Text("Not Now").frame(maxWidth: .infinity, minHeight: Size.minTarget)
                }
                .accessibilityIdentifier("autoDownloadOffer.notNow")
            }
            .buttonBorderShape(.capsule)
            .font(AppFont.ui(.body, weight: .semibold))
        }
        .frame(maxWidth: Size.messageText)
        .padding(.horizontal, Space.xl)
        .padding(.top, SheetMetrics.headerTop)
        .padding(.bottom, Space.l)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .slideUpSheet([.height(height)], closeButton: false)
        // iPad: a form sheet as tall as its content (detents are iPhone's).
        .presentationSizing(.form.fitted(horizontal: false, vertical: true))
    }
}

extension View {
    /// Shows `AutoDownloadOfferSheet` when a favorite asks for it.
    func autoDownloadOffer(_ model: AppModel) -> some View {
        sheet(isPresented: Binding(get: { model.offersAutoDownload },
                                   set: { if !$0 { model.answerAutoDownloadOffer(turnOn: false) } })) {
            AutoDownloadOfferSheet()
        }
    }
}
