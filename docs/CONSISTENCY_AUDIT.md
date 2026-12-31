# Consistency audit

An audit of main at `083170d` (2026-11-25) for places where features built in
parallel ended up doing the same thing in different ways. Each finding says
where it is, what differs, the standard to converge on, and how much it
matters:

- **High**: people notice it (different controls for the same job, labels
  that disagree, data that silently doesn't sync).
- **Medium**: visible on a close look, or a trap for the next change.
- **Low**: code tidiness.

Status: **Fixed** (in #46, or on the date given), **Guarded** (a CI check
now stops new cases), **Open** (left, usually because an open PR is changing
the same file; the note says when to do it).

Open PRs at the time (#7, #15, #17, #19, #23, #34–#43, #45) touch most screens, so
fixes here are limited to files no open PR changes. The open items are the
to-do list for after those merge.

## Guards added

| Check | Runs | What it stops |
| --- | --- | --- |
| `tools/check_design_tokens.py` | CI `ui-lint` job (seconds, Linux) | Literal corner radii, fixed font sizes on text, `.footnote`/`.subheadline`/`.title`, `Section("…")` headers, plain `Text` section headers (added 2026-11-27), "Retry" buttons. Covers `App/Sources` and `App/Sources-iOS` (the text-style rule is tvOS only). `BASELINE` is empty since 2026-11-28; keep it that way. |
| `SyncCoverageTests` (MangaCore) | `swift test` | A new `AppState` or `ProfileData` field that nobody classified as synced, device-only, or a known sync gap. |
| `tools/check_setting_scopes.py` | CI `ui-lint` | A `ReaderSettings` field (settable per series from the reader menu) with no row in Default Reader Settings. Book-specific fixes are exempt with a reason. |
| `tools/check_pinned_headers.py` (existing) | CI `ui-lint` | `.navigationTitle`, and `.scrollClipDisabled()` on vertical scroll views. |
| `tools/check_button_chrome.py` (2026-11-28) | CI `ui-lint` | Button chrome on things that aren't buttons: empty-action buttons, constant `.disabled(true)`, outlined/glass shapes outside a `ButtonStyle`, unexplained `.focusable()` (docs/HIG_AUDIT.md B3). |

Every nightly run also reviews new or changed screens against Apple's HIG
and the App Store Review Guidelines with the "Checks for every new screen"
list in docs/HIG_AUDIT.md, and records findings there (John, 2026-11-28).

## 1. Reader controls

| # | Where | What differs | Standard | Severity | Status |
| --- | --- | --- | --- | --- | --- |
| R1 | `PagedReaderView`, `BookReaderView` vs `WebtoonStripController.handlePress` | Clicking the center (Select) opens the menu in the vertical reader but does nothing in the paged and book readers, which open it with swipe down or Play/Pause. | Select opens the menu in every reader (Play/Pause stays as a second way in paged and book). Coordinate with #17, which uses click for zoom in the paged reader: if click zooms there, document that and keep Down/Play/Pause as the menu. | High | **Fixed** by #45, then replaced by #67: holding Play/Pause opens the options in every reader (docs/CONTROLS.md) |
| R2 | `BookReaderView` vs `ReaderView` | The book reader never registers with `GameControllerHub`, so shoulder buttons, triggers and Y do nothing in EPUB/text books, while README says controllers work "in the reader". | Book reader pushes a handler: L1/R1 turn pages, L2/R2 change chapter, Y toggles the drawer, like the paged reader. | High | Open, unblocked since #67 merged (needs a device check; next run) |
| R3 | `BookReaderContent.handleMove` vs `PagedReaderView.handleMove` | Up bookmarks the page in the image readers; in the book reader Up does nothing and there are no bookmarks. | Either add book bookmarks or keep Up unused there and say so in the help text. | Medium | Open |
| R4 | `ReaderMenu` vs `BookReaderMenu` | Two drawer shells with the same 900 pt width, `.thickMaterial`, Play/Pause-to-close and focus timing copied. Padding is 60 pt on both sides; DESIGN_GUIDE §7 says `Layout.safeTop` top and `Layout.safeSide` (80) trailing. | One `ReaderDrawer` view in `Shared/Design` that owns width, material, padding (tokens), Play/Pause and the first-focus hop. | Medium | Open, unblocked since #67 merged (a refactor; next run) |
| R5 | `ReaderLoadStateView` (`ReaderView`), `BookLoadStateView` (`BookReaderView`), `ChapterTransitionCard` (`PagedReaderView`) | Error and edge panels use `.regularMaterial` with radius 24, the paged edge card `Color(white: 0.12)` with radius 32, literal paddings (60, 80, 120). | Reader overlays use `Radius.panel` and `.regularMaterial`; padding from `Space`. | Medium | **Fixed** 2026-11-28 (`Radius.panel`; paddings still literal) |
| R6 | Reader errors vs `BrowseMessage` | Reader errors say "Retry"; every browse screen and the design guide say "Try Again". | "Try Again" everywhere. | Medium | **Fixed** 2026-11-28 (paged, vertical, book and webtoon error cards; guarded) |
| R7 | Webtoon vs paged/book | Play/Pause toggles auto-scroll in vertical but opens the menu in paged and book. | Acceptable (auto-scroll is the vertical reader's play action) but the menu's help line should say what Play/Pause does in the current mode. | Low | **Fixed** by #67: Play/Pause plays in every reader (auto-scroll or page timer), hold opens options |

## 2. Labels and wording

| # | Where | What differs | Standard | Severity | Status |
| --- | --- | --- | --- | --- | --- |
| W1 | `ReaderDefaultsView` vs `ReaderMenuItem.title` (MangaCore) | The same settings have different names and case: "Mode" / "Reading Mode", "Pages" / "Page Layout", "Column width" / "Column Width", "Show first page alone" / "First Page Alone", "Scroll per click" (no menu twin). | Default Reader Settings uses `ReaderMenuItem.title` for every row it shares with the menu, Title Case for the rest. | High | **Fixed** 2026-11-27: Default Reader Settings rows use `ReaderMenuItem.title` / `PictureMenuItem.title` |
| W2 | Reset buttons | The per-series reader menu said "Reset to Default" but a library's Sort & View page (also a narrower scope) said "Reset to Defaults". | DESIGN_GUIDE "Setting scopes": a narrower value offers "Reset to Default"; the profile-wide pages (Default Reader Settings, Library Defaults) keep "Reset to Defaults". | Low | **Fixed** 2026-11-29 (`LibraryOptionsView`) |
| W3 | `BookReaderView` "isn't available for this source" | "source" appears nowhere else; the app says "server". | "server". | Low | **Fixed** 2026-11-28 |
| W4 | `CategoryPickerView` loading/failed rows | "Couldn't load libraries. Try Again" is one button label with the action glued to the error. | Error as the row's title, "Try Again" as its own button, like `BrowseMessage`. | Low | **Fixed** 2026-11-26: error text row plus its own Try Again button |
| W5 | Context menus (`BookmarksView`, `SeriesBookmarksSection`, `ReaderMenu`, `SeriesPoster`, `SeriesDetailView`) | Some items are `Label` with an SF Symbol ("Mark as Unread"), others plain text ("Remove Bookmark", "Go to Series"). | Every context-menu item is a `Label` with a symbol. | Low | Partly fixed 2026-11-26 (`SeriesBookmarksSection`); `BookmarksView`, `ReaderMenu` open |
| W6 | Category nouns | Consistent: `ServerKind.categoryNoun` gives Libraries / Categories / Sections / Collections and every screen uses it. | Keep it; never hard-code "Libraries". | — | OK |

## 3. Visual tokens

| # | Where | What differs | Standard | Severity | Status |
| --- | --- | --- | --- | --- | --- |
| V1 | `WiFiBackupView`, `SeriesDetailView`, `AlphabetJumpBar` | Literal radii 20, 12, 8. | `Radius.card`, `Radius.poster`, new `Radius.small`. | Medium | **Fixed**, guarded |
| V2 | `SeriesPoster.FormatBadge`, reader overlays | Literal radii 6, 24, 32. | `Radius.small`, `Radius.panel`. | Medium | **Fixed** 2026-11-27 for the format badge (`Radius.small`); reader overlays open with R5 |
| V3 | `AlphabetJumpBar` | 22 pt letters, below the 23 pt minimum in DESIGN_GUIDE §1. | 23 pt (fixed size kept so 27 letters fit the column, marked `design-ok`). | Medium | **Fixed** |
| V4 | `ReaderMenu` help lines | `.footnote`, which the guide says isn't in the tvOS table. | `.caption`. | Low | **Fixed** 2026-11-28 |
| V5 | Spacing and padding across `App/Sources` | About 141 literal `spacing:`/`.padding(` values (20, 30, 12, 14, 28, 36, 50, 70, 120…) next to the `Space` scale; about half aren't on the 8 pt grid. Worst: `BookmarksView` (20/30 page insets), `SeriesDetailView` (20, 10), `HomeView`/`LibraryView` loading spinners (`.padding(80)` vs `.padding(40)`). | `Space` tokens. Not yet in the lint because nearly every file has some; add a `spacing` rule with a baseline once the open PRs land. | Medium | Open |
| V6 | `BrowseMessage` (`SeriesPoster.swift`) | Uses 24 / 900 / 60 literals for what DESIGN_GUIDE calls `Space.m` / `Size.messageText` / `Space.xl`. | Tokens. | Low | **Fixed** 2026-11-27: `Space.m`, `Size.messageText`, `Space.xl` |
| V7 | `RootView.PlaceholderView` | Unused, and pads 80 pt on top of the safe area (the guide's "don't double the margin"). | Delete. | Low | **Fixed** 2026-11-27: deleted |
| V8 | `ScreenTitle` | Unused on main; only #19's `ContentSettingsView` still uses it. | Move that screen to `.settingsPage` and delete `ScreenTitle`. | Low | **Fixed** 2026-11-27: Content & PIN is a `Form` in `.settingsPage`; `ScreenTitle` deleted |

## 4. Screens and states

| # | Where | What differs | Standard | Severity | Status |
| --- | --- | --- | --- | --- | --- |
| S1 | `SearchView` per-server errors, `BookmarksView` open errors | Plain `Text` lines in secondary color; other screens use `BrowseMessage`. | `BrowseMessage` (with Try Again where it can retry), or an inline row with the same icon and wording. | Medium | Open (#40, #19) |
| S2 | Loading spinners | `ProgressView().frame(maxWidth: .infinity).padding(80)` (Home, Library, Search), `.padding(40)` (Library paging), bare in a Form row (category picker, server test). | A shared `LoadingView` centered in the content area (DESIGN_GUIDE §7). | Low | Open |
| S3 | Save model | Server editor, profile editor and category picker have Save buttons; Default Reader Settings, Customize Home, Sort & View, Free Library apply as you change them. | Creating something needs Add/Save; editing an existing thing applies immediately, like Apple's Settings. The category picker (editing) is the odd one. | Medium | **Fixed** by #57 (settings apply as they change; only the server form keeps Save) |
| S5 | `ContentSettingsView`, `ICloudSyncView` | Section headers were plain `Text` (system dim header) instead of `SettingsHeader`; Content & PIN was a `List` with `ScreenTitle`. | `SettingsHeader`, `Form` + `.settingsPage`. | Medium | **Fixed** 2026-11-27, guarded |
| S6 | `ReaderDefaultsView` Picture section | Brightness, Contrast, Color, Sharpen and Upscaling used the system `Picker` (value far from the chevron) while every other row uses `SettingsPicker`. | `SettingsPicker`. | Medium | **Fixed** 2026-11-27 |
| S4 | Settings sections | DESIGN_GUIDE says every section has a header; `ServerEditorView`, `ICloudSyncView`, `CategoryPickerView`, `LibraryOptionsView`, `ReaderDefaultsView`, `FreeLibrarySettingsView` have header-less sections (footer-only or action sections). | Allow header-less sections only for the final actions section; say so in the guide. | Low | Open |

## 5. Code

| # | Where | What differs | Standard | Severity | Status |
| --- | --- | --- | --- | --- | --- |
| C1 | 13 call sites | Error text is built three ways: `(error as? LocalizedError)?.errorDescription ?? error.localizedDescription` (8), `error.localizedDescription` (4), `engine.lastError ?? …` (1). | One `Error.userMessage` helper in MangaCore. | Low | Open |
| C2 | Whole app | No logging at all (no `Logger`/`os_log`), and 162 `try?` that drop errors. Sync, image and network failures leave no trace on a device. | `Logger(subsystem: "com.rustedimac.MangaReader", category: …)` per area; log the error before every `try?` that hides a failure the user might report. | Medium | Open |
| C3 | Accessibility identifiers | `lowerCamel.dotted` everywhere except `RemoteImage.loaded/failed/loading` (PascalCase), and `bookmark.*` vs `bookmarks.*`, `category.*` vs `categories.*` for related screens. | `screen.element[.detail]`, lowerCamel. Rename `RemoteImage.*` to `remoteImage.*` together with its UI tests. | Low | Partly fixed 2026-11-26: `remoteImage.*`; bookmark/category prefixes open |
| C4 | Focus hops | `DispatchQueue.main.async { focus = … }` in `ReaderMenu`, `BookReaderMenu`, plus `asyncAfter` retries (0.1/0.4/1.0 s) in `WebtoonReaderView`. | One `.focusOnAppear(_:)` helper with the run-loop hop documented once. | Low | Open |
| C5 | Tests | Consistent: MangaCore tests are XCTest `FooTests`, UI tests `FooUITests` with `testDoesSomething` names and `-uiTesting` launch flags. | Keep. | — | OK |
| C6 | `tools/__pycache__/` | A compiled `.pyc` was committed with #80; nothing ignored Python bytecode. | `.gitignore` ignores `__pycache__/` and `*.pyc`. | Low | **Fixed** 2026-11-28 |

## 6. Per-series settings and global defaults

Rule (John, 2026-11-25): every per-series (or per-library) setting also has
a global default, the narrower value only overrides it, and it can be reset
to the default. Added to DESIGN_GUIDE §7 "Setting scopes".

| # | Setting | Narrow scope | Global default today | Status |
| --- | --- | --- | --- | --- |
| G1 | Reading mode, direction, page layout, first page alone, background, column width, scroll per click | Per series (reader menu) | Default Reader Settings; menu has Set as Default / Reset to Default | OK, guarded |
| G2 | Crop borders, page fit, click-to-zoom (#17) | Per series | Rows added to Default Reader Settings in #17 | OK (checked against #17's head), guarded |
| G3 | Split wide pages, brightness, contrast, color, sharpen, upscaling (#35) | Per series | Rows added in #35 | OK (checked against #35's head), guarded |
| G4 | Shift page pairing | Per series | None | Retired: it did the same as First Page Alone (G1), so it was folded into it. |
| G5 | Library sort (`LibraryOptions.sort`) | Per library (Sort & View) | Library Defaults | Fixed 2026-11-26: Library Defaults screen, "Default (…)" rows and Reset to Defaults on Sort & View. |
| G6 | Grid order (`LibraryOptions.gridOrder`) | Per library | Library Defaults | Fixed 2026-11-26 (same as G5). |
| G6b | Library filters (`LibraryOptions.filter`) | Per library | Library Defaults (status, read progress) | OK. Genres are exempt: each library has its own genre list. |
| G7 | Library reading style (`LibraryOptions.readingStyle`) | Per library | Default Reader Settings direction | OK; Reset to Defaults on Sort & View clears it. |
| G8 | Auto-scroll speed, book text settings, poster size, poster caption (#41) | Profile only | They are the global value | OK (no per-series override exists). |
| G9 | Wording | Default Reader Settings and the reader menu name the same settings differently (W1). | **Fixed** 2026-11-27 (W1) |

## 7. Sync coverage

`SyncMapper` syncs servers, profiles, per-server settings, favorites,
progress, default and per-series reader settings, and browse preferences.
Everything else a profile changes stays on one Apple TV, and docs/ICLOUD.md
doesn't say so:

| # | Field | Severity | Status |
| --- | --- | --- | --- |
| Y1 | `ProfileData.bookmarks` (page bookmarks; Kavita/Suwayomi sync some server-side, the rest are device-only) | High | **Fixed** 2026-11-28: `bookmark` kind. |
| Y2 | `ProfileData.bookSettings` (EPUB text size, font, theme) | Medium | **Fixed** 2026-11-28: `bookSettings` kind. |
| Y3 | `ProfileData.favoritesSort` | Low | **Fixed** 2026-11-28: `favoritesSort` kind. |
| Y4 | `ProfileData.webtoonAutoScrollLevel` | Low | **Fixed** 2026-11-28: `autoScroll` kind. |
| Y5 | `BookPositionStore` (in-chapter book position, separate UserDefaults key) | Medium | Open |
| Y6 | `AppState.freeLibraryRemoved` | Low | **Fixed** 2026-11-28: `freeLibrary` kind; a synced removal also sets the flag. |
| Y7 | `ProfileData.bookHighlights` (book highlights with colour and note, #613; bookmarks in a book's text, #609, already travel in the `bookmark` kind) | Medium | Open: needs a `SyncMapper` domain like bookmarks; docs/ICLOUD.md now lists highlights as not synced. Since #622 highlights in Kavita books sync with the server, and docs/ICLOUD.md says so (2026-12-20); Komga, Suwayomi, folder and Free Library books still keep them on one device. |
| Y8 | `ProfileData.picturePresets` (Picture Presets, #685) | Low | Open: a known gap in `SyncCoverageTests` with no `SyncMapper` domain; docs/ICLOUD.md didn't say presets stay on one device and now does (2026-12-22). `seriesLanguages` (#691) is a cache rebuilt from reading, like the other caches. |
| Y9 | Books library (#608: a Folder server with a fixed id for books opened from Files or another app) | Low | **Fixed** 2026-12-23 (docs): kept off iCloud on purpose (`SyncMapper` skips its server), as docs/BOOKS-AND-PDF.md says, but docs/ICLOUD.md's table didn't list it; it does now. |
| Y10 | `ProfileData.pdfReaderSettings` (PDF defaults, #723) | Low | **Fixed** 2026-12-24 (docs): synced with the default reader settings, but docs/ICLOUD.md's table didn't name them; it does now. |
| Y11 | `ProfileData.goals`, `stats` (Hide Activity, #832), `downloads`, `releases` and `search` | Low | **Fixed** 2026-12-25 (docs): `SyncCoverageTests` lists them as local or as known gaps, but docs/ICLOUD.md's table didn't say they stay on one device; it does now. Goals (#841, #853, #854) and Hide Activity are new; the others were older omissions. Ratings (#861) sync and are listed. |

`SyncCoverageTests` lists these as known gaps; take a field off the list when
its domain lands. `SyncMapper.swift` is being changed by #43, so the domains
should follow that merge.

## 8. Docs

| # | Where | What's stale | Status |
| --- | --- | --- | --- |
| D1 | README intro | Named only Kavita and Suwayomi; no Komga, OPDS, Free Library, PDF/EPUB or Apple TV users. | **Fixed** |
| D2 | README Tests | "CI runs both on every push and pull request"; pushes to branches no longer run CI (docs/CI.md). | **Fixed** |
| D3 | README "Connecting servers" | Only Kavita and Suwayomi. | **Fixed** 2026-11-26: Komga, OPDS and Free Library bullets, link to docs/SERVERS.md |
| D4 | DESIGN_GUIDE §7 Settings headers | Says "primary at 75 % opacity"; `SettingsHeader` uses 0.8. | **Fixed** 2026-11-26: guide says 80 %, matching the code |
| D5 | DESIGN_GUIDE §7 Reader drawer | Says content is inset 80 pt from the trailing edge; both drawers use 60. | Open (see R4). |
| D6 | docs/ICLOUD.md "What syncs" | Doesn't list bookmarks, book settings, Favorites sort, auto-scroll speed or book positions as not synced; Follow-ups still describe #14 bookmarks as "after this lands". | **Fixed** 2026-11-28. |
| D7 | Project plan (`plan/work-breakdown.md`) | No status per workstream, and nothing on Komga/OPDS, Free Library, books, iCloud or Apple TV users, which were all added later. | Open (project file, not in the repo). |
| D8 | `tools/check_design_tokens.py` | Scanned only `App/Sources`, so the iOS sources (#82, #85–#87) weren't checked. | **Fixed** 2026-11-28: it scans `App/Sources-iOS` too (text-style rule skipped there). |
| D9 | docs/READER_CONTROLS.md | Still opened with "proposal, nothing implemented yet" after #67 implemented section 10. | **Fixed** 2026-11-28: marked as the design record, pointing to docs/CONTROLS.md. |
| D10 | docs/ICLOUD.md "What syncs" | Bookmark notes (#200) sync with their bookmark, but the table didn't mention them (docs/COLLECTION.md did). | **Fixed** 2026-12-03. |
| D11 | docs/TESTING_GUIDE.md, `tools/check_testing_guide.py` | Three check IDs were used twice (IOS-34, IOS-51, IOS-52): threads working side by side each took "the next number". The lint was meant to catch that, but it skipped every row whose kind is two letters (`A/D`), and it never looked at `App/UITests-iOS`, where two test classes were named nowhere. | **Fixed** 2026-12-04: the later rows are now IOS-56, IOS-57 and IOS-58; the lint reads `A/D` rows and the iOS UI tests. A PR that reuses an ID now fails `ui-lint`. |
| D12 | docs/IOS.md §2 | Said "⌘F opens Search, ⌘, Settings (`.keyboardShortcut`)", but no tab shortcuts exist (HIG D3: two tries were taken out of #260). | **Fixed** 2026-12-07: says they are not built yet and points at D3. |
| D13 | Destructive confirmations | #287 made `confirmDestructive` the one way to ask before something can't be put back (an alert with Cancel on iPhone and iPad), but four older confirms still used a bare `confirmationDialog`, which on iPad shows as a popover with only the red button: Sign Out of a tracker, Delete Downloads on the series page, Delete Profile, Delete the Look Up dictionary. | **Fixed** 2026-12-08: all four use `confirmDestructive`; docs/CONTROLS.md "Undo and confirmations" lists them. |
| D15 | Minimum OS 26 (#350) | After the minimum went to iOS/iPadOS 26 and tvOS 26, TESTING_GUIDE IOS-74 still asked a tester to check the app icon on iOS 18, which the app no longer installs on. The other iOS 18 mentions explain why something is built a certain way (LOOKUP.md, ANNOTATIONS.md) or name an API (IOS.md), and the code has no `#available` checks below 26. | **Fixed** 2026-12-16: IOS-74 checks the icon looks only. |

## Run log

- 2026-11-25: first audit, #46.
- 2026-11-26 (nightly): #15, #36, #37, #38, #39, #41, #51 merged; lint clean, no new findings. Fixed W4, D3, D4, part of W5 and C3.

- 2026-11-27 (nightly): 33 PRs merged (#17, #19, #34, #35, #43, #45, #56, #57 and others); lint clean. New finding S5 (plain `Text` section headers in Content & PIN and iCloud) fixed and guarded; Default Reader Settings picture rows were system `Picker`s, now `SettingsPicker` (S6). Fixed W1, V2 (badge), V6, V7, V8. Next: sync domains (Y1–Y6), now that #43 is in.
- 2026-11-28 (nightly): 9 PRs merged (#67, #80–#87, including the iOS app). Lint clean. Fixed R5 (radius), R6, W3 and V4 now that #67 is in, and #67 settled R7; the design-token `BASELINE` is empty. New: the token lint now also covers `App/Sources-iOS` (D8); docs/READER_CONTROLS.md still said "nothing implemented yet" after #67 (D9, fixed); a `.pyc` was committed in `tools/__pycache__` (C6, removed and ignored). Still open: R2 (book reader controller), R4 (one drawer view), Y1–Y6 sync domains.
- 2026-11-29 (nightly): 17 PRs merged (#89–#104, #108). All `tools/check_*.py` clean. #104 closed Y1–Y4 and Y6; Y5 (in-chapter book position) stays a gap, as docs/ICLOUD.md says. #89 removed app themes and the docs follow. Fixed W2 (a library's Sort & View said "Reset to Defaults"). The HIG checklist and privacy manifests arrive with #109, which hasn't merged; findings for it were passed to that PR: the paged and webtoon page-failure cards draw a white "Try Again" pill that isn't a separate button (Select on the page retries), and `UserDefaults` (app and Top Shelf, app group) needs a required-reason entry.
- 2026-11-30 (nightly): about 30 PRs merged (#107, #110–#138: iOS layouts, content levels, button PIN, annotations, reader page tools). All `tools/check_*.py` clean, including the new button-chrome lint. The vertical reader's Try Again pill is now a capsule like the paged one (HIG B5). Apple guideline findings now go in docs/HIG_AUDIT.md.
- 2026-12-01 (nightly): 14 PRs merged (#139–#173). All `tools/check_*.py` clean, including the 19-field setting-scope check (Page Tone and Noise Reduction have global defaults). No new consistency findings; the privacy fix is HIG A15.
- 2026-12-02 (nightly): about 35 PRs merged (#131–#215). All `tools/check_*.py` clean, including the new sheet and Apple TV text-size lints; 24 reader settings all have global defaults. Sync coverage: `downloads` settings are a declared gap until the downloads sync PR; Y5 (in-chapter book position) is still open. No new consistency findings; the privacy fix is HIG A16.
- 2026-12-03 (nightly): 6 PRs merged (#200, #203, #211, #222, #230, #231). All `tools/check_*.py` clean. Bookmark notes (#200) travel inside the synced `bookmark` record, and an edited note is stamped as a new change; docs/ICLOUD.md's table now says so (D10, fixed). No other findings.
- 2026-12-04 (nightly): 13 PRs merged (#213, #216, #223, #225, #229, #232, #233, #235, #236, #239, #240, #242, #243). All `tools/check_*.py` clean. Auto-Download New Chapters (#225) and Release groups' Fill Gaps (#229) follow the setting-scope rule (a default, a per-series choice, Reset); the picked team has no default because teams differ per series. Testing guide IDs were doubled and the lint had two blind spots (D11, fixed).
- 2026-12-05 (nightly): 16 PRs merged (#169 to #289). All `tools/check_*.py` clean once this branch's stricter guide check met main: #221's IOS-55 was in twice after a merge, now once. No other findings.
- 2026-12-06 (nightly): about 45 PRs merged (#170 to #327). All `tools/check_*.py` clean, 25 reader settings each with a global default (Page Tone included), 218 unique testing guide checks. `docs/FEATURES.md` is now generated on main (#327), so PRs no longer edit it. No new findings.
- 2026-12-16 (nightly): 59 PRs merged (#350 to #626: minimum OS 26, Look fonts and screens on every platform, Read Aloud with a Live Activity, Word by Word, multi-select, Stats goals, hidden stats, share card and CSV export, Share Book…, Kavita paragraph positions, Korean Look Up). All 16 `tools/check_*.py` clean (new: `check_fonts.py`). Setting scopes: 27 reader settings with a global default; Show Stats and Pause Stats are profile switches. D15 (a stale iOS 18 check in the testing guide), fixed.
- 2026-12-19 (catch-up for the Dec 16 to 18 runs): 14 PRs merged (#600 to #632: book highlights, bookmarks and narration, PDF text selection, Read Aloud voices and Dynamic Island, the reader progress line, Apple TV Welcome and chapter order). All 16 `tools/check_*.py` clean; 27 reader settings with a global default. New persisted field `bookHighlights` is a known gap in `SyncCoverageTests` but docs/ICLOUD.md didn't say so (Y7, docs fixed, domain open). In-text book bookmarks (#609) sync with the `bookmark` kind, and the table now says so.
- 2026-12-20 (nightly): 14 PRs merged (#610 to #644: book highlights list, sharing, Kavita sync and Apple TV view, vertical Japanese text, Word List notes and pitch, Stats Hide Titles and last range, Search Wave 2 operators, Browse status tile). All 16 `tools/check_*.py` clean; 27 reader settings with a global default. docs/ICLOUD.md said highlights stay on one device, but #622 syncs them with Kavita: fixed. Stats Hide Titles and the last Stats range are this device's choices, like Pause Stats. Y7 (iCloud domain for highlights) still Open.
- 2026-12-21 (nightly): 40 PRs merged (#619 to #684: Stats pages, Goals, Achievements and At a Glance on Home; Word List status, tags, playlists, export and Shortcuts; series page rework and one shared long-press menu; rows on the page like Apple Music; fixed-layout EPUBs; Apple TV and PDF highlights). All 17 `tools/check_*.py` clean, including the new `check_series_menu.py` (#656); 27 reader settings with a global default. `SyncCoverageTests` unchanged: the new state sits inside already-classified fields. IOS-89 had been used twice by two PRs merged side by side; #674 renumbered it, and the lint catches it on the next PR. The orange goal ring (#681) is progress, so it keeps to the colour rule. No new findings; Y7 still Open.
- 2026-12-22 (nightly): 36 PRs merged (#601 to #734: Lists continue into the next series and ask "Also Add to Favorites?", Picture Presets, 4-koma mode, Shapes 1 and 2, Stats splits, controller map on iPhone and iPad, Look Up and Word List in the Look, CI changes). All 18 `tools/check_*.py` clean, including the new `check_docs.py` (#706); 29 reader settings with a global default. Lists' new choices (move on after, Ask to Add to Favorites) are profile settings in `SyncCoverageTests`' list group. New finding Y8: Picture Presets stay on one device and docs/ICLOUD.md didn't say so (docs fixed, domain open). Y7 still Open.
- 2026-12-23 (nightly): 45 PRs merged (#608 to #782: Books library and Open in ato。Reader, notifications for new chapters, the Reading Today widget, Look Up on Korean pages, Stats calendar and Reading list, Tap Zones page, folding iPhone page pairs, CI routing). All 18 `tools/check_*.py` clean; 30 reader settings with a global default. New finding Y9 (Books library not listed as unsynced in docs/ICLOUD.md), fixed. Favorites' new chapters and the notification state are this device's (they follow from each device's own checks). Y7 and Y8 still Open.
- 2026-12-24 (nightly): 54 PRs merged (#723 to #826: smart list rules, Stats words and kanji pages, Read Aloud for PDFs and Apple TV books, iPhone Duo layouts, Hardcover and MangaUpdates trackers, a Stump client, a Google Drive sync store, safer sync merges). All 18 `tools/check_*.py` clean; 31 reader settings with a global default. docs/ICLOUD.md was updated by #756 and #771 themselves. New finding Y10 (PDF defaults sync but weren't in the table), docs fixed. Y7 and Y8 still Open.
- 2026-12-25 (nightly): 39 PRs merged (#823 to #863: Keep Screen On, Mac Catalyst app with sidebar and Settings window, Google Drive sign-in and Sync With, ratings and Your Ratings, daily goal reminder, rest days, Lock Screen widget, filter chips, Likely Next, largest-text layouts, Bold Text and Reduce Motion). All 18 `tools/check_*.py` clean. Ratings got a `rating` sync kind; publication status and year are a cache (local). New finding Y11 (goals, Stats choices, download and release choices and recent searches stay on one device but docs/ICLOUD.md didn't say so), docs fixed. Y7 and Y8 still Open.
- 2026-12-26 (nightly): 17 PRs merged (#859 to #881: Mac windows per book, reading spaces, One Word and One Sentence windows, keys, trackpad and menus, the Reading Today widget on the Mac, Kitsu tracker, StoryGraph export, Increase Contrast on Apple TV, iPhone fixes from the test build). All 18 `tools/check_*.py` clean. No new persisted fields: `SyncCoverageTests` and docs/ICLOUD.md unchanged and still agree. Kitsu uses the same typed-login form as MangaUpdates. No new findings; Y7 and Y8 still Open.
- 2026-12-27 (nightly): 10 PRs merged (#880 to #891: Mac sidebar libraries and lists, cover selection with details beside them, Mac keys for every action, Mac reader bars beside the page, iPad Search and Stats on the centered column, the At a Glance goal ring). All 18 `tools/check_*.py` clean. No new persisted fields; docs/ICLOUD.md changed only where the Google client ID comes from. No new findings; Y7 and Y8 still Open.
- 2026-12-28 (nightly): 9 PRs merged (#892 to #901: Library server cards, book search as you type, Mac tables, filter and cover-size slider, OPDS and Suwayomi progress fixes). All 18 `tools/check_*.py` clean. No new persisted fields; `SyncCoverageTests` and docs/ICLOUD.md unchanged. No new findings; Y7 and Y8 still Open.
- 2026-12-29 (nightly): 9 PRs merged (#902 to #911: "Sign-in needed" worded as in the Library, Word by Word's speed menu, Mac Settings search, Undo and Open Recent, Quick Look, Contents and Options beside the page). All 19 `tools/check_*.py` clean. No new persisted fields; `SyncCoverageTests` and docs/ICLOUD.md unchanged. No new findings; Y7 and Y8 still Open.
- 2026-12-30 (nightly): 7 PRs merged (#750, #912 to #918: Next Chapter keeps your place, search finds words apart, Mac polish, the daily CI run's iPad split). All 19 `tools/check_*.py` clean. No new persisted fields; `SyncCoverageTests` and docs/ICLOUD.md unchanged. A Mac signed to run locally keeps logins in the sandbox file fallback, now readable by this user only (#912), as docs/MAC.md says. No new findings; Y7 and Y8 still Open.
- 2026-12-31 (nightly): 4 PRs merged (#919, #921 to #923: Mac menus, keys and lists, who is reading, server edits that aren't lost, chapters picked with Command and Shift). All 19 `tools/check_*.py` clean. No new persisted fields; `SyncCoverageTests` and docs/ICLOUD.md unchanged. No new findings; Y7 and Y8 still Open.
- 2026-12-15 (nightly): 12 PRs merged (#462 to #566: book picture zoom on iPhone, iPad and Apple TV, volume groups on Apple TV, Reading Patterns, Moving Backdrop, Shelf Direction default, the ato。 mark on Home, Dark/Tinted/Clear app icons, iPhone landscape form line). All 15 `tools/check_*.py` clean. Setting scopes: 27 reader settings, all with a global default. Moving Backdrop is one Settings > Display switch, not per series. No new findings.
- 2026-12-14 (nightly): 59 PRs merged (#280 to #541); the Dec 12 log (#451) was reverted by #467, so this covers Dec 9 to 13. All 15 `tools/check_*.py` clean. Setting scopes: 26 reader settings with a global default; Settings > Lists (#533) adds the global default sort and Start Reading choice that each list overrides with Use Default, as the rule asks. Colours: failures show red everywhere since #454, and docs/DOWNLOADS.md and the testing guide say so. No new findings.
- 2026-12-08 (nightly): 24 PRs merged (#267 to #408: book reader fonts and bottom bar, No surprises part 1 with Undo and confirmations, Look Up kanji pages and Word Colors, Stats Most Read and calendar, Ato logo on Apple TV, series settings keep only changes). All 12 `tools/check_*.py` clean, including the new `check_brand_assets.py`. The setting-scopes lint still counts 25 reader settings with a global default after #354. The bundled fonts (#408) each have an OFL row in docs/CREDITS.md. New finding D13 (four confirms outside `confirmDestructive`), fixed.
- 2026-12-07 (nightly): about 55 PRs merged (#246 to #381). All 11 `tools/check_*.py` clean, including the new `check_switch_rows.py` (#298). The feature list moved to a private repo (#357): `tools/features.py` and `docs/features/` are gone and no doc still points at them. docs/IOS.md still promised the ⌘F / ⌘, shortcuts (D12, fixed). New per-series state: the Word List (#246) and Continue Reading style (#281) are profile settings, not per series.

## Not checked

The simulator walk-through. DesignLayoutUITests already measures sizes,
margins and overlaps on every reachable screen, and controller and focus
behaviour needs a device, so R1, R2 and R5 should be confirmed on the Apple TV
when they're fixed.
