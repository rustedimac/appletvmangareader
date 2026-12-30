import SwiftUI
import MangaCore

/// Opens a smart list's rules (`SmartListEditor`), from the list's More
/// menu or right after New Smart List.
struct SmartListEditorRoute: Hashable {
    let id: UUID
}

/// A smart list's rules, on iPhone, iPad and Apple TV: Only Favorites, the
/// limit and how many series match (counted again after each change),
/// Match All or Any, one row per rule (its field and what it picks; a row
/// opens `SmartRuleEditor`) and Add Rule. Every change applies straight
/// away; there is no Save button (docs/DESIGN_GUIDE.md, "No Save buttons").
struct SmartListEditor: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    /// The tab's own path (see `ListPage.path`).
    @Binding var path: NavigationPath
    /// Apple TV asks before deleting a rule (it has no Undo bar).
    @State private var confirmsDelete = false
    @State private var pendingDelete: UUID?

    private var rules: SmartListRules { model.readingList(id)?.rules ?? SmartListRules() }

    var body: some View {
        let rules = self.rules
        Form {
            Section {
                Toggle("Only Favorites", isOn: Binding(get: { rules.onlyFavorites },
                                                       set: { on in update { $0.setOnlyFavorites(on) } }))
                    .accessibilityIdentifier("smartList.onlyFavorites")
                SettingsPicker("Limit", selection: Binding(get: { rules.limit }, set: { limit in update { $0.limit = limit } }),
                               options: rules.limitChoices, systemImage: "list.number") { limit in
                    limit.map { "\($0.formatted()) Series" } ?? "No Limit"
                }
                .accessibilityIdentifier("smartList.limit")
                SmartListMatchesRow(id: id)
            } footer: {
                SettingsFooter(sourceFooter(rules))
            }

            Section {
                SettingsPicker("Match", selection: Binding(get: { rules.match }, set: { match in update { $0.match = match } }),
                               options: SmartListRules.Match.allCases, systemImage: "line.3.horizontal.decrease") { $0.title }
                    .accessibilityIdentifier("smartList.match")
            } footer: {
                SettingsFooter(rules.match == .all ? "Series match when every rule fits." : "Series match when any rule fits.")
            }

            Section {
                ForEach(rules.rules) { rule in
                    ruleRow(rule)
                }
                #if os(iOS)
                .onDelete { offsets in
                    model.deleteSmartListRules(Set(offsets.map { rules.rules[$0].id }), list: id)
                }
                #endif
                #if os(tvOS)
                // The app's side panel, like the rows above: a system menu
                // draws a button inside the row. The rule waits for the
                // panel to slide out and close: a page opened under it
                // loses the focus to the tab bar.
                SettingsPicker("Add Rule", selection: Binding<SmartListField?>(get: { nil }, set: { field in
                    guard let field else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { add(field) }
                }),
                               options: rules.fields, systemImage: "line.3.horizontal.decrease") { $0?.title ?? "" }
                    .accessibilityIdentifier("smartList.add")
                #else
                Menu {
                    ForEach(rules.fields) { field in
                        Button(field.title) { add(field) }
                            .accessibilityIdentifier("smartList.add.\(field.rawValue)")
                    }
                } label: {
                    // The whole row opens the menu, not only its words. No
                    // icon: the rule rows above have none, so the words
                    // start on their line.
                    Text("Add Rule")
                        .foregroundStyle(.tint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                #if targetEnvironment(macCatalyst)
                .buttonStyle(.plain) // As in `MenuValueRow`.
                #endif
                .accessibilityIdentifier("smartList.add")
                .formRowMenu()
                #endif
            } header: {
                SettingsHeader("Rules")
            } footer: {
                SettingsFooter("A rule with nothing picked yet is left out.")
            }
        }
        .settingsPage(Platform.isMac ? model.readingList(id).map { "Rules of \($0.name)" } ?? "Rules" : "Rules", systemImage: "line.3.horizontal.decrease")
        .task(id: model.smartListTaskID(id)) { await model.loadSmartList(id, after: .milliseconds(600)) }
        .confirmDestructive("Delete Rule?", isPresented: $confirmsDelete, action: "Delete Rule",
                            actionID: "smartList.rule.confirmDelete") { [model, id, pendingDelete] in
            if let pendingDelete { model.deleteSmartListRules([pendingDelete], list: id) }
        }
    }

    @ViewBuilder private func ruleRow(_ rule: SmartListRule) -> some View {
        let value = "\(rule.comparison.title) \(rule.valueSummary)"
        Button {
            path.append(SmartRuleRoute(list: id, rule: rule.id))
        } label: {
            SettingsValueRow(title: rule.field.title, value: value)
                .contentShape(Rectangle())
                #if os(iOS)
                .foregroundStyle(Color.primary)
                #endif
        }
        .accessibilityIdentifier("smartList.rule.\(rule.field.rawValue)")
        .accessibilityLabel(rule.field.title)
        .accessibilityValue(value)
        .contextMenu {
            Button(role: .destructive) {
                // iPhone and iPad offer Undo; Apple TV asks first.
                if Platform.isTV {
                    pendingDelete = rule.id
                    confirmsDelete = true
                } else {
                    model.deleteSmartListRules([rule.id], list: id)
                }
            } label: {
                Label("Delete Rule", panelImage: "trash")
            }
            .accessibilityIdentifier("smartList.rule.delete")
        }
    }

    private func sourceFooter(_ rules: SmartListRules) -> String {
        let source = rules.onlyFavorites ? "Series come from your Favorites." : "Series come from every library you use."
        return ["\(source) A limit keeps the first ones in the list's sort.", model.smartListLeftOut(id)]
            .compactMap { $0 }.joined(separator: " ")
    }

    /// Adds a rule and opens it to pick what it looks for.
    private func add(_ field: SmartListField) {
        let rule = SmartListRule(field: field)
        update { $0.rules.append(rule) }
        path.append(SmartRuleRoute(list: id, rule: rule.id))
    }

    private func update(_ change: (inout SmartListRules) -> Void) {
        var rules = self.rules
        change(&rules)
        model.setSmartListRules(rules, list: id)
    }
}

/// How many series match a smart list's rules right now.
struct SmartListMatchesRow: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    var body: some View {
        let count = model.smartListCountLabel(id)
        LabeledContent("Matches", value: count)
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Matches")
            .accessibilityValue(count)
            .accessibilityIdentifier("smartList.matches")
    }
}

struct SmartRuleRoute: Hashable {
    let list: UUID
    let rule: UUID
}

/// One smart list rule: its field, how it compares, and its value. Names
/// (author, genre, tag, language) come from the value picker: every name
/// the profile's favorites have, most used first (or what its servers list,
/// with Only Favorites off), narrowed by the search field above them;
/// several can be picked and any of them counts. Status, age rating,
/// format and server are short pick lists without a search field. Rating,
/// Progress and the chapter counts pick a number, dates a number of days.
/// Delete Rule sits at the bottom.
struct SmartRuleEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let list: UUID
    let ruleID: UUID
    @State private var query = ""
    /// The names the servers list, with Only Favorites off; nil while loading.
    @State private var libraryNames: [SmartListSuggestion]?
    /// Names shown at once: a library can have thousands of authors.
    private static let shownNames = 200
    /// Apple TV asks before deleting the rule (it has no Undo bar).
    @State private var confirmsDelete = false

    private var rules: SmartListRules { model.readingList(list)?.rules ?? SmartListRules() }
    private var rule: SmartListRule? { rules.rules.first { $0.id == ruleID } }

    var body: some View {
        Form {
            if let rule {
                Section {
                    SettingsPicker("Field", selection: Binding(get: { rule.field }, set: { field in
                        update { $0 = $0.switching(to: field) }
                    }), options: rules.fields + (rules.fields.contains(rule.field) ? [] : [rule.field]), systemImage: "line.3.horizontal.decrease") { $0.title }
                        .accessibilityIdentifier("smartRule.field")
                    SettingsPicker("Comparison", selection: Binding(get: { rule.comparison }, set: { comparison in
                        update { $0.comparison = comparison }
                    }), options: rule.field.comparisons, systemImage: "slider.horizontal.3") { $0.title }
                        .accessibilityIdentifier("smartRule.comparison")
                    if rule.field.isNumeric {
                        SettingsPicker(rule.field.title, selection: Binding(get: { rule.number ?? rule.field.numberChoices[0] },
                                                                            set: { n in update { $0.number = n } }),
                                       options: rule.field.numberChoices(keeping: rule.number), systemImage: "list.number") { rule.field.label($0) }
                            .accessibilityIdentifier("smartRule.number")
                    }
                    SmartListMatchesRow(id: list)
                } footer: {
                    SettingsFooter(rule.summary)
                }
                if !rule.field.isNumeric {
                    valuesSection(rule)
                }
                Section {
                    Button(role: .destructive) {
                        if Platform.isTV {
                            confirmsDelete = true
                        } else {
                            dismiss()
                            model.deleteSmartListRules([ruleID], list: list)
                        }
                    } label: {
                        Label("Delete Rule", panelImage: "trash")
                    }
                    // The icon too: iPhone and iPad gave it the app's violet.
                    .tint(.red)
                    .accessibilityIdentifier("smartRule.delete")
                }
            }
        }
        .settingsPage(rule?.field.title ?? "Rule", systemImage: "line.3.horizontal.decrease")
        .task(id: model.smartListTaskID(list)) { await model.loadSmartList(list, after: .milliseconds(600)) }
        .task(id: "\(rule?.field.rawValue ?? "")|\(model.contentKey)") {
            guard let field = rule?.field, !field.isNumeric, !rules.onlyFavorites else { return }
            libraryNames = nil
            let names = await model.smartListLibrarySuggestions(field)
            if !Task.isCancelled { libraryNames = names }
        }
        .confirmDestructive("Delete Rule?", isPresented: $confirmsDelete, action: "Delete Rule",
                            actionID: "smartRule.confirmDelete") {
            dismiss()
            model.deleteSmartListRules([ruleID], list: list)
        }
    }

    /// The value picker: picked names first (also ones no favorite has any
    /// more), then every other name, narrowed by the search field.
    @ViewBuilder private func valuesSection(_ rule: SmartListRule) -> some View {
        let library = !rules.onlyFavorites
        let suggestions = library ? libraryNames ?? [] : model.smartListSuggestions(rule.field)
        let picked = Set(rule.values.map(SmartListText.folded))
        let others = SmartListSuggestions.filtered(suggestions.filter { !picked.contains(SmartListText.folded($0.value)) },
                                                   by: query)
        let counts = Dictionary(suggestions.map { (SmartListText.folded($0.value), $0.count) }, uniquingKeysWith: { a, _ in a })
        Section {
            if !rule.field.isPickList {
                TextField(rule.field.searchPrompt, text: $query) // design-ok: the value picker's search field
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .accessibilityIdentifier("smartRule.search")
            }
            ForEach(rule.values, id: \.self) { value in
                valueRow(value, count: counts[SmartListText.folded(value)], on: true)
            }
            ForEach(others.prefix(Self.shownNames)) { suggestion in
                valueRow(suggestion.value, count: suggestion.count, on: false)
            }
            if library && libraryNames == nil {
                ProgressView()
            } else if library && suggestions.isEmpty {
                Text("Your servers don't list a \(rule.field.title.lowercased()) for any series.")
                    .foregroundStyle(.secondary)
            } else if suggestions.isEmpty {
                Text("None of your favorites has a \(rule.field.title.lowercased()) yet. Open a favorite's series page to load its details.")
                    .foregroundStyle(.secondary)
            } else if others.isEmpty && !query.isEmpty {
                Text("No \(rule.field.title.lowercased()) matches \u{201C}\(query)\u{201D}.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            SettingsHeader(rule.comparison == .isNone ? "None of These" : "Any of These")
        } footer: {
            SettingsFooter(!library ? "From your favorites, most used first. The number is how many have it."
                           : others.count > Self.shownNames ? "From your servers. Search to find the rest." : "From your servers.")
        }
    }

    private func valueRow(_ value: String, count: Int?, on: Bool) -> some View {
        Button {
            update { rule in
                if on {
                    rule.values.removeAll { SmartListText.folded($0) == SmartListText.folded(value) }
                } else {
                    rule.values.append(value)
                }
            }
        } label: {
            HStack(spacing: Space.m) {
                Text(value)
                    .fullTextWraps(2)
                Spacer(minLength: Space.s)
                if let count, count > 0 {
                    Text(count, format: .number)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1) // full-text: a number
                }
                Image(panelName: on ? "checkmark.circle.fill" : "circle") // option-chip-ok: full-width checklist row
                    .checkMarkStyle(on)
            }
            .contentShape(Rectangle())
            #if os(iOS)
            .foregroundStyle(Color.primary)
            #endif
        }
        .accessibilityIdentifier("smartRule.value.\(value)")
        .accessibilityValue(on ? "on" : "off")
    }

    private func update(_ change: (inout SmartListRule) -> Void) {
        var rules = self.rules
        guard let i = rules.rules.firstIndex(where: { $0.id == ruleID }) else { return }
        change(&rules.rules[i])
        model.setSmartListRules(rules, list: list)
    }
}
