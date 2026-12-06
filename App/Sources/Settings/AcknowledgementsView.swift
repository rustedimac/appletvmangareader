import SwiftUI

/// Settings > About > Acknowledgements: everyone the app owes credit to.
///
/// The words come from `docs/CREDITS.md` ("Acknowledgements screen"), which
/// `tools/check_credits.py --write` turns into `Acknowledgements.json` in the
/// app bundle. CI fails when the two drift, so edit CREDITS.md, never the
/// JSON or this file, to change what the screen says.
///
/// Credits are plain text, not rows: on Apple TV each block takes focus with
/// no platter (`settingsTrailingInfoText`) only so the remote can scroll the
/// page. Only real actions (a licence page, Dictionary Sources, a web link on
/// iPhone and iPad) are rows. Apple TV has no browser, so links show as
/// addresses in the text there.
struct AcknowledgementsView: View {
    private let groups = Acknowledgements.bundled.groups(for: Acknowledgements.Item.currentPlatform)

    var body: some View {
        Form {
            Section {
                Text("Ato Reader is made with the help of the people and projects below. Thank you.")
                    .settingsInfoText()
                    .accessibilityIdentifier("acknowledgements.intro")
            }
            ForEach(groups, id: \.name) { group in
                Section(settingsHeader: group.name) {
                    ForEach(group.items) { item in
                        AcknowledgementRows(item: item)
                    }
                }
            }
        }
        .settingsPage("Acknowledgements", systemImage: "heart.text.square")
    }
}

/// One credit: the text block, then its actions.
private struct AcknowledgementRows: View {
    let item: Acknowledgements.Item

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(item.title)
            Text("\(item.by) · \(item.licence)")
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
            Text(bodyText)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .padding(.top, Space.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsTrailingInfoText()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("acknowledgements.item.\(item.id)")

        if let licenceText = item.licenceText {
            NavigationLink {
                LicenceTextView(title: item.title, text: licenceText)
            } label: {
                Label("\(item.title) Licence", systemImage: "doc.text")
            }
            .accessibilityIdentifier("acknowledgements.licence.\(item.id)")
        }
        #if os(iOS)
        if item.opens == "dictionary-sources" {
            NavigationLink {
                LookupSourcesView()
            } label: {
                Label("Dictionary Sources", systemImage: "books.vertical")
            }
            .accessibilityIdentifier("acknowledgements.dictionarySources")
        }
        ForEach(item.links, id: \.url) { link in
            if let url = URL(string: link.url) {
                Link(destination: url) {
                    Label(link.label, systemImage: "arrow.up.right.square")
                }
                .accessibilityIdentifier("acknowledgements.link.\(item.id).\(link.label)")
            }
        }
        #endif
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
        .settingsPage("\(title) Licence", systemImage: "doc.text")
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
