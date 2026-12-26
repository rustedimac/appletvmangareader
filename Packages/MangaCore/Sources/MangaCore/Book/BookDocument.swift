import Foundation

/// One section of a book as a web engine loads it: the page's own XHTML
/// with its stylesheets, fonts and pictures, rather than the parsed blocks
/// of `BookSection`. iPhone and iPad draw books this way (WebKit); Apple TV
/// has no WebKit and uses `BookSection`.
public struct BookDocument: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        /// A file of an unpacked book. Everything the page refers to must
        /// come from inside `root` (the unpacked book's folder).
        case file(URL, root: URL)
        /// HTML text, with relative links resolving against `base` (a
        /// server address). Pictures and stylesheets load through the
        /// server, signed in (Kavita serves pages this way).
        case html(String, base: URL)
    }

    public var section: Int
    public var source: Source

    public init(section: Int, source: Source) {
        self.section = section
        self.source = source
    }

    /// A plain text section as a small HTML page: paragraphs at blank
    /// lines, verse kept line by line (as `PlainTextBookParser` reads it).
    public static func plainText(_ text: String, section: Int, base: URL) -> BookDocument {
        let parsed = PlainTextBookParser.parse(text, section: section)
        var body = ""
        for block in parsed.blocks {
            switch block {
            case .rule:
                body += "<hr/>\n"
            default:
                let lines = block.plainText.split(separator: "\n", omittingEmptySubsequences: false).map { escape(String($0)) }
                body += "<p>" + lines.joined(separator: "<br/>") + "</p>\n"
            }
        }
        let html = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"/></head><body>
        \(body)</body></html>
        """
        return BookDocument(section: section, source: .html(html, base: base))
    }

    /// A picture that is a whole section (an image item in the spine).
    public static func picture(_ url: URL, section: Int, root: URL) -> BookDocument {
        let html = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"/></head><body style="margin:0">
        <img src="\(escape(url.lastPathComponent))" alt="" style="display:block;margin:auto"/>
        </body></html>
        """
        return BookDocument(section: section, source: .html(html, base: url.deletingLastPathComponent()))
    }

    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(ch)
            }
        }
        return out
    }
}

extension EPUBPackage {
    /// Section `index` for a web engine: the spine item's own file.
    public func document(_ index: Int) throws -> BookDocument {
        guard sections.indices.contains(index) else { throw MangaError.notFound }
        let item = sections[index]
        if item.mediaType.hasPrefix("image/") {
            return .picture(item.url, section: index, root: folder)
        }
        return BookDocument(section: index, source: .file(item.url, root: folder))
    }
}

extension LocalBook {
    /// Section `index` for a web engine.
    public func document(_ index: Int) throws -> BookDocument {
        switch self {
        case .epub(let package):
            return try package.document(index)
        case .text(let text):
            let parts = DownloadedBook.textSections(text)
            guard parts.indices.contains(index) else { throw MangaError.notFound }
            return .plainText(parts[index], section: index, base: URL(fileURLWithPath: NSTemporaryDirectory()))
        }
    }
}

extension DownloadedBook {
    func document(_ index: Int) async throws -> BookDocument {
        switch kind {
        case .epub:
            return try await archives.epub(for: request, transport: transport).document(index)
        case .text:
            let parts = Self.textSections(try await archives.text(for: request, transport: transport))
            guard parts.indices.contains(index) else { throw MangaError.notFound }
            return .plainText(parts[index], section: index, base: URL(fileURLWithPath: NSTemporaryDirectory()))
        default:
            throw MangaError.decoding("This book opens in the page reader.")
        }
    }
}
