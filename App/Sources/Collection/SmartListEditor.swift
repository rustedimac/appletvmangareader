import SwiftUI
import MangaCore

/// Opens a smart list's rules (`SmartListEditor`), from the list's More
/// menu or right after New Smart List.
struct SmartListEditorRoute: Hashable {
    let id: UUID
}

/// A smart list's rules, on iPhone, iPad and Apple TV: Match All or Any,
/// one row per rule (its field and what it picks; a row opens
/// `SmartRuleEditor`), Add Rule, and the limit. Every change applies
/// straight away; there is no Save button (docs/DESIGN_GUIDE.md, "No Save
/// buttons"). The footer counts the favorites that match.
struct SmartListEditor: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @State private var editing: SmartRuleRoute?
    /// Apple TV asks before deleting a rule (it has no Undo bar).
    @State private var confirmsDelete = false
    @State private var pendingDelete: UUID?

    private var rules: SmartListRules { model.readingList(id)?.rules ?? SmartListRules() }

    var body: some View {
        let rules = self.rules
        Form {
            Section {
                SettingsPicker("Match", selection: Binding(get: { rules.match }, set: { match in update { $0.match = match } }),
                               options: SmartListRules.Match.allCases, systemImage: "line.3.horizontal.decrease") { $0.title }
                    .accessibilityIdentifier("smartList.match")
            } footer: {
                SettingsFooter(matchFooter(rules))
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
                Menu {
                    ForEach(SmartListField.known) { field in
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
                .accessibilityIdentifier("smartList.add")
            } header: {
                SettingsHeader("Rules")
            } footer: {
                SettingsFooter("Series come from your Favorites. A rule with nothing picked yet is left out.")
            }

            Section {
                SettingsPicker("Limit", selection: Binding(get: { rules.limit }, set: { limit in update { $0.limit = limit } }),
                               options: SmartListRules.limitChoices, systemImage: "list.number") { limit in
                    limit.map { "\($0) Series" } ?? "No Limit"
                }
                .accessibilityIdentifier("smartList.limit")
            } footer: {
                SettingsFooter("A limit keeps the first series in the list's sort.")
            }
        }
        .settingsPage("Rules", systemImage: "line.3.horizontal.decrease")
        .confirmDestructive("Delete Rule?", isPresented: $confirmsDelete, action: "Delete Rule",
                            actionID: "smartList.rule.confirmDelete") { [model, id, pendingDelete] in
            if let pendingDelete { model.deleteSmartListRules([pendingDelete], list: id) }
        }
        .navigationDestination(item: $editing) { SmartRuleEditor(list: $0.list, ruleID: $0.rule) }
    }

    @ViewBuilder private func ruleRow(_ rule: SmartListRule) -> some View {
        let value = "\(rule.comparison.title) \(rule.valueSummary)"
        Button {
            editing = SmartRuleRoute(list: id, rule: rule.id)
        } label: {
            SettingsValueRow(title: rule.field.title, value: value)
                .contentShape(Rectangle())
        }
        #if os(iOS)
        .foregroundStyle(.primary)
        #endif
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

    private func matchFooter(_ rules: SmartListRules) -> String {
        let count = model.listCount(id)
        let matches = count == 1 ? "1 favorite matches." : "\(count) favorites match."
        let how = rules.match == .all ? "Series match when every rule fits." : "Series match when any rule fits."
        return "\(how) \(matches)"
    }

    /// Adds a rule and opens it to pick what it looks for.
    private func add(_ field: SmartListField) {
        let rule = SmartListRule(field: field)
        update { $0.rules.append(rule) }
        editing = SmartRuleRoute(list: id, rule: rule.id)
    }

    private func update(_ change: (inout SmartListRules) -> Void) {
        var rules = self.rules
        change(&rules)
        model.setSmartListRules(rules, list: id)
    }
}

struct SmartRuleRoute: Hashable {
    let list: UUID
    let rule: UUID
}

/// One smart list rule: its field, how it compares, and its value. Names
/// (author, genre, tag, language) come from the value picker: every name
/// the profile's favorites have, most used first, narrowed by the search
/// field above them; several can be picked and any of them counts. Status
/// and age rating are short pick lists without a search field. Rating and
/// Unread Chapters pick a number. Delete Rule sits at the bottom.
struct SmartRuleEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let list: UUID
    let ruleID: UUID
    @State private var query = ""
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
                    }), options: SmartListField.known, systemImage: "line.3.horizontal.decrease") { $0.title }
                        .accessibilityIdentifier("smartRule.field")
                    SettingsPicker("Comparison", selection: Binding(get: { rule.comparison }, set: { comparison in
                        update { $0.comparison = comparison }
                    }), options: rule.field.comparisons, systemImage: "slider.horizontal.3") { $0.title }
                        .accessibilityIdentifier("smartRule.comparison")
                    if rule.field.isNumeric {
                        SettingsPicker(rule.field.title, selection: Binding(get: { rule.number ?? rule.field.numberChoices[0] },
                                                                            set: { n in update { $0.number = n } }),
                                       options: rule.field.numberChoices(keeping: rule.number), systemImage: "list.number") { Self.number($0) }
                            .accessibilityIdentifier("smartRule.number")
                    }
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
                    .accessibilityIdentifier("smartRule.delete")
                }
            }
        }
        .settingsPage(rule?.field.title ?? "Rule", systemImage: "line.3.horizontal.decrease")
        .confirmDestructive("Delete Rule?", isPresented: $confirmsDelete, action: "Delete Rule",
                            actionID: "smartRule.confirmDelete") {
            dismiss()
            model.deleteSmartListRules([ruleID], list: list)
        }
    }

    /// The value picker: picked names first (also ones no favorite has any
    /// more), then every other name, narrowed by the search field.
    @ViewBuilder private func valuesSection(_ rule: SmartListRule) -> some View {
        let suggestions = model.smartListSuggestions(rule.field)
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
            ForEach(others) { suggestion in
                valueRow(suggestion.value, count: suggestion.count, on: false)
            }
            if suggestions.isEmpty {
                Text("None of your favorites has a \(rule.field.title.lowercased()) yet. Open a favorite's series page to load its details.")
                    .foregroundStyle(.secondary)
            } else if others.isEmpty && !query.isEmpty {
                Text("No \(rule.field.title.lowercased()) matches \u{201C}\(query)\u{201D}.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            SettingsHeader(rule.comparison == .isNone ? "None of These" : "Any of These")
        } footer: {
            SettingsFooter("From your favorites, most used first. The number is how many have it.")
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
                if let count {
                    Text("\(count)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1) // full-text: a number
                }
                Image(panelName: on ? "checkmark.circle.fill" : "circle") // option-chip-ok: full-width checklist row
                    .checkMarkStyle(on)
            }
            .contentShape(Rectangle())
        }
        #if os(iOS)
        .foregroundStyle(.primary)
        #endif
        .accessibilityIdentifier("smartRule.value.\(value)")
        .accessibilityValue(on ? "on" : "off")
    }

    static func number(_ n: Double) -> String {
        n == n.rounded() ? String(Int(n)) : String(n)
    }

    private func update(_ change: (inout SmartListRule) -> Void) {
        var rules = self.rules
        guard let i = rules.rules.firstIndex(where: { $0.id == ruleID }) else { return }
        change(&rules.rules[i])
        model.setSmartListRules(rules, list: list)
    }
}
