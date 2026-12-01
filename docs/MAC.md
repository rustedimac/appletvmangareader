# Mac

The plan and the rules for the Mac app. It is the iPhone and iPad target
(`MangaReaderiOS`, [IOS.md](IOS.md)) built with Mac Catalyst, so everything
the iPad app does, the Mac app does, with keyboard, trackpad and mouse idioms
and Mac windows. Status of each step is in section 7.

## 1. Decisions

| | Decision | Why |
| --- | --- | --- |
| Approach | **Mac Catalyst** on `MangaReaderiOS` (`SUPPORTS_MACCATALYST`), not a native macOS (AppKit) SwiftUI target. | The iOS app is built on UIKit pieces: the vertical reader's hand-driven `UIScrollView`, the touch reader's gestures, `ReaderKeyCatcher`, about ten `UIViewRepresentable`s. A native macOS target would need an AppKit version of each; Catalyst runs them as they are. |
| Interface | **Optimize Interface for Mac** (`TARGETED_DEVICE_FAMILY 1,2,6`, idiom `.mac`). | Text and controls at real Mac size (13 pt body, Mac buttons, pop-up menus, window sheets) instead of the iPad app scaled down to 77 %, which blurs text and makes every control small. |
| Device checks | `Platform.isMac` (`targetEnvironment(macCatalyst)`), `Platform.isPadOrMac` (idiom is not `.phone`). Never test the idiom for `.pad`: on the Mac it is `.mac`. Layout follows size classes and window width, as on iPad. | iPad poster sizes and regular-width layouts on the Mac; "this Mac" in text. |
| Bundle id | `com.rustedimac.MangaReader` (`DERIVE_MACCATALYST_PRODUCT_BUNDLE_IDENTIFIER NO`). | Universal Purchase: one App Store listing for Apple TV, iPhone, iPad and Mac. |
| Minimum OS | macOS 15 (what iOS 18 maps to under Catalyst). | Same SwiftUI as the iOS app. |
| Sandbox | App Sandbox on the Mac only (`App/MangaReaderMac.entitlements`, set with `CODE_SIGN_ENTITLEMENTS[sdk=macosx*]`): network client and user-picked files. | Unsandboxed, the caches, `credentials.json` and annotations would land straight in the shared `~/Library`; sandboxed they live in `~/Library/Containers/com.rustedimac.MangaReader`. The App Store requires it anyway. The iOS build keeps no entitlements. |
| Signing | "Sign to Run Locally" (`CODE_SIGN_IDENTITY[sdk=macosx*] = -`), no team. CI builds unsigned. Notarization, Developer ID and the Mac App Store need the paid membership and stay off. | Runs on the maintainer's Mac without the membership; no 7-day expiry as on iPhone. |
| Logins | `KeychainSecretStore` as on iOS. If a locally signed build is refused the Keychain, its file fallback is inside the sandbox container. | |
| Backup | Files export / import (`FilesBackupView`), as on iOS. | |
| iCloud | Off, as everywhere, until the paid membership. `project-paid.yml` must then add the iCloud keys to `App/MangaReaderMac.entitlements` too (the Mac build uses its own entitlements file). | docs/ICLOUD.md |
| Orientation lock, Top Shelf, phone setup (QR) | Not on the Mac. | |
| Look Up: Translate | Not on the Mac: the Translation framework is unavailable to Mac Catalyst. The rest of Look Up works. | `LookupTranslation.swift` |

## 2. Input

The keyboard keys and page turners of [CONTROLS.md](CONTROLS.md)
("Keyboards and page turners") work on the Mac unchanged (`ReaderKeyCatcher`
reads hardware keys under Catalyst). Planned for step 2:

| Input | Paged / Book | Vertical |
| --- | --- | --- |
| Click left / right third | previous / next page (the tap zones) | scroll a step |
| Click centre | show / hide the chrome | same |
| Two-finger swipe left / right (trackpad, Magic Mouse) | turn the page | — |
| Scroll wheel / two-finger scroll | next / previous page at the page's edge (fit page); pans when zoomed | scrolls the strip |
| Pinch, ⌘+ / ⌘− / ⌘0 | zoom in / out / back to fit | zoom the strip |
| Double-click | zoom to 2x / back to fit | same |
| Right-click a page | the page menu (Bookmark, Share Page) | same |
| Pointer idle for 2 s | hides the pointer while the chrome is hidden | same |

A **Reader** menu in the menu bar (`.commands`) lists Next / Previous Page,
Next / Previous Chapter, Zoom, Page Layout and Close Reader with their keys,
so every shortcut is findable.

## 3. Windows

Planned for step 3:

- One main window, default 1,280 × 820 pt, with a minimum size. Below about
  1,000 pt the iPad layout swaps the top tab bar for a bottom tab bar
  (`IOSTabMetrics.topBarMinWidth`), which doesn't belong on a Mac, so the
  Mac keeps the sidebar there instead.
- Title bar: unified with the toolbar; in the reader the title bar hides
  with the chrome.
- The reader can go full screen (⌃⌘F, the green button) and leaves full
  screen when it closes, if it entered it.
- ⌘, opens Settings, ⌘F Search (already keyboard shortcuts on iPad).
- Several windows (`UIApplicationSupportsMultipleScenes`) later, once the
  app model is safe to share between scenes.

## 4. Tests

- CI: the iOS job builds the Mac app after the iOS smoke tests on every PR
  (build only, unsigned). See [CI.md](CI.md).
- Step 4: Mac smoke UI tests (launch, tabs, demo reader, keys and clicks turn
  pages, window resize keeps the layout) on the runner, and a pass on the
  maintainer's Mac at the 1,280 × 820 default, the minimum size and full
  screen. TESTING_GUIDE.md gets `MAC-xx` check IDs.
- On the maintainer's Mac, shut down every simulator a run booted
  (`xcrun simctl shutdown <udid>`) as soon as the run ends; the Mac app
  itself needs none. Never delete the GameScanner simulators.

## 5. Getting it on a Mac

On the maintainer's Mac (no Apple ID or team needed):

```
xcodegen generate
xcodebuild build -project MangaReader.xcodeproj -scheme MangaReaderiOS \
  -destination 'platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath ~/Developer/Agentic/_derived/MangaReaderMac
open ~/Developer/Agentic/_derived/MangaReaderMac/Build/Products/Debug-maccatalyst/MangaReader.app
```

Or pick the **My Mac (Mac Catalyst)** destination for the `MangaReaderiOS`
scheme in Xcode and run. Distribution (Developer ID + notarization, or the
Mac App Store) needs the paid membership ([PAID_MEMBERSHIP.md](PAID_MEMBERSHIP.md)).

## 6. Order of work (PRs)

1. **Foundation**: this doc, the Catalyst build (Optimize for Mac, sandbox,
   local signing), `Platform.isMac` / `isPadOrMac`, "Mac" wording, the Mac
   build in CI, the Mac column in the feature list.
2. **Reader controls**: trackpad and mouse (section 2), the Reader menu,
   CONTROLS.md "Mac" section.
3. **Windows**: section 3.
4. **Tests**: Mac UI smoke tests in CI, TESTING_GUIDE rows, a pass on the
   maintainer's Mac.

## 7. Status

| Step | State |
| --- | --- |
| 1 Foundation | in review |
| 2 Reader controls | |
| 3 Windows | |
| 4 Tests | |
