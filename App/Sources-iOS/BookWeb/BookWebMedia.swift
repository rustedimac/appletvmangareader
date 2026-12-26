import AVKit
import UIKit
import MangaCore

/// Audio or video on the page in view, as `BookWebSection` measured it.
/// WebKit can't play it from the book's own `atobook:` pages, so a tap (or
/// VoiceOver) plays it in the system player (docs/EPUB3.md).
struct BookWebMedia: Hashable {
    /// In the web view's own coordinates (the viewport).
    var rect: CGRect
    /// The `atobook:` address the page gives it.
    var address: URL
    var isVideo: Bool
    var label: String

    init?(_ info: [String: Any]) {
        func number(_ key: String) -> CGFloat { (info[key] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0 }
        guard let src = info["src"] as? String, let address = URL(string: src) else { return nil }
        rect = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
        self.address = address
        isVideo = (info["video"] as? NSNumber)?.boolValue ?? false
        label = info["label"] as? String ?? ""
    }

    var accessibilityLabel: String {
        let kind = isVideo ? "Play video" : "Play audio"
        return label.isEmpty ? kind : "\(kind), \(label)"
    }
}

extension BookReaderSession {
    /// Audio or video under a point in `view`'s coordinates, on the page in view.
    func media(at point: CGPoint, in view: UIView) -> BookWebMedia? {
        guard let web = currentWebSection else { return nil }
        let local = view.convert(point, to: web.webView)
        return web.media.first { $0.rect.insetBy(dx: -8, dy: -8).contains(local) }
    }

    /// Plays it full screen: the book's own file straight away, a server's
    /// once it's downloaded signed in. Read Aloud pauses for it.
    func play(_ media: BookWebMedia) async {
        guard let web = currentWebSection, var file = web.resources.target(of: media.address) else { return }
        let downloaded = !file.isFileURL
        if downloaded {
            let request = server.authorize(URLRequest(url: file))
            guard let download = try? await URLSession.shared.download(for: request).0 else { return }
            let named = download.deletingPathExtension().appendingPathExtension(file.pathExtension)
            try? FileManager.default.moveItem(at: download, to: named)
            file = named
        }
        if BookReadAloud.shared.speaking { BookReadAloud.shared.pause() }
        BookMediaPlayer.present(file, deleteAfter: downloaded)
    }
}

/// The system player for a book's audio or video. While it's up the app
/// plays like a video app (through the silent switch, as Books does), and
/// gives the quiet session back when it closes.
final class BookMediaPlayer: AVPlayerViewController {
    /// A downloaded copy, removed when the player closes.
    private var download: URL?

    static func present(_ file: URL, deleteAfter: Bool) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let controller = BookMediaPlayer()
        controller.player = AVPlayer(url: file)
        controller.download = deleteAfter ? file : nil
        controller.view.accessibilityIdentifier = "book.media.player"
        top.present(controller, animated: true) { controller.player?.play() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        player?.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        AudioSessionSetup.configure()
        if let download { try? FileManager.default.removeItem(at: download) }
    }
}
