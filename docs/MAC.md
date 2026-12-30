# Mac

The Mac app is the iPhone and iPad target (`MangaReaderiOS`, [IOS.md](IOS.md))
built with Mac Catalyst. Screens, readers, settings and saved data are the same
code; this page lists only what differs.

## How it's built

| | What | Why |
| --- | --- | --- |
| Approach | Mac Catalyst (`SUPPORTS_MACCATALYST`), not a native AppKit target. | The touch readers, the web-based book reader and the page views are UIKit. Catalyst runs them as they are. |
| Interface | `TARGETED_DEVICE_FAMILY 1,2,6`: the Mac idiom (`.mac`), at its own text and control sizes. | The iPad idiom scales the whole app to 77 %, which blurs text and shrinks every control. |
| Bundle id | `com.rustedimac.MangaReader`, the same as the other apps. | One App Store listing and purchase. |
| Sandbox | `App/MangaReaderMac.entitlements`, set for the Mac only: network client, folders the user picks (kept with security-scoped bookmarks) and the camera (Camera Look Up). | Data lives in `~/Library/Containers/com.rustedimac.MangaReader`. The App Store requires it. |
| Signing | "Sign to Run Locally", no team. | Runs on the Mac that built it. Logins then go to the file fallback in the sandbox (`KeychainSecretStore`), because the Keychain needs a team. |
| Extensions | The widget extension has Reading Today only (no Live Activity) and its own `App/WidgetsMac.entitlements`. The notification extension is embedded on iOS only (`platformFilter: iOS`). | The held notification it draws is an iPhone and iPad gesture. |

## Telling the Mac apart

- `Platform.isMac` is the Mac. `Platform.isPadOrMac` is iPad-size layout:
  covers, columns and menus.
- Never test the idiom for `.pad` to pick a layout: on the Mac it is `.mac`.
  `Platform.isPad` is for Apple Pencil and the iPad's floating menu only.
- `Platform.deviceName` says "Mac" in text such as "kept on this Mac".

## Windows

- **Main window** (`MacMainView`): a sidebar with Home, the servers, the
  Collection sections and the lists, and the page beside it, instead of the
  iPad's floating menu. Pages use the iPad's regular-width layout at every size (1280 × 820 to
  start, 800 × 600 at the smallest). The search field ends every page's bar.
  There is one: File > Main Window brings it back after it was closed. Links (a
  click on the widget) and opened files always go to it.
- A window's smallest size comes from `windowMinimum`: `.defaultSize` alone
  makes that size the largest one too.
- The **series page** shows the chapters beside the details once the page is
  900 pt wide.
- **One row at the top** of the main window and Settings (`sharesTitleBar`): the
  window's buttons sit in the sidebar's card, level with the sidebar button, the
  page's title and Search. The split view starts above the window's top, because
  the system puts the card a title bar's height under it. No `NSToolbar`: with
  one, macOS takes every click in that row. `MacBridge.setButtons` places the
  buttons, and again whenever AppKit lays the title bar out. With the sidebar
  hidden the page's bar starts after them (`MacBarPlace`, which moves the bar
  itself: UIKit has no margin that moves the sidebar button and not the page).
- **Settings** (⌘, `MacSettingsWindow`) is its own window with a sidebar. Each
  part shows the iPad's own rows (`IOSSettingsRoot.macPage`), so a new
  setting goes in the iPad's row and shows here too. Always 720 pt
  wide with a 216 pt sidebar; only its height changes, as in System Settings.
  See "Settings".
- A server's page is the one form there with a Save. Left with something not saved,
  by Back, for another part or with the window, it asks (`MacAsksToSave`). What
  leaves a page in that window goes through `MacServerSettings.leave`.
- Each page draws its **own bar**, as on iPad (`preferredBehavioralStyle = .pad`,
  `PageTitleAppearance`), under a title bar with no text. In the window's
  toolbar, titles can't find their content line, a linked page keeps the main
  window's buttons, and a corner drag to a small window drops the bar into the
  page for good.
- Every window says `isKeyWindow`. Use the window of a view, or
  `MacCommands.mainScene` for the main one.
- A sidebar row with a badge is picked by its `ForEach` id, not its `tag`: use
  the `MacPlace` as the id.
- **Reading windows** (`MacReadingWindow`): each series opens in a window of
  its own, one per series and profile. A page opens one with `readerCover`,
  which is a full-screen cover on iPhone, iPad and Apple TV. The windows close
  when the profile changes or their server is removed. Continue (`OpensReader.continues`) only brings an
  open window forward; a chapter or bookmark somebody picks opens in it. The
  window's own buttons close it, so the reader's bar has no ✕, and swipes don't
  close it.
- **In a window the bars sit beside the page** (`readerBarsDocked`). They are
  38 pt rows above and below it, always there. For manga they and the
  panels are the window's, in the app's Light or Dark, and a series' own background
  is the page's alone (`readerWindowScheme`); a book's rows have its theme;
  the top one is the window's title bar. The spaces that fit a page count the
  rows in. A small window has one row, on top, without the slider.
- **In full screen** a manga page has the whole screen. The same rows come over
  it from the top and bottom edge (`ReaderStrips`, `readerBarsAreRows`) when
  the pointer moves (more than the few points of a click) and go two seconds
  after it rests, unless it's on one. A page turn sends them away at once. A
  click on the page keeps them up until the next one
  (MangaCore `FullScreenBars`). A book's text always keeps clear of both rows, so
  no line moves as they come and go; its page number stands in the lower one's room.
- **A click turns no page.** Settings > Reader > Click to Turn Manga Pages
  brings the click zones back for manga, never for books, on this Mac only
  (`ReaderSettings.activeTapZones`). While it's off a double-click zooms
  anywhere on a page, so Double-Click to Zoom is only on or off.
- **Text in a book is picked like in any app** (`BookTextHold`): drag from
  letter to letter, double-click a word, triple-click a paragraph; ⌘C copies,
  a click or Escape clears. What else to do with it is in the right-click menu.
- What closes a reader calls `ReaderDismiss`: SwiftUI's `dismiss` does nothing
  while that window is the app's only one. SwiftUI doesn't call `onDisappear`
  when a window closes, and keeps its views in memory, so a reading window
  empties itself when its scene disconnects.
- A series behind the parental PIN closes its window when the app locks. A game
  controller and Siri's reader commands go to the window in front.
- A reading window has no `defaultSize`: SwiftUI sets it a moment after the
  window has taken its place. The window stays invisible until then.
- `pageWidth` tells the margin rules whether a page fills its room: 0 in the
  main window and its covers, infinite in a sheet (`MacCovers`) and in
  Settings.
- The main window opens at 1280 × 820, then at the size and place it was left
  at (`keepsMainWindowPlace`). macOS doesn't keep them, and a `defaultSize`
  isn't used for the window the app starts with but overwrites the saved one.
- A sidebar row draws its own fill (`MacSidebarRow`), the soft tint in front,
  behind and under a cover. The system's is the accent in front and grey
  elsewhere, and it replaces a `listRowBackground` once a row is picked.
- The number in a sidebar row gives way first, then the name's middle.
- The page has the arrow keys as soon as it opens (`MacPageKeys`), also one of tiles
  or rows that a click opens (`MacKeyPicks`). In Settings they go through the parts.
- Who is reading has a row under the list (`MacProfileRow`) when there's someone to
  switch to: more than one profile, or a guest. Its menu is File > Switch Profile's.
  A guest who read something is asked before the session ends.
- The pointer tints what it's over: `hoverFill` in the shared button styles
  (rows, chips, posters, bar icons) and sidebar rows. A new control that isn't
  one of these styles needs it too. A pressed control dims to 0.6 (`pressDim`).
- In a grouped form (`formRowTrailingLine`) a click anywhere in a row does what
  the row does (`FormRowButtonStyle`, `FormRowToggleStyle`), and only such a row
  lights up, in the shape its cell has (`FormRowHover`). SwiftUI hears no click
  in a row's margins, so `FormRowHover` passes those on. A control that shares
  its row with others sets `.borderless` itself, as on iPad.
- A `Picker` in a `Menu` needs `.pickerStyle(.inline)`: here the default puts
  the choices in a submenu.
- A full-screen cover fades in place (`FadingCover`, in every `fullScreenCover`
  here; `clearCover` for one the page shows through); the system's slides over
  the whole window. One that animates itself
  also needs `interactiveDismissDisabled()` (`CoverViewer`).
- Go to Series and a link to a series this profile knows are the main window's
  next page, with Back (`MacSeriesRequest`). A link that asks for a PIN or
  another profile first still covers the window.
- A press on the sidebar row that's open, or its key, goes back to its first page
  (`MacCommands.goToFirstPage`), and ends a search over it. The press is a
  recognizer that lets the list have the touch: with a SwiftUI tap gesture on its
  rows the list selected nothing.
- A library opened from a series' page has its row marked, but the list's own
  selection stays (`MacSeriesRequest.library`): the split view empties the page's
  stack when that changes.
- A question that removes something is a `confirmDestructive`, or an alert with
  `returnCancels`: it takes the keys while it's up, and Return is its Cancel.
- A menu's items take `menuInk()`: Apple's symbols come in the accent, the app's
  own icons in the text's colour.
- `UIApplicationSupportsMultipleScenes` is on for the Mac only: a build script
  sets it (`project.yml`), so the iPad keeps one window.

## Resizing

A drag of a window's edge passes every width, so what follows the width counts
at each pixel. An empty page beside the sidebar already takes most of a 60 Hz
frame, in UIKit's own layout.

- No plain width in the environment or in a `@State` near the top of a window:
  every page, bar and text under it is made again. Keep the answer that's
  needed (a `Bool`), or an object only its readers follow (`LiveWidth`).
- Work a layout out in the layout pass (`MarginRule`'s `GeometryReader` for
  the reading column, adaptive grid columns, `MacShelfPoster`), not from
  `onGeometryChange`: that lays the page out twice, first with the last
  width's numbers.
- Posters are as wide as their column (`posterWidth` is nil), so a new width
  moves them without drawing them again.
- Pictures, the series page's backdrop and Stats' charts are made for the new
  size once it has rested 200 ms (`RemoteImage.settling`), and are stretched
  until then.

To measure, step a window through its sizes in a Release build and count the
main thread's time, or the process's instructions when the Mac is busy.

## Text sizes

A Mac is read closer than an iPad and its own body text is 13 pt, so
`AppFont.pointSize` has a scale of its own here. No screen sets a size for the
Mac by hand.

| Style | Mac | iPhone and iPad |
| --- | --- | --- |
| Large title (page titles) | 26 | 34 |
| Title (a series' title; title 2 on iPhone and iPad) | 22 | 28 |
| Title 2 (Stats' figures) | 17 | 22 |
| Title 3, headline (a linked page's title, shelf and group headers) | 15 | 20, 17 |
| Body, callout | 13 | 17, 16 |
| Subheadline, footnote | 12 | 15, 13 |
| Caption, caption 2 | 11 | 12, 11 |

11 pt is the smallest: the Mac's own footnotes are 10 pt, too small under a
cover. The text of a book's page has its own size setting and isn't part of
this. Rows follow the text: 28 pt in a sidebar, 32 pt in Settings
(`MacWindowMetrics`, set on every page: a list resets it for the pages it
opens). A sidebar's headers are 11 pt semibold, smaller than its
rows. Section tabs and filter chips are 28 pt tall.

**Pages.** Every page of the main window has the large title in the title row,
after Back where there is one (`BrowseBar`). Pages of covers fill the window;
pages of text and cards keep the iPad's 700 pt column.

## Reading spaces

A reading window's size and place, picked from the Window Size button in the reader's
bar or the View menu (`ReadingSpace`). The window can be dragged to any size
from there. Each series remembers its space, and its size and place in it.

| Space | Keys | Starts at | Smallest |
| --- | --- | --- | --- |
| One Word (books) | ⌥⌘1 | 380 × 116, on top of other apps | 220 × 84 |
| One Sentence (books) | ⌥⌘2 | 540 × 164, on top of other apps | 300 × 120 |
| Mini | ⌥⌘3 | 300 × 427, on top of other apps | 220 × 300 |
| Tall (vertical reading and books) | ⌥⌘4 | 380 wide, the screen's height | 280 × 300 |
| One Page | ⌥⌘5 | 596 × 848 | 280 × 300 |
| Two Pages (not for vertical reading) | ⌥⌘6 | 1192 × 848 | 280 × 300 |

- **One Word** is Word by Word ([WORD_BY_WORD.md](WORD_BY_WORD.md)) filling the
  window: the word grows with it and never moves. **One Sentence** shows a
  sentence at a time; a click, Space or an arrow goes on. Both open paused, and
  their controls show only while the pointer is over the window
  (`MacWordView`). A drag anywhere moves the window. Behind them the pages keep
  One Page's size, so the saved place moves as in the page. The sentence it was
  left at is kept too, for the same page (`BookWordByWord.placeKey`). A
  sentence shrinks until all of it shows.
- **A book's lines** are about 70 letters at most (`BookLineLength`); the rest
  of a wide window goes to the margins. Under about 45 they aren't justified,
  except in Japanese and Chinese, which have no spaces between words.
- **Page Layout** for manga is the Mac's own (`AppModel.macLayout`): it starts
  on Automatic, two pages in a wide window, and never goes into the profile,
  which would take it to the iPhone. A series' own layout is shared as before.
- Two pages show only while both fit the window's height
  (`ReaderTouch.isOnePageWindow`). Two Pages shows them whatever the series'
  Page Layout is.
- **Keep on Top** (⌥⌘T) floats a window above other apps, but not above another
  app in full screen. Settings > Reader > All Readers > Keep Small Windows on Top is what a
  small space starts with.
- Under 520 pt wide or 420 pt tall the two rows become one, along the top
  beside the window's buttons, with the Window Size button in place of Play and Pages.
- Window level, saved frames, the window's buttons and full screen go through
  `MacBridge.bundle` (`App/MacBridge`), because Mac Catalyst can't call AppKit.

## The panels

Two panels stand beside the page of a reading window (`MacReaderPanels.swift`):
**Contents** on the left (⌥⌘P: pages, chapters or a book's images, and bookmarks)
and **Options** on the right (⌥⌘I). Find (⌘F) takes the place of Contents' tabs;
in a book the word found is marked until a click (⌘G goes on to the next).

- They stay open while you read, and as they were left on this Mac. The same
  button or key closes one; Escape leaves Find first, then closes the one opened
  last.
- The page keeps at least 480 pt (MangaCore `ReaderPanel.beside`). A panel without
  room is a popover from its button; with room for one, the older one closes.
  One Word, One Sentence and Mini only have the popover.
- One page or two is decided with the panels' width added back, so a panel makes
  two pages smaller and never one. A book column needs 45 letters
  (`BookLineLength.shortest`), 400 pt at most: in a 1280 pt window either panel
  leaves two columns, both leave one.
- Contents > Chapters has what's read by now (`MacChapterList`): the reader's own list
  is as it opened. Digits typed while it shows go to that chapter
  (`MacReadingWindowModel.typesNumber`).
- An edge can be dragged (`MacDragEdge`): Contents 200 to 360 pt, Options 260 to
  400, a double-click for 220 and 280, the same in every reading window. The panel
  follows the pointer over the page; the page takes its new size when it's let go.
- A panel is built the first time it opens and then kept outside the window
  (`built`) while it has room there. Building it each time took two frames. So `onAppear` runs once: what
  should happen at every opening goes by `isOpen`.
- `isMenuPresented` and a book's `panel` are only the popover. They stop clicks and
  keys, which a panel beside the page must not.
- Rows of Options are `MacOptionRow`: `MenuValueRow` and `PanelValueRow` draw
  themselves as one where `isReaderOptions` is set, so a new option goes in the
  shared menu and shows here too. On and Off are in one place, `MacOptionToggle`.

## Cards at a word and drawing

- Look Up and a highlight's options are cards that point at the word
  (`macWordCard`), 320 pt wide and as high as their text, up to 420 pt. The page
  doesn't move. Escape, a click outside or a page turn closes one; a click on
  another word moves Look Up there.
- The page gets the clicks beside a card (`PassesClicks`), so the system doesn't
  close it: `MacReadingWindowModel.pressed` does.
- A popover inherits no app data, no menu values and no button style. `macWordCard`
  hands them on.
- Apple's tool picker never shows on the Mac. Annotate puts `MacInkRow` in the
  bottom bar: pen, marker and eraser, six colors that show on white and on dark
  pages, three widths. `MacInk` keeps the choice on this Mac.

## Quick Look

Space shows the selected cover's series over the covers (`MacQuickLook`): the page
you stopped at, or the cover. Nothing is changed or sent: `AppModel.peek` and
`MacPagePictures.page` only read. Where a server gives no page without a trace
(OPDS, Calibre, folders, books, PDFs, a Suwayomi chapter that isn't on the server),
the cover stays. A series behind the parental PIN shows no more than its cover does.

## Keys, trackpad and menus

The keys are in [CONTROLS.md](CONTROLS.md), "Mac: trackpad, mouse and menu
bar", and in Help > Keyboard Shortcuts (`ReaderControls.mac`).

- `MacCommands` is the menu bar. The reader in a window hands itself over with
  `macReader(_:bars:close:)`; the Reader menu and the right-click menu
  (`MacPageMenu`) both act on that `MacReader`.
- Plain keys (Space, the arrows, Escape) stay with `ReaderKeyCatcher`, not the
  menus: a menu's key would not repeat and would win over a text field.
- Every menu key is in MangaCore's `MacKey`; `MacKeyTests` fails when two in a
  window are the same, or when Help leaves one out.
- What the front page can do reaches the menus through `macPage(_:)` (the Series
  menu, Refresh). A focused scene value stays a closed page's after Back, and once
  Settings had been in front the other windows' didn't come back until it closed:
  which window the menus act on is `MacFront` (`macFront(_:)`). An action holds its
  page's view: let go of it when the page goes (`letGo`), or neither is freed.
- `MacPageScroll` turns scrolls into page turns, for the page and book readers.
  A sideways one is handed on as the one-finger drag it stands for. The
  vertical reader's own pan takes scrolls (`WebtoonStripController`).
- The pointer hides two seconds after it stops on the page
  (Settings > Reader > Hide Pointer While Reading).

## Sidebar

- It is 180 pt at its narrowest, what "Reading Lists" needs under its server.
- `MacPlace` is what a row opens. A server's libraries share its page
  (`MacPlace.page`), so going from one to another doesn't load it again, and the
  page has no chips. A server with several leads to one of them (`settled`).
- The libraries come through `model.client(for:)`, like the page's: one the
  profile may not see is no row and in no count. They are kept with the
  `clientKey` they were loaded with, and none show under another. A sync leaves
  them; another login forgets them.
- Every list is a row and a page of its own (`MacListPage`); there is no Lists
  page. Anything that asks for a list's name in the main window (`listNamePrompt`)
  gets it in the list's row instead (`MacLists.naming`). A smart list's name is asked
  for first (`MacLists.asksSmartList`): its rules open next.
- A list's page is the window's: nothing on it may call `dismiss()`, which would
  close the window. `MacMainView` goes on to the next list after a delete.
- Covers dragged onto a row stay in the app (`MacCoverDrag`). Which rows take
  them, and what a drop adds, is MangaCore's `CoverDrop`.

- Every row has a right-click menu, made of what exists already: the settings
  pages' own question (`confirmRemoval`), Updates' and Downloads' own items. A
  guest gets no settings and no Remove; with a parental PIN Remove goes to the
  server's settings, which ask for it. A server's row in Settings has the same one
  (`MacServerMenuItems`).
- Under a server's libraries stand its reading lists, collections and smart
  filters, only the kinds it has any of (`macRows`, asked for with the libraries).

## The title row and the filter

- Each group of icons, and the field, is a `MacBarItem`: a tile of its own, since
  the system's glass is as white as the page in Light. An icon has 36 pt here
  (`BrowseBarMetrics.actionWidth`). `macTitleBar` says what the tiles leave the
  title; count a new one there, or the bar puts the last one (Search) into a menu.
- The row is there at once, greyed until the libraries are loaded.
- Sort is a menu too (`SortControl`).
- `MacFilterMenu` stands in for the Filter & Display sheet of iPhone and iPad and
  changes the same saved filter. A server that can't filter has no button. What is
  on stands under the title (`FilterToken`, `MacScopeLine`); how many that leaves
  is in the line under the covers, "7 of 60 series" (`MacSeriesPage.whole`).
- Under All Servers' results the page's buttons stay in their places, greyed.
- The rest of that sheet: Shelf Direction and Reading Direction are in the
  library's "…", Show Percentage Read and Show Author in the View menu.

## Search

- The field at the end of the title row is the only one, and it never moves
  (`MacSearch`, `MacSearchField`). It is 180 pt wide, 150 at the least; with less
  room it is an icon that opens in place, over the page's buttons. ⌘F puts the
  keys in it on every page.
- In a library, a list and Collection's pages, typing narrows the page
  (`MacSearch.here`). The line under the page says how many were found. A line
  under the title offers All Servers: the results every platform has, over the
  page. On Home, a series page and Stats the field searches all servers at once.
- The arrows go through the suggestions while the field keeps the keys
  (`MacSearch.step`); `MacBridge` hears them first, as a text field takes them.
- Escape, Back, the cross or an emptied field bring the page back as it was: it
  stays under the results (`MacSearchHost`) with its scroll place and selection.
- A library finds titles only, with its filter and its order, and asks its
  server (`LibraryFilter.title`, never saved) 0.3 s after the last letter. The
  covers found before stay until the new ones are there. OPDS can't look inside
  one section, so from two letters on (or one character of Japanese or Korean)
  the section is read to its end once, one page after the other, until the search
  is closed.
- The page with Browse and Surprise Me is under Home's empty field, and at
  Go > Search.
- SwiftUI doesn't tell whether a field in a bar has the keys, and `onKeyPress`
  doesn't reach it: `MacFieldKeys` hears it from UIKit, and Escape is a
  `closesOnEscape`.

## Selecting covers

- `macSeriesPage()` makes a page of covers one where they are selected
  (`MacSeriesPage`). `seriesNavigation` puts it on every stack's root and on the
  pages it pushes; any other page of covers that is pushed needs its own.
- A grid, list or shelf says what it holds with `macBlock`, each cover is
  `macSelectable`. A slot is a block and a series: Home can show one series twice.
- The rules are MangaCore's `PointerSelection`. iPhone's and iPad's Select mode
  (`SelectionSession`) isn't used on the Mac, but for the chapters of a series'
  page, where a click opens one (`SelectionSession.takes`).
- `MacPageKeys` is the page's first responder. It leaves the keys to a text field.
- UIKit gives a right-click to no gesture: `MacBridge` tells of it before the menu
  opens (`onSecondaryPress`), and the page selects what's under it.
- A cover watches only its own mark (`MacSelection.isSelected`), so a step of the
  selection redraws two covers and not the page. Keep what reads the whole
  selection in views of its own.
- Letters go to the next title that starts with them, as in Finder (`TypedWord`,
  `AlphabetIndex.starts`): there is no A–Z strip. A library in title order loads
  on until the title is there. Space counts only within a word.

- Select All loads what the page hasn't yet, then selects (`macLoadsRest`): a page
  of covers that loads in parts says how the next part comes.
- Marking several series says how far it is in the line under the covers
  (`UndoCenter.work`), with Stop, on whatever page is open.

## Cover size

- The slider at the end of the line under the covers (`MacCoverSlider`) sets one
  size, 82 to 190 pt, for the covers of every page that wraps them, on this Mac
  only (`MacCoverSize`). Until then it's the profile's poster size. Home's rows
  keep that one.
- The knob follows the pointer. The covers change once, after 0.15 s of rest or on
  letting go: 2,000 covers take 0.2 to 0.5 s, and laying out only those near the
  window while dragging still stuttered at every change of columns.
- Covers fill their row, so nothing is laid out until the number of columns
  changes (`CoverColumns`). Bigger and Smaller Covers go one column at a time.
- Under covers narrower than 110 pt the title has two lines, the second in the
  author's place (`isNarrowPoster`), so the caption keeps its height.
- A selected cover in view stays in its place, or else the middle one
  (`layOutCovers`). The lazy grid only estimates rows it never drew, so this
  scrolls to the cover, then corrects by where it really is.

## Tables

- A library, Favorites, a list and a server's collections and smart filters can be a
  table (`MacSeriesTable`): the page
  gives its sort as a `MacTablePlace`, and `SeriesGrid` draws one or the other.
  The choice is kept by place in `MacTables`, on this Mac only. The synced size
  List only says how a place without a choice starts.
- The rows are `SeriesListRow`s, so selecting, dragging, the menu and loading
  more are the covers'. The system's `Table` scrolls by itself, so it can't stand
  in a page, and brings its own selection.
- Updates, Bookmarks, Word List, History and Downloads are only tables
  (`MacCollectionPage`), on one view, `MacTable`. Their sort is kept by page in
  `MacTables` too. A row of a series is a `MacSeriesRow`; `MacRows` says what
  Return, Delete and the line under the page mean there. Bookmarks have several
  rows for one series, told apart by `MacSlot.item`. The Word List's rows aren't
  series: it has a `MacSelection` and `MacPageKeys` of its own.
- Day headings stand only while a page is sorted by that day (`TableLine.make`),
  and every table says a day the same way (`TableDay`).
- A bookmark's picture is asked for once its row has stood still, one at a time
  (`MacPagePictures`): a download, the page cache, then the server. Never from
  Suwayomi for a chapter it hasn't downloaded (it would ask the source), nor over
  OPDS (some servers count the page as read), nor where a page means the whole
  book (Calibre, folders, PDFs). The series' cover stays otherwise.
- `MacColumn.layout` has the columns' widths, for the header and the rows. In a
  narrow window the last columns go first.
- A right-click on the headings sorts, and ticks the columns that show; the edge
  between two drags. Both are kept by place in `MacTables`, on this Mac only. A name
  has the room the others leave. A column that had something in it stays while more
  rows load, and Last Read is there from the start on a server read from.
- A header sorts with the page's own sort. One the server can't sort by is plain
  (`MacColumn.sortable(on:)`): never sort what's loaded so far. Recent words and
  playlists keep their order, so their headers are plain too.
- Another sort, or a table for covers, is a new block: `renameBlock` keeps what's
  selected.

## Details beside the covers

- `SeriesPanel` is the series page in a narrow layout: `SeriesDetailContent` with
  `panel` set, so loading, read marks, downloads and menus are the same code. Add
  what both need there, and only layout in `SeriesPanel.swift`.
- It loads 250 ms after the selection rests. Until then it shows what the cover
  in the grid knows.
- A page narrower than `MacSeriesPage.roomWidth` has no room for it.
- Its edge can be dragged (`MacDragEdge`): 280 to 600 pt, 400 to start with, one
  width for every page of covers on this Mac. The covers keep 440 pt, so a
  narrow page shows less without changing the width (`DetailsBeside`).
- Over the chapters stand the first lines of the description and a line of
  genres; they leave when the chapters would have fewer than six rows. A short
  list of chapters leaves the description more lines. More opens the rest there,
  which scrolls so that four chapters stay in view.
- A series behind the parental PIN shows what its cover shows, no more.

## Undo

- Edit > Undo names the last change ("Undo Mark as Read") and has no time limit
  (`UndoCenter`, `SyncAppDelegate.validate`). There is no floating notice: for four
  seconds the line under the covers says what happened, with Undo beside it. A page
  without that line has it at its bottom edge (`MacPageNotice`).
- It never puts something older over something newer. Each change says what it left
  (`offerUndo(_:as:while:)`); once that is anything else, the Undo is gone. This is
  checked as the menu opens and again before it runs.
- Read marks compare what was read, not dates (MangaCore `ReadMarkUndo`), and ask the
  server first: he may have read on there with another app. If it doesn't answer,
  nothing is written, the line says so and the Undo stays for another try.
- A removed bookmark that was sent to a server can't be compared there: it keeps the
  six seconds of the other devices.
- `UndoCenter.asOne` makes one Undo of several changes.

- Edit > Redo makes the change again (`offerUndo`'s `redo`) where that asks no
  server: not read marks, nor a bookmark a server has.

## Open Recent and the Dock

- File > Open Recent has the ten last read, File > Continue Reading the first of them,
  the Dock menu the first five (`MacRecents`). There is no On Deck bar on the Mac.
- Entries and order are History's. The chapter's title comes from `RecentTitles`, kept
  on this Mac only and gone with its entry; without one the series stands alone.
  Two entries with the same title from two servers name their server.
- The menu items are named as the menu opens. The Dock shows an app's quick actions
  (`shortcutItems`), filled when a book opens or closes and as the app is left.
- A server Home stopped waiting for at launch has its mark in the sidebar.

## Home

- A row that runs on has arrows while the pointer is over it (`macRowArrows`): a click
  moves by the covers that fit, less one. A heading opens everything in its row.
- Continue Reading says where he is ("Chapter 3, page 14 of 20", MangaCore `placeLine`),
  the other rows the author. The server is named only where two have the same title.
  Each cover asks for its place once (`peek`), and again when Home's reload brings the
  series back changed, as after reading on another device. In between it follows what
  else loads it.

## Settings

- The parts hold other rows than the iPad's groups: Profile has the profile, Content
  Filters, the PIN and Shared Device; Notifications, Search and Lists are in Display,
  and so are Library Defaults, Covers and Series Pages, which Customize Home has on
  the other devices.
  Only the place differs: every setting keeps its key and its value.
- **Rows** are 32 pt, with a pop-up for three or more choices (`MacPopUpValue`), no
  icons, and every control on one right edge. `SettingsLink` draws the arrow of a row
  that opens a page; `isAction` rows ("Add Server…") have none. Lists of servers and
  the profile are taller. A page inside keeps the window's title, with a small arrow
  before it (`macSettingsTitle`).
- **Reader** is one page with its part on top (`MacReaderPartPicker`). Each part's last
  row resets what that part shows and nothing else (MangaCore `ReaderPart`), with Undo.
  Look Up and preloading aren't reset, nor what a series set for itself. An open
  book or chapter follows a change at once (`MacReadingWindow`).
- **Click Zones** open under their switch (`MacClickZones`). The layout is every
  device's, the switch this Mac's. With the layout Disabled elsewhere no card is lit,
  and nothing is written until one is picked.
- **Search** (⌘F, `MacSettingsSearch`): a row is named with `.settingsRow("…")` and
  listed in `MacSettingsEntry.all` under that name, with other words for it.
  tools/check_settings_search.py fails when a row is missing. A row that isn't there
  now (a switch is off, it's on a page inside) leads to the one that brings it.
- **Diagnostics** is in the Help menu while Option is held (`SyncAppDelegate`: SwiftUI
  has no such items), not in the sidebar.

## What the Mac leaves out

- Slide for Brightness: an app can't dim a Mac's screen.
- The reader's Orientation setting: a window has no orientation.
- The app's own folder as a Folder server: it sits inside the sandbox, where
  Finder doesn't show it. Any other folder can be picked.
- Read Aloud's Live Activity: Mac Catalyst has them only from macOS 27.3.
- Send to Anki: it needs AnkiMobile.
- Voice search: macOS has Dictation in every text field.
- Annotate's taps with two and three fingers: Undo and Redo are on the top bar.
- The camera in the Word List: Add from Picture (also File > Add from Picture and
  dropping one on the page) reads a picture the same way.
- PDFKit's `selectionForWord(at:)`: it stops the app, so `PDFTextSelection`
  finds the word in the page's text.

## Buttons and scroll bars

- The Mac gives a `Button` with no style a grey box, so the app's root sets
  `.borderless`, which is what iPad does by itself. A `Menu` then draws only
  the first text or icon of its label: give one with more `.buttonStyle(.plain)`
  (`MenuValueRow`).
- The system's filled button turns grey in a window behind another, with a
  white label on it: `filledButtonStyle` draws its own. `glassChrome` adds a
  thin line, because glass loses its edge there.
- With a mouse connected, `scrollIndicators(.hidden)` still shows them. Use
  `.never`.

## Full-screen covers and sheets

- What asks for one line or a note is a `MacFieldDialog`: a system alert stacks its
  buttons when it has a field. It keeps its own text.

Mac Catalyst runs their content once before it has the environment, so a screen
that needs `AppModel` there crashed (Look Up in a small window).
`App/Sources-iOS/Mac/MacCovers.swift` passes the model and the button looks to
every `fullScreenCover` and `sheet`; call them as on iPhone and iPad. One that
needs another required environment object must set it itself.

A sheet can't be dragged down, and a click beside it does nothing, so
`slideUpSheet` puts a ✕ on it. A popover closes with a click beside it.

## Run it

```
xcodegen generate
python3 ~/Developer/Agentic/_ci/mac_slot.py build -- xcodebuild build \
  -project MangaReader.xcodeproj -scheme MangaReaderiOS \
  -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath <folder>
open <folder>/Build/Products/Debug-maccatalyst/MangaReader.app
```

It needs no simulator. CI builds it in the iOS job ([CI.md](CI.md)).
