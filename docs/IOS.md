# iPhone and iPad

The plan and the rules for the iOS / iPadOS app. The tvOS app stays the
reference: everything it can do, the iOS app does too, with touch idioms
instead of the Siri Remote. Status of each step is in section 9.

## 1. Decisions

| | Decision | Why |
| --- | --- | --- |
| Targets | A second app target, `MangaReaderiOS` (iPhone + iPad, `TARGETED_DEVICE_FAMILY 1,2`), next to the tvOS `MangaReader`. Same scheme layout: scheme `MangaReaderiOS` with its own UI test target `MangaReaderiOSUITests`. | One Xcode project, one MangaCore, no fork. A Mac Catalyst / macOS build can follow later on the same seam. |
| Bundle id | `com.rustedimac.MangaReader` for both apps. | Universal Purchase on the App Store later: one listing, one purchase, one iCloud container. |
| Minimum OS | iOS / iPadOS 26.0 (tvOS 26.0 for the Apple TV app; John 2026-12-06, ADR-73). | Liquid Glass everywhere with no material fallback, vertical text recognition and the on-device model for Look Up, and one OS family to test: CI runs 27.2 only, so 26 itself is untested. Every iPhone that runs iOS 26 is supported. |
| Shared code | Every file under `App/Sources` compiles for both platforms unless it is in the iOS target's `excludes` list. Platform-only code goes in `App/Sources-iOS/` (iOS only) or stays tvOS-only behind `#if os(tvOS)`. | Screens, models, readers' sessions and settings are the same features; only input and layout differ. |
| Platform seams | `App/Sources/Shared/Platform/` holds the shims (`tvFocusSection()`, `posterButtonStyle()`, `Platform.isTV`, …). Shared views call the shim, never a tvOS-only API directly. Inline `#if os(tvOS)` inside a modifier chain is fine for one-offs. | Keeps tvOS behaviour byte-for-byte the same while iOS gets the touch version. |
| Design tokens | `DesignTokens.swift` keeps its names; values switch per platform (`#if os(tvOS)` for the 1920 × 1080 canvas, otherwise iOS values in points, iPad wider than iPhone via size class where a token needs it). | Screens keep using `Space.l`, `Grid.posterWidth`, … and get sensible sizes on a phone. |
| Settings layout | `SettingsPage` on iOS is a plain inset-grouped `Form` with a large navigation title (the tvOS hero column is tvOS only). | iOS HIG: navigation titles collapse into the bar, nothing pins over rows. |
| Profiles | An iPhone, iPad or Mac is normally one person's, so in-app profiles are hidden by default and the app runs as one profile. Settings → Advanced → Shared Device turns them on, with Switch Profile, Manage Profiles and Read as Guest directly under the switch so nothing above it moves (the tvOS fallback: "Who's reading?" at launch with several profiles, Switch/Manage Profiles, Read as Guest, "Only <name>" servers). Off keeps every profile's data; on brings them back. A device setting, never synced or backed up; on after an upgrade that already has several profiles. `SingleUserDevice` identity. | Each person has their own device and (with iCloud) their own Apple ID; profiles are for a family iPad (John 2026-11-30). `DeviceUserIdentity` is the seam (docs/ARCHITECTURE.md). |
| iCloud | Same `CloudSyncController`, still off until the paid membership (empty `MR_ICLOUD_CONTAINER`). When it is on, the iPhone, iPad and Apple TV share one container, so favorites, progress and bookmarks follow the person. | docs/ICLOUD.md |
| Backup | iOS replaces the Wi-Fi backup web page with Files: Export Backup (`fileExporter`, `.mangabackup` JSON) and Import Backup (`fileImporter`). Same `MangaBackup` format both ways, so a phone backup restores on the TV page and vice versa. | iOS has Files; the TV doesn't. |
| Phone setup (QR) | Not on iOS: the phone *is* the keyboard. The server editor hides "Set Up from Your Phone". | |
| Top Shelf | tvOS only. The iOS target leaves out `TopShelfPublisher` and the extension; deep links (`atoreader://`) still work on iOS. | |
| App Groups / user-management entitlements | tvOS only. The iOS app has no entitlements until iCloud is turned on. | A free (Personal Team) provisioning profile can't hold App Groups or iCloud; this keeps the iOS app installable without the paid membership. |
| Game controllers | Shared: `GameControllerHub` works on iOS too (MFi / Xbox / PlayStation pads, same mapping). | Free feature, same code. |
| Reader input | Touch-first (section 3). Remote-only code (`ReaderRemoteCatcher`, `TouchSurfacePan`, `onMoveCommand`) stays tvOS only. | |
| Orientation | Every orientation on iPad and iPhone. The reader can lock orientation from its options (per series, with a global default, like every per-series setting). | |
| Look | Settings > Display > Appearance on every platform: Automatic (the system's light/dark), Light or Dark. The reader is always dark-backed (its own background setting). No user-selectable app themes (removed 2026-11-28); the app's own look (Panel icons, App Color System) is in DESIGN_GUIDE "Look: the Ato design language". | |

## 2. Navigation

- **iPhone**: bottom tab bar with Home, Library, Collection, Settings, Search (Search uses the iOS 18 search tab role, so it sits on its own). Each tab is a `NavigationStack` with large titles.
- **iPad**: the same `TabView` with its tab bar hidden in regular width; the tabs are a floating glass menu in the bottom right corner (`IPadTabMenu`), in one row; every page ends with room to scroll its last row clear of it. Tapping the tab that's already selected goes back to its first screen, and on the first screen scrolls to the top, like the iPhone's tab bar (`NavigationReset.reselect`, `TabReselect`); tabs never reset on a timer as on Apple TV. No sidebar, no top tab bar; servers open from the Library tab, and Collection's sections sit centered in its top bar. In Split View and Slide Over the window gets compact width and the app switches to the iPhone layout by size class, not by device.
- The reader opens as a `fullScreenCover` from series detail on both (it already does on tvOS). On iPad the cover takes the whole window, never a sheet.
- Swipe back works everywhere (no custom back buttons). Swipe down on the reader's chrome-hidden page does nothing (no accidental dismiss); the close button and the chrome's back arrow close it.
- Hardware keyboards, Bluetooth page turners and foot pedals in the readers: arrows, Page Up / Page Down, Space, Enter and Esc, with key repeat (docs/CONTROLS.md, "Keyboards and page turners"; `ReaderKeyMapping`, caught by `ReaderKeyCatcher`). ⌘F for Search and ⌘, for Settings are not built yet (docs/HIG_AUDIT.md D3).

## 3. Reader on touch

Same `ReaderSession`, `ReaderNavigator`, `SpreadLayout`, `ReaderSettings` as tvOS. New for touch:

| Action | Paged | Vertical | Book |
| --- | --- | --- | --- |
| Tap centre | show / hide the chrome (top bar: back, title, chapter, bookmark, Annotate (paged); bottom: Play, Pages (page grid), page slider, page number, options (the book reader and annotating keep options in the top bar); grouped buttons on a 36 pt pitch, both capsules' end glyphs 24 pt from their ends; Liquid Glass capsules on iOS 26) | same | same |
| Tap left / right third | previous / next page (direction follows reading direction; right-to-left manga flips them) | scroll one screen up / down | previous / next page |
| Swipe left / right | turn page (interactive, follows the finger) | — | turn page |
| Slide up / down | on the left or right quarter of the page: screen brightness, up brighter, down dimmer, with a level pill in the middle of the screen; in the middle half a swipe down closes the reader (pans instead while zoomed or in Fit Width) | scroll | — |
| Pinch | zoom 1x to 4x into the spot between the fingers, panning with them, rubber band past the limits and edges (`PinchZoom`, docs/CONTROLS.md); page pans while zoomed, turns disabled until back at 1x | zoom the column 1x to 4x the same way; one finger scrolls and pans sideways while zoomed (swipe right closes only at fit) | text size |
| Double tap (by Double Tap to Zoom: Center Only, the default, = the Menu zones and anywhere while zoomed; Everywhere; Off) | zoom to Zoom Level (2x) / back to fit | — | — |
| Long-press a page | Look Up on Japanese text under the finger, read only then ([LOOKUP.md](LOOKUP.md)); elsewhere nothing (no hold to bookmark, John 2026-12-02: the top bar's bookmark button does that) | same | — |
| Hold Japanese text (0.5 s) | Look Up panel for that bubble, at any time ([LOOKUP.md](LOOKUP.md)); a tap on text is still a tap | same | — |
| Drag the bottom slider | scrub pages (the tvOS scrubber's thumbnails above it) | jump | jump |
| Apple Pencil on a page (iPad) | draws on the active layer (docs/ANNOTATIONS.md); double-tap or squeeze turns Annotate on | — | — |
| Annotate button (top bar) | shows the tool palette (the page bar steps aside); on iPhone a finger draws while it is on | — | — |

- Tap zones are reader settings modeled on Mihon/Suwayomi (John, 2026-11-29: "L-shape needs to be implemented"), per series with a global default in Default Reader Settings, shown in the options on iOS only:
  - `tapZones`: **Edge** (both side columns forward, bottom of the middle back), **Kindle** (top third Menu; below it the left third back, the rest forward), **L-Shape** (top band and left middle back, right middle and bottom band forward, centre Menu), **Right and Left** (left/right thirds, centre Menu; new settings start here, except vertical-reader defaults, which start on L-Shape), **Disabled** (every tap toggles the chrome). No "Default" (John, 2026-12-02: it was Right and Left); a saved "default" loads as Right and Left, or L-Shape in a vertical-reader series, which is what it did.
  - `tapZoneInvert`: **None**, **Horizontal** (swap left and right), **Vertical** (swap top and bottom), **Both**. Hidden when Tap Zones is Disabled. A choice that would change nothing is greyed out (John, 2026-12-02): Vertical and Both with Right and Left, Horizontal and Both with Edge (`TapZones.allows`); picking a layout drops a direction it can't mirror (`TapZones.limiting`), in the options and in Default Reader Settings.
  - Every layout's boundaries fall on thirds, so MangaCore's `TapZoneGrid` holds a layout as a 3 x 3 grid of Previous / Next / Menu. The paged reader mirrors it for a right-to-left book (Next sits on the side the pages move toward); the vertical reader always reads down and isn't mirrored. Invert mirrors on top. `ReaderTouch.tap` hit-tests taps against the grid and the zone overlay draws the same grid.
  - Zone overlay (`TapZoneOverlay`, as in Suwayomi): light see-through red (Previous), green (Next) and gray (Menu) areas, each labeled in dark text with a light halo, drawn under the bars, buttons and notices, for 2.5 s the first time a reader opens on the device (8 s under `-tapZoneOverlay` for UI tests) and whenever the zones change (layout, Invert, direction or mode); changed with the options open, it shows again when they close. While it shows, a tap on the page only puts it away (no turn, bars unchanged) and the bars' buttons still work: the overlay takes no touches and the reader lays a catcher over the page under the bars (`ReaderSession.tapZonesShowing`). UI tests see the first-open overlay only with `-tapZoneOverlay`; the demo reader takes `-readerTapZones` and `-readerTapZoneInvert`.
- Page Layout (`PageLayout`): Single Page is the default on iPhone and iPad (`PageLayout.platformDefault`; Apple TV keeps Two Pages). Two Pages shows two pages side by side in either orientation. Automatic (touch only, `PageLayout.options(touch:)`) shows one page upright and two when the device is turned. Per series, with its default in Default Reader Settings. Two Pages saved before this existed (it was the default and drew one page upright) becomes Single Page once on iPhone/iPad (`AppModel.adoptSinglePageDefault`); Apple TV data is untouched.
- The options open as a sheet on iPhone (medium / large detents) and a popover from the options button on iPad, built from the same rows as the tvOS menu (`ReaderMenu` sections), touch sized.
- Status bar and home indicator hide with the chrome (`.statusBarHidden`, `.persistentSystemOverlays(.hidden)`).
- Idle timer stays off while the reader is open (already done for auto-scroll).
- Play / auto-advance stays (Play button in the chrome) for the vertical auto-scroll and the paged page timer.

### As built (step 2)

- Rules live in MangaCore `ReaderTouch` (unit tested): `tap(_:zones:mode:direction:zoomed:)`, `swipeTurn`, zoom clamp (1x to 4x), double-tap target, `effectiveLayout` (only the Automatic layout follows the window: one page upright, two side by side when wide; Single Page and Two Pages are drawn as set; the saved layout is untouched, `ReaderSession.layoutSettings`).
- `ReaderSettings.tapZones` (`TapZones`) and `tapZoneInvert` (`TapZoneInvert`), saved per series with rows in Default Reader Settings (iOS only) and in the reader options (`ReaderMenuOptions.items(for:touch:)`). Snapshots `appstate-v1-2026-11-27-tapzones.json` and `appstate-v1-2026-11-29-tapzone-layouts.json`. Values from older builds map on decode: `edges` → Default, `leftHanded` → Edge, `off` → Disabled.
- While zoomed, side taps only toggle the chrome. Double-tap zooms only where a single tap doesn't turn (`ReaderTouch.doubleTapZooms`: the grid's Menu cells, anywhere while zoomed, everywhere with Tap Zones disabled), so side taps that turn act at once instead of waiting out the double-tap interval (John, 2026-11-29).
- Double Tap to Zoom (`ReaderSettings.doubleTapZoom`, `DoubleTapZoom`; John, 2026-11-30: double tap got in the way of flipping pages quickly): **Off**, **Center Only** (default, the rule above), **Everywhere**. Per series with its default in Default Reader Settings; paged reader only. `ReaderTouch.doubleTapCells(for:zoomed:)` says which cells of the tap-zone grid carry the double-tap gesture: none when Off (every tap acts at once, the middle too), all nine when Everywhere (as in Mihon; taps that turn wait out the double-tap interval). Pinch always zooms. Zoom Level (`zoomScale`: 1.5x, 2x, 3x; "Click to Zoom" on Apple TV) is how far a double tap zooms and is hidden when Double Tap to Zoom is Off. Snapshot `appstate-v1-2026-11-30-double-tap-zoom.json`; demo flag `-readerDoubleTap off|center|everywhere`.
- Default Reader Settings opens four pages (John, 2026-12-21): **All Readers** (what manga and PDFs share: Taps and Zoom, Direction Arrow, Chapter Progress Bar, Orientation, Japanese Look Up, Annotations, Preloading), **Manga** and **PDF** (Reading, Pages, Display, Vertical Scroll, Picture; `PageDefaultsPage`) and **Books**. Which settings are a page's own is `ReaderSettings.withPages(of:)`. On those pages iPhone and iPad keep this order (the reader options use the first screen and groups in the next point; MangaCore `ReaderMenuSection`, `ReaderMenuOptions.touchSections(for:)`): **Reading** (Reading Mode, Direction), **Pages** (Page Layout, Cover on Its Own Page, Split Wide Pages, Page Timer), **Display** (Page Fit, Crop Borders, Background, Direction Arrow, Orientation), **Taps and Zoom** (Tap Zones, Invert Tap Zones, Slide for Brightness, Look Up, Double Tap to Zoom, Zoom Level; in Default Reader Settings Look Up has its own **Japanese Look Up** group right after, with its language, hold, voice and dictionary rows, then **Annotations** on iPad), **Vertical Scroll** (Column Width, Auto-Scroll in the reader; Column Width, Scroll per Tap in Default Reader Settings), then **Picture**. A row that depends on another comes right after it, rows that can't affect what's on screen are left out, and an empty group is dropped. A new touch setting goes in the group it belongs to, never at the end of the list. Apple TV's rows come from `ReaderMenuOptions.items(for:)`.
- Reader options, first screen and groups (John, 2026-12-04; `ReaderMenuOptions.plan`, the same on Apple TV): the everyday rows are always on the first screen (Reading Mode, Page Layout, Direction, Cover on Its Own Page, Page Fit; vertical reader: Reading Mode, Column Width, Auto-Scroll; Apple TV adds Brightness). Page Display, Taps and Zoom (Zoom on Apple TV), Annotations and Picture are title rows that open in place and stay as they were left on that device (`ReaderMenuGroups`, a device preference, not synced). A new reader setting goes into its group, not onto the first screen. UI tests start with every group open; `-readerMenuGroups` starts them closed. Default Reader Settings keeps its full grouped page (`touchSections`).
- A group in the reader options whose values this series changed says "This Series" on its title row, before the chevron (`ReaderMenuItem.differs(_:from:)`, compared with the series' library default); Picture and Annotations too. Reset to Default clears it; the tutorial never shows it.
- A turned page shows on the turn's first frame when it was preloaded (`PageImageView` starts from the image cache; with Crop Borders only once the page's margins are known).
- Swiping draws the neighbouring spread (or the chapter card) beside the current one (`ReaderNavigator.neighbor(toward:)`). A swipe that turns slides it the rest of the way in, then turns with no animation, so nothing snaps back; a short swipe slides back. Reduce Motion turns at once.
- Screen brightness (John, 2026-11-29): iPhone and iPad have no Brightness row in the reader options or Default Reader Settings (`ReaderMenuOptions.pictureItems(for:brightness:)`); Apple TV keeps it. In the paged reader a one-finger drag is given one job when it starts (`ReaderTouch.pagedDrag`): pan when the spread is bigger than the screen, brightness when it starts more up-and-down than sideways on a side edge (the left or right quarter of the width, `ReaderTouch.brightnessEdge`), otherwise a page turn (ties turn) or, in the middle, a swipe down to close (John, 2026-12-01: both gestures, split by where the finger lands). It keeps that job until the finger lifts, so a turn that wanders never changes the brightness, and a slide never turns or closes. Taps, long-press, pinch and the bars are separate gestures. Sliding 60 % of the screen's height covers the whole range (`ReaderTouch.brightness`). `ReaderScreenBrightness` (App/Sources-iOS/ReaderBrightness.swift) sets the screen (`UIScreen.brightness`) and `ReaderBrightnessIndicator` shows the level for a moment.
  - `ReaderSettings.brightnessSlide` (Slide for Brightness) turns the slide on or off (John, 2026-11-29); off by default since John's call on 2026-12-06, and settings saved with it on keep it on (a missing value reads as off): a toggle in the paged reader's options and the book reader's options (Color group, after Dim Pictures on Dark; the book reader runs the same edge rule on its swipe down to close, `readerSwipeDownToClose(brightness:)`), saved per series, with the default under Default Reader Settings > Touch. Off, an up-and-down drag does nothing. Snapshot `appstate-v1-2026-11-29-brightness-slide.json`. UI tests: `-readerBrightnessSlide 1` turns it on.
  - The level belongs to the reader: closing the reader, or sending the app to the background, puts back the level from before the first slide; returning to the open reader applies the reader's level again. A level changed another way meanwhile (Control Center, auto-brightness) is kept. Nothing is saved, so the next book opens at the system's level.
  - The saved picture brightness (`PictureSettings.brightness`) stays in the data for Apple TV and for sync, but doesn't apply on iPhone or iPad (`PictureSettings.onThisDevice`), so a value from an older build can't keep dimming pages with no row to change it. Reset Picture there leaves it alone.
  - The simulator has no backlight; a stored level stands in so UI tests can follow it (`-readerBrightnessSeconds N` keeps the pill up).
- Reader Pages view (iOS): `ReaderPagePanel`, a glass panel that slides up above the page bar, as tall as its content, holding `ReaderPageStrip`: one horizontally scrolling row of thumbnails in screen order (`PageScrubber.screenOrder`, page 1 on the right for right-to-left), each its page's shape (`PageScrubber.thumbnailWidth`, 150 pt tall on iPhone, 190 on iPad, 96 on a sideways iPhone) with its number until the picture loads, opened centered on the current page, bookmarked pages marked, and a "Bookmarked (n)" chip in the header (only when the chapter has bookmarks) that filters to them (John, 2026-11-30: a strip, not a grid). The bar's Pages button toggles it, a drag down on its top edge closes it, and so does a tap anywhere outside it (`TapOutsideToClose`); the X still closes the reader.
- Slide-up sheets (iOS, `App/Sources-iOS/SlideUpSheet.swift`): every sheet and panel closes on a tap outside it, and that tap does nothing else. System sheets use `.slideUpSheet()` (half height, grabber, background interaction off so the dimming layer takes the tap); app-drawn panels put `TapOutsideToClose` behind them; Look Up keeps bubbles tappable and closes on any other page tap (`ReaderView.handleTap`). `tools/check_sheets.py` (CI) fails `presentationDetents` or an enabled background interaction without it. The top bar's title opens a popover with the full series title and chapter.
- Series page (iOS): the title and each author name (links in the meta line) open a choice of Search in App (`SeriesQueryView`, `.search`: every server's results on top of the series page, so Back returns to it, as on Apple TV) or Search the Web (a Google search in the browser). Genres and tags are capsules on one line beside the cover (`TagChips`: as many as fit, three at most, then "+N" that wraps in the rest with "Less"); a tag opens every series with it on that server (`SeriesQueryView`, MangaCore `GenreSearch`: the library genre filter across every library, or a text search where the server can't filter). The synopsis shows two and a half lines, the half line fading under a down arrow in the tint at its centre; a tap anywhere on it opens the whole text in place (the lines already shown don't move) and the arrow turns up under the last line (`ExpandableText`; John, 2026-12-14). The heart and the "…" menu are in the top bar; Continue and the round download button share a line under the cover. The meta line wraps only after a dot (`MetaLine`) and carries "(42%)" after the read count when Show Percentage Read is on. tvOS keeps plain text.
- Annotations (docs/ANNOTATIONS.md): the page reader's options have an Annotations group between the reading rows and Picture with Show Annotations, Layers (pushes `ReaderLayersPage` in the options' `NavigationStack`) and, on iPad only, Apple Pencil Draws (`ReaderSettings.pencilDraws`, per series with its default in Default Reader Settings > All Readers > Annotations). Not in webtoon, the tutorial or the book reader.
- Look Up (Japanese word lookup, docs/LOOKUP.md): `ReaderSettings.lookUp`, per series with its default in Default Reader Settings > All Readers > Japanese Look Up, the last row of the reader options on iOS (`ReaderMenuItem.lookUp`). Bubbles take their own taps; the double-tap zoom layer leaves them out (`LookupBubbleFramesKey`).
- Books use the profile's default Tap Zones and Invert, read left to right (books have no per-series reader settings). Book pages use touch geometry (`BookPageGeometry.touch`: half the TV text size, width-based margins, two columns only when each is 400 pt or wider, docs/BOOKS-AND-PDF.md).
- The vertical reader scrolls with a finger (its pan recognizer takes direct touches on iOS, gain 1); side taps scroll `webtoonScrollStep` of a screen.
- Choices on iOS (reader options and every `SettingsPicker`) are `MenuValueRow`s: name on the left, value and an up/down chevron on the right, opening the system pop-up menu with a checkmark, like iOS Settings. The TV's slide-in choices panel (`PanelChoiceList` on `.choicePanel`, `SettingsChoicesPanel`) is tvOS only.
- Options: the same `ReaderMenu` / `BookReaderMenu` panels in a popover from the chrome's options button, a sheet (medium / large) on iPhone. No Done button: drag the sheet down or tap outside the sheet or popover to close.
- Polish (after step 6): a hold on text for Look Up (`ReaderPageMenu`; no hold to bookmark since 2026-12-02); Share Page (system share sheet with the page image) is the reader options header's share button (`ReaderShareButton`, 2026-11-30); `ReaderSettings.orientationLock` (Follow Device / Portrait / Landscape, per series with its default in Default Reader Settings, snapshot `appstate-v1-2026-11-27-orientation`; iPhone only, since an iPad app that supports Split View can't lock its orientation; `OrientationGate` + the app delegate); the vertical reader's column fills a portrait window (`ReaderTouch.effectiveWebtoonWidth`, Column Width applies in landscape).
- iPad: servers open from the Library tab, the same as iPhone (one server opens its library directly). The page slider shows a thumbnail of the page under the finger while it moves.
- Not yet: pinch in the book reader.

## 4. Layout

- Poster grids use `GridItem(.adaptive(minimum:))` with a minimum from the token (`Grid.posterWidth`: 110 pt iPhone, 150 pt iPad, 217 tvOS) so the column count follows the window, including Split View and Stage Manager resizing.
- Home rows: horizontal scroll rows of posters, as on tvOS, with smaller posters and the row title as a button to the full list.
- Series page: compact width stacks cover over details; regular width puts the cover on the leading side and the chapter list on the trailing side.
- Settings: inset-grouped `Form`, standard iOS rows (`LabeledContent`, `Picker` with `.menu` / `.navigationLink` styles). `SettingsPicker` on iOS is a system `Picker` in navigation-link style.
- Dynamic Type: every text uses text styles already (lint `check_design_tokens.py`); layouts must survive the accessibility sizes (rows wrap, grids drop columns).

### As built (step 3)

- Poster sizes per device: `GridDensity.points` / `spacingPoints` (iPhone 80 / 100 / 150, iPad 120 / 150 / 190; tvOS unchanged). `PosterMetrics` and `Grid.posterWidth` follow them.
- Browse tabs get side margins (`screenMargins()`, see below) and a browse bar (`browseBar(_:actions:)`, 2026-11-29): the title at the leading edge of the bar row (inline-large), the screen's actions as icons on the same row, no large-title band (the first poster moved from 142 to 90 pt under the status bar on Home). A server's library shows its name in the bar with Random, Sort & View and "…" (reading lists, collections, Choose Libraries); the category chips are alone below. The Settings root has the same browse bar title (2026-12-02: its system large title sat on a second row, about 50 pt below Home, Library and Collection); every page pushed from it (and Customize Home) has a small inline title that never grows on scroll (`SettingsTitleMode`, 2026-12-01: `.large` on a page pushed from an inline root opened small and jumped as you scrolled). Add Server's Server Type picker is its section's only row and has no card behind it (`settingsSegmentedRow(ownSection: true)`), like on Apple TV.
- Sort & View on iPhone and iPad is a half-height sheet (`LibraryOptionsSheet`) with Filter, Sort and Display tabs over the live grid; tvOS has a drawer (`LibraryOptionsDrawer`). Random is a sort (`LibrarySort.random`, `RandomOrder`): the category is loaded in title order and shuffled with a seed, so the order holds while scrolling; the shuffle button or picking Random again reshuffles. List (`GridDensity.list`, `SeriesList`) can be picked per library and with See All's grid/list switch on a Home row; the profile's Poster Size (Customize Home) is only Normal or Large since 2026-12-08, and a saved List reads as Normal with a List See All. Every library starts in Grid (John, 2026-12-01): a profile layout saved before then ("gridDensity", including the old Small size) reads as Grid unless it was Large Grid; one picked since is saved as "posterLayout".
- Series page: compact width puts a 120 pt cover beside the title with the tags under it, then Continue (a 44 pt capsule taking the line) with the round download button beside it, then the three-line description; Favorite and "…" sit in the top bar (John, 2026-12-04), and the chapter order is an up/down arrow on the Chapters line that flips the order at a tap, newest first unless Customize Home > Series Pages > Chapter Order says Oldest First (John, 2026-12-14). Chapter rows put the date and pages under the title. Regular width keeps the same order beside a 220 pt cover; an iPhone in landscape puts it all beside the 120 pt cover, so the description clears the tab bar.
- A–Z jump bar: a narrow iOS-style index.
- Favorites and Bookmarks are sections of the Collection tab on every device (docs/COLLECTION.md), never tabs of their own.
- `platformValue(tv:touch:)` for one-off spacings; the tvOS numbers are the old ones.
- Servers are listed on the Library tab, the same as iPhone (polish, see §3 "As built").

### As built (margins and rows, 2026-11-28)

- One side margin for every screen (DESIGN_GUIDE §2 "iPhone and iPad layout"): `Layout.contentMargin(width:sizeClass:)` lines content up with the large title and the form cards (16 pt below 414 pt compact width, 20 pt on wider windows and iPad), from the window width and size class, not the idiom. `screenMargins()` replaced `browseMargins()`; Library no longer added it twice for a single server, and the collection, reading list and profile picker screens, which had no margin, now have it.
- Wide windows: forms (`readableFormColumn()`) and the Library server list (`readableScrollColumn()`) start under the large title and are at most 700 pt wide, the spare width on the trailing side (not centered, so the title and the form line up); the series page's text column stops at `Size.readableText`. Poster grids keep the full width.
- iPad mini (744 × 1133 pt) is regular width: iPad poster sizes and the regular series layout; its forms are just over the readable column, so they keep the plain 20 pt margins.
- Rows: Library servers, a reading list, chapters and Bookmarks are inset-grouped cards (`RowCard`, `cardRow`) with separators, primary row text and chevrons instead of accent-tinted rows floating on the page.
- A server's library and category strip is capsule chips (`chipStyle`) instead of plain blue text; the A–Z index sits over the trailing margin.
- "Who's reading?" uses hand-held tile sizes (96 pt avatars) instead of the TV's 220 pt.
- Edit Profile is an inset-grouped form on iPhone and iPad (name, avatar and color grids of 44 pt tiles, Add / Delete buttons); it used the TV's 88 pt tiles in six fixed columns, which ran past an iPhone's edge.
- iPad tab bar: five tabs (Home, Library, Collection, Settings, Search); Bookmarks is a Collection section, not a tab, because iOS 27 fit just four tabs plus Search in the top bar at 1,032 pt (iPad Pro 13" portrait) and 1,133 pt (iPad mini landscape) and hid Settings behind the overflow arrow. The top bar needs about 1,000 pt (`IOSTabMetrics.topBarMinWidth`); narrower regular-width windows get the bottom tab bar (the tab view sees a compact size class; screens keep the real one).
- Series page bookmarks are small cards (`cardButtonStyle()`) instead of accent-tinted text.
- Poster grids reach both margins (fixed columns, spare width shared as spacing, from PR #106); the collections grid puts each cover at the leading edge of its adaptive column (`PosterGridMetrics.cellAlignment`).

### As built (large iPads, 2026-11-30)

John tested on a 13-inch iPad (`LargeScreenLayoutUITests`, TESTING_GUIDE IOS-31):

- Welcome: `centeredFormColumn()` centers the 700 pt column (there is no title to line up with); on regular width the emblem is 96 pt instead of 72 and there is more room above it.
- Chapter rows (2026-12-01): no "…"; the long-press menu has every item, the download control holds the trailing target, smaller title (`.subheadline`) with 12 pt above and below. Before that: the "…" target was the row's trailing `RowCardMetrics.trailingTarget` (64 pt, 88 pt regular) at full row height, out to the card edge; the glyph didn't move. Reading-list entries' "…" got the same treatment, out through the card's padding, and on iPhone and iPad the entry row fills its card (it was capped at the 700 pt form column, which left the "…" mid-card on a 13-inch iPad).
- Sort & View sheet: the Filter / Sort / Display tabs (no Done: drag down or tap outside) are a header of the sheet's own under the grabber; the navigation bar is hidden on the sheet's root (pushed pages keep theirs).
- Reader Pages panel: the Bookmarked Pages Only toggle takes taps on its whole 44 pt square, not only the glyph.
- CI runs `LargeScreenLayoutUITests` and `WelcomeLayoutUITests` on an iPad Pro 13-inch and an iPad mini as well as the iPhone.

### As built (bar titles and sheet edge, 2026-11-30)

- Browse bar: a drawn title (a server's library, a results page) asks for its text's width, capped by `BrowseBarMetrics.titleRoom` (the bar's measured width minus the back button and the icons; beside the iPad top tab bar, the room to its leading side, at least 150 pt). Before, the toolbar gave the leading title next to no width, so "Demo Kavita" showed as "D…" on iPhone, iPad mini portrait and every pushed results page.
- Server library: the list buttons are bar icons on a regular-width window only when they fit beside the whole name (iPad mini portrait with "Demo Kavita"); a long name moves them into "…".
- Bar icons: one `BarActionGroup` item (44 pt targets, no gaps, one capsule) on every browse bar: iPhone 17 Pro 165 → 140 pt for three icons, iPad mini portrait 337 → 272 pt for six; the freed width goes to the title. It keeps 20 pt clear of the group (`BrowseBarMetrics.titleGap`; at 10 pt the toolbar moved the whole group into its own overflow menu) on open, after a push and pop, and after rotating.
- A–Z index (iPhone, iPad): touch and slide to scrub, with a selection haptic; 44 pt touch area; letters 12 pt wide, so a gap stays before the grid; jumps land on the first matching row in the List layout too. No scroll indicator beside the index (John, 2026-12-01).
- Sort & View sheet: on iOS 26 the header is a `safeAreaBar` over a soft top scroll edge (no background of its own); before iOS 26 a solid header that fades into the rows. No hard cut under the tabs.

### As built (step 4)

- `FilesBackupView` (App/Sources-iOS): Export Backup (`fileExporter`, a `.json` file named "ato。Reader Backup <date>", so Files, AirDrop and Mail open it without a custom type) and Restore from a Backup File (`fileImporter`). Same `MangaBackup` format as the Apple TV page.
- Server editor: no "Set Up from Your Phone" on iOS. Settings: no Remote and Controller page; the reader's controls tutorial isn't offered; remote hints and the Siri Remote legend are tvOS only.
- Text: "this Apple TV" reads "this iPhone" / "this iPad" (`Platform.deviceName`), a page that didn't load has a Try Again button (no tap-anywhere retry), empty Bookmarks and Search explain the touch way.
- The app follows the system's light or dark setting unless Settings > Display > Appearance says Light or Dark (DESIGN_GUIDE "Light and dark"). The reader stays dark-backed.
- Profiles: hidden unless Settings → Advanced → Shared Device is on (`SharedDevice`, `AppModel.showsProfiles`); with it on, in-app profiles with `SingleUserDevice` (from step 1) and "Who's reading?" only with several profiles. Content Filters (age limit, libraries, genres, tags) work the same either way: the levels are one set for the device, and the age limit belongs to the profile that's open. UI tests that use profiles on iPhone/iPad seed two profiles (which turns it on) or pass `-sharedDevice`.

### Selecting several (2026-12-14)

John asked to pick many series or chapters at once and act on them together. iPhone and iPad only; Apple TV has no Select.

- Where: a server's library (grid and List layouts) selects series; a series page (rows and the chapter grid) selects chapters. Home, Collection and Search offer no Select.
- Starting: the long-press menu's first item is Select, in a section of its own (`SelectMenuItem`). It picks that item and turns selecting on. There is no Select button in the top bar.
- While selecting (`SelectionSession`, App/Sources/Shared/Selection/MultiSelect.swift): a tap picks or unpicks instead of opening; the item's own menu and swipe actions are off. A cover's top-left mark (the favorite heart) gives way to a checkbox (`SelectionCheckbox`) and a picked cover gets a ring in the tint; a chapter row's read mark gives way to the checkbox and the row takes the selection color. VoiceOver reads each item as Selected or Not Selected under its usual identifier.
- Slide to select (`SlideSelectRecognizer`, App/Sources-iOS): a finger that starts on an item and moves sideways picks every item from there to the one under it, in the page's order, like Photos; a slide that starts on a picked item unpicks. Rows may also start on their checkbox and go up or down. A slide that starts by going up or down anywhere else scrolls.
- Top bar, as in Files and Mail: Select All (Deselect All once all are picked) leads in the back button's place, the title in the middle says how many are picked ("3 Selected"), and Done trails in place of the page's own buttons, each on its own. A picked cover's ring sits outside the long-press menu's view, so the closing menu never cuts it.
- Bottom: the tab bar (and on iPad the floating tab menu and On Deck) gives its place to an action bar, as in Photos and Files (`LibrarySelectionBar`, `ChapterSelectionBar`, App/Sources-iOS/MultiSelectBars.swift):
  - Library: Download (Next 5 Unread, Next 10 Unread, Unread Chapters, All Chapters, for each picked series), Favorite (Unfavorite when every picked series is one already, with Undo), Add to List (the profile's lists, and New List…), and More: Mark as Unread (asks first) and Delete Downloads (asks first, when any picked series has downloads).
  - Chapters: Download, and More: Mark as Read and Mark as Unread (with Undo, as one chapter's) and Delete Downloads (asks first, when any picked chapter is downloaded or queued).
- Every action ends the selection. So do Done, leaving the page and picking another library.
- `MultiSelectUITests` (TESTING_GUIDE IOS-80, IOS-81) checks it.

## 5. Files and local content

- **Open from Files** (phase 2, after the release build): CBZ / ZIP / PDF / EPUB picked with `fileImporter` or opened from the share sheet go into an on-device "On This iPhone" source, read with the existing `ZipArchive`, PDF and book readers. Not needed for the first device build.
- PDF pages render with PDFKit on iOS (CoreGraphics on tvOS stays the TODO in BOOKS-AND-PDF.md).

## 6. Signing and getting it on a device

| Route | Needs | Limits |
| --- | --- | --- |
| Xcode / `devicectl` install with the free Personal Team | Apple ID signed in to Xcode, the device plugged in once (then Wi-Fi), Developer Mode on the device | Profile expires after **7 days** (re-install from the Mac to renew), at most 3 apps per device, no iCloud / App Groups / push. Fine for testing. |
| TestFlight | Paid Apple Developer Program membership | 90-day builds, up to 10,000 testers, needed before the App Store. |
| Ad-hoc .ipa | Paid membership (device UDIDs in a profile) | |

The first test build uses the Personal Team route: the maintainer's Mac builds the `MangaReaderiOS` scheme with `DEVELOPMENT_TEAM` set to the Personal Team and `-allowProvisioningUpdates`, and installs with `xcrun devicectl device install app`. Steps in [IOS_DEVICE.md](IOS_DEVICE.md).

## 7. Tests

- MangaCore: unchanged, runs on macOS; iOS-only logic (tap zones, spread orientation rule) goes in MangaCore with `swift test` coverage.
- `MangaReaderiOSUITests`: an iPhone smoke set and an iPad smoke set (launch, tabs, server editor with demo servers, open the demo reader, tap zones turn pages, pinch zoom, chrome toggle, rotation). Same `-uiTesting`, `-readerDemo`, `-demoServers` flags as tvOS.
- CI: a `ios` job builds the iOS app for the simulator on every PR (build only, a few minutes) and runs the iOS smoke UI tests on main / nightly. The tvOS jobs don't change.
- TESTING_GUIDE.md gets section 3.12 "iPhone and iPad" with check IDs `IOS-xx` and device rows for L5.

## 8. Order of work (PRs)

1. **iOS foundation**: this doc, the iOS target and scheme, platform shims, per-platform tokens, iOS root navigation, everything compiling and launching on iPhone and iPad simulators; tvOS unchanged. CI builds iOS.
2. **Touch reader**: tap zones, swipe, pinch and double-tap zoom, chrome with slider, options sheet/popover, orientation-aware spreads, keyboard shortcuts.
3. **iPhone and iPad layouts**: adaptive grids, series page, Home rows, settings on iOS, Split View.
4. **iOS system pieces**: Files backup export/import, hide phone setup, profiles on iOS, light/dark.
5. **iOS UI tests + TESTING_GUIDE section, simulator pass on iPhone and iPad.**
6. **Device build**: IOS_DEVICE.md, a signed build installed on the maintainer's iPhone.
7. Later: Open from Files source, PDFKit pages, App Store assets (only after "release ready").

## 9. Status

| Step | State |
| --- | --- |
| 1 Foundation | built; iPhone + iPad smoke tests pass on simulators |
| 2 Touch reader | built; iPhone + iPad touch UI tests pass on simulators |
| 3 Layouts | built; browse screens, series page and library grid checked on iPhone and iPad simulators |
| 4 System pieces | built; Files backup, no phone setup, system light/dark, iOS wording |
| 5 Tests | |
| 6 Device build | |
