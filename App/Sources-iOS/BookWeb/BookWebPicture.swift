import UIKit
import ImageIO
import WebKit
import MangaCore

/// A picture on the page in view, as `BookWebSection` measured it: where
/// it's drawn in the web view, the file it came from (`atobook:`; empty
/// for a drawn SVG), and its description for VoiceOver.
struct BookWebPicture: Hashable {
    /// In the web view's own coordinates (the viewport).
    var frame: CGRect
    var source: URL?
    var description: String
    /// The file's own size in pixels (0 when the page doesn't know it).
    var pixelSize: CGSize
    /// Its place among the page's pictures, links and text (VoiceOver).
    var order = 0
    /// The section it's on, and how far right its web view sits on screen
    /// (the right page of a fixed-layout spread); set when shown.
    var section = -1
    var stageX: CGFloat = 0

    init?(_ info: [String: Any]) {
        func number(_ key: String) -> CGFloat { (info[key] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0 }
        frame = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
        guard frame.width > 0, frame.height > 0 else { return nil }
        let src = info["src"] as? String ?? ""
        source = src.isEmpty ? nil : URL(string: src)
        description = (info["alt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        pixelSize = CGSize(width: number("naturalWidth"), height: number("naturalHeight"))
        order = Int(number("order"))
    }

    func shown(in web: BookWebSection) -> BookWebPicture {
        var picture = self
        picture.section = web.section
        picture.stageX = web.webView.frame.minX
        return picture
    }

    var zoomFrame: BookPictureZoom.Frame {
        BookPictureZoom.Frame(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
    }
}

extension BookReaderSession {
    /// The WebKit page in view, when the page in view is one.
    var currentWebSection: BookWebSection? {
        guard edge == nil, loadState == .loaded else { return nil }
        return currentLayout as? BookWebSection
    }

    /// The web page on screen that holds `section` (either page of a spread).
    func shownWebSection(_ section: Int) -> BookWebSection? {
        shownWebSections.first { $0.section == section } ?? currentWebSection
    }

    /// The picture under a point in `view`'s coordinates on the page in
    /// view (`BookPictureZoom` rules: ornaments never, a little slop at
    /// the edges), and the page it's on.
    func picture(at point: CGPoint, in view: UIView) -> (BookWebSection, BookWebPicture)? {
        guard !webPictures.isEmpty else { return nil }
        // Both pages of a fixed-layout spread.
        for web in shownWebSections {
            let local = view.convert(point, to: web.webView)
            let pictures = web.pictures
            if let hit = BookPictureZoom.picture(atX: local.x, y: local.y, in: pictures.map(\.zoomFrame)) {
                return (web, pictures[hit])
            }
        }
        return nil
    }
}

extension BookWebSection {
    /// Where a picture is in `view`'s coordinates.
    func frame(of picture: BookWebPicture, in view: UIView) -> CGRect {
        webView.convert(picture.frame, to: view)
    }

    /// The picture as it's on screen now, at once: the first frame the
    /// lifted picture shows while its file loads.
    func snapshot(of picture: BookWebPicture) -> UIImage? {
        guard webView.window != nil else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = webView.window?.screen.scale ?? 2
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: picture.frame.size, format: format)
        return renderer.image { _ in
            webView.drawHierarchy(in: CGRect(origin: CGPoint(x: -picture.frame.minX, y: -picture.frame.minY),
                                             size: webView.bounds.size),
                                  afterScreenUpdates: false)
        }
    }

    /// The picture at full detail for the viewer: its own file, decoded
    /// to at most `maxPixels` on its long side, or (a drawn SVG, or a
    /// file the device can't decode) the page drawn again at that size.
    func fullImage(of picture: BookWebPicture, maxPixels: CGFloat = 4096) async -> UIImage? {
        if let source = picture.source, source.scheme == BookWebResources.scheme,
           let data = await resources.data(at: source),
           // Off the main thread: a big plate's decode would stall the
           // picture under the fingers.
           let image = await Task.detached(priority: .userInitiated, operation: {
               Self.decode(data, maxPixels: maxPixels)
           }).value {
            return image
        }
        let config = WKSnapshotConfiguration()
        config.rect = picture.frame
        let scale = webView.window?.screen.scale ?? 2
        // Points wide, drawn at the screen's scale.
        config.snapshotWidth = NSNumber(value: Double(min(maxPixels / scale, picture.frame.width * 4)))
        config.afterScreenUpdates = false
        return try? await webView.takeSnapshot(configuration: config)
    }

    nonisolated static func decode(_ data: Data, maxPixels: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixels),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

extension BookWebResources {
    /// The bytes behind an `atobook:` address, read the same way the page
    /// reads them (a file in the book's folder, or the server, signed in).
    func data(at address: URL) async -> Data? {
        guard let target = target(of: address) else { return nil }
        if address.host == BookWebFonts.host { return nil }
        switch origin {
        case .folder:
            return try? Data(contentsOf: target, options: .mappedIfSafe)
        case .server(_, let server):
            let request = server.authorize(URLRequest(url: target))
            guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
            return data
        }
    }
}
