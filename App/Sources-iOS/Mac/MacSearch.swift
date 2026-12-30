#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// A page's search (docs/MAC.md, "Search"): the field at the end of its title
/// row. What's typed narrows the page, or shows all servers' results over it. The
/// page below stays as it is, so nothing typed is the page as it was.
@MainActor @Observable
final class MacSearch: MacPageActions {
    var text = "" {
        didSet {
            if text != oldValue { picked = nil } // Return sets it again
            if words.isEmpty { (all, asksResults) = (false, false) }
        }
    }
    /// The suggestions on screen, in order, and the one the arrows are on.
    @ObservationIgnored var suggested: [(id: String, open: () -> Void)] = []
    private(set) var picked: String?
    @ObservationIgnored fileprivate var hasKeys = false

    /// A text field keeps the arrows from SwiftUI's shortcuts.
    fileprivate static let hearsArrows: Void = MacBridge.shared?.onVerticalArrow { isDown in
        MainActor.assumeIsolated {
            guard case .main = MacFront.shared.window, let search = MacPages.shared.front(MacSearch.self), search.hasKeys, !search.suggested.isEmpty,
                  // Japanese and the like: they pick a word there.
                  (UIResponder.withTheKeys as? UITextInput)?.markedTextRange == nil else { return false }
            search.step(isDown ? 1 : -1)
            return true
        }
    } ?? ()

    /// Down goes into the suggestions, up from the first leaves them.
    func step(_ by: Int) { picked = SearchSuggestions.step(by, from: picked, in: suggested.map(\.id)) }

    /// Return: false with none picked.
    func openPicked() -> Bool {
        guard let one = suggested.first(where: { $0.id == picked }) else { return false }
        picked = nil
        one.open()
        return true
    }
    /// All Servers was picked instead of `here`.
    var all = false
    /// The field was clicked, and not left empty since. On Home the Search page
    /// shows then.
    var isOpen = false
    /// Return, or All Servers: the results, not suggestions.
    var asksResults = false
    /// Goes up when the field should have the keys.
    private(set) var focusAsks = 0
    /// "This Library": the page can narrow itself. Nil: always all servers.
    var here: String?
    var prompt = "Search"
    /// Home: the Search page under an empty field.
    var browses = false
    /// The Search page itself: it shows everything in its own place.
    var isPage = false
    /// A library: it draws the line under the title row itself, and shows the
    /// titles found over it once they're there (`isNarrowed`).
    var isLibrary = false
    var isNarrowed = false
    /// The details and covers-or-table buttons of what's over the page.
    var cover: (owner: ObjectIdentifier, details: MacDetailsButton, layout: MacLayoutButton?)?

    init(here: String? = nil, browses: Bool = false, isPage: Bool = false, isLibrary: Bool = false) {
        (self.here, self.browses, self.isPage, self.isLibrary) = (here, browses, isPage, isLibrary)
        Self.all.add(self)
    }

    private static let all = NSHashTable<MacSearch>.weakObjects()
    /// Also under a page opened from the results.
    static func endAll() { for search in all.allObjects where search.isOpen || !search.text.isEmpty { search.end() } }

    var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// More than a first letter; one character of Japanese or Korean can be a
    /// word. Reading a whole section to look through it waits for that.
    var isWord: Bool { words.count > 1 || !words.allSatisfy(\.isASCII) }
    /// All servers' results, or the Search page, are over this one.
    var showsAll: Bool { !isPage && (words.isEmpty ? browses && isOpen : here == nil || all) }
    /// What the page looks for in what it has.
    var narrows: String { here == nil || all ? "" : words }

    /// The ones with what's typed in the title or an author's name.
    func narrowed(_ series: [SeriesSummary]) -> [SeriesSummary] {
        narrows.isEmpty ? series : series.filter { ListSearch.matches(narrows, in: [$0.title] + ($0.authors ?? [])) }
    }

    func focus() { focusAsks += 1 }

    func everywhere() { (all, asksResults) = (true, true) }

    /// Escape and Back: the page as it was.
    func end() {
        text = ""
        isOpen = false
        UIResponder.endTyping()
    }

    /// Escape with nothing selected. False: nothing is typed.
    static func endInFront() -> Bool {
        guard let search = MacPages.shared.front(MacSearch.self), !search.words.isEmpty else { return false }
        search.end()
        return true
    }

    func letGo() {}
}

extension EnvironmentValues {
    /// The search of the page this is on.
    @Entry var macSearch: MacSearch?
    /// How wide the field may be; nil: an icon that opens it.
    @Entry var macFieldWidth: CGFloat? = 180
    /// Set over a page, for what the title row shows.
    @Entry var macIsCover = false
}

/// Whether something is over the page: its details and its count hide.
struct MacPageCovered: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Gives a page its search, and shows all servers' results over it.
struct MacSearchHost: ViewModifier {
    let search: MacSearch
    @Environment(\.macSeriesPage) private var page
    /// What was selected before the page was narrowed, and how many there were.
    @State private var selected: Set<MacSlot> = []
    @State private var total: Int?

    func body(content: Content) -> some View {
        let narrowsInPlace = !search.narrows.isEmpty && !search.isLibrary
        ZStack {
            content
                .safeAreaBar(edge: .top, spacing: 0) {
                    if narrowsInPlace { MacScopeLine(search: search).screenMargins() }
                }
                .background { MacScrollKeeper(isNarrowed: narrowsInPlace).accessibilityHidden(true) }
                .onChange(of: narrowsInPlace) { _, now in
                    guard let page else { return }
                    if now { selected = page.selection.selected } else { Task { page.selection.box(selected, adding: []) } }
                }
                .onChange(of: narrowsInPlace ? nil : page?.total, initial: true) { if let now = $1 { total = now } }
                .onChange(of: narrowsInPlace) { page?.whole = $1 ? .init(total: total) : nil }
                .opacity(search.showsAll ? 0 : 1)
                .allowsHitTesting(!search.showsAll)
                .accessibilityHidden(search.showsAll)
            if search.showsAll {
                SearchView()
                    .safeAreaBar(edge: .top, spacing: 0) {
                        if search.here != nil { MacScopeLine(search: search).screenMargins() }
                    }
                    // Beside a page that has them; Home hasn't.
                    .macSeriesPage(keepsDetails: search.here != nil)
                    .environment(\.macIsCover, true)
            }
        }
        .environment(\.macSearch, search)
        .transformPreference(MacPageCovered.self) { $0 = $0 || search.showsAll }
        .macPage(search)
    }
}

/// A page narrowed in place is a shorter one: it scrolls back to where it was.
private struct MacScrollKeeper: UIViewRepresentable {
    let isNarrowed: Bool

    func makeUIView(context: Context) -> Keeper { Keeper() }
    func updateUIView(_ view: Keeper, context: Context) { view.isNarrowed = isNarrowed }

    final class Keeper: UIView {
        private var kept: (scroll: UIScrollView, y: CGFloat)?

        var isNarrowed = false {
            didSet {
                guard isNarrowed != oldValue else { return }
                if isNarrowed {
                    kept = window.flatMap(MacScroll.page).map { ($0, $0.contentOffset.y) }
                } else if let kept {
                    // Once every row is there again.
                    DispatchQueue.main.async { DispatchQueue.main.async { kept.scroll.contentOffset.y = kept.y } }
                }
            }
        }
    }
}

/// Go > Search: Browse, genres and Surprise Me, with the results in their place.
struct MacSearchPage: View {
    @State private var path = NavigationPath()
    @State private var search = MacSearch(isPage: true)

    var body: some View {
        NavigationStack(path: $path) {
            SearchView()
                .browseBar("Search")
                .environment(\.macSearch, search)
                .seriesNavigation(path: $path)
        }
        .onAppear { search.isOpen = true }
    }
}

/// For a page that has no `browseBar`.
struct MacOwnSearch: ViewModifier {
    @State private var search = MacSearch()

    func body(content: Content) -> some View { content.modifier(MacSearchHost(search: search)) }
}

/// "Search: This Library | All Servers", and what is on of a library's filter.
struct MacScopeLine: View {
    let search: MacSearch
    var tokens: [FilterToken] = []
    var remove: (FilterToken) -> Void = { _ in }

    var body: some View {
        HStack(spacing: Space.s) {
            if !search.words.isEmpty, let here = search.here {
                Text("Search:").font(TextStyle.detail).foregroundStyle(.secondary)
                HStack(spacing: Space.xxs) {
                    scope(here, isOn: !search.all) { search.all = false }
                    scope("All Servers", isOn: search.all, pick: search.everywhere)
                }
                .fixedSize()
            }
            if !search.all, !tokens.isEmpty { MacFilterTokens(tokens: tokens, remove: remove) }
            Spacer(minLength: 0)
        }
        .frame(height: MacFilterTokens.line)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.scope")
    }

    private func scope(_ title: String, isOn: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Text(title)
                .font(TextStyle.detail)
                .foregroundStyle(isOn ? AnyShapeStyle(AppColor.onTintSoft) : AnyShapeStyle(.primary))
                .padding(.horizontal, Space.s)
                .frame(minHeight: MacFilterTokens.token)
                .background(isOn ? AppColor.tintSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
                .hoverFill()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("search.scope.\(title)")
    }
}

/// Nothing on the page has what's typed.
struct MacNoMatch: View {
    /// "Manga", "History".
    let place: String
    /// A library is only searched for titles.
    var isLibrary = false
    /// The library's filter is on too.
    var clearFilters: (() -> Void)?
    @Environment(\.macSearch) private var search

    var body: some View {
        if let search {
            HStack(spacing: Space.s) {
                Text(isLibrary ? "No titles in \(place) match \u{201C}\(search.words)\u{201D}\(clearFilters == nil ? "" : " with these filters")." : "Nothing in \(place) matches \u{201C}\(search.words)\u{201D}.")
                    .foregroundStyle(.secondary)
                if let clearFilters {
                    Button("Clear Filters", action: clearFilters).foregroundStyle(.tint).accessibilityIdentifier("search.clearFilters")
                    Text("\u{00B7}").foregroundStyle(.secondary)
                }
                Button("Search All Servers", action: search.everywhere).foregroundStyle(.tint).accessibilityIdentifier("search.everywhere")
            }
            .buttonStyle(.plain)
            .font(AppFont.ui(.body))
            .padding(.vertical, Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("search.noMatch")
        }
    }
}

/// What one server found, as covers like a library's: three rows, and the rest
/// at a click.
struct MacServerResults: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isLargeCanvas) private var isLargeCanvas
    @Environment(\.macSeriesPage) private var page
    let server: String
    let series: [SeriesSummary]
    @State private var width: CGFloat = 0
    @State var showsAll = false

    var body: some View {
        let density = model.gridDensity.isList ? .standard : model.gridDensity
        let columns = CoverColumns(width: width, gap: density.spacingPoints).count(size: page?.laidOutSize ?? density.points(largeCanvas: isLargeCanvas))
        let shown = showsAll ? series : Array(series.prefix(columns * 3))
        VStack(alignment: .leading, spacing: 0) {
            ShelfHeader(title: server, identifier: "search.\(server)")
            SeriesGrid(series: shown, display: density, total: series.count)
            if shown.count < series.count {
                Button("Show All \(series.count.formatted())") { showsAll = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .accessibilityIdentifier("search.showAll.\(server)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .macLoadsRest {
            showsAll = true
            return .all
        }
    }
}

/// The field at the end of every page's title row. It stays where it is; on a
/// page too narrow it's an icon that opens it.
struct MacSearchField: View {
    @Bindable var search: MacSearch
    let width: CGFloat?
    /// Gives it the keys; whether it has them only UIKit tells in a bar.
    @FocusState private var takesKeys: Bool
    @State private var hasKeys = false

    static let fullWidth: CGFloat = 180
    static let leastWidth: CGFloat = 150

    var body: some View {
        if width == nil, !search.isOpen, search.text.isEmpty {
            Button(action: open) { Image(panelName: "magnifyingglass") }
                .help("Search")
                .accessibilityLabel("Search")
                .accessibilityIdentifier("mac.search")
                .onChange(of: search.focusAsks) { open() }
        } else {
            HStack(spacing: Space.s) {
                Image(panelName: "magnifyingglass").imageScale(.medium).foregroundStyle(.secondary)
                // `.secondary` is a part of the example text's own light grey here.
                TextField(search.prompt, text: $search.text,
                          prompt: Text(search.prompt).foregroundStyle(Color.secondary))
                    .textFieldStyle(.plain)
                    .font(SettingsFieldFont.text)
                    .characterLimit(.search, text: $search.text)
                    .autocorrectionDisabled()
                    .focused($takesKeys)
                    .onSubmit { if search.openPicked() {} else if search.narrows.isEmpty { search.asksResults = !search.words.isEmpty } else { UIResponder.endTyping() } }
                    .accessibilityIdentifier("mac.search")
                if !search.text.isEmpty || search.showsAll {
                    Button(action: search.end) { Image(panelName: "xmark.circle.fill").imageScale(.medium).foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        .help("Close the search")
                        .accessibilityLabel("Close the Search")
                        .accessibilityIdentifier("mac.search.close")
                }
            }
            .padding(.horizontal, Space.m)
            .frame(width: width ?? Self.fullWidth, height: BrowseBarMetrics.actionWidth)
            .background { MacFieldKeys(changed: keysChanged).accessibilityHidden(true) }
            // `onKeyPress` doesn't reach a field in a bar.
            .background { if hasKeys { Color.clear.closesOnEscape(search.end) } }
            .overlay { if hasKeys { Capsule().strokeBorder(AppColor.tintFill, lineWidth: 2) } } // chrome-ok: a text field's focus ring
            .onAppear { if search.isOpen, search.text.isEmpty { takesKeys = true } }
            .onChange(of: search.focusAsks) { takesKeys = true }
        }
    }

    private func open() { search.isOpen = true }

    private func keysChanged(_ now: Bool) {
        hasKeys = now
        search.hasKeys = now
        MacSearch.hearsArrows
        if now { search.isOpen = true } else {
            takesKeys = false
            if search.words.isEmpty, !search.browses { search.isOpen = false }
        }
    }
}

/// Behind a text field: whether that field has the keys.
struct MacFieldKeys: UIViewRepresentable {
    let changed: (Bool) -> Void

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.changed = changed }

    final class Probe: UIView {
        var changed: (Bool) -> Void = { _ in }
        private var watches: [NSObjectProtocol] = []

        override func didMoveToWindow() {
            super.didMoveToWindow()
            watches.forEach(NotificationCenter.default.removeObserver)
            watches = window == nil ? [] : [watch(UITextField.textDidBeginEditingNotification, true), watch(UITextField.textDidEndEditingNotification, false)]
        }

        private func watch(_ name: Notification.Name, _ hasKeys: Bool) -> NSObjectProtocol {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let field = note.object as? UITextField, field.window === self.window,
                          self.bounds.intersects(self.convert(field.bounds, from: field)) else { return }
                    self.changed(hasKeys)
                }
            }
        }
    }
}
#endif
