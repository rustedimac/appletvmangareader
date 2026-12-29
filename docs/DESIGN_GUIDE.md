# Design guide

How screens in this app (Ato Reader) should look and behave, starting from
Apple TV. The look is our own design language (§9, "Look: the Ato design
language"): the Panel icon set and the App Color System. Apple's
[tvOS Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/designing-for-tvos)
are the floor for sizes, focus, safe areas and accessibility, and this guide
turns them into concrete numbers for this app. The numbers live in code in
`App/Sources/Shared/Design/DesignTokens.swift`; use the tokens instead of typing
numbers into views. When a screen needs a value the tokens don't have, add a
token here and in code rather than a one-off number.

All sizes are points on the 1920 × 1080 tvOS canvas (Apple TV 4K renders them
at 2×).

## 1. Principles

1. **Readable from the couch.** People sit 8+ feet away. Body text is 29 pt and
   nothing is smaller than 23 pt (HIG minimum).
2. **Room to breathe, but no runways.** Things shouldn't touch, and they
   shouldn't stretch across the whole TV either. A settings row that runs
   1,800 pt wide with its label at one end and its value at the other is as
   hard to read as one that's crammed.
3. **Let focus do the talking.** Keep the system focus engine (lift, scale,
   parallax); our look goes on top of it (see "Focus" in §9). Leave room
   around every focusable item for it to grow about 10 % without covering
   its neighbours.
4. **System behaviour first, our look on top.** `Form`, `List`, `Picker`,
   `Toggle`, `TextField`, `Button` and `TabView` already handle focus,
   VoiceOver, Dynamic Type, gestures and the remote. Build on them and style
   them with our icons, colours and shapes; don't rebuild their behaviour.

## 2. Safe area and margins

| Token | Value | Source |
| --- | --- | --- |
| `Layout.safeTop` / `safeBottom` | 60 | HIG: inset primary content 60 pt top and bottom |
| `Layout.safeSide` | 80 | HIG: 80 pt from the sides |
| Tab bar | 68 tall, top edge 46 from the screen top | HIG (fixed by the system) |

Tab bar items are titles only (`.tabItem { Text("Home") }`) because of
width: an icon beside each title makes the six tabs wider than the bar,
which then scrolls sideways and cuts off Settings.
`TabBarVisibilityUITests.testAllTabsFitInTheBar` checks that every tab fits;
adding a seventh tab needs that test to pass too.

SwiftUI already applies these insets. **Don't add your own 80 pt padding on top
of the safe area** (that doubles it to 160). Only use `Layout.safeSide` for
views that call `.ignoresSafeArea()`, such as the reader and the reader menu
drawer.

Full-bleed things (reader pages, backdrops) may ignore the safe area. Text and
focusable controls never do.

### iPhone and iPad layout

One margin rule for every iPhone and iPad screen, in
`App/Sources/Shared/Design/ScreenLayout.swift`. tvOS keeps the safe area
above: every modifier below does nothing there.

**Side margin.** Content starts where the cards of an inset-grouped form
start, and the screen's title starts on the same line:
`Layout.contentMargin(width:sizeClass:sideSafeArea:)` from the safe area's
edge, 16 pt in compact windows narrower than 414 pt (iPhone SE to iPhone
Pro) and 20 pt in wider ones (Plus and Pro Max phones) and in regular width
(iPad, Split View, Stage Manager). It follows the window's width and size
class, so an iPad in a narrow Split View gets the iPhone margin. One
exception follows the device: an iPhone in landscape beside the Dynamic
Island or notch is as far from the side safe area as system forms are: 8 pt
on iOS 27 (70 pt from the window edge on an iPhone 17 Pro), 16 pt on iOS 26
(78 pt); before iOS 26 system forms keep 20 pt there, and so does content. An
iPhone SE in landscape has no side safe area and keeps 20 pt.

Every main tab has its name in the bar row, drawn by `browseBar` (Home has
the ato。 mark there, and Collection on iPad its sections instead); no tab
hides its bar (John 2026-12-20: every tab has a header title or none does).

`browseBar` draws a tab root's title on the content line
(`Layout.contentLine(in:)`: the leading edge and safe-area inset of the
navigation bar it sits in, plus this margin, so a form sheet on iPad uses
the sheet's line), in portrait and landscape. It reads where the bar put the title
from UIKit and moves it there with an offset (never padding, which changes
the item's width and makes the bar move it again). The system's own bar
title doesn't follow the content: it sits 38 pt from the window edge in
every iPhone landscape and 10 pt on an iPad mini in portrait. Never place
a title or content with a
literal number to line them up; both come from this rule.

| Screen | Modifier |
| --- | --- |
| Browse screens, the Library's server cards, poster grids, series page, collections, profile picker | `screenMargins()`: safe-area padding, so shelves and chip strips still scroll to the window edge. No vertical scroll indicator (UIKit would inset it by the margin, over the posters) |
| `Form` (Settings and its pages via `SettingsPage`, Customize Home, Back Up and Restore) | `iPadReadingFormColumn()`: on iPhone and compact iPad windows `readableFormColumn()`, whose cards always start at the system inset, under the title, at most `Size.formColumn` (700 pt) wide with the spare width on the trailing side; on iPad the shell's centered reading column (below), with the title on the column's edge. Content margins, so the scroll indicator stays at the window edge Settings' root has its title in the bar row like every tab, and every page pushed from it has the small title in the bar beside Back (John 2026-12-08). |
| A `Form` with no navigation title to line up with (the first-run Welcome) | `centeredFormColumn()`: the same 700 pt column, centered with equal space on both sides once the window is wide enough (13-inch iPad, iPad mini landscape); narrower windows keep the plain insets. A leading column there left a third of a 13-inch iPad empty (John, 2026-11-29) |
| The series page (iPhone and iPad) | A plain `ScrollView` on `iPadReadingScrollColumn()`, never a system `List` (in one, iOS 27 adds Ask Siri to every long-press menu and lifts the whole cell, so a chapter grid shrank; John 2026-12-20): chapter rows on the page margin with `cardRow` separators and no card (on iPad the reading column keeps them at most 700 pt), their full swipe to mark read from `rowSwipe` |

The A–Z index is an overlay in the trailing margin, like the system section
index, so a grid keeps equal margins on both sides. Its letters are a 12 pt tinted
column at the screen edge, leaving a gap before the grid; its touch area is
44 pt wide, reaching into the content's edge. Touch it and slide: the grid
or list jumps to each letter as the finger reaches it, with a selection
haptic, and a letter with no titles lands on the next one ("#" holds digits,
symbols and non-Latin titles). No scroll indicator beside the index (John
2026-12-01: the index is the way to move through the library). Poster grids
(`PosterGridMetrics.fit`) fit as many columns as the poster size allows and,
on iPhone and iPad, grow the posters to share the spare width, so the gap
stays the `GridDensity` spacing (12 pt, Large 16 pt) and the first and last
columns sit on the margins. Never put the spare width in the gaps: two Large
posters on a 402 pt iPhone got a 70 pt gap beside 16 pt margins (John,
2026-11-30). Apple TV keeps the HIG poster width and spreads the spare width
as spacing. Numbers only the TV layout has go through `tvPadding(_:_:)`.
`check_design_tokens.py` rule `screen-margin` fails a literal side padding
(`.padding(.horizontal, 20)`), `safeAreaPadding` or `contentMargins` in
screen code; padding inside a small control (a badge) ends with
`// margin-ok: <reason>`. The reader's own chrome (App/Sources/Reader) isn't
checked.

**Rows.** Settings stay in a `Form` (inset-grouped cards, the system's
look). Every other list of rows on iPhone and iPad (chapters, history,
bookmarks, lists, the series list, the word list)
sits straight on the page like Apple Music's track lists (John,
2026-12-20): no card, the row text on the page margin, a thin separator
between rows that starts at the row text and runs to the margin.

- Use `RowCard` (short lists), `cardRow(last:)` (long lazy lists),
  `RowCardHeader` for the header above a list. In a `List`, clear row
  backgrounds and `listSectionMargins(.horizontal, 0)` (the series page).
  `groupedPageBackground()` is only for pages of cards (stat tiles).
- Rows aren't tinted wholesale. A row that opens something has a primary
  title, a secondary subtitle, an accent-tinted icon in the `Size.icon`
  column and a trailing chevron (`rowChevron()`; forms draw their own). Row
  buttons use `listRowButtonStyle()`: primary label, full width, 44 pt tall.
- A row with a title over a detail line pads its text above and below so
  it sits centered between the separators: `RowCardMetrics.verticalInset`
  (8 pt) for the series list and reading lists; chapter rows use
  12 pt. Never none: chapter rows had no padding and their titles touched
  the line above (John, 2026-11-30).
- A collapsible section (the series page's Bookmarks on iPhone and iPad)
  keeps the section header's look on the row text line, with the count
  when collapsed and a chevron after the text (right when collapsed, down
  when open). The whole header is the button, 44 pt tall, reaching into the
  space around the text so the page's gaps don't change. Its default lives
  in Settings with a per-series choice and a reset, like every per-series
  setting.
  Only buttons that act (Start Reading, Add Another Address) use the accent
  color, on their label. Destructive actions are red (`role: .destructive`).
- Never give something that isn't a button a button's look. Information
  (counts, a server's type, descriptions, status text, read-only values) has
  no tint, no chevron, no capsule or bordered look and no press highlight;
  only real buttons, links and navigation rows look tappable. Put it in a
  plain `Text` / `LabeledContent`, not in a `Button`, a `RowCard` row style
  or a chip.
- Rule `row-list` fails `.listStyle(.plain)` and a hand-drawn
  `chevron.right` outside Shared/Design (`// row-ok: <reason>`, e.g. TV-only
  code).

Small tappable cards in a horizontal strip (a series page's bookmarks) use
`cardButtonStyle()`: primary label on the card color.

A card that isn't rows (a Stats tile, a card of bars) uses
`cardBackground()`: the same card color as the row cards on its page, so
every card on a page is one grey. Never a tint of the text color
(`Color.primary.opacity(…)`) behind a card on iPhone and iPad: on Dark's
black page 8 % comes out darker than the card color and is hard to tell
from the page on a dimmed screen (John, 2026-12-14). Apple TV has no card
color and keeps that tint.

**Tab bar.** Five tabs everywhere: Home, Library, Collection, Settings and
Search (Apple TV: Home, Library, Collection, Search, Settings). Collection
holds Favorites, Bookmarks and more as sections (tabs at the content's
leading edge on Apple TV, a section button in the bar on iPhone,
docs/COLLECTION.md). Never a sixth tab: as one, iOS 27 hid
Settings behind the iPad top bar's overflow arrow at 1,032-1,133 pt. iPad in
a regular-width window (every iPad size and orientation) has no system tab
bar, no top tab bar and no sidebar: the tabs are a floating glass menu in
the bottom trailing corner (`IPadTabMenu`, John 2026-12-01), in one row (a
stacked column was tried and dropped 2026-12-03), and every page leaves
room at its end (`IPadTabMenuMetrics.clearance`: the menu, its edge gap and
24 pt of air; the screen margin rules add it inside each scroll view, and
sheets opt out with `outsideTabMenu()`) so its end scrolls clearly above it. Tab roots draw their own title in the bar row, as on iPhone, and
Collection centers its sections in that bar. iPhone and compact iPad
windows (Split View, Slide Over) keep the system bottom tab bar.

**The iPad shell.** iPad in a regular-width window (every iPad size and
orientation, not Split View or Slide Over) has its own numbers, in one place:
`IPadShell` (App/Sources-iOS/IPadShell.swift), with the arithmetic in
MangaCore `IPadShellLayout` (unit-tested in `IPadShellLayoutTests`).

| What | Rule |
| --- | --- |
| Reading column | `iPadReadingFormColumn()` (a `Form`) and `iPadReadingScrollColumn()` (any other scroll view) center a column of `IPadShell.columnWidth(available:)`: 700 pt, never less than 40 pt from each side, so 664 pt on an iPad mini in portrait (744 pt) and 700 pt on every larger iPad. Used by Settings and its pages, Customize Home, Back Up and Restore, Collection and the pages Stats opens, Search (its field too, moved by the navigation bar's margins) and the series page. Only on a page as wide as its window: a sheet keeps its own insets. On iPhone and compact iPad windows they are `readableFormColumn()` and `screenMargins()` (or the form's column, `elsewhere: .readableColumn`) |
| Title on the column | A page on the column sets `onIPadReadingColumn()` outside its `browseBar`, and its bar title moves onto the column's edge (`Layout.contentLine(in:onReadingColumn:)`). A screen with its sections in the bar (Collection) draws no title on iPad: the sections and the menu's highlighted tab name it |
| Reader bars | The page bar, the top bar and Return to page are centered on the same column (`ReaderBarSideInset`); a large canvas keeps its 820 pt bars |
| Grids and shelves | The 20 pt content margins (`screenMargins()`) |
| Page-end room | `IPadShell.pageEndRoom` (108 pt, `IPadTabMenuMetrics.clearance`), added inside every scroll view by the margin rules. A page adds no bottom padding of its own on top (Home's 60 pt is iPhone only) |
| Shelf peek | A sideways shelf (`SeriesShelf`: Home's rows, and shelves on Search and Collection) ends in half a poster at the window's trailing edge: `IPadShell.shelfFit(available:spacing:)` picks the count of whole posters whose width is closest to 148 pt (the picked Large size, or the large-canvas size, on those), then the width that leaves half a poster. A large canvas keeps its default posters at least 175 pt (`IPadShell.largeCanvasMinPoster`), the peek a little under half. A peek under 40 pt (`IPadShellLayout.minPeek`) reads as a clipped poster |

**Browse bar.** Every browse screen (Home, Library, a server's library,
Collection, Search) uses `browseBar(_:actions:)`: the title bold
as the leading item of the bar row itself, right under the status bar, and
the screen's actions as icon buttons on the same row, trailing. A tab
root's title is the large title font, moved onto the content line (see Side
margin); a pushed page's is the `.title3` font next to the back button, as
wide as its text up to a cap (the room the back button and
the icons leave) and truncated with "…" past it, so
it never shrinks to "D…". No large
title band, the same bar height on every tab, and the bar stays pinned
while scrolling. Actions: Home has Customize Home and, with more than one
profile, the profile avatar (switch profile); a
server's library has Sort and Filter & Display, then its reading
lists, collections, smart filters and Choose Libraries: each its own icon in
a regular-width window when they fit beside the
whole server name (iPad mini in portrait), in the "…" menu otherwise
(iPhone, Split View and a long name). That menu has Select and Refresh first and Server Settings
last (none for a guest). The icons are one tight group (`BarActionGroup`): 44 pt targets side
by side in one glass capsule, about 140 pt for three (the system's own group
was 165), on the same trailing margin. A drawn title (a server's library, a
pushed results page) asks for
its text's width, capped by the room the back button and icons leave it
(`BrowseBarMetrics.titleRoom`): the toolbar otherwise gave it next to no width and
"Demo Kavita" showed as "D…". A short name shows in full on every iPhone and
iPad; only a long one truncates with "…", and the icons never wrap or clip
(iPhone SE). Icon-only buttons keep their names for VoiceOver
and as a tooltip. Under the bar a server's library shows only its category
chips, left-justified: they start at the content margin, on the title's and
the grid's edge, even when they all fit, and scroll when they don't. Settings' root has the same bar title as every
other tab, at the same height (no large-title row under the bar), and pages
pushed from it have a small inline title. Pushed detail pages (a series)
keep the standard back button and inline title.

**Filter & Display sheet.** On iPhone and iPad a library's Filter &
Display is a sheet from the bar (`LibraryOptionsSheet`): half height first,
with the grid above still visible and changing live as options change (no
Save button), and two tabs in a segmented control: Filter and Display. Its
sort is the icon beside it ("Sort menus"). Each
tab's options start right under the tabs; under them, as a plain footnote
line above the Library Defaults row, one scope line says "Using Library
Defaults: …" or "<library> has its own …" with Reset to Default. It is
never a card of its own (at the top it sat on an island and pushed the
options down, John 2026-11-30) and never mixed in as a fake option row. The
filters are chips ("Filter chips"). tvOS keeps its Sort & View page.

**Filter chips.** A filter's choices (status, read progress, genres) on
iPhone and iPad are chips as wide as their words (`FilterChips`), so a whole
filter shows at once (John, 2026-12-24): in Filter & Display and in Library
Defaults. "Any" comes first and is picked while nothing else is. 38 pt tall,
44 pt to touch, 8 pt apart, on the page's ground and not in a card. A picked
chip looks like the Sort panel's picked row (`tintSoft`, `onTintSoft` text),
with a 1.5 pt ring in place of the tick and the bolder text, which would make
it wider and move the chips after it. Never the accent fill of the chips
below: those switch what a screen shows. A library with more than 12 genres
has 12 as chips (known genres before a server's tags), any others that are
picked, and an All Genres link with no card. Only filters are chips: a setting is a value
row, and a sort is the Sort panel's rows.

**List layout.** The Display tab's Layout is List, Grid or Large Grid
(`GridDensity`; the old Small poster size is the List). The list is rows in
a card (`SeriesList`): small cover, title, the poster caption line and the
unread count. Per library, and on a Home row's See All with the switch in
its top right corner. Customize Home's Poster Size is only Normal or Large
(John, 2026-12-08): Home's rows are always posters.

**Chips.** A strip that switches what a screen shows (a server's
libraries and categories; on tvOS with Sort & View and the list buttons
after them)
is a row of capsule chips (`chipStyle(selected:)`): the open one filled
with the accent color and white text, the others on the secondary fill with
primary text, 36 pt tall on screen and 44 pt to touch. Always chips, however
few there are, so the strip looks the same on every server. Horizontal
strips use `edgeToEdgeStrip()`: the strip scrolls from window edge to window
edge, its first item starts at the content margin and the last ones run off
the edge (that cut-off chip is the sign it scrolls), with no scroll
indicator. Tabs inside a panel (the reader menu) stay `SectionTabBar`.
On Apple TV the chips stay system buttons and the open one is tinted with
the accent; a tinted button keeps a white label when focus turns its platter
white, so the label draws black while focused (`CategoryButtonLabel`).
Any tinted focusable needs the same: never white text on the white focus
platter (`LibraryChipFocusUITests` measures it).

`ScreenMarginsUITests` (App/UITests-iOS) checks that content starts at the
title, in portrait and in landscape (where on an iPhone the title, the
content and the system form cards in Settings must share one line), that
nothing reaches past the window, and that forms on wide iPads stay in the
readable column. It runs on whichever simulator the iOS scheme is tested on;
run it on an iPhone SE, a Pro Max, an iPad mini and an iPad Pro after layout
changes.

### iPhone Duo (foldable)

Sizes come from the Xcode 27.2 iPhone Duo simulator profile, behaviour from
Apple's "Designing for iPhone Duo" HIG page.

| State | Size (pt) | Size classes | System bars | Fold |
| --- | --- | --- | --- | --- |
| Closed, upright | 466 × 678 | compact w, regular h | side edge | none |
| Closed, sideways | 678 × 466 | compact, compact | side edge | none |
| Open, tall | 669 × 951 | regular, regular | top and bottom | across, y 475.5 |
| Open, wide (flat or bent) | 951 × 669 | regular, regular | side edge | down the middle, x 475.5 |

- **Ask for the fold, never the device.** The Duo reports the phone idiom on
  both screens, and a big iPhone held sideways is regular width too, so
  neither tells the open screen apart. `FoldLine.current` (read once at the
  app's root from iOS 27.1's `.division` reserved region) does: nil on every
  other screen, otherwise whether the fold runs down the middle and whether
  the phone is bent. Half of Split View is a phone-size window with no fold:
  the system reports one along its edge, which doesn't count. The one exception is the floating tab menu, which stays
  iPad only.
- **The open screen uses the iPad's sizes:** poster widths in both ways of
  holding it, and held tall the iPad shell (reading column, shelves). The
  closed screen is an iPhone. The reader's Orientation setting isn't offered
  while it's open, as that screen ignores the lock.
- **Two pages meet at the fold** held wide, like a printed book
  (`SpreadFold`): each page fits its own half, no gap while the phone is
  flat, 24 pt between them while it's bent, and nothing drawn there. A page
  alone keeps to its half: the first page is a front page (the right half
  read left to right, the left half read right to left), any other opens its
  spread. A wide picture spans both halves. Single Page stays centred.
- **A swipe turns one page at the fold** held wide (`PageSwipe.leaf`): the
  page follows the finger over the fold and the new spread's page comes down
  on the other half, while the pages beside it stay still. A wide picture, a
  chapter card, pages wider than the screen and Reduce Motion keep the slide.
- **The vertical reader's column** held wide is half the screen, about as
  wide as the closed phone, until Column Width is changed. While the phone is
  bent the strip moves to the half without the bars, 20 pt clear of the bend.
- **The reader's controls keep to one half** held wide, flat or bent: both
  bars, their panels, Reader Options and notices, on the right half, or the
  left with Left-handed on (Settings > Default Reader Settings > All
  Readers > Touch, shown while the phone is open). Close and Options sit at that half's outer edge under the thumb,
  so the top bar runs the other way round on the right half and the page bar
  on the left (`MirroredRow`). Closed and held tall, the bars are as on every
  iPhone and iPad. `onFoldHalf` keeps a layer 20 pt clear of the fold while
  it's bent; the card of a chapter that didn't load moves to that half too.
- **Look Up covers the half the word isn't on** held wide, and the pages stay
  where they are.
- **Books** held wide show a column on each half, with the gap between them
  on the fold.
- **A series page held wide is two panes** that meet at the fold, 40 pt apart
  (`FoldLine.paneGap`): the cover, title, buttons and description on the left,
  bookmarks and chapters on the right, each scrolling by itself.
- **Settings held wide is two halves** (`SettingsPanes`): the rows on the left,
  the picked page on the right (Default Reader Settings until one is picked),
  as wide as each other, starting on one line, 40 pt apart at the fold. A
  page's own links open on the right. In one column the picked page is on top
  of the rows, so it stays open as the phone folds and turns.
- **Lists and Bookmarks held wide** (`CollectionView.pane`): the rows on the
  left, the picked one on the right (the first until one is picked), 40 pt
  apart at the fold, the picked row on the selected-row ground
  (`pickedRow`). A list shows its name, its icons and its series; a bookmark
  its page and Open. A series, Edit Rules and Reorder open over both halves.
  Turned or closed, the picked list is over the lists; under a series, Edit
  Rules or Reorder opened from the right half it isn't, so Back shows the
  lists.
- **System bars move to the side** on the closed screen and on the open
  screen held wide. Don't override this. Toolbar items need an icon and a
  title, because a vertical bar drops title-only items and custom views.
  Pages keep the usual 16 or 20 pt margin beside it (`Layout.contentMargin`).
- **Pages held wide are centered on the fold.** They keep as much room clear
  on the left as the side bar takes on the right (`Layout.mirroredInset`), so
  titles, rows, posters and cards start 104 pt from the edge. A title-sorted
  library has its A–Z index in the middle of that strip.
- **No cover sits on the fold.** Poster grids and shelves held wide have an
  even number of columns (`PosterGridMetrics.fit`), four at both poster
  sizes, with the fold in the gap between the middle two.
- **On Deck, Undo and the slow-servers note** sit at the safe area's bottom
  when the tab bar is at the side, on the left half while the phone is held
  wide and bent. iOS places On Deck (`docs/ON_DECK.md`), so flat it runs
  across the fold.
- **Folding keeps your place.** Closing, opening, bending or turning the
  phone never changes the page, and resets zoom to fit. A spread folded
  closed shows its first page in reading order.
- **Testing:** `-uiTestingFold flat|bent` gives any simulator's window a
  fold in the middle. On a Duo simulator, screenshot both displays with
  `simctl io <udid> screenshot --display=primary` (outer) and
  `--display=primary-1` (inner). Folding works only through Device Hub, so
  check bent postures by hand. Duo simulator jobs go through the mac_slot
  queue like every other simulator job.

## 3. Spacing scale

An 8 pt grid with a few named steps. Pick the step by relationship, not by eye.

| Token | Value | Use for |
| --- | --- | --- |
| `Space.xxs` | 4 | Title to its subtitle inside one row |
| `Space.xs` | 8 | Icon to badge, tight label pairs |
| `Space.s` | 16 | Items inside one control (icon and label) |
| `Space.m` | 24 | Rows in a custom list, a label and its control |
| `Space.l` | 40 | Between focusable items side by side (HIG grid spacing), buttons in a row |
| `Space.xl` | 60 | Between sections of a page |
| `Space.xxl` | 80 | Between major regions (hero column and form column) |

Rules:

- Focusable neighbours are at least `Space.l` (40) apart horizontally, so the
  focused one can scale up without overlapping. Vertically, system list rows
  already include this room; custom stacks of buttons use at least `Space.m`.
- Grids follow the HIG minimum of 100 pt vertical spacing between unfocused
  rows of artwork, counting the caption under each poster.

## 4. Typography

Always use text styles (`.font(.headline)`), never fixed sizes, so Dynamic
Type and bold text keep working. If a screen takes the brand typeface, it
still scales with a text style: `.custom(name, size:, relativeTo: .headline)`. tvOS sizes for reference:

| Style | Size / leading | Use in this app |
| --- | --- | --- |
| `.title` (Title 1) | 76 / 96 | Not used (too big for our screens) |
| `.title2` | 57 / 66 | Screen hero titles: series title, "Who's reading?" |
| `.title3` | 48 / 56 | Server names on Home and Library, empty-state titles |
| `.headline` | 38 / 46 | Shelf titles, section labels on custom pages |
| `.callout` | 31 / 38 | Secondary lines that still need emphasis (metadata, genres) |
| `.body` | 29 / 36 | Default: row labels, values, buttons, synopsis |
| `.caption` | 25 / 32 | Subtitles under row labels, poster titles |
| `.caption2` | 23 / 30 | Smallest allowed: badges, server name under a poster |

- `.footnote` and `.subheadline` aren't in the tvOS table; use `.caption` or
  `.body` instead.

### Typefaces

The app bundles three fonts (`App/Fonts/`, registered by `UIAppFonts` in
`project.yml`) and reaches them through `AppFont` in
`Shared/Design/AppType.swift`. Each is `Font.custom(_:size:relativeTo:)`
at the system size for its text style, so Dynamic Type still scales it.
On Apple TV each style takes the system's own size and weight (body 29 pt
Medium, caption2 23 pt and so on), read from UIKit; a large title there is
title 1. The Mac has its own scale around a 13 pt body ([MAC.md](MAC.md)
"Text sizes").

| Font | Used for | Call |
| --- | --- | --- |
| Pretendard (Regular, Medium, SemiBold, Bold) | All UI text, Latin and Korean | `AppFont.ui(.body)`, `AppFont.ui(.callout, weight: .semibold)`; UIKit labels and text measuring: `AppFont.uiFont(.headline)` |
| Zen Kaku Gothic New (Regular, Medium, Bold) | All UI text when the app runs in Japanese (`AppFont.uiFamily`), so kanji take Japanese forms; and Japanese text in every language, in Look Up and the Word List (`AppFont.ui(_:family: .zenKakuGothicNew)`): Pretendard has kana but no kanji, so a word would draw in two fonts | the same calls |
| DM Serif Display (Regular) | Page and section titles, Latin only | `TextStyle.pageTitle`, `AppFont.title(.largeTitle, for: text)` |
| SF (system) | Numbers that change in place, the tab bar's labels, the A-Z index | `AppFont.numbers(.footnote)`, `TextStyle.indexLetter(weight:)` |

- **Weights are faces.** Pass `weight:`; never add `.weight()` or
  `.bold()` to an `AppFont` or `TextStyle` font. `TextStyle.detail(weight:)`
  and `.textStyle(_:weight:digits:)` take a weight too. A missing weight
  draws the next heavier face (Zen Kaku has no 600, so semibold is Bold).
- **CJK titles:** DM Serif Display has no Korean, Japanese or Chinese
  letters. `AppFont.title(_:for:)` checks the text and draws such a title
  in the UI font, semibold.
- **Numbers that change** (counters, percentages, times, page numbers)
  stay SF with `.monospacedDigit()` via `AppFont.numbers`, so they don't
  jitter; Zen Kaku has no tabular figures. The A-Z index stays SF caption2
  (11 pt, never smaller).
- Every `TextStyle` token and `.textStyle(_:)` role is Pretendard on
  every platform, and so is text with no font of its own: each scene's
  root sets `AppFont.ui(.body)` (`followsAppAppearance()`). That default
  also reaches form section footers and headers, so they always set their
  own font: use `SettingsFooter`, `SettingsHeader` / `Section(settingsHeader:)`,
  or `.font(TextStyle.fineDetail)` on a footer `Text`.
- **No system text styles.** `tools/check_fonts.py` (CI) fails on
  `.font(.headline)`, `Font.body`, `.font(.system(...))` and
  `UIFont.preferredFont` used as a font. Use `AppFont` or a `TextStyle`
  token. `.font(.system(size:))` on the line after an `Image(` sizes a
  symbol and passes; SF on purpose ends its line `// font-ok: <reason>`.
- Debug builds stop at launch if a bundled face fails to register
  (`AppFont.assertRegistered()`).

### Text on large iPads (`LargeCanvas`)

A window at least 1,000 pt wide (a 13-inch iPad either way up, an iPad mini
in landscape) is read at arm's length, so the small text that labels
artwork and the reader's chrome goes one step up there (John, 2026-12-02:
it was iPhone-sized on a 13-inch iPad). One rule, `LargeCanvas` in
`DesignTokens.swift`, applied with `.textStyle(_:weight:digits:)`:

| Role | Elsewhere | Large canvas |
| --- | --- | --- |
| `.caption`: poster titles, the reader's info pills | caption | footnote |
| `.badge`: lines and badges under a title | caption2 | caption |
| `.readerTitle` / `.readerSubtitle`: the reader bar's title and chapter | subheadline / caption2 | headline / caption |
| `.readerCounter`: the page counter | footnote | subheadline |

The iOS tab view sets `isLargeCanvas` from the window's width; the reader's
bars set it from their own (the reader can open outside the tab view).
Rows, values and footers use `TextStyle.detail` / `fineDetail` / `value`,
which are larger on every iPhone and iPad already, so the step leaves them
alone. iPhones, an iPad mini in portrait and Apple TV don't change.

### Text sizes on Apple TV

John (2026-11-30): text in Settings was still too small from the couch,
for example the Kavita username under a server. Anything a person reads is
at least body size (29 pt); only artwork labels and badges go smaller.

| Token (`TextStyle`, DesignTokens.swift) | Apple TV | iPhone/iPad | Use |
| --- | --- | --- | --- |
| `TextStyle.detail` | 29 pt (body) | subheadline (15 pt) | Row subtitles, status lines under a label, footers, help lines, hints, counters |
| `TextStyle.fineDetail` | 29 pt (body) | footnote (13 pt) | The same, where touch needs a slightly smaller line; the touch minimum for anything read |
| `TextStyle.value` | 29 pt (body) | body (17 pt) | A row's trailing value or status on the label's line ("john", "Can't connect") |
| `TextStyle.caption` | 25 pt | caption | Poster titles, page numbers, the reader's info pills |
| `TextStyle.badge` | 23 pt (HIG minimum) | caption2 | Badges, the lines under a poster title |

- Settings pages, forms, the PIN pad, profiles, the welcome, the reader
  options drawer and Sort & View use `detail` or larger, never `caption`
  or `badge`.
- Form section footers are `SettingsFooter("…")`, never `Text`: the system
  footer style is caption size on Apple TV and footnote (13 pt) on iPhone
  and iPad; `SettingsFooter` uses `detail` on both.
- iPhone and iPad (John, 2026-12-01: server-row subtitles, the username
  and footers read too small): settings never use raw `.caption`,
  `.caption2` or `.footnote` (`check_tv_text_size.py` rule
  `touch-settings`); a row's subtitle is `detail`, its trailing value
  `value`. Everything is a Dynamic Type style, so it grows with the
  person's text size.
- Never shrink Apple TV text: `minimumScaleFactor` is 1 there
  (`platformValue(tv: 1, touch: x)`).
- Text fields keep `SettingsFieldFont.text` (38 pt, see below).
- These are the sizes at the default text size. tvOS 27 has Larger Text,
  about 1.75 times as large at the top, so nothing may assume one size:
  section tabs scroll sideways when they don't fit (`SectionTabBar`), rows
  of buttons and details stack at `dynamicTypeSize.isAccessibilitySize`,
  and an icon in a place of a fixed size stops growing at
  `tvLargestText(_:)`.
- iPhone and iPad at the accessibility text sizes: a row's value or
  control goes under its name and both wrap (`ValueRowStack`,
  `rowLines()`), so no row is wider than the screen. A series title goes
  under its cover and See All under its shelf's name, Settings rows show
  no icon, and posters are Large with their text no larger than
  `DynamicTypeSize.posterFit`, so words don't break in the middle. Home's
  At a Glance chips wrap from xxLarge up. Seven days across and chart
  marks (Stats) stop growing at `DynamicTypeSize.tightFit`.
- Enforced by `tools/check_tv_text_size.py` (CI ui-lint: no raw
  `.caption`/`.caption2`/`.footnote`, footers, fixed sizes under 23 pt,
  shrinking) and by `DesignLayoutUITests` on the drawn screens (every
  one-line text on the audited settings, PIN, profile and welcome screens
  measures at least 29 pt, everywhere else at least 23 pt; each screen's
  measurements are a "text sizes" attachment). CI uploads every audited
  screenshot as the `tvos-screenshots` artifact.
- Avoid Light/Thin weights. Use `.semibold`/`.bold` for emphasis.
- Secondary text uses `.secondary`; never go lower than `.tertiary` for text
  someone needs to read.
- Long text (synopsis, explanations) stays within `Size.readableText` (1,100
  pt) so lines aren't longer than about 80 characters.

## 5. Shapes and corner radii

**Shape tells you which layer you're on** (John 2026-12-06, after the iPad
menu's rounded rectangle sat between the round Search button and the On Deck
capsule). Every shape belongs to one layer, and each layer has one shape
family. Values below are iPhone and iPad; Apple TV keeps the system's card and
button shapes and its own `Radius` values.

| Layer | What's in it | Shape |
| --- | --- | --- |
| Chrome: floats over the content and holds controls | Tab bar and the iPad tab menu, Search, On Deck, reader bars, a bar's icon group, back, close and other round buttons, chips, segmented controls, section tabs, text fields, the page-return row | `Capsule()` or `Circle()`, nothing else. The radius is always half the height, so chrome never takes a radius token. A selection platter inside chrome is a capsule too. |
| Surfaces: sheets, popovers, floating panels | System sheets and popovers; our own bottom sheets (Look Up); floating panels (the reader's page panel, load, error and download cards, the A–Z bubble) | System sheets and popovers keep the system's shape (no `presentationCornerRadius`). Our own bottom sheets copy it (`Radius.sheet`). A floating panel is `Radius.group`. |
| Content: sits in the scroll | Card groups, list cards, tiles, Continue Reading cards, Look Up cards, stat tiles, PIN keys | `Radius.group` for a card; `Radius.inner` for a shape inside a card or a tile in a grid. |
| Marks: small things on content | Badges, cover tags, page-number and hint pills | Information plates (`infoPlate(in:)`): `Capsule()` for a text pill, `Radius.small` for a corner tag. |
| Cover art | Every cover and page thumbnail, at every size | One `Radius.cover`, whatever the size (a large cover doesn't get a larger radius). |

**Concentric corners.** A shape inside another shape takes the outer radius
minus the gap between them: a selection platter 4 pt inside a 64 pt capsule
is a capsule (32 − 4 = 28 = its own half height); a cover 12 pt inside a
`Radius.group` card is `Radius.group − 12`; a cover inside a capsule keeps its
margin from the capsule's curve, not just from its straight edge.
Never pick a radius by eye for a nested shape.

**One shape per row.** Never mix radii in one row of controls. If a custom
control sits next to standard buttons, use `Capsule()` so the row keeps one
shape.

**Glass follows the layer.** Chrome uses `glassChrome(in: Capsule())` or
`glassChrome(in: Circle())`, panels `glassChrome(in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))`.
Never a system material (`.regularMaterial`, `.ultraThinMaterial`) on chrome
(see Glass and transparency), and information is an info plate, never glass.

Tokens (`Radius`, `Shared/Design/DesignTokens.swift`):

| Token | iPhone/iPad | Apple TV | Use for |
| --- | --- | --- | --- |
| `Capsule()` / `Circle()` | half the height | — | All chrome; text pills; slider tracks. Progress bars are square: `TitleProgressBar`, 4 pt (6 on Apple TV), orange on a grey track |
| `Radius.sheet` | 38 | — | Our own bottom sheets, matching the system sheet |
| `Radius.group` | 22 | 20 (`card`) | Cards, card groups, floating panels |
| `Radius.inner` | 14 | — | Tiles, keys and shapes inside a card |
| `Radius.cover` | 6 | 12 (`poster`) | Cover art and page thumbnails |
| `Radius.small` | 6 | 8 | Corner tags on covers, a focused jump-bar letter |

`Radius.card` and `Radius.panel` are the names code shared with Apple TV
uses; on iPhone and iPad both equal `Radius.group`. Write `Radius.group` in
iOS-only code. `tools/check_design_tokens.py` (rule chrome-shape) fails any
`glassChrome(in:)` that isn't a `Capsule()`, a `Circle()` or a
`Radius.group` panel.

Known exception in main (2026-12-06 shape audit): S2, the iPhone tab bar's
symbols are filled by the system; they should be outlines like the iPad
menu's (`symbolVariants .none`, then the Panel icons). Rule chrome-material
in `tools/check_design_tokens.py` fails a system material in a capsule or
circle on iPhone and iPad.

## 6. Sizes

| Token | Value | Use for |
| --- | --- | --- |
| `Size.minTarget` | 66 | Minimum height of anything focusable (system buttons and rows are 66–70) |
| `Size.buttonMinWidth` | 240 | Text buttons don't get stubby ("OK", "Save") |
| `Size.buttonMaxWidth` | 760 | Text buttons don't become bars; long labels truncate |
| `Size.formColumn` | 1,000 | Max width of a settings form column |
| `Size.heroColumn` | 600 | Width of the icon/artwork column beside a form |
| `Size.textField` | 800 | Max width of a free-standing text field |
| `Size.readableText` | 1,100 | Max line length of long text |
| `Size.messageText` | 900 | Max width of empty-state and error messages |
| `Size.icon` | 50 | Width reserved for leading row icons, so labels line up |
| `Size.avatarRow` | 52 | Profile avatar and the icon column inside a row (keeps every row the same height) |

### Poster grid

The HIG grid table (unfocused width / 40 pt horizontal spacing / ≥100 pt
vertical) gives seven columns of 217 pt across the 1,760 pt safe width. We use
that for shelves and library grids: `Grid.posterWidth` 217, height 1.5×,
`Grid.columnSpacing` 40, `Grid.rowSpacing` 100 (poster bottom to next poster
top, caption included).

Every poster grid fills from the top left, and a short last row starts in
the first column (John, 2026-12-13). Library Shelf Direction defaults to Left
to Right even when the profile reads right to left; Right to Left and Match
Reading are the profile's own choice.

Apple TV library grids: a Down press moves the focused row to the middle of
the screen (the last two rows: the bottom row to the bottom edge), the way
Fast Scroll keeps it, so the row below is on screen and built before the
next press (`GridFocusFollow`). The lazy grid builds only rows near the
screen and focus moves only to a poster that exists; when the system's own
scroll left the focused row at the bottom edge, every Down, even held,
waited about 0.6 s for the slide to bring the next row in (John, 2026-12-09).
Up, Left, Right and jumps keep the system's scroll.

Apple TV library grids are their full length from the start: past the
loaded posters, blank posters (the cover's placeholder gradient, no title)
fill the grid up to the library's count, and turn into posters as their
pages arrive. A blank poster coming on screen loads pages until they reach
it, so a fast scroll can go to the end. Without them the scroll bar sprang
back up each time a page added rows, and a fast scroll stopped at the last
loaded poster (John, 2026-12-09). Only for a library with a known count and
no filters (the count doesn't count filters); iPhone and iPad page as
before.

Where the A–Z bar shows, Apple TV's own fast-scroll index (a column of dots
and a round marker at the right edge) is hidden, since the two drew over
each other; the A–Z bar is the index there (John, 2026-12-09). Fast
scrolling itself is the system's.

Under each poster: only the title (`.caption`, two lines, always reserving
both). Home rows add one `.caption2` line saying where the series lives,
"Server · Library" (`showsPlace`; the server part follows Customize Home's
Server Name setting, the library name comes from `LibraryNameStore` and
fills in once loaded). Library and Collection grids (`SeriesGrid`) add the
author instead, on the same `.caption2` secondary line in the spot the old
caption line had (John, 2026-12-02: "in thinner typeface"; smaller and grey,
regular weight, since Light/Thin weights are out, see Typography), one line,
truncated, blank but kept when a series has none. The author sits right
under the title, so a one-line title has its author on the next line, not
after an empty one; a hidden copy of the caption with the two title lines
reserved keeps the poster's height the same as its neighbours'. Settings › Posters → Show
Author (on by default) turns it off. Home doesn't show it (John's pick,
2026-12-02: Home keeps "Server · Library"). The server's name in a grid that
mixes servers (Favorites) goes on a line under the author. No count, page count or progress line (John,
2026-11-30: the corner badge already has the unread count, the bar along
the cover's bottom edge the progress, and the posters get the room). The
saved `PosterCaption` is kept for old data but nothing reads it; List rows
keep their "42 chapters" detail line. Don't add lines under a poster. On
a large canvas (`LargeCanvas`) the default Grid's posters are at least
180 pt wide (150 elsewhere on iPad) so they read in proportion to the
larger titles; a Large Grid someone picked stays 190 pt, and
`PosterGridMetrics.fit` keeps the gap and edges as everywhere. Every progress bar (cover bar, List rows) fills with `ProgressBarStyle.fill`,
an explicit colour, never `.tint`: on Apple TV the tint inside a focusable card is grey and
the bar disappeared on its dark track. By the App Color System that colour is the
progress orange (orange means reading progress only); the code uses system blue
until the colour tokens land.

Posters (`SeriesPoster`):

- iPhone and iPad: the whole cell is the button (cover, title, the line
  under it and the gap between, `contentShape(Rectangle())`), so a tap
  anywhere on it opens the series (John, 2026-12-02: a tap on the title did
  nothing). The long-press preview is shaped to the cover
  (`.contentShape(.contextMenuPreview, TopRect(...))`). Apple TV keeps only
  the cover as the card: the card style scales its whole label, and the
  title stays outside it with the focus drop below. Server collection
  posters (`CollectionPoster`) follow the same split.

- The card button style scales a focused cover by about 1.1, so the cover
  grows over the space under it. The title block moves down by
  `PosterMetrics.focusedTitleDrop` while the poster has focus and comes back
  when focus leaves. Don't put fixed-height text right under a card without
  that drop.
- Titles get two lines (`.lineLimit(2)` plus
  `.fixedSize(horizontal: false, vertical: true)`, so a row never squeezes them
  to one truncated line).
- Every poster in a row is the same height. The title always reserves two
  lines (`.lineLimit(2, reservesSpace: true)`), and each line the row's
  settings call for (the author, the server name) is drawn even while its value is
  missing (an empty line). So titles line up across the row whatever the
  title's length (the author follows its own title, so it lines up only
  between titles of the same length), as in the TV app and Infuse.
  `PosterLayoutUITests.testCaptionLinesLineUpAcrossARow` checks it.
- The unread badge counts chapters on every server. Kavita listings report
  pages, so its posters fetch the unread chapter count with the chapter count
  (`SeriesCount.unread` → `SeriesSummary.unreadChapters`). Home, Library, Favorites, Search and collections all use
  `SeriesPoster`, so badge, bar and percentage are the same on every screen;
  don't draw posters any other way.
- Badges on covers are flat tags: a dark rounded plate (black at 60 % on
  iOS, 70 % on tvOS, `Radius.small`) with white bold text, or a white check
  for Finished. No rim, stroke or lifting shadow: those read as a button.
  Never put badge text on a translucent tint: it disappears on light covers.
  The unread tag is as wide as its digits, with phone-sized type and padding
  on iPhone/iPad (`PosterTagStyle`), never the TV sizes.
  `PosterLayoutUITests` checks the title rules.
- A favorite (this profile's) carries a white heart on the same square tag
  in the top-left corner, `PosterTagStyle.inset` from the edges, opposite
  the unread count or check (John, 2026-12-13). It sits over a blurred
  cover too, and VoiceOver reads "Favorite" first in the poster's value.
  The Favorites grid, Home's Favorites row and its See All leave it out
  (`hidesFavoriteMark`): every poster there is one.
  A List row has a small grey heart before its count, by the same rules.
  Settings › Posters → Show Favorite Mark (on by default) turns it off.
  `FavoriteMarkUITests` checks it.
- While selecting (iPhone and iPad, docs/IOS.md "Selecting several"), a
  checkbox takes the top-left corner instead: the tag's size and inset, a
  white outline on the dark plate when unpicked, filled with
  `AppColor.tintFill` and a check when picked (`SelectionCheckbox`). A
  picked cover also gets a 3 pt ring in the tint inside its corners. Chapter
  tiles do the same; chapter and List rows put the checkbox where the read
  mark or cover starts the row, outlined in the secondary color.

With Show Percentage Read on, a started poster carries its percentage
("40%", from `PosterBadges.percentText`, never "0%" once something is read or
"100%" before the end). It's an option, off by default since 2026-11-30
(`BrowsePreferences.showsProgressPercent`; one global switch in Settings and
in every library's Display options). On a poster it is a
badge in the cover's bottom right corner, above the thin bar, on the same
dark plate as the format badge. The format tag (bottom left) and the
percentage share one row (`CoverBottomTags`): at least `PosterTagStyle.gap`
apart, the same `PosterTagStyle.inset` from the cover edge as the unread
count (so the percentage's trailing edge lines up with the count's), and on
a cover too narrow for both the percentage drops under the format, still on
the right. Neither tag ever truncates. Every text tag (`CoverTag`, also the
chapter rows' format tag) has the same padding on all four sides (John,
2026-12-05). List rows keep their bar and number on the
detail line. The series page adds "(42%)" after
"17 of 40 read" on its detail line under the title (`PosterBadges.readPercent`,
measured the same way as the poster) under the same setting, and updates
when the reader closes. Posters lay
`AppModel.withCurrentProgress` over their summary, so progress made after a
row loaded (reading, Mark as Unread) shows without reloading the row.

## 7. Components

Shared views live in `App/Sources/Shared/Design/`. Use them for new screens.

### Settings pages (`SettingsPage`)

Every `Form`/`List` screen under Settings (and other configuration screens like
the server editor and category picker) uses the tvOS Settings layout:

```
| 80 safe | hero column 600 | 80 | form column up to 1,000 | 80 safe |
```

- The hero column shows a large Panel icon (or the profile avatar) and the
  page title (`.title3` semibold) centered vertically, so the page has an
  anchor and the form isn't stretched across the whole TV.
- The form column scrolls by itself. Its rows keep the system row behaviour
  and focus (rounded platter that lifts when focused); the focus colour
  follows "Focus" in §9.
- Use `Form` (not `List`) so every settings page has the same row and
  section rhythm.
- Every section has a header, and headers use `SettingsHeader` (or
  `Section(settingsHeader:)`): `.callout` semibold, primary at 80 % opacity, title case,
  24 pt above and 16 pt below. Don't use `Section("Title")`: on tvOS its
  size and case differ between `List` and `Form`.
- Row icons go through `Label`; `SettingsPage` applies `.settingsRow`, which
  puts the icon in a 52 pt column with 24 pt before the text, so icon rows
  and avatar rows line up.
- Footers follow "Short text" below. Say only what the rows' names don't;
  never go through the rows one by one (John, 2026-12-21). The
  `long-footer` check in `check_tv_text_size.py` still stops at 180
  characters; it drops to 80 once the older long footers are rewritten.
- On iPhone and iPad a pushed page's rows run under the glass bars at the
  bottom with no fade drawn above them (John, 2026-12-24), and its last
  footer clears them when the page is scrolled to its end.
- Order inside a form: what it is (name, type) → how to reach it (address,
  login) → options → actions. Destructive actions last, in their own section,
  with `role: .destructive` and a confirmation dialog.

```swift
Form { … }
    .settingsPage("Library Defaults", systemImage: "square.grid.3x3")
    // The hero draws the Panel glyph for that symbol (PanelSymbol).
```

- The page title sits under the symbol in the hero column, **not** in
  `.navigationTitle`. A navigation title above a scrolling form stays fixed on
  tvOS and ends up drawn over the rows, and it's centered on the screen
  instead of on the content.
- `.settingsPage(_:hero:)` takes any view for the hero (the profile editor
  shows the avatar being edited).

#### Switches add rows below themselves

A control that shows or hides other rows (a switch, a picker, a segmented
control, a button that flips a setting) changes only what comes **after
it** on the page: rows under it in its own section, or sections below it.
Nothing above it appears, disappears or changes height, so the control stays
under the finger and the page doesn't jump (John, 2026-12-05: turning on
Shared Device added Switch Profile and Read as Guest above the switch and
the whole page moved). This is how the system's own Settings work (Wi-Fi,
Bluetooth, Personal Hotspot).

- Rows that only make sense with the setting on go **directly under the
  control**, in the same section, like Shared Device's Switch Profile,
  Manage Profiles and Read as Guest.
- A row that belongs higher up on the page stays where it is in both states:
  show it dimmed (`.disabled`) with the setting off instead of removing it.
- Above the control, footers, headers, badges and subtitles keep their
  height too: don't add or drop a line of footer text, a header word that
  wraps, or a badge on a row above a switch. Say it under the control
  instead (the Servers section's "Logins are saved separately for each
  profile" moved to Shared Device's footer on iPhone and iPad).
- Value text that changes inside the control's own row is fine, as is
  anything below it.
- Two checks hold the rule. `tools/check_switch_rows.py` (CI, every PR)
  fails when a view reads a switch's value, or a Bool property that wraps
  it, in an `if`, `guard` or `? :` above the switch; a line that really is
  below it on screen, or on another platform, ends with
  `// rows-above-ok: <reason>`. `SettingsSwitchStabilityUITests` (iOS,
  TESTING_GUIDE IOS-62) flips every switch on the Settings pages and fails
  if a row above it moves.

### Pickers and value rows (`SettingsPicker`)

A row that shows a value and opens a list of choices uses `SettingsPicker`,
not `Picker`. It puts the title leading and the
value in `.secondary` with the chevron `Space.s` (16 pt) after it, both
trailing, in the same place whether or not the row has focus. The chevron
ends where a `Toggle`'s On/Off ends, so the right edge of a form lines up.
The system `Picker` leaves about 60 pt between its value and chevron, and
SwiftUI can't change that.

```swift
SettingsPicker("Mode", selection: $settings.mode, options: ReadingMode.allCases) { $0.title }
```

On tvOS the choices slide in on a **choices panel** from the right edge
(`SettingsChoicesPanel`, presented by the page): the row's symbol and name,
one row per choice with a checkmark on the current one, focus starting
there. Picking one applies it and closes the panel; Menu closes it without
changing anything. The page behind stays where it is (dimmed), so focus
goes straight back to the same row and nothing scrolls (John, 2026-11-28:
the old pushed page and the in-place list lost his place). iPhone and iPad
use the system pop-up menu in the row instead (`MenuValueRow`), its value
and chevron in the full-strength accent (`.tint`): `.secondary` on top of
the tint drew them pale blue, like a disabled option (John, 2026-12-01). A custom row
that opens another page with a value uses `SettingsValueRow` for the same
spacing.

#### Form rows on iPhone and iPad: one height, one trailing edge

Every row of a settings form has the height the form gives it, whatever it
holds: a toggle, a value with its pop-up menu, a link. A control in a row
never sets its own minimum height (a 44 pt menu label inside the form's row
padding made picker rows 74 pt beside 52 pt toggle rows). The 44 pt touch
target reaches into the row's padding instead: `MenuValueRow(formRow: true)`
(what `SettingsPicker` uses in a form) and `.formRowTouchTarget()` for a
custom button row. Outside a form (reader options) a row is the 44 pt target
itself.

A tap anywhere on a form's value row, its name included, opens the menu (the
whole row is the menu's label), like a pop-up row in iOS Settings. A row that
picks an option with a check mark (`ChoiceRow`, the Age Limit rows) keeps its
title in the label color with `.choiceTitleStyle()`; only the check mark
takes the accent. A form tints a button's label like a link, and a choice
isn't an action.

Trailing controls end on one line, the form's trailing line: where the
system puts a link row's chevron and a checkmark. Switches are moved in to
it (`FormRowToggleStyle`, applied to every settings page by
`.formRowTrailingLine()`; a form outside `SettingsPage` such as the Sort &
View sheet applies it itself), and the up/down chevron's ink ends on it
(`MenuValueRowMetrics.chevronBearing`). The moved switch takes no height in
the row (on iOS 27 a switch inside custom row content made toggle rows 58 pt
beside 52 pt value rows), so the form sizes toggle rows from their label like
every other row. Segmented picker rows trim their
vertical inset (`.settingsSegmentedRow()`) so they are as tall as the rest.
Toggle labels stay one line on the smallest iPhone: name the setting
("Sync Reading Progress") and put the detail in the footer.
`SettingsRowLayoutUITests` measures heights and the trailing line, in
pixels.

### Choices panel (`.choicePanel`, `ChoicePanelSurface`)

Every row with choices, on every screen, opens the same panel:

- 720 pt wide (narrower than the 900 pt reader drawer, so it reads as a layer
  on top of it), full height, `.glassChromePanel()` (Liquid Glass on
  tvOS 26, `.regularMaterial` before), sliding in from the
  trailing edge in 0.25 s (a fade under Reduce Motion). Content inset
  `Layout.safeTop` top and bottom, `Space.xl` leading, `Layout.safeSide`
  trailing; long lists scroll inside it.
- What's behind it is dimmed (black at 35 %), locked (it can't take focus)
  and hidden from VoiceOver, but never collapsed, rebuilt or scrolled.
- Focus starts on the current choice and comes back to the row it opened
  from. Menu closes the panel first, before anything else on the screen.
- In a drawer: `.choicePanel(isPresented:) { PanelChoiceList(…) }` on the
  drawer. On a settings page: `SettingsPicker` does it for you.

### Two leading lines (`RowMetrics.textLeading`)

A drawer or settings page has two leading lines and no others (John,
2026-11-29: "be extra nitpicky with proportions, margins lines"):

- **The edge**: row platters, buttons, steppers and section headings.
- **The text line**, `RowMetrics.textLeading` in from the edge (30 pt on
  tvOS, the system button's content inset, so it is where a row's title
  starts): help text under a row (`PanelFootnote`), captions between rows,
  and plain-text blocks such as the reader's Controls legend. A text block
  that takes focus draws its highlight as a platter on the edge, with the
  text on the text line, like a row.

iPhone and iPad reader options follow the same two lines. Their rows have
no platter, so the always-open rows (Reading) sit on the edge with their
help text. A group that opens in place (Page Display, Taps and Zoom,
Annotations, Picture) shows where it starts and ends (John, 2026-12-15):

- **Header**: a Panel icon on the edge (`ReaderMenuGroup.icon`), the
  semibold title on the text line, `SettingsGroupMetrics.textLeading`
  (30 pt) in, the chevron on the trailing line.
- **Open rows** (`SettingsGroupRows`): titles and help text on that text
  line, values and chevrons still on the rows' one trailing line, one row
  height. A 2 pt rail in the system separator colour (opaque separator
  under Increase Contrast) runs under the header's icon from the first row
  to the last; VoiceOver skips it.
- **Help text** hugs the row it explains: 4 pt under it, 14 pt above the
  next row (`helpTextSpacing()`), still `TextStyle.detail`.

Only groups that open in place outside a `Form` get the rail: a form's
cards already hold each group, and Apple TV draws section cards (below).

Never use another inset (16, 24) for text between rows, and don't use a
leading symbol on a caption (a `Label`, or an `Image` first): a symbol's
ink starts about 3 pt inside its frame, so the caption looks indented. Put
the symbol after the text. Rows in one column also share one trailing line: no
fixed-width rows beside full-width ones. Checked by
`ReaderMenuUITests.testSettingsTabLeadingLines` (Apple TV),
`ReaderOptionsLayoutUITests.testGroupRowsOnTheTextLine` (iPhone and iPad) and
`LibraryBrowsingUITests.testHomeRowsSpanTheRowLines`.

### Section cards on Apple TV (`SettingsCard`)

The manga reader's options and Default Reader Settings draw each section as
one card (John, 2026-12-21:
the options were "very hard to decipher", and "all depending on the font
size is not a good idea"). What belongs together shows by the card, not by
text size:

- **Card**: in the reader, `SettingsCard { rows } header: { title row }`. The
  everyday rows are a card with no header; Page Display, Zoom and Picture are
  a card each, and a closed group is just its header band. On a settings page,
  `SettingsForm { Section { … } header: { SettingsHeader("Zoom", systemImage:
  "…") } }.settingsPage(…)`: a card per section on Apple TV, a plain `Form`
  on iPhone and iPad.
- **Header band**: a slightly stronger fill, the group's Panel icon and a
  semibold title at the rows' own size; in the reader also the chevron.
- **Rows**: titles and hairlines start on the header title's text line,
  values end on one trailing line. A row has no platter of its own; the
  focused one gets a white platter 8 pt wider than the card on each side.
- **Help text** is never between the rows. The focused row's help shows in
  one fixed spot, so nothing moves: a strip at the bottom of the reader's
  drawer, or under the page title in Settings (`.settingsHelp("Name", "…")`
  on the row; `SettingsForm` doesn't show section footers on Apple TV).
- **Links** in a `SettingsForm` end their label with `settingsLinkChevron()`.
- **Ground**: solid (`SettingsCardColor.ground` in the reader, the page's own
  in Settings), not glass. Over a page, glass is light in one place and dark
  in another, and the rows can't be told apart. The card's fills are thin
  white or black layers, so they take the ground's tint.

### Value rows outside a form (`PanelValueRow`, `PanelChoiceList`)

Every setting is a row, wherever it lives: the setting's name on the left,
its current value on the right, like Apple's Settings (John, 2026-11-26).
That holds outside a `Form` too: the reader menu drawers and custom settings
pages built from a `ScrollView` (Customize Home).

- A setting with choices: `PanelValueRow(title:value:)`, value and chevron.
  In a drawer a click slides the choices in on the choices panel
  (`PanelChoiceList` on `.choicePanel`); picking one applies it and closes
  the panel, Menu closes it without changing anything, a second Menu closes
  the drawer. Never swap the rows for the choices in place. On a
  settings page use `SettingsPicker` and add `.settingsRowsOutsideForm()` to
  the scroll view so its rows fill the width and get the row inset.
- An On/Off setting: `PanelValueRow(title:isOn:toggle:)`, "On"/"Off" where
  the chevron would be, flipped by a click (a form uses `Toggle`). On
  iPhone and iPad "On"/"Off" is drawn like the pop-up rows' values beside
  it (`menuValueStyle`): white in the reader's options, the tint elsewhere,
  never grey, which reads as a disabled setting (John, 2026-12-14).
- A number you nudge (contrast, column width, auto-scroll speed) keeps its
  − value + stepper on iPhone and iPad. In the Apple TV manga reader these and
  brightness are value rows that open a list; the page shows the highlighted
  brightness or contrast live. The book drawer keeps its text-size stepper.
- Help text goes under the row with `PanelFootnote`, like a form footer; in a
  drawer with section cards it goes in the strip at the bottom.
- **Never draw a setting's values as side-by-side chips** (radio rings,
  `OptionButton`). Labels of different lengths wrap to different heights, a
  row of chips reads as separate actions, and the list scrolls more.
  Sections use `SectionTabBar`. `tools/check_option_chips.py` enforces this.
  A library's filters are the one exception ("Filter chips").

Identifiers: the row is `<prefix>.<setting>` with the value as its
accessibility value; its choices are `<prefix>.<setting>.<option>`, and the
list's title `<prefix>.<setting>.title`. UI tests drive them with
`MenuRowDriver` (`pick("layout.single")`, `setToggle`, `expectValue`).

### Sort menus

Every sort in the app is one control, `SortControl` (`SortControls.swift`),
on ato's own panel instead of the system menu (John, 2026-12-21 and
2026-12-22). The system's menu is for going somewhere; ours changes how a
page looks.

- The panel lists each **field once**, named for what it sorts by, in one
  order everywhere: Title, Author, Last Updated, Date Added, Last Read, then
  the page's own (Date Favorited, List Order, Unread, Server), Random last.
  Never an entry per direction (one for A to Z, one for Z to A) or a name
  with the direction in it ("Newly Added").
- **One order button** switches the direction of whichever field is picked.
  It names the order in use ("A to Z", "Newest First") with an arrow that
  turns over. Random has no order: **Shuffle** takes the button's place.
- **The Mac** has a menu instead, as Filter beside it: the fields, then Ascending
  and Descending.
- Picking a field starts it in its usual order (titles A to Z, dates newest
  first); picking the current one again changes nothing. Series without the
  value go last in both orders.
- iPhone and iPad: a page's sort is one **icon in the bar**
  (`arrow.up.arrow.down`), never a row of text buttons over the content. Its
  panel is a system popover, so a tap outside, Escape and VoiceOver close it
  like any other. From the bar it opens over the icon; from a page (the Word
  List) it hangs under it. The icon looks the same while it's open.
  It stays open while you pick, and the page behind it changes live.
- The panel is a solid card, 282 pt wide (wider with larger text),
  `Space.s` inside: "Sort" in DM Serif Display with the filled 38 pt order
  button on the same line, then 44 pt rows. The picked row is a soft violet
  capsule (`tintSoft`; it fits the popover's own corners, which
  `Radius.inner` crowded) with semibold text and a tick at the end; there
  are no radio marks. A page with a sort of its own says so at the bottom
  ("Only for this library") with Use Default.
- Apple TV: Sort, the order button and Shuffle are buttons on a row above
  the grid (`sortRow()`). Sort slides the fields in on the side panel
  (`ChoicePanelMetrics`), Use Default last. A library's sort is in its Sort &
  View drawer.
- In settings a sort is two value rows: Sort By and, under it, Order (not
  for Random).

### Uniform heights and headroom

- Every label in a row, chip or button is **one line** (`lineLimit(1)`). If
  it doesn't fit, shorten it or make it a row; never let it wrap.
- On iPhone and iPad everything a finger presses takes a **44 pt** touch.
  A control that can't be 44 pt tall without changing the design (a tag
  chip) keeps its look and gets `.contentShape(MinTargetShape())`: a hit
  area at least 44 pt, centred on it, with no change to layout. A plain
  text button or menu takes
  `.frame(minHeight: Size.minTarget)` inside its label: an outer frame or
  content shape on the button doesn't widen its touch. Exceptions: the reader bar's grouped
  buttons (36 pt wide by design, #202) and a single system bar button
  (UIKit gives those their own larger touch area).
- Text keeps `RowMetrics.textInset` (8 pt) of headroom above and below
  inside its platter, on top of the system button padding.
- Buttons side by side are the **same height**. An icon-only button beside a
  text button uses `.lineHeightLabel()`, which gives the icon one text line's
  height plus the inset. On the iPhone and iPad series page Continue
  (`SeriesPrimaryButtonStyle`, a capsule) and the round download button
  beside it are both the 44 pt target height (`LargeScreenLayoutUITests`).
- **Series page actions (iPhone and iPad; John, 2026-12-04)**: Favorite (a
  heart) and the "…" menu (Mark Series as Read / Unread, Tracking) sit in
  the top bar, not on the page. Under the cover: Continue, taking the line
  on a phone, and the round download button, whose tap always opens its
  choices. The chapter order is an up/down arrow at the trailing end of the
  Chapters line, its glyph over the rows' download marks, that flips the
  order at a tap like the Chapter Layout switch beside it (John,
  2026-12-14). Shapes drawn by hand follow the one radius rule: buttons and tags
  are capsules or circles, cover art keeps `Radius.poster`.
- **Series page backdrop** (`SeriesBackdrop`; John, 2026-12-04): the cover,
  zoomed in and blurred past recognition, sits behind the top of the page
  (560 pt from the top of the screen on iPhone and iPad, the whole screen on
  Apple TV) under a tint of the page color (77 % in Dark, 72 % in Light, blur 60 pt, zoom 1.5x; John, 2026-12-05;
  the grey lines under the title go 50 % toward the title color, so text keeps its
  contrast on a bright cover) and fades out before the
  chapter list. It scrolls away with the page. Reduce Transparency, or no
  cover, shows the plain page. The art drifts along a circle (radius 4 % of
  the page width, one turn in 40 s, redrawn 30 times a second); the
  cover is blurred once into a picture and only that picture moves. Settings > Display > Moving
  Backdrop (on by default, this device) turns it off; Reduce Motion keeps it
  still, Low Power Mode, a full-screen page over it (the reader) and the app
  leaving the foreground pause it where it is. Any change to the drift re-checks 4.5:1 at every point of the circle.
- **Tags on the series page**: one line, as many as fit and three at most,
  then "+N" (tint text on iPhone and iPad, a chip on Apple TV) that brings
  in the rest with "Less" after them. On iPhone the line sits beside the
  cover, under the title block. Apple TV always shows the authors (link text
  at the start of the detail line), whatever the tag count.
- **Small trailing controls in a row** (a chapter's download control, a
  reading-list entry's "…") on iPhone and iPad: the glyph stays where it is, but the touch target
  is the row's full height and `RowCardMetrics.trailingTarget` wide (64 pt
  compact, 88 pt regular), out to the row's edge, never just the glyph. On
  the Mac it's only as wide as the glyph, and a download's only its circle. An
  icon button with `.buttonStyle(.plain)` takes taps only on its pixels, so
  give its framed label `.contentShape(Rectangle())`.
- **Chapter rows** (series page, iPhone and iPad): no "…"; every chapter
  action is in the long-press menu (John, 2026-12-01: the row was cramped).
  The title is `AppFont.ui(.subheadline)`, at most two lines, the details `TextStyle.detail`
  under it, with `Space.m` (12 pt) above and below so the text never sits on
  the separators. The download control holds the trailing end; a row with no
  download control gives the title the full width. The leading mark is the
  read state: an 8 pt orange dot on an unread chapter, the open 。 ring
  (`ProgressRing`, 14 pt, line 14/72 of its width) filled to your page on
  the chapter you are in (its title semibold), and a quiet secondary check
  on a read one. The ring is a status, never a button, and never pulses.
- **Sheet grabbers stay clear.** A half-height sheet with a drag indicator
  never puts a control in the navigation bar's principal slot (a segmented
  picker there sat on the grabber). Use a header of its own under the grabber
  (`LibraryOptionsSheet`: `SheetMetrics.headerTop`, 32 pt from the sheet's
  top to the tabs, no Done (John, 2026-12-01: drag down, tap outside or
  Escape closes it); 20 pt left the tabs touching the
  grabber). Rows scrolling under that header fade out, never a hard cut: on
  iOS 26 the header is a safe-area bar with no background of its own and the
  form has the system's soft top scroll edge (`scrollEdgeEffectStyle(.soft)`),
  like a navigation bar; before iOS 26 the header is solid and fades into
  the rows below it. Leaving the page closes its sheet at once, with no
  slide-down.
- `DesignLayoutUITests` checks every audited screen: focusable items side by
  side may differ by at most 4 pt (`assertUniformRowHeights`).

### Information isn't focusable

Text that only explains (a button legend, help) is plain text, never a
button with no action: anything focusable looks like it does something. If
the information doesn't fit on screen, split it with `SectionTabBar` so each
part fits without scrolling (Settings > Remote and Controller:
`ControlsLegend`, two columns, only the tabs take focus).

In a settings form, informational text uses `.settingsInfoText()`: no row
platter, no focus, default insets so it lines up with the header. Text that
belongs below the last control (credits, licenses) uses
`.settingsTrailingInfoText()`: the same look, but on tvOS it takes focus with
no platter or highlight, only so Down from the last control scrolls it into
view (a form scrolls only by moving focus). Settings > Free Library: About
and the title count at the top, Credits at the very bottom.

On iPhone and iPad, informational text never shares a section with real
rows that come after it. The grouped form rounds only a section's first and
last rows and draws a divider under every row but the last, so the rows
after a cleared text row come out as square strips between loose text
(Acknowledgements, John 2026-12-14: "scraps of list element as buttons").
Text with rows of its own (a credit with its licence page and links, a
dictionary source with its links) is the header of those rows' section,
`SettingsInfoHeader`: the words stay plain text on the page, the rows are
one rounded card right under them, and the next block starts a section
spacing lower. Text with no rows of its own keeps `.settingsInfoText()` in a
section by itself. Apple TV rows are separate platters, so a group of
credits stays one section there. Settings > About > Acknowledgements and
Japanese Look Up > Dictionary Sources.

### Short text: messages, footers and dialogs

Every description, footer, note, dialog and error is as short as it can be
(John, 2026-12-24). It applies to all text the app shows, on every platform,
and to everything added from now on.

- **80 characters or fewer in total, as one sentence, or two very short
  ones.** The model is Hide Activity's popup: "Turns off History, Stats, Continue Reading, read marks and sync for
  this series."
- **No text at all when the label already says it.** A footer explains only
  the row whose name isn't clear, not every row in its section.
- **Dialogs:** the title asks the question, the message says only what is
  lost or changes, and the button names the action. Don't list what stays the
  same. Say "This can't be undone." only when it's true.
- **Errors:** what went wrong and the one thing to try.
- **Menu items have no small text under them.** If one needs explaining, a
  dialog does it when it's picked.
- Say what happens, not how or why it works. Say it in one place: the row,
  the footer or the dialog.
- Exempt: credits in the words a licence asks for, and system permission
  prompts, which must name the reason (one sentence).

### Cut-off text (`Shared/Design/FullText.swift`)

Wherever text can be cut short, there is a way to see all of it, on every
screen and device (John, 2026-12-08: "when something got cut short, there
should always be a way to see the full info on any screen"). One pattern
per platform:

- **iPhone and iPad: long press.** A row, card, poster or label whose text
  can be cut has a long-press menu whose title is the whole text, with Copy
  Text under it, which copies only the name (a chapter: series title and
  chapter; never the date, pages, server or detail lines; plain "Copy" makes iOS 27 add Ask Siri). A view with a long-press menu of its own puts
  `FullTextSection(title, detail, ...)` first in it; one with none gets
  `.fullTextMenu(title, detail, ...)`. Chapter rows, History, posters,
  bookmarks, Continue Reading and the reader's lists all work this way.
- **A title in the bar: tap.** One cut short (a long server name) shows in
  full in a small popover with nothing else in it, no Copy Text
  (`BarTitleLabel`; John, 2026-12-24).
- **Apple TV: focus.** Text inside something focusable uses
  `.fullTextOnFocus(n)` in place of `.lineLimit(n)`: n lines until the row
  has focus, then all of it (the row grows). Information text can't take
  focus ("Information isn't focusable"), so it uses `.fullTextWraps(n)`:
  cut to n lines on iPhone and iPad (with a long-press menu), never cut on
  Apple TV.
- **Long passages** (a synopsis, a collection summary): `ExpandableText`.
  On iPhone and iPad the last line shown is half cut and fades under a
  down arrow at its centre, which turns up once the text is open; the
  whole text is laid out either way, so opening it never moves a word
  (John, 2026-12-14).
- **Something that opens the whole text** needs nothing more: a poster or a
  Continue Reading card opens the series page, a value row opens its
  choices, a tag opens results headed with the whole tag.
- A line that holds more than one thing puts the thing people look for
  first and the one that can give way last: a chapter row reads
  "Jan 26, 2023 · 17 pages · Kizen Manga", so a long team name is what gets
  cut, never the date.

`tools/check_full_text.py` (CI, every PR) makes every `.lineLimit(` and
`.truncationMode(` in the app carry a `// full-text: <how>` note: where the
whole text is (`long-press menu`, `opens the series page`, `menu lists
it`), or `fixed label` for the app's own short words and numbers, never for
a title or a name. `FullTextUITests` (iPhone/iPad and Apple TV) checks the
chapter row: the long-press menu shows the whole title and team, and the
focused Apple TV row grows to show them.

### Not a button, no button look

John (2026-11-28): "Never put things that are not buttons in button
style." Button chrome (a platter, an outlined or glass capsule, a bordered
or prominent style, a focus highlight, a pointer lift) promises that
pressing does something. Only things that act get it.

- Information, labels, counts, stats, dates, credits and licenses are plain
  text (`.secondary` for supporting text). In a form, `.settingsInfoText()`.
- Badges and tags on artwork (unread count, format, server name) are flat:
  a solid dark plate (`Radius.small` or `Capsule()`) with white bold text,
  no outline, no glass, no shadow that lifts it off the cover. On iOS 26 an
  outlined capsule is exactly what a button looks like.
- A state (Favorited, Bookmarked, Finished) is shown by the control that
  changes it (its label or symbol) or by a plain glyph, not by a second
  button-shaped label.
- Never a `Button` with an empty action, never `.disabled(true)` as a
  constant, never `.buttonStyle(...)` on something that isn't a `Button`,
  `Menu`, `NavigationLink`, `Toggle` or `Picker`.
- Outlines and glass belong to `ButtonStyle`s and controls only.

`tools/check_button_chrome.py` (CI ui-lint) enforces what code can show:
empty actions, constant `.disabled(true)`, outlined/glass shapes outside a
`ButtonStyle` (`// chrome-ok: <reason>` for a real exception, such as a
progress ring), and `.focusable()` outside Shared (`// focus-ok: <reason>`
when a screen needs a focus target that draws no highlight). The nightly
consistency audit checks new screens for the rest (docs/HIG_AUDIT.md).

### Text that acts, lookup chips (series page)

On the Apple TV series page (John, 2026-11-29) the title, the authors and a
long description are buttons drawn as plain text until they take focus, then
a white platter like a focused system button (`LookupTextStyle`); the
platter reaches past the text so the column still lines up. Authors are
link-colored names at the start of the detail line, "Demo Author ·
Completed · 2 of 8 read", like iPhone and iPad (John, 2026-12-04: not
chips). Genres/tags sit under the title block as one wrapping row of 66 pt
chips (`TagChips`, `FlowLayout`, `Space.l` apart), so the remote moves
across them like any row. A click on the title or an author searches this
app only, no choices panel and no web search (John, 2026-12-04): the
results, a shelf per server headed "Results for “…”", open on top of the
series page, so Back returns to it with focus where it was (iPhone and
iPad open results the same way from their choices). A tag opens
every series with it on that server, and Back returns the same way. Past
three tags a "+N" chip brings in the rest (focus moves to the first of
them) and turns into "Less". A description
longer than three lines fades its third line and shows More; a click opens
it in place and Less closes it. Text that fits stays plain, unfocusable
text.

### Slide-up sheets (iPhone and iPad)

Every sheet or panel that slides up from the bottom (reader Pages, reader
options on iPhone, Filter & Display, share) behaves the same way, from
`App/Sources-iOS/SlideUpSheet.swift` (John, 2026-11-30):

- It shows a grabber and can be dragged down. A swipe on its content scrolls
  the content; it never grows the sheet (only the grabber resizes it).
- A sheet you change settings in leaves the page in view: the reader options
  are `.slideUpSheet([.medium])` on an upright iPhone and a popover on a
  sideways iPhone (every sheet is full height there) and on iPad.
- **A tap anywhere outside it closes it**, including on the page or grid
  behind it, and that tap does nothing else (no page turn, no bars toggled,
  no series opened). The content behind stays visible, not usable.
- System sheets: `.slideUpSheet()` (half height and full height, grabber,
  background interaction off). Never `.presentationBackgroundInteraction(.enabled…)`.
- Filter & Display on a regular-width window (iPad) has one height,
  `LibraryOptionsSheetMetrics.regularDetent` (600 pt): both tabs fit, and a
  longer genre list scrolls. Full height was half empty. Its tabs are large
  (`.controlSize(.large)`, at least 36 pt). iPhones keep half and full height.
- Panels the app draws: `TapOutsideToClose(action:)` behind the panel, under
  the bars so their buttons still work.
- Stepper rows in the reader options (Page Timer, Column Width, Brightness,
  Contrast) are one row on iPhone and iPad: title left, − value + right,
  the + glyph on the rows' trailing line. tvOS keeps the title above.
- The one exception is Look Up, whose bubbles stay tappable under its sheet;
  any other tap on the page closes it.
- `tools/check_sheets.py` (CI) enforces this; `// sheet-ok: <reason>` allows a line.

### Motion

Movement follows Reduce Motion (HIG "Motion"). Panels that slide in (reader
options drawer, page scrubber, notices, setting choices) use
`.transition(.panelSlide(from:reduceMotion:))`, which fades in place when
Reduce Motion is on. Anything else the app moves itself (a scroll, a zoom that
settles, rows that open) uses `withMotion`, which goes straight there.
Repeating animations (page timer ring) drop to a slow step. Focus and press
effects are the system's and need nothing.

Something moves only when it comes from an edge or follows the finger, and
fades only when it would otherwise pop or blink (John, 2026-12-21: "do we
need motion effect on everything? No."). On iPhone and iPad two things fade,
in 0.2 s: a cover that had to be downloaded (`RemoteImage`'s `fades`; one
that is on the device just appears), and a library's grid after a new sort,
filter or shuffle. The old grid stays until the new one has its first page
and fades in from the top; after a second it dims under the spinner
(`ServerLibraryView.grids(for:)`).

#### Chapter cards

Turning past either end of a chapter on iPhone and iPad shows one dark card
near the bottom (`ReaderChapterCard`, the same on every page colour and at
both ends; John, 2026-12-14). At the end: the 。 ring (`CompletionRing`,
timings in MangaCore `CompletionMotion`), "<chapter> finished" and
"Chapter 3 of 10". At the start: "Start of <chapter>" and "Chapter 3 of 10",
no ring. Under a hairline, the chapter on the other side, "Next" or
"Previous" and its title, with an arrow on the side of the screen it lies
on (`ReadingDirection.screenSide(across:)`): a right-to-left book's next
chapter is to the left. That row is a signpost, not a button: a swipe or a
tap zone turns onto the chapter, as from any page, and VoiceOver opens it
from the row. With nothing on the other side the row reads "No more
chapters" or "This is the first chapter", and the card offers Close Reader.
While a card is on screen the top bar is Close and the title only: no
Bookmark, Annotate or Options.

The arc draws for 700 ms from 12 o'clock, lands with a small swell and one
soft haptic (iPhone), and 5 to 9 dots fly off. After the last chapter the
ring ends in eight fixed 2.2 pt ticks instead.

- The motion is decoration: the words are there from the first frame, and a
  swipe or a tap zone works at once.
- Reduce Motion: the whole ring, still, from the start; the haptic stays.
- The ring is flat orange, no glow; the card is dark so it keeps contrast.
- `-completionSeed <n>` fixes the dots for tests and screenshots.
- Apple TV keeps its own card (`ChapterTransitionCard`), which names where
  the next press goes.

### Buttons

- Default: system `Button` in its default (bordered) style. On tvOS that is a
  rounded platter that turns white when focused.
- A row of actions uses `ActionRow { … }`: `Space.l` between buttons,
  leading-aligned, each at least `Size.buttonMinWidth` wide via
  `.actionButtonSizing()`.
- Primary action first (leading), then secondary, destructive last.
- Labels are verbs in Title Case ("Add Server", "Test Connection"), short
  enough to fit without truncation at `Size.buttonMaxWidth`.
- Icons in buttons go through `Label`, never a manual HStack:
  `Label(_, panelImage:)` (§9, Icons).

### No Save buttons

Settings apply the moment they change, like Apple's Settings app: a toggle,
tick box, picker or text field stores its value as soon as it's set, and
Menu simply goes back.

- The one exception is the server form (`ServerEditorView`): its Save (or
  "Add Server") tests the address and login and stores the credential, so
  it has to be an explicit step.
- Inside the server form, things that belong to an already saved server
  and don't depend on a changed address or login (the libraries/categories
  checklist) still apply live; Save covers the connection.
- Creating something new is an action, not a save: "Add Profile",
  "Add Server". Name it after what it does.
- When a value can't be stored as it stands (no category ticked, an empty
  profile name), keep the last valid value and say so in the footer. Don't
  add a Save button to gate it.
- No "Apply", "Done" or "Save Changes" buttons either, and no Done on a
  slide-up sheet (John, 2026-12-01): it closes by dragging down, a tap
  outside or Escape.
- `tools/check_save_buttons.py` (CI) fails on a "Save"/"Apply"/"Done"/
  "Save Changes" label or a `.save` accessibility id in App/Sources or
  App/Sources-iOS anywhere but the server form.

### Text fields

- Inside a settings `Form`, add `.settingsTextFieldRow()` to every field. It
  removes the row platter so the field's own capsule is the only outline
  (otherwise tvOS draws a capsule inside a capsule).
- Segmented pickers in a settings `Form` get `.settingsSegmentedRow()` for
  the same reason: without it the row platter shows as a third rounded
  layer behind the picker's track, with corners that don't match.
- Outside a form, cap the width at `Size.textField` and give them a visible
  label or a prompt that says what to type. Prefer pickers or buttons when
  the choices are known (HIG: minimize text entry on tvOS).
- Show the right keyboard (`.keyboardType(.URL)`), and turn off
  autocorrection for names, addresses and keys.
- Field text uses Apple's text-field size, set once by
  `.settingsTextFieldRow()` (`SettingsFieldFont.text`, headline size at
  regular weight, 38 pt). Measured against tvOS Settings at 4K: placeholder,
  typed text (54 px "h") and password dots (32–34 px) match in every state.
  `.body` made them about 0.76× Apple's size; no font made typed text 1.7×
  its placeholder.
- Passwords and keys use a plain SwiftUI `SecureField` with no font or scale
  modifier of its own, and never a UIKit `isSecureTextEntry` wrapper (greys
  the dots). `tools/check_secure_fields.py` (CI) enforces both and that every
  field gets `.settingsTextFieldRow()` or an explicit `SettingsFieldFont`.

### Rows

- Leading icon in a `Size.icon` frame, title in `.body`, optional subtitle in
  `TextStyle.detail` `.secondary` `Space.xxs` below, trailing value in
  `TextStyle.value` `.secondary`.
- One line each; truncate the middle part, never the value. When the title,
  subtitle and a trailing status can't all fit on one line (a server row
  showing "Can't connect" on iPhone), move the status under the subtitle
  (`ViewThatFits`) instead of truncating the title.
- Status words ("No API key") use `TextStyle.value` on the trailing line
  (`detail` under a label) and `AppColor.errorText` for attention and
  errors, `AppColor.successText` for a check that passed. Never the system
  `.red` or `.green` for text or a status symbol: they are too light on a
  light page.

### Empty, loading and error states

- `BrowseMessage`: Panel icon at 64 pt, title in `.title3`, message in `.body`
  `.secondary` capped at `Size.messageText`, one "Try Again" button when it
  can be retried. When trying again can't help (a missing login), a link to the
  page that does instead.
- Loading: a single `ProgressView()` centered in the space the content will
  take, not at the top edge. A library's waits 0.3 s on the Mac
  (`showsLateOnMac`).

### Reader menu drawer

- Slides in from the trailing edge, 900 pt wide, full height,
  on a solid ground (`SettingsCardColor.ground`); the book reader's drawer
  is Liquid Glass (`.glassChromePanel()`).
- Ignores the safe area for its background only; its content is inset
  `Layout.safeTop` from the top and `Layout.safeSide` from the trailing edge.
- Settings are value rows (`PanelValueRow`) in section cards
  (`SettingsCard`); a row's choices slide in on the
  choices panel over the drawer (`.choicePanel`) and Menu closes the panel
  before it closes the drawer. No option chips, no steppers.
- Its section switcher is a `SectionTabBar`, not option chips (see Section tabs).

### Section tabs (`SectionTabBar`)

Tabs and choices must never look alike. A control that switches what the
screen shows (the reader menu's Settings / Chapters / Bookmarks, the book
reader's Settings / Contents) is a tab; a control that sets a value (On/Off,
Single/Double, a sort order) is a choice.

- Tabs use `SectionTabBar`, drawn like the top tab bar: a `Capsule()` track
  with text-only tabs inside, the open tab as a filled pill, the focused tab
  as the white focus pill. No checkmarks, rings or icons in a tab.
- Labels are one line and never wrap or truncate (the bar sizes to its
  labels); keep them to one short word.
- Clicking a tab opens it. Focus moving across the tabs doesn't, so the pane
  below doesn't rebuild and take focus while you pass over a tab.
- Choices keep their own look: value rows (`PanelValueRow`, `SettingsPicker`)
  or a toggle, never tabs.
- A tab root on iPhone with more sections than fit side by side puts them in
  a menu button in the bar instead: the open section's icon and name with an
  arrow down, the system menu, dots under the bar and swiping between the
  pages (`CollectionSectionMenu`, John 2026-12-21). Never a row of tabs that
  runs off the screen.
- Identifiers: `<screen>.tab.<name>` for each tab (with the `.isSelected`
  trait when open) and `<screen>.tabs` for the track.

### Server cards (Library)

With more than one server the Library shows a card for each
(`ServerCardsView`; John, 2026-12-27) instead of a list of names: the
server's row (icon, name, "Kavita · 90 series", or what's wrong with it),
its libraries as chips with their counts, then the covers of the books last
read there, newest first. The row opens the server, a chip opens that
library, a cover opens its series. A server nothing was read on shows its
newest books. The covers have no title under them (`SeriesPoster.coverOnly`);
their badges and bars stay. The Mac has its sidebar instead.

- iPhone and iPad: `cardBackground`, contents `Space.l` from its edges; two
  cards side by side from 900 pt of room. The covers scroll inside the card
  and end in half a cover (`IPadShellLayout.shelfFit`). At the accessibility
  text sizes the row has no icons, so its lines start together and words
  don't break.
- Apple TV: the server's icon has the text's colour, as in Settings, since
  the light violet can't be read on the focused white button. The row and
  the chips share a line, eight covers fill the card below, so nothing is
  cut at its edge. Down from the tab bar lands on whatever is nearest in the
  first card's top line.
- No loading of its own: covers are Home's rows (`AppModel.home`) and the
  libraries come from `LibraryStatsStore`, both kept between launches.

### Library page rows (Apple TV)

A server's library page has three bands (John, 2026-11-29): the server name
and stats with its options (Random, Sort & View, reading lists, collections,
smart filters, Choose Libraries) as icon-only buttons at the trailing end of the
same row, the focused one's name in secondary text beside them (a long
server name shortens with "…" first); then the libraries and categories
alone on their row, left-aligned under the name; then the grid, with equal left and right
margins. The A–Z bar sits in the trailing screen margin
(`LibraryLayout.jumpBarBox`), never beside the grid taking its width.

Random is the first icon (shuffle), a button of its own and not only a sort
choice: a click sorts the library in Random order (`RandomOrder`), another
reshuffles. The name beside the icons reads "Random Order", then "Shuffle
Again". Focus stays on the button while the grid reloads.

### List layout (Apple TV)

Layout → List (`GridDensity.list`, in a library's Sort & View, and See
All's grid/list switch on a Home row) replaces the grid with rows (`SeriesList`): **two equal columns**
of focus platters across the 1,760 pt safe width, `Space.l` (40) between
the columns and `Space.m` (24) between rows. One full-width column would
be a runway (§1); two keep the left edge on the server name's line and the
right edge on the option icons' line. Rows read across, then down, and
start from the right column when the grid order is right to left (the row
itself never flips).

A row is a system button, 120 pt tall: a 60 × 90 cover (`Radius.small`)
15 pt from the platter's leading edge, top and bottom
(`SeriesListMetrics.coverInset`; the count at the other end keeps the
system's 30), with no title card when the cover is missing, `Space.m`, the
title in `.body` over a `.caption` `.secondary` detail line ("42 chapters ·
40% read · Server"), and at the trailing end the unread count as plain
secondary digits or a check for finished. Both lines are one line each and
always there, so every row is the same height and titles line up across
the columns. No progress bar and no badge plates in a row: the detail line
says the percentage. `LibraryBrowsingUITests.testListLayoutRowsAndMargins`
measures the columns, gaps and margin lines.

### Sort & View drawer (Apple TV)

A library's Sort & View is a 900 pt drawer on the right over the library
(`LibraryOptionsDrawer`), not a pushed page, so about half the grid stays in
view and changes live while the user adjusts it (John, 2026-11-29, like the
iPhone's slide-up sheet). The grid is locked, not dimmed, while it's open.
Tabs (`SectionTabBar`): Filter, Sort, Display. Every setting is a
`PanelValueRow` whose choices slide in on the choices panel. The top says
once whether the library uses Library Defaults or its own settings, with
Reset to Default and Library Defaults beside it; the Filter tab says on its
own line where the filters come from, with Use Defaults, and never shows a
"Default" row among the filters. Filters you can combine (status, genres)
use `PanelMultiChoiceList`: a circle per row that fills with a check, an
"Any …" row first, and the list stays open until Menu. Menu closes the list,
then the drawer, and focus goes back to Sort & View.

### Setting scopes

- Every setting a series (or a library) can override also has a global
  default for the profile, on the matching settings screen: reader settings
  in Default Reader Settings, library sort, grid order and filters in Library
  Defaults (linked from Settings, Customize Home and every library's options).
- Manga and PDFs each have a default for how pages open
  (`AppState.pdfReaderSettings(profile:)`): until a PDF setting is changed,
  PDFs follow manga's, left to right. Everything else in `ReaderSettings` is
  shared, on All Readers. Set as Default on a PDF sets the PDF default.
- The narrower value only overrides, one setting at a time: a series saves
  only the settings changed for it (`ReaderSettingsOverride`, never a full
  copy), so changing the global default changes every series that didn't
  change that setting itself (John, 2026-12-06). Changing a setting back to
  the default's value drops it from the series.
- Wherever a narrower value is set, offer "Reset to Default" next to it, and
  show when the current values already match the default.
- Use the same row names on both screens (`ReaderMenuItem.title`).
- Exempt only fixes that make no sense for every book. Before adding one,
  check it isn't the per-series value of an existing setting (the old "Shift
  by one" was just Cover on Its Own Page flipped).
  `tools/check_setting_scopes.py` checks every `ReaderSettings` field has a
  row in Default Reader Settings.

## 8. Focus

- Rely on system focus: `.buttonStyle(.card)` for artwork, the default style
  for buttons and rows. Custom styles (e.g. `ProfileTileButtonStyle`) scale to
  1.1 and add a shadow, nothing else.
- Every screen has a sensible first focus: the primary action (Continue on a
  series, the current profile in the picker, the first row in a form).
- Group regions with `.focusSection()` so moving down from a wide row of
  buttons lands somewhere predictable.
- A lone centered control under or above a row (Customize Home under the last
  Home shelf, Try Again in an error message) uses `.centeredFocusRow()`, which
  makes the full width a focus section. Otherwise focus only reaches it from
  the items directly above it.
- Never move focus without the user doing something, except restoring it when
  a screen appears.
- Scrolling containers must scroll back to the top when focus moves to their
  first item, so titles and the tab bar come back into view. Don't put
  `.scrollClipDisabled()` on a vertical scroll view that sits under a
  navigation title.
- Focusing the tab bar scrolls the visible screen back to its top, so the bar
  is never left half off screen (`TabBarScrollReset`, installed once in
  `RootView`). It finds the UIKit scroll view behind any SwiftUI
  `ScrollView`, `List` or `Form`, so new screens need nothing extra. Don't
  wrap a tab's content in a scroll view that offsets itself (custom
  `.offset` scrolling or a `ScrollViewReader` that pins content), since
  it can't reset those.
- Back (Menu) on Apple TV: on a scrolled-down page, Back first scrolls it
  to the top (`.backScrollsToTop()` on the scroll content). On a screen with
  a section or category row (Collection's sections, a Library server's
  libraries), the first Back from anywhere under the row puts focus on the
  row's selected button, never the first poster or the tab bar; the next
  Back goes to the tab bar or the page before. Put
  `.backFocusesSectionRow { … }` on the content under the row, setting the
  selected button's `@FocusState` (John, 2026-12-07). The series page has
  its own rule: Back from anywhere but Continue scrolls to the top, the
  tab bar showing (John, 2026-12-22), and puts focus on Continue,
  and Back on Continue leaves the page, scrolled or not (John,
  2026-12-08; `backScrollsToTop(enabled:)` stays off while Continue is
  there). Where tvOS's own focus search lands on the wrong neighbour, set
  it with `.defaultFocus(_:_:priority: .userInitiated)` on the region
  focus enters (the series page's bookmarks and chapters, its header), and
  use `.onMoveCommand` only where tvOS finds nothing in that direction.
- tvOS clicks only when its own focus engine moves focus; setting a
  `@FocusState` in code is silent. Leave single presses to the engine (the
  chapter rows, John, 2026-12-22). A held arrow that code takes over
  (`RemoteHoldCatcher`, since the engine's own repeat turns into a fast
  scroll to the end of the list) plays our click (`FocusClick.wav`) with
  each move.
- A column of short rows (the series page's header) gives each row its own
  focus section as wide as the column (`headerRow()`), or Up from an item
  further right than the row above skips it.
- A focus plate switches at once; animate only the lift. A fading plate
  leaves two items lit and its text unreadable on the way.
- A tab left for 10 seconds or more goes back to its top screen
  (`NavigationReset`), and so does one showing a page from behind a PIN
  screen when the app is left. A new tab gets `.navigationResetTab("<tag>")` in
  RootView and `.resetsNavigationWhenLeft(path:)` on its NavigationStack;
  keep state that should survive (a search query) outside the stack.

## 9. Look: the Ato design language

The app has its own look, built on system behaviour (2026-12-05; this
replaces "Apple's standard look everywhere", 2026-11-28). The source for it
is the App Color System and the Panel icon set; the protections stay:
Dynamic Type, bold text, minimum sizes, VoiceOver labels, contrast, Reduce
Transparency, Increase Contrast and Reduce Motion.

- **Icons: Panel.** Our own icon set, 98 glyphs (24 grid, 1.75 pt stroke,
  square ends, mitred joins, true circles; the 45° panel cut only on the
  outer frame of single-shape glyphs). They ship as SF Symbols custom
  templates in `App/Resources/PanelIcons.xcassets`, so they follow Dynamic
  Type, `.font`, `.fontWeight`, `.imageScale`, bold text and the tint.
  - Code names an icon by its SF Symbol name and draws it through the
    router: `Image(panelName: "house")`, `Label("Home", panelImage: "house")`,
    `UIImage(panelName:)`. `PanelSymbol.map` (Shared/Design/PanelSymbols.swift)
    turns 138 SF names into Panel glyphs, one meaning per glyph; a name it
    doesn't list draws Apple's symbol. A glyph that replaces no SF Symbol is
    named directly: `Label("Dictionary Sources", panelImage: "panel.dictionary")`.
    The app's own views that take `systemImage:` (settingsPage,
    SettingsPicker, IPadTabItem, RowActionLabel, …) route it the same way.
    iOS tabs use `Tab(value:) { … } label: { Label("Home", panelImage: "house") }`.
  - Icon trial: launch with `-panelIcons NO` and every icon draws Apple's
    symbol again (`PanelSymbol.isEnabled`), so one build shows both looks.
  - Apple's symbols stay only for system marks: checkmarks, chevrons,
    warning, share/download arrows, plain arrows, minus, `person.*` (except
    person.2 and person.badge.key), the series status set, profile avatars,
    the launch splash, and hardware pictures (the Apple TV remote, Apple
    Pencil, game controllers, devices; John 2026-12-06). A deliberate
    system symbol ends its line with `// system-symbol: <reason>`.
  - `tools/check_panel_icons.py` (CI) fails on `Image(systemName:)`,
    `UIImage(systemName:)` or a SwiftUI `Label`/`Button`/`Tab`/`Toggle`/`Menu`
    built with `systemImage:`, and on a `"panel.…"` name with no symbolset.
  - One style per bar or row group: never Panel and SF Symbols side by
    side, except the system marks above. Every icon sits in a `Label` with
    a title, or has an accessibility label. Toggles (Bookmark, Favorite,
    speaker, saved word, lock) have an outline and a filled form; a filled
    glyph means on/selected or transport (play, pause, stop). A selected
    tab keeps the outline in the tint.
  - New glyphs: drawn in the Panel source (project files
    `design/icons/panel-v2.1/`, README "Style rules"), then the symbolset
    and a map entry here. Don't draw a new icon with an SF Symbol that has a
    Panel meaning.
- **Color: the App Color System.** Violet is the accent and means
  tappable; orange means reading progress only (progress bars, unread
  counts, current page), and nothing tappable is orange. "Accent" in this
  guide means the violet tint. Text keeps 4.5:1 and glyphs 3:1 against
  their ground. John, 2026-12-06: Quiet tint on iPhone and iPad (Apple's
  grounds, labels and status colours, violet tint), Brand surfaces on
  Apple TV, no gradients in the interface.
  - **Where the values live.** `docs/colors/tokens.json` is the source.
    `python3 tools/make_color_assets.py` writes one colour set per role
    (Any + Dark) into each platform's own asset catalog (`Brand/` in
    `App/Sources-iOS/Assets.xcassets` and `App/Resources/Assets.xcassets`)
    and the Swift namespace `AppColor` (`Shared/Design/AppColor.swift`).
    Never edit those by hand; CI runs the script with `--check`.
  - **The tint** is the catalog's AccentColor (#6F459C Light, #BB97E8
    Dark on iPhone and iPad; #D1B5F6 on Apple TV), so `.tint`,
    `Color.accentColor` and system controls follow it.
  - **A filled button** uses `filledButtonStyle()`: `AppColor.tintFill`
    (#6F459C Light, #8B5DBD Dark) with a white label. A white label on the
    tint itself fails in Dark, so never fill with the tint; a selected chip
    uses the same pair.
  - **A bordered button** on a shared or Apple TV page uses
    `borderedButtonStyle()`, and an Apple TV page's content carries
    `readableButtons()` (`ReadableButton.swift`): with Increase
    Contrast or Reduce Transparency the Apple TV system plate turns light grey under white text.
    A `SettingsPage` does the same for its Form rows (`readableRows()`),
    where the focused row's text stays white on white in Dark.
  - **Orange** is `AppColor.progress` on covers, the reader slider and the
    current page, `AppColor.progressOnPage` on a plain page (deeper in
    Light), and `AppColor.badge` / `AppColor.onBadge` for unread counts.
  - **Status colours** stay Apple's (`.green`, `.red`, `.yellow`). John,
    2026-12-06: a good status (signed in, up to date) is green and a
    warning or failure (not signed in, failed download) is red, never
    orange. Text uses `AppColor.successText` / `AppColor.errorText`
    (deepened in Light for 4.5:1); glyphs use `.green` / `.red`.
  - Rule 9 (colour) in `tools/check_design_tokens.py` rejects literal
    colours, system blue and orange, a bare `.borderedProminent` and a
    literal hue as a tint.
- **Focus.** The system focus engine (lift, scale) stays. On Apple TV
  focused artwork (a poster, the series cover, a Continue Reading card, a
  See All tile) also gets a violet ring (`focusRing(_:in:)` or, inside a
  card button's label, `focusRing(in:)`; `AppColor.focus`); system
  buttons keep the system's focused platter.
- **The mark.** Apple TV Home shows the ato。 mark at the leading edge of
  the tab bar (`TVTabMark`); the other tabs don't.
- **Covers without a picture.** A row or card with the title beside its
  cover (History, Lists, Bookmarks, a library's list, the Continue Reading
  card) shows a plain stand-in; a poster's or a cover's own shows the title.
- **Apple TV Continue Reading.** With the Posters style, Home's Continue
  Reading row opens with the first series as a wide card (cover at poster
  size, title, place, bar, orange pages left and a filled Resume button);
  the rest follow as posters. The Card style shows every entry as a card.
- **Apple TV default font.** The app root and full-screen covers set
  `AppFont.ui(.body)`, so text without a font of its own is Pretendard.
- **Apple TV series page.** The title is DM Serif Display at `.title` (title1 on Apple TV)
  (`AppFont.title`); chapter rows carry the same marks as touch (orange
  unread dot, the 。 ring filled to your page, a quiet check when read),
  sized up (`SeriesPageMetrics`), and row details are Pretendard.
- **Reader overlays.** The options drawer, the Pages strip, the direction
  cue and the first-read tips use `AppFont` (Pretendard; page numbers in
  `AppFont.numbers`).
- **Light and dark.** Settings > Display > Appearance: Automatic (the
  device's setting), Light or Dark, on iPhone, iPad and Apple TV; rules in
  "Light and dark" below. The reader's bars follow its page (white or
  black, Automatic by default), not the app.
- **Shapes:** one shape family per layer (§5): chrome is capsules and
  circles, cards and panels `Radius.group`, covers `Radius.cover`.

No user-selectable app themes: Settings > Theme (from Theme Lab) was removed
on 2026-11-28 because it couldn't restyle Apple's own controls and screens
mixed the theme with system platters. Section labels use
`sectionLabelStyle()` or `SettingsHeader`, titles a text style.

### The app's name (`MangaCore/Models/AppName.swift`)

- **Written:** always lowercase "ato" with the Japanese full stop. With
  "Reader" it takes no space: "ato。Reader" (`AppName.written`); the mark on
  its own is "ato。" (`AppName.mark`). Never "Ato。", "ATO", "ato Reader" or
  "Manga Reader". Code uses the constants, not the literal. Where the
  mark alone is enough, use it: the Welcome title is "Welcome to ato。".
  The Info.plist has it twice: `CFBundleDisplayName` for the Home Screen and
  `CFBundleName` for the system's sign-in prompt.
- **Heard:** "Ato Reader" (`AppName.spoken`). Wherever the name or the
  mark shows, the accessibility label says "Ato Reader"
  (`AppName.spoken(text)` swaps it into a whole string), so VoiceOver never
  reads the full stop.
  `SettingsFooter` and the `settingsPage` title do this by themselves.
  Siri answers use `AppName.spoken`.
- **Siri phrases** keep `\(.applicationName)`; the Info.plist gives
  `CFBundleSpokenName` "Ato Reader" and the synonyms "Ato Reader" and "Ato"
  (`INAlternativeAppNames`), so "Continue reading in Ato Reader" works.
  Docs write the phrases as spoken: "… in Ato Reader".
- **Artwork:** the logo, app icon and Top Shelf art are drawn, not set in
  type; this rule is for text only.
- Identifiers keep the old name (bundle ID `com.rustedimac.MangaReader`,
  app group, keychain services, log subsystems, the Kavita auth key
  "Apple TV Manga Reader"): changing them would lose saved data or
  sign-ins.

### Light and dark (`Shared/Design/Appearance.swift`)

John (2026-12-04): "support dark mode, based on system settings". Settings >
Display > Appearance is Automatic (the default: the device's own Light or
Dark setting), Light or Dark, on iPhone, iPad and Apple TV. It is a setting
of the device, not of a profile. The Apple TV app was locked to Dark from
2026-11-25 until then.

- **Every screen is built for both.** Text is `.primary` / `.secondary`
  (or a `UIColor` label color), fills are system fills and grouped
  backgrounds, chrome is the Glass.swift helpers. None of these need a
  second value.
- **No `.white` or `.black` for text or fills on the page.** They are right
  only on a surface that is the same in both appearances: a cover and what
  sits on it (tags, the progress bar's track), a scrim over the page, a
  tinted button, a QR code's white card, a shadow, a mask, and the reader.
  A focused Apple TV plate is white with black text in both, like the
  system's, and needs a shadow so it has an edge on a light page.
- **A custom color has a value for each**: `Color(light:dark:)`, defined
  once with a name (`PosterPlaceholder`), or a color set with a Dark
  variant (`LaunchBackground`). Give the contrast against its ground in
  the comment: 4.5:1 for text, 3:1 for large text and for shapes.
- **Tint on a light page**: system blue text on white is 4.0:1, which is
  enough only at 17 pt semibold or larger. Smaller tinted text (a caption
  link, a status word) uses `.primary` or `.secondary`, or sits on a filled
  shape with white text.
- **Never `preferredColorScheme` or `\.colorScheme` to set the app's
  look**; `followsAppAppearance()` on the scene's root sets the window, so
  sheets, popovers, alerts and the keyboard agree.
- **The reader follows its page, not the app** (`Series/ReaderLook.swift`).
  Background Automatic (the default) is white while the app is light and
  black while it's dark; `readerChrome(light:)` then draws the bars and
  menus light over a white page and dark over a black or grey one, and
  every sheet or popover the reader opens sets
  `.preferredColorScheme(readerScheme)`. Pages and covers stay as printed.
  Book theme Automatic (the default) follows the app the same way: Dark
  while it's dark, its Light Theme pick (Light or Sepia) while it's light.
  The book reader keeps dark bars over every theme.
- **Check both**: every screen in Light and in Dark, on Apple TV, iPhone,
  iPad 13-inch and iPad mini. UI tests pin one with `-uiTestingAppearance
  light|dark`; unpinned tests follow the simulator (an Apple TV simulator
  is Dark and can't be switched).
- **Apple TV page ground is the brand's** (Brand surfaces): midnight
  #191023 in Dark, #FFFBF7 in Light (`AppColor.background`), drawn flat
  behind the whole app by `followsAppAppearance()` and behind full-screen
  covers by `tvCoverGround()`, whatever the Appearance setting. Pages stay
  transparent so it shows through; don't draw another page ground.

### Glass and transparency (`Shared/Design/Glass.swift`)

John (2026-11-29): use Apple's Liquid Glass, so the app follows the
device's own settings for it. The system draws the glass, so it follows
Clear / Tinted (iOS/iPadOS 26.1 Settings > Display & Brightness > Liquid
Glass), Reduce Transparency (frosted, almost opaque), Increase Contrast
(darker, with borders) and Reduce Motion. Never draw a hand-made blur or a
fixed translucent fill for chrome; those ignore every one of those settings.

- **System chrome is already glass** on iOS, iPadOS and tvOS 26 (tab bars,
  sidebars, navigation bars, sheets, popovers, menus, alerts). Don't cover
  it: no `toolbarBackground`, `UITabBarAppearance` or `presentationBackground`
  fills, and no `UIDesignRequiresCompatibility` key.
- **Custom chrome that holds controls** uses `glassChrome(in:)` (a shape)
  or `glassChromePanel()` (a full-bleed drawer, scrubber or choices panel).
  Below OS 26, or built with an SDK before Xcode 26 (CI's Xcode 16), they
  draw a system material, which follows Reduce Transparency and Increase
  Contrast too. Neighbouring glass shapes sit in `glassGroup()`.
- **iPhone/iPad reader bars** (`readerBarSurface`, `ReaderBarMetrics`): on
  26, floating glass capsules exactly one 44 pt button row tall plus 2 pt
  (48 pt), their sides on the content margin line (16 / 20 pt). End buttons
  sit 2 pt from the capsule's end, concentric with it; a bar that ends in
  text keeps 16 pt. Buttons sit edge to edge (each target has its own
  slack). Top bar: Close, then the series title over the chapter's number
  and title (`ReaderTitle.chapterLine`, "Chapter 12: The Pier" when the
  title lacks the number) and the time left, then Bookmark and Annotate;
  on an iPad wide enough the series and chapter share one line. The top
  bar starts 4 pt under the status bar; the bottom bar sits
  just above the home indicator, not a whole safe area above it. Bottom
  bar: Play, Pages, slider (small 14 pt thumb in a 44 pt touch strip; the
  system thumb doesn't shrink with `controlSize`), page counter sized for
  the chapter's widest value, all text primary (grey is faint on glass over
  a white page). Glyphs stop growing at `.xxLarge` (Large Content Viewer
  on long press). iPad: the bars are centered, at most 700 pt wide, clear
  of the window controls and resize corner. The options sheet keeps the
  system's own edges. The tap's page-number pill is Apple TV only (the
  bar has the number). Before 26: edge-to-edge material bars.
- **Information is never glass**: a glass capsule is what an iOS 26 button
  looks like ("Not a button, no button look"). Page numbers, the page
  timer, the reader's title and hint pills and the tags on covers use
  `infoPlate(in:)`: a flat dark plate with white text that turns opaque
  with Reduce Transparency and at least 80 % black with Increase Contrast.
- Glass is for the layer above the content. Rows, cards, posters and pages
  are content: no glass on them, and no glass on glass.
- `.glassEffect(` is written only in Glass.swift (the button-chrome lint
  flags it anywhere else).
- Check a change with Reduce Transparency on and off, in light and dark,
  over a white page and over a dark cover.

## 10. Checklist for a new or changed screen

- [ ] No text or focusable control outside the 60/80 safe area.
- [ ] Nothing focusable shorter than 66 pt; text buttons 240–760 pt wide.
- [ ] Every setting is a row (name left, value right); no side-by-side chips.
- [ ] Labels on one line; items side by side share one height.
- [ ] Every description, footer, dialog and error is 80 characters or fewer in total, or gone (§7 "Short text").
- [ ] Nothing focusable that does nothing (legends and help are plain text).
- [ ] Nothing that isn't a button looks like one: badges, counts and credits are flat text or plain tags.
- [ ] Slide-in panels use `.panelSlide(from:reduceMotion:)`; nothing moves with Reduce Motion on.
- [ ] Checked against docs/HIG_AUDIT.md "Checks for every new screen".
- [ ] Forms sit in `SettingsPage`; no row wider than 1,000 pt.
- [ ] Spacing uses `Space` tokens; focusable neighbours ≥ 40 pt apart.
- [ ] Only text styles (brand fonts via `relativeTo:`); nothing below `.caption2`.
- [ ] Shapes (§5): chrome (anything floating that holds controls) is `Capsule()` or `Circle()`; cards and panels `Radius.group`; covers `Radius.cover`; nested shapes concentric; one shape per row.
- [ ] Icons are Panel; Apple's symbols only for the system marks in §9; never both in one bar. Until the AppIcon PR lands: SF Symbols, listed for Panel.
- [ ] Tabs that switch sections use `SectionTabBar`; only real choices look like radio options.
- [ ] First focus is the obvious action; Menu goes back.
- [ ] Changes apply as they're made; no Save button (server form excepted).
- [ ] A switch or picker that shows or hides rows changes only what's below it: nothing above it moves (§7 "Switches add rows below themselves").
- [ ] Scrolling to the first item shows the title again.
- [ ] Any text that can be cut short has a way to all of it: long press on iPhone and iPad, focus on Apple TV (§7 "Cut-off text"); `tools/check_full_text.py` passes.
- [ ] Looks right with the largest Dynamic Type size and with Bold Text on (`AppFont` picks the heavier face; a font made any other way has to do it itself).
- [ ] Looks right in both Light and Dark, on every platform ("Light and dark").
- [ ] Floating chrome uses the Glass.swift helpers; reads with Reduce Transparency on and off.

## Layout tests

`App/UITests/DesignLayoutUITests.swift` walks the screens it can reach without
a server and checks the rules a test can measure: focusable elements are at
least 60 pt tall (system rows report a few points less than they draw),
everything focusable stays inside the safe area (with room for focus growth),
form rows aren't wider than the form column, and sibling rows don't overlap.
`assertUniformRowHeights` fails a screen where focusable items side by side
differ in height by more than 4 pt (a wrapped label).
`testSettingsValueSitsNextToChevron` measures value rows from the screenshot:
8–30 pt between the value and the chevron, chevrons in the same place on every
row with and without focus, and a toggle's On/Off ending in line with them.

Set `DESIGN_AUDIT_DIR` (as `TEST_RUNNER_DESIGN_AUDIT_DIR` for `xcodebuild`) to
also save a screenshot of every screen it visits to that folder. Those
screenshots are for local review only and must not be committed (see the
README's rule on sample content).
