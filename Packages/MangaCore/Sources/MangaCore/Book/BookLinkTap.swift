import Foundation

extension BookLink {
    /// A link tapped on a web page (iPhone and iPad), the way
    /// `HTMLBookParser` reads one: Kavita's rewritten `kavita-page` links,
    /// `#id` in the same section, web and mail addresses, or another file
    /// of the book (`address` is the page's own resolved `atobook:` URL,
    /// matched by its path against `sectionPaths`). Nil when it goes
    /// nowhere the reader can follow.
    public static func tapped(href: String, address: URL?, kavitaPage: Int? = nil, kavitaPart: String? = nil,
                              isNote: Bool, section: Int, sectionPaths: [String]) -> BookLink? {
        if let kavitaPage {
            let part = kavitaPart.flatMap { $0.isEmpty ? nil : $0 }
            return BookLink(.place(section: kavitaPage == section ? nil : kavitaPage, anchor: part), isNote: isNote)
        }
        let href = href.trimmingCharacters(in: .whitespacesAndNewlines)
        if href.hasPrefix("#") {
            let id = String(href.dropFirst())
            return id.isEmpty ? nil : BookLink(.place(section: nil, anchor: id.removingPercentEncoding ?? id), isNote: isNote)
        }
        guard let address, let scheme = address.scheme?.lowercased() else { return nil }
        if ["http", "https", "mailto"].contains(scheme) { return BookLink(.web(address), isNote: false) }
        let components = URLComponents(url: address, resolvingAgainstBaseURL: false)
        let path = String((components?.percentEncodedPath.removingPercentEncoding ?? address.path).drop { $0 == "/" })
        guard !path.isEmpty, let index = sectionPaths.firstIndex(of: path) else { return nil }
        let anchor = components?.fragment.flatMap { $0.isEmpty ? nil : ($0.removingPercentEncoding ?? $0) }
        return BookLink(.place(section: index == section ? nil : index, anchor: anchor), isNote: isNote)
    }
}

extension BookSection {
    /// A note's text for a pop-up: the footnote kept under `id`
    /// (`notes`), else the paragraph the `id` is on.
    public func noteText(_ id: String) -> String? {
        let picked = notes[id] ?? blockIndex(forAnchor: id).map { [blocks[$0]] } ?? []
        let text = picked.map(\.plainText).joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
