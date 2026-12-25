import SwiftUI
import MangaCore

/// What a Top Shelf link opens, presented full screen over the tabs.
struct DeepLinkRoute: Identifiable {
    let id = UUID()
    let link: DeepLink
    /// The profile it opens in: it closes when another one is reading
    /// (`RootView`). Nil in the tabs' own covers, which go with the tabs.
    var profile: UUID? = nil
    /// A profile that asks for its PIN to open: the link waits for the PIN
    /// before switching to it.
    var unlocking: UUID? = nil
    /// Another profile than the one on screen: the link asks before
    /// switching to it (`DeepLinkGate`).
    var confirming: UUID? = nil
    /// iPhone/iPad: the On Deck bar a Go to Series page zooms out of, so a
    /// swipe down closes it (`IOSMainTabs`).
    var seriesZoomSource: String? = nil
    /// The On Deck bar's own chapter (`OpensReader`).
    var continues = false
}

extension DeepLinkRoute: OpensReader {
    /// A series page still covers the tabs.
    var readerSeries: SeriesRef? {
        if case .read = link { link.ref } else { nil }
    }

    var readerProfile: UUID? { profile }
}

extension EnvironmentValues {
    /// Called once the reader shows its first page (or can't): the card it
    /// opens under gives way to it then (`ReaderCard`).
    @Entry var readerShowedPage: (() -> Void)? = nil
}

extension AppModel {
    /// Prepares the app for a link (`DeepLinkGate`): switches to the profile
    /// it was made for (if it still exists) and closes "Who's reading?".
    /// Returns the route to present, or nil when the link's server is gone
    /// or hidden from that profile. A profile that asks for its PIN, or a
    /// switch away from the profile on screen, isn't opened yet: the route
    /// asks first. A guest session ends only once the profile opens.
    func route(for link: DeepLink) -> DeepLinkRoute? {
        // The owner's state, also while a guest reads: Top Shelf links
        // belong to a real profile.
        let saved = savedState
        let onScreen = isGuest ? (saved.activeProfile?.id ?? activeProfile.id) : activeProfile.id
        switch DeepLinkGate.decide(link, state: saved, onScreen: onScreen, isPickingProfile: isPickingProfile,
                                   isGuest: isGuest, isLocked: { self.isLocked($0) }) {
        case .reject:
            return nil
        case .unlock(let target):
            return DeepLinkRoute(link: link, profile: target, unlocking: target)
        case .confirm(let target):
            return DeepLinkRoute(link: link, profile: target, confirming: target)
        case .open(let target):
            openForLink(target)
            return DeepLinkRoute(link: link, profile: target)
        }
    }

    /// Ends a guest session, switches to the link's profile and closes
    /// "Who's reading?".
    func openForLink(_ profile: UUID) {
        if isGuest { endGuestSession(showPicker: false) }
        if profile != activeProfile.id || isPickingProfile {
            pickProfile(profile)
        }
    }
}

/// Asks for the parental PIN when the profile a link belongs to needs it,
/// or to confirm a switch to another profile, then shows the link. Menu
/// (or ✕) goes back to where the app was, without switching profiles.
struct DeepLinkHost: View {
    let route: DeepLinkRoute

    @Environment(AppModel.self) private var model
    @ReaderDismiss private var dismiss
    @State private var unlocked = false

    var body: some View {
        if let profile = route.unlocking, !unlocked {
            let name = profileName(profile)
            ParentalPINEntry(message: name.map { "\($0) asks for the parental PIN to open." } ?? "This profile asks for the parental PIN to open.",
                             opening: profile) {
                model.openForLink(profile)
                unlocked = true
            }
            .modalExit(identifier: "deepLink.close") { dismiss() }
        } else if let profile = route.confirming, !unlocked {
            DeepLinkSwitchConfirm(profile: model.savedState.profiles.first { $0.id == profile },
                                  onSwitch: {
                                      model.openForLink(profile)
                                      unlocked = true
                                  },
                                  onCancel: { dismiss() })
        } else {
            DeepLinkView(link: route.link)
        }
    }

    private func profileName(_ id: UUID) -> String? {
        model.savedState.profiles.first { $0.id == id }?.name
    }
}

/// "Switch to Dad?": a Top Shelf item made for another profile than the
/// one on screen. Cancel (or Menu, or ✕) goes back without switching.
struct DeepLinkSwitchConfirm: View {
    let profile: Profile?
    let onSwitch: () -> Void
    let onCancel: () -> Void

    var body: some View {
        let name = profile?.name ?? "this profile"
        VStack(spacing: Space.l) {
            if let profile {
                ProfileAvatarView(profile: profile, size: Size.heroSymbol)
                    .accessibilityHidden(true)
            }
            Text("Switch to \(name)?")
                .font(AppFont.ui(.title2, weight: .bold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("deepLink.switch.title")
            Text("This item belongs to \(name). Opening it switches to their profile.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Size.messageText)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: Space.m) {
                Button(action: onSwitch) {
                    Text("Switch to \(name)").frame(minWidth: Size.minTarget * 4)
                }
                .filledButtonStyle()
                .accessibilityIdentifier("deepLink.switch.confirm")
                Button(role: .cancel, action: onCancel) {
                    Text("Cancel").frame(minWidth: Size.minTarget * 4)
                }
                .borderedButtonStyle()
                .accessibilityIdentifier("deepLink.switch.cancel")
            }
            .readableButtons()
            .padding(.top, Space.s)
            .touchTargetHeight()
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Opaque: the cover has no background of its own, and on Apple TV
        // Home showed through, under the text and the avatar.
        .background { Self.backdrop.ignoresSafeArea() }
        .centeredFocusRow()
        .modalExit(identifier: "deepLink.close", perform: onCancel)
    }

    private static var backdrop: Color {
        #if os(tvOS)
        // The tvOS app is dark only.
        Color.black
        #else
        Color(uiColor: .systemBackground)
        #endif
    }
}

private extension View {
    /// iPhone and iPad: large buttons, past the 44 pt touch target
    /// (regular bordered buttons are about 34 pt tall). Apple TV's are
    /// already taller.
    @ViewBuilder func touchTargetHeight() -> some View {
        #if os(iOS)
        controlSize(.large)
        #else
        self
        #endif
    }
}

/// The ground of a reading link's loading and error pages: the page color
/// and bar scheme the reader will open with (the series' Background, with
/// Automatic resolved against the app's look), so the reader takes over
/// with no change of color.
private struct ReadLinkGround: ViewModifier {
    let ref: SeriesRef

    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        Ground(background: model.readerSettings(for: ref).background, content: content)
            .readerKnowsAppLook()
    }

    private struct Ground: View {
        let background: ReaderBackground
        let content: Content
        @Environment(\.appIsDark) private var appIsDark

        var body: some View {
            content
                .background { background.color(appIsDark: appIsDark).ignoresSafeArea() }
                .readerChrome(light: background.resolved(appIsDark: appIsDark) == .white)
        }
    }
}

/// Loads the series behind a link, then shows its detail page or opens the
/// reader on the linked chapter. Menu goes back to where the app was.
struct DeepLinkView: View {
    let link: DeepLink

    @Environment(AppModel.self) private var model
    @ReaderDismiss private var dismiss
    @Environment(\.readerShowedPage) private var showedPage
    @State private var detail: SeriesDetail?
    @State private var errorMessage: String?
    /// The series page's own stack (a tag's series, a series from there).
    @State private var path = NavigationPath()

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else if let errorMessage {
                let message = BrowseMessage(title: "Couldn't open this series", message: errorMessage,
                                            systemImage: "exclamationmark.triangle") { Task { await load() } }
                    .modalExit(identifier: "deepLink.close") { dismiss() }
                if case .read = link {
                    // The reader's cover is clear (the reader draws its own
                    // page), so the error page needs its own ground too.
                    message.modifier(ReadLinkGround(ref: link.ref))
                } else {
                    message
                }
            } else if case .read = link {
                // The reader's own page color and bars from the first
                // frame: on the system background it flashed white first.
                loading.modifier(ReadLinkGround(ref: link.ref))
            } else {
                loading
            }
        }
        // No accessibilityIdentifier on this Group: it would land on each
        // child and replace theirs (the reader's "reader.paged").
        .task { await load() }
        // The error shows from under the card it opens under.
        .onChange(of: errorMessage != nil) { _, failed in if failed { showedPage?() } }
    }

    private var loading: some View {
        ProgressView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("deepLink.loading")
            .modalExit(identifier: "deepLink.close") { dismiss() }
    }

    @ViewBuilder
    private func content(_ detail: SeriesDetail) -> some View {
        switch link {
        case .series:
            NavigationStack(path: $path) {
                SeriesDetailView(series: summary(detail))
                    .seriesNavigation(path: $path)
                    .deepLinkCloseItem { dismiss() }
            }
            #if targetEnvironment(macCatalyst)
            // The cover's own ground goes while another cover is over it, and
            // Home showed through the page behind an enlarged cover.
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .environment(\.pageWidth, 0) // The page fills its cover: the reading column applies.
            #endif
            // The tabs' Play host is behind this cover: posters on the
            // pages pushed here (a tag's series) open the reader from here.
            .playSeriesHost()
        case .read(_, let chapterID, let page, _):
            if let chapter = detail.chapters.first(where: { $0.id == chapterID }) ?? detail.continueChapter {
                let series = summary(detail)
                // Top Shelf leaves Blurred and Locked series out, but an
                // older shelf can still link to one: ask for the PIN like
                // its page does.
                if model.asksPIN(toOpen: series) {
                    // The ✕ (iPhone/iPad) or Menu (Apple TV) only while the
                    // PIN shows: the reader has its own Close.
                    PINGate(reason: "Enter the parental PIN to open \(series.title).",
                            onCancel: { dismiss() }) {
                        reader(series, detail: detail, chapter: chapter, chapterID: chapterID, page: page)
                    }
                } else {
                    reader(series, detail: detail, chapter: chapter, chapterID: chapterID, page: page)
                }
            } else {
                NavigationStack { SeriesDetailView(series: summary(detail)).deepLinkCloseItem { dismiss() } }
                    #if targetEnvironment(macCatalyst)
                    .environment(\.pageWidth, 0)
                    #endif
            }
        }
    }

    private func reader(_ series: SeriesSummary, detail: SeriesDetail, chapter: Chapter, chapterID: String,
                        page: Int?) -> some View {
        ReaderView(series: series, chapters: detail.chapters, start: chapter,
                   startPage: chapter.id == chapterID ? page : nil, seriesTags: detail.genres + (detail.tags ?? []))
            // Like ReaderHost: the reader's bars follow the page.
            .readerKnowsAppLook()
    }

    /// The server's summary, with the library id and cover the profile
    /// already knows (Kavita needs the library id to save progress).
    private func summary(_ detail: SeriesDetail) -> SeriesSummary {
        var s = detail.summary
        if let known = model.state.knownSummary(link.ref, profile: model.activeProfile.id) {
            s.libraryID = s.libraryID ?? known.libraryID
            s.coverURL = s.coverURL ?? known.coverURL
            if s.title.isEmpty { s.title = known.title }
        }
        return s
    }

    private func load() async {
        errorMessage = nil
        do {
            detail = try await model.seriesDetail(link.ref)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private extension View {
    /// A linked series page's way back to the app: a ✕ in its bar and
    /// Escape on iPhone, iPad and Mac (`modalExit` covers the other link
    /// screens). Apple TV's Menu closes the cover by itself.
    @ViewBuilder func deepLinkCloseItem(_ action: @escaping () -> Void) -> some View {
        #if os(iOS)
        modifier(DeepLinkCloseItem(action: action))
        #else
        self
        #endif
    }
}

#if os(iOS)
/// The ✕ in a linked page's bar, gone while the page selects: Select All
/// takes its place (`selectionTopBar`).
private struct DeepLinkCloseItem: ViewModifier {
    let action: () -> Void
    @State private var selecting = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                if !selecting {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: action) {
                            Label("Close", panelImage: "xmark")
                        }
                        .accessibilityIdentifier("deepLink.close")
                    }
                }
            }
            .onPreferenceChange(SelectingKey.self) { selecting = $0 }
            .closesOnEscape(action)
    }
}
#endif
