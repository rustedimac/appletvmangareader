import SwiftUI
import MangaCore

/// "Library Defaults": the sort, filters and grid order every library uses
/// until its own Sort & View sets something else. Opened from Settings,
/// Customize Home and each library's Sort & View.
struct LibraryDefaultsView: View {
    @Environment(AppModel.self) private var model
    /// Apple TV: Reset to Defaults waits for OK.
    @State private var confirmsReset = false

    /// iPhone and iPad reset at once and offer Undo; Apple TV asks first.
    private func reset() {
        if Platform.isTV {
            confirmsReset = true
            return
        }
        let previous = model.libraryDefaults
        model.updateLibraryDefaults { $0 = .default }
        model.undoCenter.post("Library defaults reset") { [model] in
            model.updateLibraryDefaults { $0 = previous }
        }
    }

    private func flipSort() { model.updateLibraryDefaults { $0.sort = $0.sort.reversed } }

    var body: some View {
        let defaults = model.libraryDefaults
        Form {
            Section {
                ForEach(LibrarySort.fields) { sort in
                    ChoiceRow(title: sort.title, isSelected: defaults.sort.field == sort,
                              identifier: "libraryDefaults.sort.\(sort.rawValue)") {
                        model.updateLibraryDefaults { $0.sort = $0.sort.selecting(sort) }
                    }
                }
                #if os(tvOS)
                if let order = defaults.sort.directionLabel {
                    Button(action: flipSort) { SettingsValueRow(title: "Order", value: order, showsChevron: false) }
                        .accessibilityIdentifier("libraryDefaults.sort.direction")
                }
                #endif
            } header: {
                #if os(tvOS)
                SettingsHeader("Sort By")
                #else
                SortByHeader(order: defaults.sort.directionLabel, ascending: defaults.sort.ascending,
                             identifier: "libraryDefaults.sort.direction", flip: flipSort)
                #endif
            }

            // Genres are per library, so the default has none.
            LibraryFilterSections(filter: defaults.filter, support: [.status, .readProgress],
                                  change: { change in model.updateLibraryDefaults { change(&$0.filter) } })

            Section {
                ForEach(GridOrder.allCases) { order in
                    ChoiceRow(title: order.title, isSelected: defaults.gridOrder == order,
                              identifier: "libraryDefaults.gridOrder.\(order.rawValue)") {
                        model.updateLibraryDefaults { $0.gridOrder = order }
                    }
                }
            } header: {
                SettingsHeader("Shelf Direction")
            } footer: {
                SettingsFooter("Right to left puts the first series at the top right, the way manga shelves read.")
            }

            Section {
                Button("Reset to Defaults") { reset() }
                .disabled(defaults.isDefault)
                .accessibilityIdentifier("libraryDefaults.reset")
                .alert("Reset library defaults?", isPresented: $confirmsReset) {
                    Button("Reset", role: .destructive) { model.updateLibraryDefaults { $0 = .default } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("A library's own Sort & View choices stay as they are.")
                }
            } footer: {
                SettingsFooter("A library's own Sort & View choices override these. Filters apply on Kavita, Komga and Suwayomi; genres are picked per library.")
            }
        }
        .settingsPage("Library Defaults", systemImage: "square.grid.3x3")
    }
}
