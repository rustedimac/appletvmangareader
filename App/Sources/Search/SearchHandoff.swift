import SwiftUI

/// "Search in App" on a series page (a title or an author): switches to
/// the Search tab and runs the search there, with the text in its search
/// field to refine (John, 2026-11-30: no separate results page). The tab
/// the request came from keeps its screens, so tapping it again goes
/// back to the series page.
@Observable
final class SearchHandoff {
    struct Request: Equatable {
        let id = UUID()
        let text: String
    }

    /// The search the Search tab hasn't picked up yet.
    private(set) var request: Request?

    func search(_ text: String) {
        request = Request(text: text)
    }

    /// The pending search's text, once.
    func take() -> String? {
        defer { request = nil }
        return request?.text
    }
}
