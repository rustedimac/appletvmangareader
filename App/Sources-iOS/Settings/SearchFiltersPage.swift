import SwiftUI
import MangaCore

/// Settings > Search > Search Filters: what can be typed in Search, with
/// an example of each (`SearchCheatSheet`).
struct SearchFiltersPage: View {
    var body: some View {
        Form {
            ForEach(SearchCheatSheet.groups, id: \.title) { group in
                Section(settingsHeader: group.title) {
                    ForEach(group.entries, id: \.self) { entry in
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(entry.example)
                            Text(entry.meaning)
                                .font(TextStyle.detail)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, Platform.isMac ? Space.xs : 0)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("searchFilters.\(entry.example)")
                    }
                }
            }
        }
        .settingsPage("Search Filters", systemImage: "line.3.horizontal.decrease.circle")
    }
}
