import SwiftUI
import UIKit

#if os(tvOS)
/// Apple TV's search field and keyboard, with `content` under them: UIKit's
/// own search screen (`UISearchContainerViewController`), the one Apple's
/// apps use, in place of SwiftUI's `.searchable`.
///
/// Why: Korean typed into `.searchable` on Apple TV came out as separate
/// letters (ㅎㅏㄴ, not 한; John, 2026-12-09). A Korean keyboard builds each
/// syllable in the field from the letters typed, and anything that sets the
/// field's text while it does starts a new syllable. `.searchable` sets the
/// field from its binding when the page under it updates, so the page
/// changing as you type (recents, then suggestions, then their results)
/// broke every syllable. Here the field is the only thing that changes its
/// text while you type: it reports each change to `text`, and `text` is
/// written back to the field only when the app changed it (Search pressed,
/// a recent or a suggestion picked, the 100 character limit), never while
/// a syllable is being built.
///
/// `content` is hosted in a UIKit controller of its own, so it gets the
/// app's environment values (`hosted`), but a `NavigationLink` inside it
/// can't reach the NavigationStack: posters open through
/// `openSeriesFromPoster`, which the caller sets.
struct TVSearchField<Content: View>: UIViewControllerRepresentable {
    @Binding var text: String
    @Environment(AppModel.self) private var model
    @Environment(NavigationReset.self) private var navigationReset: NavigationReset?
    let prompt: String
    let onSubmit: () -> Void
    let content: Content

    init(text: Binding<String>, prompt: String, onSubmit: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        _text = text
        self.prompt = prompt
        self.onSubmit = onSubmit
        self.content = content()
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIViewController {
        let host = ResultsHost(rootView: hosted(context))
        host.view.backgroundColor = .clear
        let search = UISearchController(searchResultsController: host)
        search.searchResultsUpdater = context.coordinator
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = prompt
        search.searchBar.text = text
        search.searchBar.delegate = context.coordinator
        context.coordinator.host = host
        context.coordinator.search = search
        context.coordinator.lastReported = text
        // The search controller presents itself into the superview of the
        // container's view. Returned bare, that superview is SwiftUI's
        // host, which hides the presented field and page from
        // accessibility (UI tests found neither). Under a parent of ours,
        // the presentation stays inside the view SwiftUI hosts.
        let parent = UIViewController()
        let container = UISearchContainerViewController(searchController: search)
        parent.addChild(container)
        container.view.frame = parent.view.bounds
        container.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.view.addSubview(container.view)
        container.didMove(toParent: parent)
        return parent
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.host?.rootView = hosted(context)
        guard let search = coordinator.search else { return }
        let bar = search.searchBar
        if bar.placeholder != prompt { bar.placeholder = prompt }
        // Only a change the app made goes into the field, and never in the
        // middle of a syllable: typing reports through `lastReported`.
        guard text != coordinator.lastReported, !Self.isComposing(bar) else { return }
        coordinator.lastReported = text
        if bar.text != text { bar.text = text }
    }

    /// Whether the keyboard is building text in the field (marked text).
    /// tvOS has no `searchTextField`, so the field is found among the
    /// bar's views.
    private static func isComposing(_ bar: UISearchBar) -> Bool {
        func field(in view: UIView) -> UITextField? {
            if let field = view as? UITextField { return field }
            for sub in view.subviews { if let found = field(in: sub) { return found } }
            return nil
        }
        return field(in: bar)?.markedTextRange != nil
    }

    /// The page with this view's environment: the app's own values only.
    /// A copy of the whole environment (`\.self`) also carried SwiftUI's
    /// internal values from the outer host into this one, and a List under
    /// them (recents, suggestions) dropped out of the accessibility tree.
    /// Colour scheme and the like come with the window, as for any
    /// UIHostingController.
    private func hosted(_ context: Context) -> AnyView {
        let env = context.environment
        return AnyView(content
            .environment(model)
            .environment(navigationReset)
            .environment(\.playSeries, env.playSeries)
            .environment(\.openSeriesQuery, env.openSeriesQuery)
            .environment(\.openSeriesFromPoster, env.openSeriesFromPoster)
            .environment(\.navigationResetTab, env.navigationResetTab)
            .environment(\.imagePipeline, env.imagePipeline)
            .environment(\.posterWidth, env.posterWidth)
            .environment(\.currentReadingList, env.currentReadingList)
            .environment(\.settingsNavigator, env.settingsNavigator)
            .environment(\.settingsRowsOutsideForm, env.settingsRowsOutsideForm)
            .environment(\.contentMargin, env.contentMargin)
            .environment(\.isGroupedPage, env.isGroupedPage)
            .environment(\.isLargeCanvas, env.isLargeCanvas)
            .environment(\.tabBarNamesScreen, env.tabBarNamesScreen)
            .environment(\.hidesTabRootTitle, env.hidesTabRootTitle)
            .environment(\.isTabRoot, env.isTabRoot))
    }

    /// Hands the page's scroll view (it changes with the step: a List, a
    /// ScrollView) to the search controller, which then scrolls the field
    /// and keyboard away with it, as `.searchable` did. Without it the
    /// keyboard folds up as soon as focus leaves it, and scrolling back to
    /// the top (Back) doesn't bring it back.
    final class ResultsHost: UIHostingController<AnyView> {
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let scroll = Self.firstScrollView(in: view)
            if contentScrollView(for: .top) !== scroll { setContentScrollView(scroll, for: .top) }
        }

        private static func firstScrollView(in view: UIView) -> UIScrollView? {
            for sub in view.subviews {
                if let scroll = sub as? UIScrollView { return scroll }
                if let found = firstScrollView(in: sub) { return found }
            }
            return nil
        }
    }

    final class Coordinator: NSObject, UISearchResultsUpdating, UISearchBarDelegate {
        var parent: TVSearchField
        weak var host: ResultsHost?
        weak var search: UISearchController?
        /// The field's text as last reported to `text` (or written to the
        /// field by the app).
        var lastReported = ""

        init(parent: TVSearchField) {
            self.parent = parent
        }

        func updateSearchResults(for searchController: UISearchController) {
            let typed = searchController.searchBar.text ?? ""
            guard typed != lastReported else { return }
            lastReported = typed
            parent.text = typed
        }

        func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
            parent.onSubmit()
        }
    }
}
#endif
