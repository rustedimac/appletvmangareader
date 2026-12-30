import SwiftUI
import MangaCore

/// "Library Defaults": the sort, filters and grid order every library uses
/// until it sets something else itself. Opened from Settings, Customize
/// Home and each library's own options.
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
        model.offerUndo("Library defaults reset", as: "Reset to Defaults", while: { [model] in model.libraryDefaults }, redo: { [model] after in model.updateLibraryDefaults { $0 = after } }) { [model] in
            model.updateLibraryDefaults { $0 = previous }
        }
    }

    var body: some View {
        let defaults = model.libraryDefaults
        Form {
            Section {
                SettingsPicker("Sort By", selection: Binding(get: { defaults.sort.field }, set: { field in
                    model.updateLibraryDefaults { $0.sort = $0.sort.selecting(field) }
                }), options: LibrarySort.fields, systemImage: "arrow.up.arrow.down") { $0.title }
                    .settingsRow("libraryDefaults.sort")
                if defaults.sort.directionLabel != nil {
                    SettingsPicker("Order", selection: Binding(get: { defaults.sort }, set: { sort in
                        model.updateLibraryDefaults { $0.sort = sort }
                    }), options: [defaults.sort.field, defaults.sort.field.reversed], systemImage: "list.number") {
                        $0.directionLabel ?? ""
                    }
                    .accessibilityIdentifier("libraryDefaults.sort.direction")
                }
            } header: {
                SettingsHeader("Sort")
            }

            // Genres are per library, so the default has none.
            LibraryFilterSections(filter: defaults.filter, support: [.status, .readProgress],
                                  change: { change in model.updateLibraryDefaults { change(&$0.filter) } })

            Section {
                #if targetEnvironment(macCatalyst)
                SettingsPicker("Shelf Direction", selection: Binding(get: { defaults.gridOrder }, set: { order in model.updateLibraryDefaults { $0.gridOrder = order } }),
                               options: GridOrder.allCases) { $0.title }
                    .settingsRow("libraryDefaults.gridOrder")
                #else
                ForEach(GridOrder.allCases) { order in
                    ChoiceRow(title: order.title, isSelected: defaults.gridOrder == order,
                              identifier: "libraryDefaults.gridOrder.\(order.rawValue)") {
                        model.updateLibraryDefaults { $0.gridOrder = order }
                    }
                }
                #endif
            } header: {
                if !Platform.isMac { SettingsHeader("Shelf Direction") }
            } footer: {
                SettingsFooter("Right to left starts each shelf at the top right, like manga.")
            }

            Section {
                Button("Reset to Defaults") { reset() }
                .disabled(defaults.isDefault)
                .accessibilityIdentifier("libraryDefaults.reset")
                .alert("Reset library defaults?", isPresented: $confirmsReset) {
                    Button("Reset", role: .destructive) { model.updateLibraryDefaults { $0 = .default } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("A library's own choices win over these. Filters need Kavita, Komga or Suwayomi.")
                }
                .returnCancels(confirmsReset)
            } footer: {
                SettingsFooter("A library's own choices win over these. Filters need Kavita, Komga or Suwayomi.")
            }
        }
        .settingsPage("Library Defaults", systemImage: "square.grid.3x3")
    }
}
