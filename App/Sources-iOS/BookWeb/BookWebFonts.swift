import Foundation
import MangaCore

/// The reader's fonts in a web page. WebKit draws in another process,
/// which can't see the fonts the app registers for itself
/// (`BookFontLibrary`), so the fonts the app ships are handed to the page
/// as `@font-face` rules that load from the app (`atobook://appfont/<file>`,
/// served by `BookWebResources`). WebKit only fetches a file when text uses
/// it. Installed and downloaded fonts are named by family.
@MainActor
enum BookWebFonts {
    static let host = "appfont"

    /// The `font-family` list for a book in `script`: the picked face, then
    /// the faces picked for the other Chinese, Japanese and Korean scripts
    /// (a Japanese name in a Korean book), then a generic family.
    static func family(for script: BookScript, settings: BookSettings) -> String {
        let library = BookFontLibrary.shared
        let primary = library.resolved(for: script, settings: settings)
        let others = BookScript.allCases.filter { $0 != script && $0.isCJK }
            .map { library.resolved(for: $0, settings: settings) }
            .filter { $0.familyName != nil }
        let generic = isSerif(primary) ? "serif" : "sans-serif"
        return (([primary] + others).map(name) + [generic]).joined(separator: ", ")
    }

    /// The block quote face for the script, if it has one (Korean).
    static func quoteFamily(for script: BookScript) -> String? {
        guard let face = BookTypeface.quoteTypeface(for: script), BookFontLibrary.shared.isAvailable(face) else { return nil }
        return name(face)
    }

    /// One `@font-face` per file the app ships. Bold files carry weight 700.
    static var fontFaces: String {
        let faces = BookScript.allCases.flatMap { BookTypeface.choices(for: $0) + [BookTypeface.quoteTypeface(for: $0)].compactMap { $0 } }
        var seen = Set<String>()
        var rules: [String] = []
        for face in faces {
            guard case .bundled(let family, let files) = face.source else { continue }
            for file in files where seen.insert(file).inserted {
                let weight = file.lowercased().contains("bold") ? 700 : 400
                rules.append("@font-face { font-family: '\(family)'; src: url('\(BookWebResources.scheme)://\(host)/\(file)'); "
                             + "font-weight: \(weight); font-style: normal; font-display: block; }")
            }
        }
        return rules.joined(separator: "\n")
    }

    /// A shipped font file by name, from the app bundle. Only the files in
    /// `BookTypeface` are served.
    static func file(_ name: String) -> URL? {
        guard BookTypeface.allBundledFiles.contains(name) else { return nil }
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        return Bundle.main.url(forResource: base, withExtension: ext)
    }

    private static func name(_ face: BookTypeface) -> String {
        switch face.source {
        case .system(let serif):
            return serif ? "ui-serif, 'New York'" : "system-ui, -apple-system"
        case .family(let family), .downloadable(let family, _), .bundled(let family, _):
            return "'\(family.replacingOccurrences(of: "'", with: ""))'"
        }
    }

    private static func isSerif(_ face: BookTypeface) -> Bool {
        if case .system(let serif) = face.source { return serif }
        let id = face.id.lowercased()
        return !(id.contains("sans") || id.contains("gothic") || id.contains("hei") || id.contains("avenir"))
    }
}
