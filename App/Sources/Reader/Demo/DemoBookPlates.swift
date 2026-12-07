import UIKit
import MangaCore

/// `-readerBookImages`: pictures for the demo book, so UI tests can check
/// the Images gallery. They are test patterns drawn in code (a numbered
/// card on diagonal stripes), not illustrations from any book: section 2
/// ends with plate 1 (upright) and a small ornament, which the gallery
/// leaves out; section 3 ends with plate 2 (wide).
enum DemoBookPlates {
    static var isEnabled: Bool { ProcessInfo.processInfo.arguments.contains("-readerBookImages") }

    static func blocks(forSection index: Int) -> [BookBlock] {
        guard isEnabled else { return [] }
        switch index {
        case 1:
            return [.image(url: file("plate-1", size: CGSize(width: 600, height: 800), label: "1"), alt: "Test plate 1"),
                    .image(url: file("ornament", size: CGSize(width: 120, height: 24), label: ""), alt: nil)]
        case 2:
            return [.image(url: file("plate-2", size: CGSize(width: 800, height: 600), label: "2"), alt: "Test plate 2")]
        default:
            return []
        }
    }

    /// Draws the pattern once into the temporary folder and returns its file.
    private static func file(_ name: String, size: CGSize, label: String) -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DemoBookPlates", isDirectory: true)
        let url = folder.appendingPathComponent("\(name).png")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.9, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.55, alpha: 1).setStroke()
            let path = UIBezierPath()
            var x = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 40
            }
            path.lineWidth = 6
            path.stroke()
            guard !label.isEmpty else { return }
            let side = min(size.width, size.height) * 0.5
            let card = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: card).fill()
            let text = NSAttributedString(string: label, attributes: [
                .font: UIFont.systemFont(ofSize: side * 0.6, weight: .bold),
                .foregroundColor: UIColor(white: 0.2, alpha: 1),
            ])
            let bounds = text.size()
            text.draw(at: CGPoint(x: card.midX - bounds.width / 2, y: card.midY - bounds.height / 2))
        }
        try? image.pngData()?.write(to: url)
        return url
    }
}
