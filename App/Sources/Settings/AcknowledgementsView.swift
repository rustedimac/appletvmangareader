import SwiftUI

/// Settings > About > Acknowledgements: everyone the app owes credit to.
///
/// The words come from `docs/CREDITS.md` ("Acknowledgements screen"), which
/// `tools/check_credits.py --write` turns into `Acknowledgements.json` in the
/// app bundle. CI fails when the two drift, so edit CREDITS.md, never the
/// JSON or this file, to change what the screen says.
///
/// Credits are plain text, not rows. Only real actions (a licence page,
/// Dictionary Sources, a web link on iPhone and iPad) are rows.
///
/// On iPhone and iPad each credit is a section of its own: its words are the
/// section's header (`SettingsInfoHeader`), text on the page, and its rows
/// are one rounded card under them, apart from the next credit. With every
/// credit of a group in one section, a credit's rows sat as square strips
/// between loose text (John, 2026-12-14).
///
/// On Apple TV each row is a platter of its own, so a group stays one
/// section. Each block of words takes focus with no platter
/// (`settingsTrailingInfoText`) only so the remote can scroll the page.
/// Apple TV has no browser, so links show as addresses in the text there.
struct AcknowledgementsView: View {
    private let groups = Acknowledgements.bundled.groups(for: Acknowledgements.Item.currentPlatform)

    private func name(_ group: Acknowledgements.Group) -> String { group.name == "Japanese Look Up" ? Platform.lookUpGroup : group.name }

    var body: some View {
        Form {
            Section {
                Text("Ato Reader is made with the help of the people and projects below. Thank you.")
                    .settingsInfoText()
                    .accessibilityIdentifier("acknowledgements.intro")
            }
            ForEach(groups, id: \.name) { group in
                #if os(tvOS)
                Section(settingsHeader: name(group)) {
                    ForEach(group.items) { item in
                        AcknowledgementWords(item: item)
                        AcknowledgementActions(item: item)
                    }
                }
                #else
                ForEach(Array(group.items.enumerated()), id: \.element.id) { i, item in
                    Section {
                        AcknowledgementActions(item: item)
                    } header: {
                        // The group's name sits above its first credit.
                        SettingsInfoHeader(i == 0 ? name(group) : nil) {
                            AcknowledgementWords(item: item)
                        }
                    }
                }
                #endif
            }
        }
        .settingsPage("Acknowledgements", systemImage: "panel.info")
    }
}

/// One credit's words: its name, who made it and the licence, what it is.
private struct AcknowledgementWords: View {
    let item: Acknowledgements.Item

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(item.title)
            Text("\(item.by) · \(item.licence)")
                .creditDetail()
            Text(bodyText)
                .creditDetail()
                .padding(.top, Space.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(tvOS)
        .settingsTrailingInfoText()
        #endif
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("acknowledgements.item.\(item.id)")
    }

    /// iPhone and iPad open links as rows; Apple TV shows the addresses.
    private var bodyText: String {
        #if os(tvOS)
        let addresses = item.links.map(\.displayAddress).joined(separator: " · ")
        return addresses.isEmpty ? item.text : "\(item.text)\n\(addresses)"
        #else
        return item.text
        #endif
    }
}

private extension Text {
    /// A credit's supporting line. iPhone and iPad name the color: the
    /// words are a section header there, which dims `.secondary` further.
    func creditDetail() -> some View {
        #if os(tvOS)
        font(TextStyle.detail).foregroundStyle(.secondary)
        #else
        font(TextStyle.detail).foregroundStyle(Color(uiColor: .supportingLabel))
        #endif
    }
}

/// One credit's rows: its licence page, then Dictionary Sources and its web
/// links on iPhone and iPad.
private struct AcknowledgementActions: View {
    let item: Acknowledgements.Item

    var body: some View {
        if let licenceText = item.licenceText {
            SettingsLink {
                LicenceTextView(title: item.title, text: licenceText)
            } label: {
                Label("\(item.title) Licence", panelImage: "doc")
            }
            .accessibilityIdentifier("acknowledgements.licence.\(item.id)")
        }
        #if os(iOS)
        if item.opens == "dictionary-sources" {
            SettingsLink {
                LookupSourcesView()
            } label: {
                Label("Dictionary Sources", panelImage: "panel.dictionary")
            }
            .accessibilityIdentifier("acknowledgements.dictionarySources")
        }
        ForEach(item.links, id: \.url) { link in
            if let url = URL(string: link.url) {
                // The title in the label color, like the rows around it: a
                // form tints a link's whole label otherwise.
                Link(destination: url) {
                    RowActionLabel(link.label, systemImage: "arrow.up.right.square")
                }
                .accessibilityIdentifier("acknowledgements.link.\(item.id).\(link.label)")
            }
        }
        #endif
    }
}

/// A licence's full text, as the licence asks to be shipped. One block per
/// paragraph so the Apple TV remote can scroll through it.
struct LicenceTextView: View {
    let title: String
    let text: String

    var body: some View {
        Form {
            Section {
                ForEach(Array(Self.paragraphs(text).enumerated()), id: \.offset) { i, paragraph in
                    Text(paragraph)
                        .font(TextStyle.detail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        #if os(iOS)
                        .textSelection(.enabled)
                        #endif
                        .settingsTrailingInfoText()
                        .accessibilityIdentifier("licence.paragraph.\(i)")
                }
            }
        }
        .settingsPage("\(title) Licence", systemImage: "doc")
    }

    /// Licence files are hard-wrapped at about 72 characters. Joins the
    /// lines of each paragraph so the text flows to the screen width, but
    /// keeps line breaks before list items and indented lines (file lists).
    static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n\n").compactMap { block in
            var out = ""
            for line in block.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                if out.isEmpty {
                    out = trimmed
                } else if line.hasPrefix("  ") || trimmed.hasPrefix("*") || trimmed.hasPrefix("-")
                            || trimmed.allSatisfy({ $0 == "=" || $0 == "-" }) {
                    out += "\n" + trimmed
                } else {
                    out += " " + trimmed
                }
            }
            return out.isEmpty ? nil : out
        }
    }
}

/// `Acknowledgements.json`, generated from docs/CREDITS.md.
struct Acknowledgements: Decodable {
    struct Link: Decodable, Hashable {
        let label: String
        let url: String

        /// "anilist.co" for "https://anilist.co/": what Apple TV shows.
        var displayAddress: String {
            var s = url.replacingOccurrences(of: "https://", with: "")
            if s.hasPrefix("www.") { s.removeFirst(4) }
            while s.hasSuffix("/") { s.removeLast() }
            return s
        }
    }

    struct Item: Decodable, Identifiable {
        let id: String
        let group: String
        let title: String
        let by: String
        let licence: String
        let text: String
        let links: [Link]
        let platforms: [String]
        let opens: String?
        let licenceText: String?

        static var currentPlatform: String {
            #if os(tvOS)
            "tvos"
            #else
            "ios"
            #endif
        }
    }

    struct Group {
        let name: String
        let items: [Item]
    }

    let items: [Item]

    /// Groups in the order CREDITS.md lists them, for one platform.
    func groups(for platform: String) -> [Group] {
        var order: [String] = []
        var byGroup: [String: [Item]] = [:]
        for item in items where item.platforms.contains(platform) {
            if byGroup[item.group] == nil { order.append(item.group) }
            byGroup[item.group, default: []].append(item)
        }
        return order.map { Group(name: $0, items: byGroup[$0] ?? []) }
    }

    /// The bundled list. Empty (an intro-only page) if the file is missing,
    /// which the UI test and the CI check both catch.
    static let bundled: Acknowledgements = {
        guard let url = Bundle.main.url(forResource: "Acknowledgements", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode(Acknowledgements.self, from: data) else {
            return Acknowledgements(items: [])
        }
        return list
    }()
}
