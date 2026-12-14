import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// TEMPORARY: diagnosis of "iPad recent searches can't be picked or cleared".
// Everything in this file is removed before the fix is proposed for main.
//
// `-uiTesting -uiTestingSearchProbe <tokens>` (comma-separated) changes how
// the Search page is built, so one test run can compare the variants:
//
// - `bare`: a plain NavigationStack + List + searchable page instead of the
//   app (no tabs, no iPad shell); with `tabs` it sits in a search-role tab
//   of a TabView set up like the app's iPad shell.
// - `drawer` (default), `automatic`, `toolbar`: the search field's placement.
// - `suggestions`: the recent searches as the field's search suggestions
//   instead of a list in the page.
// - `keepTitle`: the bar keeps its content while searching.
// - `always`: the recent list shows whenever the field is empty.
// - `hold`: the recent list stays 0.6 s after the search ends.
// - `norole`: the app's Search tab without the search role.
// - `touches`: logs every touch that begins in one of the app's windows.
// - `noobscure`: turns off the search controller's "obscures the page
//   while searching" setting if UIKit has it on.
//
// The log goes on screen, into the `probe.log` element's label and, when
// the test gives a path (`SEARCH_PROBE_LOG`), into that file.
enum SearchProbe {
    static let tokens: Set<String> = {
        guard UITestingSeed.isUITesting, let raw = UITestingSeed.value(after: "-uiTestingSearchProbe") else { return [] }
        return Set(raw.split(separator: ",").map { String($0) })
    }()

    /// Where the log is also written, when the test names a file.
    static let filePath: String? = {
        guard UITestingSeed.isUITesting else { return nil }
        return ProcessInfo.processInfo.environment["SEARCH_PROBE_LOG"]
    }()

    static var isOn: Bool { !tokens.isEmpty }
    static var isBare: Bool { tokens.contains("bare") }
    static var usesTabs: Bool { tokens.contains("tabs") }
    static var usesSuggestions: Bool { tokens.contains("suggestions") }
    static var keepsTitle: Bool { tokens.contains("keepTitle") }
    static var alwaysShowsRecents: Bool { tokens.contains("always") }
    static var holdsRecents: Bool { tokens.contains("hold") }
    static var dropsSearchRole: Bool { tokens.contains("norole") }
    static var logsTouches: Bool { tokens.contains("touches") }
    static var stopsObscuring: Bool { tokens.contains("noobscure") }

    static var placement: SearchFieldPlacement {
        if tokens.contains("automatic") { return .automatic }
        if tokens.contains("toolbar") { return .toolbar }
        return .navigationBarDrawer(displayMode: .always)
    }

    static var toolbarBehavior: SearchPresentationToolbarBehavior {
        keepsTitle ? .avoidHidingContent : .automatic
    }

    /// Every window of the app's scenes.
    @MainActor static func windows() -> [UIWindow] {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var all: [UIWindow] = []
        for scene in scenes { all.append(contentsOf: scene.windows) }
        return all
    }

    /// The app's windows: class, level, key or not.
    @MainActor static func windowSummary() -> String {
        var parts: [String] = []
        for window in windows() {
            var text = String(describing: type(of: window))
            text += "(level \(Int(window.windowLevel.rawValue))"
            if window.isKeyWindow { text += ", key" }
            if window.isHidden { text += ", hidden" }
            let recognizers = (window.gestureRecognizers ?? []).map { String(describing: type(of: $0)) }
            if !recognizers.isEmpty { text += ", recognizers " + recognizers.joined(separator: "+") }
            text += ")"
            parts.append(text)
        }
        return "windows: " + parts.joined(separator: ", ")
    }

    /// The navigation controllers on screen, each with the search
    /// controller of its top page, if it has one.
    @MainActor static func navigationControllers() -> [UINavigationController] {
        var found: [UINavigationController] = []
        var queue: [(UIViewController, Int)] = []
        for window in windows() {
            if let root = window.rootViewController { queue.append((root, 0)) }
        }
        while !queue.isEmpty {
            let (controller, depth) = queue.removeFirst()
            if let navigation = controller as? UINavigationController { found.append(navigation) }
            if depth < 14 {
                for child in controller.children { queue.append((child, depth + 1)) }
            }
        }
        return found
    }

    /// What UIKit search controller SwiftUI set up, if one can be found.
    @MainActor static func searchControllerSummary() -> String {
        var found: [String] = []
        for navigation in navigationControllers() {
            guard let top = navigation.topViewController else { continue }
            let item = top.navigationItem
            guard let search = item.searchController else {
                found.append("navigation(no search controller)")
                continue
            }
            var text = "search(active \(search.isActive)"
            text += ", fieldFirstResponder \(search.searchBar.searchTextField.isFirstResponder)"
            text += ", obscures \(search.obscuresBackgroundDuringPresentation)"
            text += ", hidesNavBar \(search.hidesNavigationBarDuringPresentation)"
            text += ", autoCancelButton \(search.automaticallyShowsCancelButton)"
            text += ", cancelButton \(search.searchBar.showsCancelButton)"
            text += ", preferredPlacement \(item.preferredSearchBarPlacement.rawValue)"
            text += ", placement \(item.searchBarPlacement.rawValue)"
            text += ", hidesWhenScrolling \(item.hidesSearchBarWhenScrolling)"
            text += ", navBarHidden \(navigation.isNavigationBarHidden)"
            if let results = search.searchResultsController {
                text += ", results \(String(describing: type(of: results)))"
            }
            text += ")"
            found.append(text)
        }
        return found.isEmpty ? "no navigation controller found" : found.joined(separator: "; ")
    }

    /// `noobscure`: turns the setting off wherever UIKit has it on.
    @MainActor static func applyTweaks() {
        guard stopsObscuring else { return }
        for navigation in navigationControllers() {
            guard let search = navigation.topViewController?.navigationItem.searchController else { continue }
            if search.obscuresBackgroundDuringPresentation {
                search.obscuresBackgroundDuringPresentation = false
                SearchProbeLog.shared.add("tweak: obscures the page while searching, turned off")
            }
        }
    }

    /// `touches`: a touch logger on every window that has none yet.
    @MainActor static func installTouchLoggers() {
        guard logsTouches else { return }
        for window in windows() {
            var has = false
            for recognizer in window.gestureRecognizers ?? [] where recognizer is SearchProbeTouchLogger { has = true }
            if has { continue }
            window.addGestureRecognizer(SearchProbeTouchLogger(target: nil, action: nil))
            SearchProbeLog.shared.add("touch logger on \(String(describing: type(of: window)))")
        }
    }
}

/// What happened, in order, with seconds since launch. Shown on screen
/// (`SearchProbeOverlay`) and read by the probe tests.
@MainActor
final class SearchProbeLog: ObservableObject {
    static let shared = SearchProbeLog()

    @Published private(set) var lines: [String] = []
    private let start = Date()
    private var observers: [NSObjectProtocol] = []

    func add(_ text: String) {
        let seconds = String(format: "%6.2f", Date().timeIntervalSince(start))
        let line = "\(seconds) \(text.prefix(1500))"
        lines.append(line)
        if lines.count > 80 { lines.removeFirst(lines.count - 80) }
        guard let path = SearchProbe.filePath, let data = (line + "\n").data(using: .utf8) else { return }
        if let handle = FileHandle(forWritingAtPath: path) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }

    /// `isSearching` changed: now, and what UIKit says once it has settled.
    func searching(_ value: Bool) {
        SearchProbe.applyTweaks()
        SearchProbe.installTouchLoggers()
        add("isSearching \(value) | \(SearchProbe.searchControllerSummary())")
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            SearchProbe.applyTweaks()
            SearchProbe.installTouchLoggers()
            SearchProbeLog.shared.add("settled after isSearching \(value) | \(SearchProbe.searchControllerSummary()) | \(SearchProbe.windowSummary())")
        }
    }

    func startObserving() {
        guard observers.isEmpty else { return }
        add("probe \(SearchProbe.tokens.sorted().joined(separator: ",")) on \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
        SearchProbe.applyTweaks()
        SearchProbe.installTouchLoggers()
        let names: [(Notification.Name, String)] = [
            (UITextField.textDidBeginEditingNotification, "text field began editing"),
            (UITextField.textDidEndEditingNotification, "text field ended editing"),
            (UIWindow.didBecomeKeyNotification, "window became key"),
            (UIWindow.didResignKeyNotification, "window resigned key"),
            (UIResponder.keyboardWillShowNotification, "keyboard will show"),
            (UIResponder.keyboardWillHideNotification, "keyboard will hide"),
        ]
        for (name, label) in names {
            let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                var source = "-"
                if let object = note.object { source = String(describing: type(of: object)) }
                let text = "\(label) (\(source))"
                MainActor.assumeIsolated {
                    SearchProbe.applyTweaks()
                    SearchProbe.installTouchLoggers()
                    SearchProbeLog.shared.add(text)
                }
            }
            observers.append(observer)
        }
    }
}

/// Logs every touch that begins in its window: the view it hit, the
/// recognizers that receive it, and the search controller's state at that
/// moment. Never recognizes and never holds a touch back.
final class SearchProbeTouchLogger: UIGestureRecognizer, UIGestureRecognizerDelegate {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            var chain: [String] = []
            var view: UIView? = touch.view
            while let current = view, chain.count < 10 {
                chain.append(String(describing: type(of: current)))
                view = current.superview
            }
            var recognizers: [String] = []
            for recognizer in touch.gestureRecognizers ?? [] where recognizer !== self {
                var owner = "-"
                if let ownerView = recognizer.view { owner = String(describing: type(of: ownerView)) }
                var text = "\(String(describing: type(of: recognizer)))@\(owner)"
                if !recognizer.isEnabled { text += "(off)" }
                recognizers.append(text)
            }
            var window = "no window"
            if let touched = touch.window {
                window = String(describing: type(of: touched)) + (touched.isKeyWindow ? " (key)" : " (not key)")
            }
            let point = touch.location(in: nil)
            SearchProbeLog.shared.add("TOUCH DOWN at \(Int(point.x)),\(Int(point.y)) in \(window) | hit \(chain.joined(separator: " < "))")
            SearchProbeLog.shared.add("  touch recognizers: \(recognizers.joined(separator: ", "))")
            SearchProbeLog.shared.add("  at touch down: \(SearchProbe.searchControllerSummary())")
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        SearchProbeLog.shared.add("TOUCH UP | \(SearchProbe.searchControllerSummary())")
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        SearchProbeLog.shared.add("TOUCH CANCELLED | \(SearchProbe.searchControllerSummary())")
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

/// The end of the log on screen, so it shows in screenshots; the element's
/// label (`probe.log`) holds all of it.
struct SearchProbeOverlay: View {
    @ObservedObject private var log = SearchProbeLog.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(log.lines.suffix(14).enumerated()), id: \.offset) { _, line in
                Text(line).lineLimit(2)
            }
        }
        .font(.system(size: 10, design: .monospaced))
        .foregroundStyle(Color.white)
        .padding(6)
        .frame(width: 600, alignment: .leading)
        .background(Color.black.opacity(0.78))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("probe.log")
        .accessibilityLabel(log.lines.joined(separator: "\n"))
        .allowsHitTesting(false)
    }
}

extension View {
    /// The log overlay, the touch loggers and the notification log, when a
    /// probe is on.
    @ViewBuilder func searchProbeChrome() -> some View {
        if SearchProbe.isOn {
            self
                .overlay(alignment: .bottomLeading) { SearchProbeOverlay().padding(8) }
                .onAppear { SearchProbeLog.shared.startObserving() }
        } else {
            self
        }
    }
}

// MARK: The bare page

/// A plain searchable list with two "recent" rows, shown instead of the app
/// (`bare`), alone or inside a TabView set up like the app's iPad shell
/// (`tabs`).
struct SearchProbeBareView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var tab = "search"

    var body: some View {
        if SearchProbe.usesTabs {
            TabView(selection: $tab) {
                Tab(value: "home") {
                    Text("Home")
                } label: {
                    Label("Home", systemImage: "house")
                }
                Tab(value: "search", role: .search) {
                    SearchProbeBarePage()
                        .environment(\.horizontalSizeClass, sizeClass)
                        .toolbar(.hidden, for: .tabBar)
                } label: {
                    Label("Search", systemImage: "magnifyingglass")
                }
            }
            .tabViewStyle(.tabBarOnly)
            .environment(\.horizontalSizeClass, .compact)
        } else {
            SearchProbeBarePage()
        }
    }
}

private struct SearchProbeBarePage: View {
    @State private var query = ""
    @State private var picked = ""
    private let recents = ["Lantern", "Romance"]

    var body: some View {
        NavigationStack {
            SearchProbeBareList(query: query, picked: picked, recents: recents, pick: pick)
                .navigationTitle("Bare search")
                .searchable(text: $query, placement: SearchProbe.placement, prompt: "Title, author or genre")
                .modifier(SearchProbeBareSuggestions(recents: recents, isEmpty: query.isEmpty, pick: pick))
                .searchPresentationToolbarBehavior(SearchProbe.toolbarBehavior)
        }
    }

    private func pick(_ name: String) {
        SearchProbeLog.shared.add("ROW ACTION pick \(name)")
        picked = name
        query = name
    }
}

private struct SearchProbeBareSuggestions: ViewModifier {
    let recents: [String]
    let isEmpty: Bool
    let pick: (String) -> Void

    func body(content: Content) -> some View {
        if SearchProbe.usesSuggestions {
            content.searchSuggestions {
                if isEmpty {
                    ForEach(recents, id: \.self) { name in
                        Button(name) { pick(name) }
                            .accessibilityIdentifier("search.recent.\(name)")
                    }
                }
            }
        } else {
            content
        }
    }
}

/// The page under the field: the recent rows while the field is selected
/// and empty (unless they are its suggestions), other rows once text is
/// typed, and what was picked.
private struct SearchProbeBareList: View {
    @Environment(\.isSearching) private var isSearching
    let query: String
    let picked: String
    let recents: [String]
    let pick: (String) -> Void

    var body: some View {
        List {
            if showsRecents {
                Section("Recent") {
                    ForEach(recents, id: \.self) { name in
                        Button(name) { pick(name) }
                            .accessibilityIdentifier("search.recent.\(name)")
                    }
                }
            }
            if !query.isEmpty {
                Section("Typed") {
                    ForEach(recents, id: \.self) { name in
                        Button("\(name) for \(query)") { pick(name) }
                            .accessibilityIdentifier("probe.row.\(name)")
                    }
                }
            }
            Section("State") {
                Text("picked: \(picked)")
                Text(isSearching ? "searching" : "not searching")
            }
        }
        .onChange(of: isSearching, initial: true) { _, value in
            SearchProbeLog.shared.searching(value)
        }
    }

    private var showsRecents: Bool {
        if SearchProbe.usesSuggestions || !query.isEmpty { return false }
        return isSearching || SearchProbe.alwaysShowsRecents
    }
}
