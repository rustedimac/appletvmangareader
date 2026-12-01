import SwiftUI
import MangaCore

/// Top-level tabs. Each tab's folder under App/Sources is owned by one
/// workstream; replace the placeholder views there.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = UITestingSeed.initialTab ?? "home"
    /// A Top Shelf item the user opened.
    @State private var link: DeepLinkRoute?
    /// Sends a tab back to its top screen after it's been out of sight.
    @State private var navigationReset = NavigationReset()
    /// Search in App from a series page, for the Search tab.
    @State private var searchHandoff = SearchHandoff()

    var body: some View {
        content
            .fullScreenCover(item: $link) { route in
                DeepLinkHost(route: route)
            }
            .onOpenURL { url in
                if let parsed = DeepLink(url: url) { link = model.route(for: parsed) }
            }
            .task {
                #if os(tvOS)
                TabBarScrollReset.install()
                model.startTopShelf()
                #endif
                if let test = UITestingSeed.openLink(in: model) { link = model.route(for: test) }
            }
            .onChange(of: scenePhase) { _, phase in
                // PINs are asked for again after the app has been away.
                if phase == .background {
                    // Time away isn't reading time.
                    model.stopReadingClock()
                    model.lockAll()
                }
                if phase == .active {
                    Task { await model.refreshStaleFavorites() }
                    Task { await model.retryPendingProgressNow() }
                    // Reading may have happened elsewhere while the app was away.
                    Task { await model.reloadHomeIfDue(minimumAge: HomeRefreshPolicy.foregroundMinimumAge) }
                }
            }
            #if os(tvOS)
            // The tvOS app is dark only; iPhone and iPad follow the system.
            .preferredColorScheme(.dark)
            #endif
    }

    @ViewBuilder
    private var content: some View {
        if model.isPickingProfile {
            ProfilePickerView()
        } else if model.showsWelcome || model.isBusyInWelcome {
            // Nothing to read yet: pick Free Library collections, add a
            // server or restore a backup (see `Welcome`).
            WelcomeView()
                .id(model.activeProfile.id)
        } else {
            mainTabs
                .environment(navigationReset)
                .environment(searchHandoff)
                .onChange(of: tab) { old, new in navigationReset.tabChanged(from: old, to: new) }
                // Search in App: the Search tab runs it; the tab it came
                // from stays on the series page.
                .onChange(of: searchHandoff.request) { _, request in
                    guard request != nil, tab != "search" else { return }
                    navigationReset.keep(tab)
                    tab = "search"
                }
                // Rebuild every tab for the newly picked profile.
                .id(model.activeProfile.id)
                // Which series the filter hides and blurs, for lists built
                // from local data (Favorites, Home's local rows, Bookmarks).
                .task(id: "\(model.activeProfile.id)|\(model.contentFilterKey)") {
                    await model.refreshHiddenSeries()
                }
        }
    }

    #if os(iOS)
    /// iPhone tab bar / iPad sidebar-adaptable tabs (App/Sources-iOS).
    private var mainTabs: some View { IOSMainTabs(tab: $tab) }
    #else
    @ViewBuilder
    private var mainTabs: some View {
            // Titles only, like Apple's own tvOS apps: with a symbol next to
            // every title the six tabs no longer fit the bar and it scrolls
            // sideways (Settings ends up cut off). TabBarLayoutUITests checks
            // that all six fit.
            TabView(selection: $tab) {
                HomeView()
                    .tabItem { Text("Home") }
                    .tag("home")
                    .navigationResetTab("home")
                LibraryView()
                    // tvOS has no tab badges: a server that can't load (Home
                    // leaves it out) puts a "!" after the title instead.
                    .tabItem { model.serversWithIssues.isEmpty ? Text("Library") : Text("Library ") + Text("!").bold() }
                    .tag("library")
                    .navigationResetTab("library")
                FavoritesView()
                    .tabItem { Text("Favorites") }
                    .tag("favorites")
                    .navigationResetTab("favorites")
                BookmarksView()
                    .tabItem { Text("Bookmarks") }
                    .tag("bookmarks")
                    .navigationResetTab("bookmarks")
                SearchView()
                    .tabItem { Text("Search") }
                    .tag("search")
                    .navigationResetTab("search")
                SettingsView()
                    .tabItem { Text("Settings") }
                    .tag("settings")
                    .navigationResetTab("settings")
            }
    }
    #endif
}
