# Apple HIG and App Review audit

John (2026-11-28): "continue auditing the app so it complies with Apple's own
guidelines. Try to match the design philosophies of UI/UX of Apple as much as
possible." And: "Never put things that are not buttons in button style."

**Superseded in part (2026-12-05):** the app now has its own look (Panel icons,
App Color System; DESIGN_GUIDE "Look: the Ato design language"). Apple's
guidelines stay the floor for sizes, focus, accessibility and App Review;
"match Apple's look" no longer applies. The button rule stands.

A code-and-docs audit of main at `b2d7b46` (2026-11-28) against Apple's
Human Interface Guidelines (tvOS, iOS, iPadOS) and the App Store Review
Guidelines. No simulator runs; items that need eyes on a device say so.
It builds on docs/DESIGN_GUIDE.md (which already turns most of the tvOS HIG
into numbers) and docs/CONSISTENCY_AUDIT.md, and leaves out what open PRs are
already changing: iOS margins, list styling and iPad mini scaling (the iOS
margins thread), the iOS fixes in #106, setting choice panels (#102) and the
paid-membership build (#104).

Severity: **High** blocks App Review or breaks an Apple rule people notice;
**Medium** is visible on a close look or for some users (accessibility);
**Low** is polish. Status: **Fixed** (in the PR that added this file unless a
date says otherwise), **Guarded** (a CI check stops new cases), **Open**,
**John** (needs a decision or an account step), **Device** (check on hardware).

## Checks for every new screen

The nightly consistency audit runs these on every screen a merged PR adds
or changes, on tvOS, iPhone and iPad (including iPad mini).

1. **Buttons are buttons.** Only things that act when pressed have button
   chrome (platter, outlined or glass capsule, bordered style, focus
   highlight, pointer lift). Counts, badges, stats, credits and help are plain
   text or flat tags. `tools/check_button_chrome.py` covers what code shows.
2. **System behaviour first, our look on top.** `Form`, `List`, `Toggle`,
   `Picker`/`SettingsPicker`, `Menu`, `TextField`, `Button`, `TabView`,
   `NavigationStack`, sheets and alerts before anything custom (DESIGN_GUIDE
   §1.4), styled with our icons and colours. A control that rebuilds system
   behaviour needs a reason in its doc comment.
3. **Panel icons** for every icon (Apple's symbols only for the system
   marks in DESIGN_GUIDE §9, never both in one bar), in a `Label` with a
   title (VoiceOver reads it even when only the icon shows). Until the
   AppIcon PR lands, new icons use SF Symbols and are listed for Panel.
4. **Type** from text styles only (lint), nothing below `.caption2` on tvOS,
   and it still fits at the largest Dynamic Type size on iPhone and iPad.
5. **Color** from the App Color System (violet = tappable, orange = progress
   only) and system materials; text and glyphs on artwork sit
   on a plate with at least 4.5:1 (text) or 3:1 (glyphs). Both light and
   dark on iOS; Increase Contrast doesn't make anything unreadable.
6. **Safe areas and margins**: tvOS 60/80 (DESIGN_GUIDE §2); iOS readable
   content margins from the system, never fixed edge paddings.
7. **Navigation**: tvOS Menu/Back always goes back one level and exits the
   app at the top level; iOS swipe-back works, titles are navigation titles.
8. **Focus (tvOS)**: first focus is the obvious action; nothing focusable that
   does nothing; focus never jumps on its own.
9. **Touch and pointer (iOS)**: targets at least 44 × 44 pt; custom tiles
   react to the iPad pointer; hardware-keyboard shortcuts for the main actions.
10. **Motion**: slides fade instead under Reduce Motion
    (`.panelSlide(from:reduceMotion:)`); nothing loops without a way to stop.
11. **Accessibility**: every control has a label, value and the right trait
    (`.isSelected`, `.isHeader`); custom gestures have a VoiceOver path.
12. **App Review**: a new Info.plist key, entitlement, framework or
    required-reason API (UserDefaults, file timestamps, boot time, disk space,
    active keyboards) updates `App/Resources/PrivacyInfo.xcprivacy` /
    `TopShelf/PrivacyInfo.xcprivacy` and section A below.

## A. App Store requirements

| # | Finding | Guideline | Severity | Where | Fix | Status |
| --- | --- | --- | --- | --- | --- | --- |
| A1 | No privacy manifest. The app and MangaCore use `UserDefaults` (standard and the App Group suite) and file modification dates (image and archive cache eviction), both required-reason APIs. Uploads without a manifest get ITMS-91053 and are rejected. | [Privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files); App Review 5.1.1 | High | — | `App/Resources/PrivacyInfo.xcprivacy` (both apps) and `TopShelf/PrivacyInfo.xcprivacy`: no tracking, no collected data, UserDefaults `CA92.1` + `1C8F.1`, file timestamps `C617.1`. | **Fixed** |
| A2 | Privacy "nutrition label" answers aren't written down. Nothing goes to the developer: progress, servers and settings stay on the device, in the person's own iCloud, or on their own servers. | App Store Connect App Privacy | Medium | — | Answer **Data Not Collected** in App Store Connect. Trackers (#152) send progress to the person's own AniList or MyAnimeList account at their request, and Look Up translates on device (Apple Translation), so the answer should still hold; confirm at submission. Revisit if analytics, crash reporting with identifiers, or a developer-run server is ever added. | **John** (at submission) |
| A3 | The tvOS app had no `ITSAppUsesNonExemptEncryption` (iOS did), so every tvOS TestFlight upload stops at the export-compliance question. The app only uses HTTPS through URLSession, which is exempt. | Export compliance | Medium | `project.yml` | `ITSAppUsesNonExemptEncryption: false` on tvOS. | **Fixed** |
| A4 | `NSAllowsArbitraryLoads: true` on both apps. Needed: Kavita, Suwayomi, Komga, Calibre and OPDS servers are usually plain HTTP on home host names (`kavita.home`), which `NSAllowsLocalNetworking` doesn't cover (it only exempts `.local` and IP addresses, and turns arbitrary loads off). App Review asks for a justification. | App Transport Security (justification asked at review) | Medium | `project.yml` | Keep it; in the review notes say: "The app is a client for the person's own self-hosted media servers on their home network, which commonly run plain HTTP on custom host names; all other traffic is HTTPS." | **John** (review notes) |
| A5 | `NSLocalNetworkUsageDescription` is present on both apps and says why. No Bonjour browsing, so no `NSBonjourServices` needed. | Local network privacy | — | `project.yml` | None. If server discovery over Bonjour is added later, add `NSBonjourServices`. | OK |
| A6 | App Review must be able to use the app without John's LAN. The built-in Free Library (public-domain collections) and the demo library give a reviewer real content with no server. | App Review 2.1 (complete, testable) | High | — | In the review notes: open the app, pick Free Library collections on the welcome screen; servers are optional. Don't attach a demo server login that points at John's network. | **John** (review notes) |
| A7 | Age rating. Content comes from the person's own servers and can be anything, which the rating questionnaire treats as unrestricted content; the app has per-profile content filters and PINs (#19, #105) but they don't change the answer. | App Review 1.1, 2.3.6; age rating questionnaire | High | — | Answer the questionnaire honestly (likely the highest rating because of unrestricted server content). Mention the content filters and PINs in the description, not as a way to lower the rating. | **John** |
| A8 | Piracy perception. Suwayomi's sources are Tachiyomi extensions, many of which scrape unlicensed sites. The app ships no sources and only talks to the person's own server, but review has rejected readers that look like they bundle or promote such sources. | App Review 5.2.2, 5.2.3 | High | README, App Store text, Free Library | Describe the app as a reader for your own library (Kavita, Komga, Calibre, OPDS, Suwayomi); never name extension sources or sites; screenshots only from licensed/public-domain works (standing rule). The app must not add sources or extensions itself. | **John** (store text) |
| A9 | Sign in with Apple isn't required: the only logins are to the person's own servers, not third-party social accounts. No in-app account creation, so no account-deletion requirement. | App Review 4.8, 5.1.1(v) | — | — | None. | OK |
| A10 | No private API use found (`NSSelectorFromString`, `performSelector`, `dlopen`, private KVC keys, `exit()`): none in app, Top Shelf or MangaCore. | App Review 2.5.1 | — | — | Keep it that way; the nightly audit greps for these. | OK |
| A11 | Icons and Top Shelf assets are the right sizes and opaque where required: tvOS icon stacks 400 × 240 (@1x/@2x) and 1280 × 768, Top Shelf 1920 × 720 and wide 2320 × 720 (@1x/@2x), iOS single 1024 × 1024 RGB with no alpha. Fixed 2026-12-06: the Ato logo v6.40 files replace the script-drawn placeholders, and `tools/check_brand_assets.py` keeps sizes and opacity. | App icon / Top Shelf HIG | Low | `App/Resources/Assets.xcassets`, `App/Sources-iOS/Assets.xcassets` | Done. iOS moves to `Ato.icon` (Liquid Glass) after minimum OS 26. | Fixed |
| A12 | User Management (`runs-as-current-user-with-user-independent-keychain`) moves to the paid build in #104. Before the first App Store build, confirm the paid team's App ID has the capability; if Apple has to grant it, request it early. | tvOS User Management entitlement | Medium | `project-paid.yml` (#104) | Check in the developer portal when the membership is active. | **John** |
| A13 | Version and build: `CFBundleVersion` is a fixed "1"; #104 makes it `CURRENT_PROJECT_VERSION` and the upload script bumps it. | App Store Connect | — | #104 | None here. | OK (#104) |
| A14 | The button PIN pad (#122) times presses with `ProcessInfo.systemUptime`, a required-reason API (system boot time) the manifest didn't list. Found by the nightly audit 2026-11-30. | [Privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files) | High | `Profiles/BlindPINPadView.swift`, `App/Resources/PrivacyInfo.xcprivacy` | `NSPrivacyAccessedAPICategorySystemBootTime` with `35F9.1` (time between events inside the app). Top Shelf doesn't use it. | **Fixed** 2026-11-30 |
| A15 | Offline downloads (#155) check free space with `volumeAvailableCapacityForImportantUsageKey` before writing chapters, a required-reason API (disk space) the manifest didn't list. Found by the nightly audit 2026-12-01. | [Privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files) | High | `Sources-iOS/Downloads/DownloadManager.swift`, `App/Resources/PrivacyInfo.xcprivacy` | `NSPrivacyAccessedAPICategoryDiskSpace` with `E174.1` (enough space to write files). | **Fixed** 2026-12-01 |
| A16 | Folder servers (#153, #161) list a folder the person picked in the Files picker and read each file's size and modification date. The manifest's file-timestamp reason only covered the app's own container (`C617.1`). Found by the nightly audit 2026-12-02. | [Privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files) | High | `MangaCore/Folder/FolderSource.swift`, `App/Resources/PrivacyInfo.xcprivacy` | Add `3B52.1` (files the person granted access to, such as with a document picker) to the FileTimestamp reasons. Top Shelf doesn't read those folders. | **Fixed** 2026-12-02 |
| A17 | Voice search (#208) adds `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription`; both say why in plain words, and recognition is forced on device where the device supports it. Where it doesn't, audio goes to Apple's speech service, not to the developer. | HIG Privacy (purpose strings); App Review 5.1.1 | — | `project.yml`, `VoiceSearch` | None. Mention voice search in the review notes; the privacy label answer (A2) is unchanged. | OK |
| A18 | Auto-Download New Chapters (#225) adds `UIBackgroundModes: fetch` and one `BGTaskSchedulerPermittedIdentifiers` entry on iPhone and iPad. Background app refresh is used for what it is for (fetching new content the person asked to keep current), is off by default, needs no entitlement, and follows Download over Cellular, Low Data Mode and the storage limit. No required-reason API and no new data leaves the device. | App Review 2.5.4 (background modes used as intended); HIG Background tasks | — | `project.yml`, `MangaCore/Downloads/AutoDownloadNew.swift` | None. People can turn it off under Settings > General > Background App Refresh; the app copes with never being woken (it also checks at foreground). | OK |
| A19 | The smooth vertical reader (#170) adds `CADisableMinimumFrameDurationOnPhone` so its own display link can run at 120 Hz on ProMotion iPhones. This is Apple's documented opt-in key; it needs no entitlement, purpose string or privacy manifest entry. | [Optimizing ProMotion refresh rates](https://developer.apple.com/documentation/quartzcore/optimizing_promotion_refresh_rates_for_iphone_13_pro_and_ipad_pro) | — | `project.yml` | None. | OK |

## B. Buttons look like buttons, nothing else does

| # | Finding | Guideline | Severity | Where | Fix | Status |
| --- | --- | --- | --- | --- | --- | --- |
| B1 | The unread count on covers is a dark capsule with a white rim and a drop shadow. On iPhone with iOS 26 that is exactly the look of a glass button (screenshots 2026-11-28), so a count reads as something to press. | HIG Buttons ("make buttons look tappable"; don't make non-interactive elements look like buttons); John 2026-11-28 | High | `Series/SeriesPoster.swift` `UnreadBadge` | Flat tag: solid dark plate, no rim, no lifting shadow, corner-pinned, same shape family as the format and server tags. Done in #106 (flat `PosterTagStyle` tags); lint baseline removed. | **Fixed** 2026-11-29 (#106) |
| B2 | Rule written: "Not a button, no button look" in DESIGN_GUIDE §7, checklist line, and this file's checks. | — | — | docs/DESIGN_GUIDE.md | — | **Fixed** |
| B3 | Lint: empty-action buttons, constant `.disabled(true)`, outlined/glass shapes outside a `ButtonStyle`, `.focusable()` outside Shared without a reason. Existing focus targets on Phone Setup, Wi-Fi Backup and the empty collections screen are marked `focus-ok` (they draw no highlight). | — | — | `tools/check_button_chrome.py`, CI ui-lint | — | **Guarded** |
| B4 | The finished checkmark badge is a white glyph on a 90 % green circle (about 2.3:1), under the 3:1 glyph minimum. | HIG Color / Accessibility (contrast) | Medium | `Series/SeriesPoster.swift` | White check on the same dark plate as the other tags. | **Fixed** 2026-11-29 (#106) |
| B5 | Reader page-failure cards draw "Try Again" by hand: a white capsule `Text` in the paged reader, a white rounded `UILabel` (`Radius.poster`, not a capsule) in the vertical reader. They do act (Select, or a tap on iOS, retries), so they aren't fake buttons, but they skip the system button and the two readers disagree on its shape. Found by the nightly audit 2026-11-29. | HIG Buttons (system buttons first); consistency | Low | `Reader/Paged/PagedReaderView.swift` `PageFailureCard`, `Reader/Webtoon/WebtoonStripView.swift` `retryLabel` | Keep the reader's focus model (the page keeps focus so left/right still turn), but give both the same capsule shape and a button trait for VoiceOver (`.accessibilityAddTraits(.isButton)` / `accessibilityTraits = .button`). A real focusable `Button` only if the reader focus is reworked. | **Fixed** 2026-11-30: both are capsules with a VoiceOver button trait |

## C. tvOS HIG

| # | Finding | Guideline | Severity | Where | Fix | Status |
| --- | --- | --- | --- | --- | --- | --- |
| C1 | Panels slid in with Reduce Motion on: reader options drawer, book options drawer, page scrubber and reader notices used `.move` transitions unconditionally (only the tutorial and #102's choice panel checked Reduce Motion). | HIG Motion; Accessibility (Reduce Motion) | Medium | `Reader/ReaderView.swift`, `Reader/Book/BookReaderView.swift` | `.panelSlide(from:reduceMotion:)` (`Shared/Design/Motion.swift`): fades in place with Reduce Motion. | **Fixed** |
| C2 | Menu/Back at the top level must leave the app (to the Home Screen); with several profiles, "Who's reading?" is the first screen, so Menu there must exit too, not loop back to the picker. Code paths look right (`onExitCommand` only inside the reader and drawers) but nothing tests it. | tvOS HIG Remotes; App Review (tvOS Menu behaviour) | High | `RootView`, `ProfilePickerView` | Check on device: Menu from Home, from each tab's top, and from the profile picker goes to the Home Screen. Add a UI test that presses Menu at the top and asserts the app is in the background. | **Device** |
| C3 | The tvOS app is dark only (`UIUserInterfaceStyle: Dark`). The HIG allows a fixed appearance for media-centric apps; Apple's TV app does the same in its player but follows the system elsewhere. | HIG Dark Mode | Low | `project.yml` | Settings > Display > Appearance (Automatic, Light, Dark) set on the window, so presented screens can't flip on their own (John asked for it 2026-12-04). | **Fixed** 2026-12-04 |
| C4 | Top Shelf is a sectioned list of Continue Reading (#103). HIG prefers Top Shelf content the person can resume, which it is; artwork should be the cover at the system's poster aspect. | tvOS HIG Top Shelf | Low | `TopShelf/ContentProvider.swift` | Device check after #103: covers aren't cropped or letterboxed. | **Device** |
| C5 | Wi-Fi Backup and Phone Setup are information screens whose only focus target is the text block (so Menu goes back and the page scrolls). It draws no highlight, which matches "information isn't focusable" in spirit. | HIG Focus | Low | `Sync/WiFiBackupView.swift`, `Settings/PhoneSetupView.swift` | Marked `focus-ok`. Device check that no platter appears. | **Device** |

## D. iOS and iPadOS HIG

| # | Finding | Guideline | Severity | Where | Fix | Status |
| --- | --- | --- | --- | --- | --- | --- |
| D1 | iPhone allowed upside-down portrait. Apple's iPhone apps don't, and Face ID iPhones never rotate there. | HIG Layout (orientation); Xcode default | Low | `project.yml` | iPhone: portrait and both landscapes; iPad keeps all four. | **Fixed** |
| D2 | Poster and series tiles use a custom press-dim button style, which drops the system pointer effect on iPad, so tiles didn't react to a trackpad or mouse. | HIG Pointing devices | Medium | `Shared/Platform/PlatformShims.swift` `PressDimButtonStyle` | `.hoverEffect(.lift)` on iOS (Apple's effect for tiles). | **Fixed** |
| D3 | docs/IOS.md promises ⌘F (Search) and ⌘, (Settings); only the reader has keyboard shortcuts. iPad keyboard users expect them and the ⌘-hold shortcut overlay lists them. | HIG Keyboards | Medium | `App/Sources-iOS/IOSMainTabs.swift` | Hidden buttons with `.keyboardShortcut("f")` / `(",")` that switch tabs, as `ReaderKeyboard` does. | Open. Tried 2026-12-04 in #260 and taken out: neither SwiftUI `.keyboardShortcut` on hidden buttons nor a first-responder `UIKeyCommand` catcher made `app.typeKey("f", modifierFlags: .command)` switch tabs in the iPhone CI simulator. Needs a run on a simulator to see who gets the keys (next try: key commands at the window or scene level, or SwiftUI `.commands`). |
| D4 | One window only on iPad (`UIApplicationSupportsMultipleScenes: false`). The HIG encourages multiple windows where people work with two things at once (two series side by side). Not required. | HIG Multitasking; iPadOS windows | Low | `project.yml` | Later: scene support needs per-window navigation state; reader sessions are per window already. | **John** (later) |
| D5 | Haptics: only the reader's page menu uses one. Apple uses light haptics for state changes (bookmark added, favorite toggled) on iPhone, never on every page turn. | HIG Playing haptics | Low | iOS reader, series page | `.sensoryFeedback(.success, trigger:)` on bookmark/favorite toggles (iPhone only). | **Fixed** 2026-12-14: `Haptics.stateChanged()` (one success tap) when a bookmark is added or removed (`ReaderSession.toggleBookmark`) and when a favorite is toggled (`AppModel.toggleFavorite`), so every way in (reader menu, series page heart, list menus, remote) gets it; page turns stay silent. |
| D6 | Settings is a tab. Common in Apple's own apps on iPad (tab bar) and acceptable on iPhone; fine while the tab bar has room (four tabs plus Search in compact width). | HIG Tab bars | Low | `IOSMainTabs.swift` | Keep. If a fifth regular tab is ever needed, move Settings behind a profile button instead of losing a tab to "More". | OK |
| D7 | Margins, list styles, iPad mini scaling and phone-scale badges are being fixed by the iOS margins thread and #106. | HIG Layout | — | — | Not duplicated here. | (other threads) |

## E. Accessibility

| # | Finding | Guideline | Severity | Where | Fix | Status |
| --- | --- | --- | --- | --- | --- | --- |
| E1 | Nothing reads `colorSchemeContrast`. Badges and tags on covers use translucent plates (#106 lowers the unread plate to 60 %), which Increase Contrast should make opaque. | HIG Accessibility (Increase Contrast) | Medium | `Series/SeriesPoster.swift`, reader HUD/notice capsules | `InfoPlate` (`Shared/Design/Glass.swift`): opaque with Reduce Transparency, at least 80 % black with Increase Contrast; cover tags and reader pills use it. | **Fixed** 2026-11-29 (Liquid Glass PR) |
| E2 | Dynamic Type on iPhone/iPad: text styles only (lint), but a few fixed frames around text (poster captions reserve two lines, value rows) may clip at the largest accessibility sizes. | HIG Typography; Accessibility | Medium | iOS screens | Device/simulator pass at AX5 on iPhone SE size and iPad mini; fix clipping with `ViewThatFits` or wrapping. | **Device** |
| E3 | VoiceOver basics are good: posters have title + server labels and badge values, section tabs and choice lists carry `.isSelected`, icon-only reader buttons have labels, reader pages have accessibility values (#17). | HIG VoiceOver | — | — | Keep; the per-screen checks cover new controls. | OK |
| E4 | Repeating animation: the page-timer ring steps every 0.5 s with Reduce Motion instead of animating smoothly. | HIG Motion | — | `ReaderView.swift` | — | OK |
| E5 | Floating chrome drew its own fills (black 45–55 % capsules, `.ultraThinMaterial` reader bars, materials on the tvOS drawers), so it ignored the Liquid Glass Clear/Tinted setting and, for the fixed fills, Reduce Transparency. | HIG Materials (Liquid Glass), Accessibility (Reduce Transparency, Increase Contrast); John 2026-11-29 | Medium | Reader bars, drawers, scrubber, choices panel, error cards | Native Liquid Glass on iOS/iPadOS/tvOS 26 through `Glass.swift` helpers, system materials before; information pills are `InfoPlate`. DESIGN_GUIDE "Glass and transparency". | **Fixed** 2026-11-29 |

## Run log

- 2026-11-28: first run (this file). Fixed A1, A3, B2, B3, C1, D1, D2. Open
  for after #106: B1, B4, E1. Open: D3, D5. For John: A2, A4, A6, A7, A8,
  A11, A12, D4. Device checks: C2, C4, C5, E2.
- 2026-11-29: #109 merged (squash 456fd2c). Nightly audit found B5. #106 makes the poster badges flat tags (B1, B4); drop the `check_button_chrome.py` baseline when it merges.
- 2026-11-29: #106 merged: B1 and B4 fixed; `check_button_chrome.py` BASELINE is now empty, keep it that way.
- 2026-11-30 (nightly): about 30 PRs merged (#107, #110–#138). All `tools/check_*.py` clean. Fixed B5 (both Try Again pills are capsules with a button trait) and A14 (`systemUptime` in the button PIN pad needed a SystemBootTime reason). Still open: D3, D5.
- 2026-12-01 (nightly): 14 PRs merged (#139–#173: downloads, trackers, Look Up, Pencil ink, folder servers, reading log). All `tools/check_*.py` clean. Fixed A15 (download free-space check needed a DiskSpace reason). Translation is on device; trackers go to the person's own accounts (noted on A2).
- 2026-12-02 (nightly): about 35 PRs merged (#131–#215: trackers, voice search, folder servers over SMB and CBR, Collection, downloads 4–5, iPad and reader polish). All `tools/check_*.py` clean (10 scripts now). Fixed A16 (Folder servers read file dates in a picked folder: `3B52.1`). Logged A17 (voice search purpose strings, OK). D3 waits for #213. Still open: D3, D5.
- 2026-12-03 (nightly): 6 PRs merged (#200, #203, #211, #222, #230, #231: bookmark notes, Look Up on demand, Settings titles, Korean and Japanese index). All 10 `tools/check_*.py` clean. No new Info.plist keys, entitlements or required-reason APIs; no new findings. D3 still waits for #213. Still open: D3, D5.
- 2026-12-04 (nightly): 13 PRs merged (#213, #216, #223, #225, #229, #232, #233, #235, #236, #239, #240, #242, #243: iPad floating tab menu, release groups, auto-download of new chapters, Look Up speech). All 10 `tools/check_*.py` clean. D3 tried and taken out of #260 again (CI never saw the shortcuts fire; see D3). Logged A18 (background app refresh for auto-downloads, OK; no manifest change). Still open: D3, D5.
- 2026-12-05 (nightly): 16 PRs merged (#169, #221, #226, #228, #234, #244, #248, #250, #253, #268, #269, #273, #277, #278, #285, #289: collapsible series bookmarks, whole-cell posters, author sort, Apple TV Half Page and chip focus, Kavita PDFs, Look Up balloons). All 10 `tools/check_*.py` clean. No new Info.plist keys or entitlements; the new `UserDefaults` reads are covered (CA92.1) and the new `attributesOfItem` call reads file size only, not dates. The two new controls, Look Up's ⓘ and the series Bookmarks header, are real buttons with 44 pt targets, labels and plain styling. No new findings. Still open: D3, D5.
- 2026-12-06 (nightly): about 45 PRs merged (#170 to #327: smooth vertical scrolling, Page Tone, annotation tools, Look Up word chips and meaning ranking, book chapter navigation, PDF pages, folder import, Apple TV Back to top, iOS settings rows, the Ato design language docs, the website). All 10 `tools/check_*.py` clean. One new Info.plist key, logged as A19 (OK); no new entitlements; the new `UserDefaults` reads are covered (CA92.1) and the new `attributesOfItem` call reads size only. Look Up's legend draws sample chips that are not buttons: acceptable, because it is the key to the tappable word chips beside it and is marked `chrome-ok`. No new findings. Still open: D3, D5.
- 2026-12-15 (nightly): 12 PRs merged (#462 to #566). All 15 `tools/check_*.py` clean. No new Info.plist keys, entitlements or required-reason APIs (the Frame Rate Meter's UserDefaults read is app-own data, CA92.1); both privacy manifests stand. Icon Composer icon with Dark, Tinted and Clear looks (#555), as iOS 26 asks. Moving Backdrop stops with Reduce Motion, in Low Power Mode and in the background (HIG Motion). Home's top row shows the ato。 mark instead of "Home" but VoiceOver still reads it as a header with the screen name. The Apple TV progress strip's outlined capsule is a track, marked `chrome-ok`, not a control. Holding a book picture to zoom it gives a light haptic when the hold registers. Still open: D3.
- 2026-12-14 (nightly): 59 PRs merged since the last logged run (#280 to #541: WebKit books, Camera Look Up, Share Panel, Smart Lists, Pick Up Again, Clear History & Stats page, Acknowledgements screen, signed dictionary manifests, hostile-file and transport hardening, libarchive 3.8.1, Wi-Fi restore, iPad Undo above the menu). The #451 run log for Dec 12 was reverted by #467 during John's merge hold, so this entry covers that ground too. All 15 `tools/check_*.py` clean (new: `check_credits.py`). Info.plist: `NSCameraUsageDescription` for Camera Look Up says what the camera is for and that the photo stays on the device; access is asked only when Take Photo is tapped, and Choose Photo uses the system photo picker, which needs no permission (HIG: ask in context, explain why). Bundle ID and display name now take a suffix for the separate unattended-test app (#466); the shipping values are unchanged. No new entitlements or required-reason APIs (the only new file metadata read is `isDirectoryKey`); both privacy manifests stand. New bordered buttons checked (Camera Look Up, Share Panel editor): real actions. D5 fixed (haptics on bookmark and favorite changes). Still open: D3.
- 2026-12-08 (nightly): 24 PRs merged (#267 to #408). All 12 `tools/check_*.py` clean. No new Info.plist keys or entitlements; the only new file-attribute read is a file size in folder streaming (#377), which is not a required-reason API, so both privacy manifests stand. New buttons checked: Word List's Open Page (bordered, large, a real action), the book bar's picture cells (a plain button with a current-page ring); the Word Colors legend swatch is a non-interactive colour sample, not a chip. iPad: destructive confirms now all use an alert with Cancel instead of a Cancel-less popover (Apple: give people a clear way to back out; consistency D13). Still open: D3, D5.
- 2026-12-07 (nightly): about 55 PRs merged (#246 to #381: Word List, Appearance light/dark, Siri and Shortcuts, Home See All grids, swipe to close and Photos-style paging, EPUB 3 content, Top Shelf loading and NSFW filter, PIN gating, iPad 13" sizing, one-row iPad menu). All 11 `tools/check_*.py` clean. `UIUserInterfaceStyle: Dark` is gone (#274): every screen must now work in light and dark, so the "Checks for every new screen" walk-through covers both from here on. The Top Shelf extension type is a plain app extension now (#270); its manifest already declares 1C8F.1 for the App Group snapshot. No new required-reason APIs. New buttons checked: Look Up's Save (bordered, small), the profile-switch screen's Switch and Cancel; chips use `ChipButtonStyle`. No new findings. Still open: D3, D5.
