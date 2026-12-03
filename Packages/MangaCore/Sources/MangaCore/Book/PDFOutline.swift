import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A PDF's own chapter list: its outline, the "Bookmarks" sidebar of a PDF
/// viewer. Ebooks and papers usually have one; scanned comics usually
/// don't. Entries point at pages (zero-based, the same numbering as the
/// pages the readers show).
public struct PDFOutlineEntry: Codable, Hashable, Sendable {
    public var title: String
    /// Zero-based page.
    public var page: Int
    public var children: [PDFOutlineEntry]

    public init(title: String, page: Int, children: [PDFOutlineEntry] = []) {
        self.title = title
        self.page = page
        self.children = children
    }

    /// Depth-first list with each entry's nesting level, for a flat list.
    public static func flatten(_ entries: [PDFOutlineEntry], level: Int = 0) -> [(entry: PDFOutlineEntry, level: Int)] {
        entries.flatMap { e in [(e, level)] + flatten(e.children, level: level + 1) }
    }
}

/// Moving between a PDF's outline entries, like `BookChapterNav` for
/// EPUBs: the current entry is the last one starting at or before the page,
/// Next the first one starting after it, Previous the one before the
/// current. Entries on the same page count once.
public enum PDFOutlineNav {
    public struct Stop: Hashable, Sendable {
        public var title: String
        public var page: Int
        public var level: Int
        /// Row in the flattened outline (the Contents list).
        public var index: Int
    }

    public static func stops(_ outline: [PDFOutlineEntry], pageCount: Int) -> [Stop] {
        PDFOutlineEntry.flatten(outline).enumerated().compactMap { i, item in
            guard item.entry.page >= 0, pageCount <= 0 || item.entry.page < pageCount else { return nil }
            return Stop(title: item.entry.title, page: item.entry.page, level: item.level, index: i)
        }
    }

    private static func ordered(_ stops: [Stop]) -> [Stop] {
        stops.sorted { $0.page != $1.page ? $0.page < $1.page : $0.index < $1.index }
    }

    /// Two or more distinct starting pages.
    public static func hasChapters(_ stops: [Stop]) -> Bool { Set(stops.map(\.page)).count > 1 }

    public static func current(in stops: [Stop], page: Int) -> Stop? {
        ordered(stops).last { $0.page <= page }
    }

    public static func next(in stops: [Stop], page: Int) -> Stop? {
        ordered(stops).first { $0.page > page }
    }

    public static func previous(in stops: [Stop], page: Int) -> Stop? {
        guard let current = current(in: stops, page: page) else { return nil }
        return ordered(stops).last { $0.page < current.page }
    }
}

#if canImport(CoreGraphics)
extension PDFOutlineEntry {
    /// Reads the outline of the PDF at `url`. Empty when it has none, or
    /// when the file can't be opened.
    public static func outline(ofPDFAt url: URL) -> [PDFOutlineEntry] {
        guard let doc = CGPDFDocument(url as CFURL) else { return [] }
        return outline(of: doc)
    }

    public static func outline(of doc: CGPDFDocument) -> [PDFOutlineEntry] {
        guard !doc.isEncrypted || doc.unlockWithPassword(""), let catalog = doc.catalog else { return [] }
        var outlines: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(catalog, "Outlines", &outlines), let outlines else { return [] }
        var reader = OutlineReader(doc: doc, catalog: catalog)
        return reader.items(firstOf: outlines, depth: 0)
    }
}

/// Walks the outline's linked list (`First` / `Next`) and turns each
/// item's destination into a page index. Destinations come as an explicit
/// array (`[page /XYZ ...]`), a GoTo action (`/A << /S /GoTo /D ... >>`),
/// or a name looked up in the catalog's `Dests` dictionary or `Names` /
/// `Dests` name tree.
private struct OutlineReader {
    let doc: CGPDFDocument
    let catalog: CGPDFDictionaryRef
    /// Page dictionary → zero-based index. CoreGraphics hands out the same
    /// dictionary for the same page object, so pointers identify pages.
    private var pageIndex: [CGPDFDictionaryRef: Int] = [:]
    private var count = 0
    /// Outlines in the wild loop or nest absurdly; stop somewhere sane.
    static let maxEntries = 5000
    static let maxDepth = 16

    init(doc: CGPDFDocument, catalog: CGPDFDictionaryRef) {
        self.doc = doc
        self.catalog = catalog
        if doc.numberOfPages > 0 {
            for i in 1...doc.numberOfPages {
                if let dict = doc.page(at: i)?.dictionary { pageIndex[dict] = i - 1 }
            }
        }
    }

    mutating func items(firstOf parent: CGPDFDictionaryRef, depth: Int) -> [PDFOutlineEntry] {
        guard depth < Self.maxDepth else { return [] }
        var result: [PDFOutlineEntry] = []
        var item: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(parent, "First", &item) else { return [] }
        var seen = Set<CGPDFDictionaryRef>()
        while let current = item, count < Self.maxEntries, seen.insert(current).inserted {
            count += 1
            let children = items(firstOf: current, depth: depth + 1)
            if let page = page(of: current) {
                result.append(PDFOutlineEntry(title: title(of: current, fallback: page), page: page, children: children))
            } else if let first = children.first {
                // A heading with no page of its own opens its first child.
                result.append(PDFOutlineEntry(title: title(of: current, fallback: first.page), page: first.page,
                                              children: children))
            }
            var next: CGPDFDictionaryRef?
            item = CGPDFDictionaryGetDictionary(current, "Next", &next) ? next : nil
        }
        return result
    }

    private func title(of item: CGPDFDictionaryRef, fallback page: Int) -> String {
        var string: CGPDFStringRef?
        if CGPDFDictionaryGetString(item, "Title", &string), let string,
           let text = CGPDFStringCopyTextString(string) as String? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\0", with: "")
            if !trimmed.isEmpty { return trimmed }
        }
        return "Page \(page + 1)"
    }

    private func page(of item: CGPDFDictionaryRef) -> Int? {
        var dest: CGPDFObjectRef?
        if CGPDFDictionaryGetObject(item, "Dest", &dest), let dest, let page = page(destination: dest, depth: 0) {
            return page
        }
        var action: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(item, "A", &action), let action {
            var kind: UnsafePointer<CChar>?
            if CGPDFDictionaryGetName(action, "S", &kind), let kind, String(cString: kind) == "GoTo",
               CGPDFDictionaryGetObject(action, "D", &dest), let dest {
                return page(destination: dest, depth: 0)
            }
        }
        return nil
    }

    private func page(destination: CGPDFObjectRef, depth: Int) -> Int? {
        guard depth < 4 else { return nil }
        switch CGPDFObjectGetType(destination) {
        case .array:
            var array: CGPDFArrayRef?
            guard CGPDFObjectGetValue(destination, .array, &array), let array else { return nil }
            return page(destinationArray: array)
        case .dictionary:
            // A named destination's value can be `<< /D [...] >>`.
            var dict: CGPDFDictionaryRef?
            var inner: CGPDFObjectRef?
            guard CGPDFObjectGetValue(destination, .dictionary, &dict), let dict,
                  CGPDFDictionaryGetObject(dict, "D", &inner), let inner else { return nil }
            return page(destination: inner, depth: depth + 1)
        case .name:
            var name: UnsafePointer<CChar>?
            guard CGPDFObjectGetValue(destination, .name, &name), let name else { return nil }
            return named(String(cString: name), depth: depth)
        case .string:
            var string: CGPDFStringRef?
            guard CGPDFObjectGetValue(destination, .string, &string), let string,
                  let text = CGPDFStringCopyTextString(string) as String? else { return nil }
            return named(text, depth: depth)
        default:
            return nil
        }
    }

    private func page(destinationArray array: CGPDFArrayRef) -> Int? {
        guard CGPDFArrayGetCount(array) > 0 else { return nil }
        var dict: CGPDFDictionaryRef?
        if CGPDFArrayGetDictionary(array, 0, &dict), let dict { return pageIndex[dict] }
        // Some writers put the page number (zero-based) instead.
        var number: CGPDFInteger = 0
        if CGPDFArrayGetInteger(array, 0, &number), number >= 0, number < doc.numberOfPages { return Int(number) }
        return nil
    }

    private func named(_ name: String, depth: Int) -> Int? {
        // PDF 1.1: the catalog's Dests dictionary.
        var dests: CGPDFDictionaryRef?
        var value: CGPDFObjectRef?
        if CGPDFDictionaryGetDictionary(catalog, "Dests", &dests), let dests,
           CGPDFDictionaryGetObject(dests, name, &value), let value {
            return page(destination: value, depth: depth + 1)
        }
        // PDF 1.2+: the Names dictionary's Dests name tree.
        var names: CGPDFDictionaryRef?
        var tree: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(catalog, "Names", &names), let names,
              CGPDFDictionaryGetDictionary(names, "Dests", &tree), let tree,
              let found = lookUp(name, in: tree, depth: 0) else { return nil }
        return page(destination: found, depth: depth + 1)
    }

    /// Finds `key` in a name tree (`Names` leaf arrays of key, value pairs,
    /// `Kids` for the rest).
    private func lookUp(_ key: String, in node: CGPDFDictionaryRef, depth: Int) -> CGPDFObjectRef? {
        guard depth < 32 else { return nil }
        var pairs: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(node, "Names", &pairs), let pairs {
            let n = CGPDFArrayGetCount(pairs)
            var i = 0
            while i + 1 < n {
                var string: CGPDFStringRef?
                if CGPDFArrayGetString(pairs, i, &string), let string,
                   (CGPDFStringCopyTextString(string) as String?) == key {
                    var value: CGPDFObjectRef?
                    if CGPDFArrayGetObject(pairs, i + 1, &value) { return value }
                }
                i += 2
            }
        }
        var kids: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(node, "Kids", &kids), let kids {
            for i in 0..<CGPDFArrayGetCount(kids) {
                var kid: CGPDFDictionaryRef?
                if CGPDFArrayGetDictionary(kids, i, &kid), let kid, let found = lookUp(key, in: kid, depth: depth + 1) {
                    return found
                }
            }
        }
        return nil
    }
}
#endif
