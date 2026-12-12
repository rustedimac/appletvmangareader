import Foundation
import CoreGraphics

/// `-imageStatsLog <path>`: one line per image the pipeline serves, saying
/// where its bytes came from and how big it was decoded against the size
/// asked for (`GridScrollSpeedUITests`, docs/MEASURING.md). Off (and free)
/// without the argument.
public enum ImageStats {
    static let path = UserDefaults.standard.string(forKey: "imageStatsLog")
    static var isOn: Bool { path != nil }
    private static let queue = DispatchQueue(label: "ImageStats")
    private static var handle: FileHandle?

    /// `src` is memory, thumbnail, disk, net or file.
    static func served(_ src: String, original: PageSize?, decoded: PageSize?, target: CGSize?) {
        guard let path else { return }
        func px(_ s: PageSize?) -> String { s.map { "\(Int($0.width))x\(Int($0.height))" } ?? "-" }
        let t = target.map { "\(Int($0.width))x\(Int($0.height))" } ?? "-"
        let line = "src=\(src) orig=\(px(original)) decoded=\(px(decoded)) target=\(t)\n"
        queue.async {
            if handle == nil {
                if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
                handle = FileHandle(forWritingAtPath: path)
                handle?.seekToEndOfFile()
            }
            handle?.write(Data(line.utf8))
        }
    }
}
