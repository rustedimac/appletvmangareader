import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// A new-chapters notification, held: every series in it with its cover and
/// new chapters (docs/COLLECTION.md, "Notifications"). Only draws what the
/// notification carries (`ChapterNotificationList`, covers as attachments);
/// the button under it, Download All New, runs in the app.
final class NotificationViewController: UIViewController, UNNotificationContentExtension {
    private var host: UIHostingController<ChapterListView>?

    func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        guard let data = content.userInfo["list"] as? Data,
              let list = try? JSONDecoder().decode(ChapterNotificationList.self, from: data) else { return }
        var covers: [Int: UIImage] = [:]
        for cover in content.attachments {
            guard let row = Int(cover.identifier), cover.url.startAccessingSecurityScopedResource() else { continue }
            covers[row] = (try? Data(contentsOf: cover.url)).flatMap(UIImage.init(data:))
            cover.url.stopAccessingSecurityScopedResource()
        }
        host?.view.removeFromSuperview()
        host?.removeFromParent()
        let host = UIHostingController(rootView: ChapterListView(list: list, covers: covers))
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        self.host = host
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let host, view.bounds.width > 0 else { return }
        let height = host.sizeThatFits(in: CGSize(width: view.bounds.width, height: .greatestFiniteMagnitude)).height
        host.view.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: height)
        if preferredContentSize.height != height {
            preferredContentSize = CGSize(width: view.bounds.width, height: height)
        }
    }
}

private struct ChapterListView: View {
    let list: ChapterNotificationList
    let covers: [Int: UIImage]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(list.title)
                    .font(.custom("Pretendard-SemiBold", size: 17, relativeTo: .headline))
                Text(list.detail)
                    .font(.custom("Pretendard-Regular", size: 13, relativeTo: .footnote))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 14)
            ForEach(list.rows.indices, id: \.self) { n in
                Divider()
                row(list.rows[n], cover: covers[n])
            }
            if list.more > 0 {
                Divider()
                Text("And \(list.more) more series")
                    .font(.custom("Pretendard-Regular", size: 15, relativeTo: .subheadline))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 14)
            }
        }
        .padding(.horizontal, 16)
        // With the last row's own 8, as wide as the sides.
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ row: ChapterNotificationList.Row, cover: UIImage?) -> some View {
        HStack(spacing: 12) {
            Group {
                if let cover {
                    Image(uiImage: cover).resizable().scaledToFill()
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(width: 40, height: 60)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.custom("Pretendard-SemiBold", size: 16, relativeTo: .callout))
                Text(row.line)
                    .font(.custom("Pretendard-Regular", size: 15, relativeTo: .subheadline))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
