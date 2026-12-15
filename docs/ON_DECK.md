# On Deck (iPhone and iPad)

John, 2026-12-05: "instead of a typical on deck (now reading) section on the
home page, i'd like to take a apple music/spotify approach of reducing the
viewer to the bottom row right above the menu in a widget form."

## What it does

- Closing the reader anywhere but the last page of the last chapter leaves
  the series **On Deck**: a glass capsule with the cover, the title, and
  "where you stopped · Author" (the place first, so a narrow bar cuts the
  author, never the chapter; John, 2026-12-13). Nothing else (no progress
  bar, no buttons), except Read Aloud's controls for an EPUB when a Read
  Aloud player is set.
- A tap opens the reader on that chapter at its saved page (through
  `DeepLinkView`, which also asks for the PIN for a Blurred and Locked series).
- Holding it opens its menu (John, 2026-12-13): the whole title and line
  with Copy (`FullTextSection`), then **Go to Series** (the series page over
  the tabs with a ✕, as from Siri or a link; a Blurred and Locked series asks
  for the PIN), **Favorite**, **Add to List** (`CollectionMenuItems`),
  **Download** (Next 5 Unread, Next 10 Unread, Unread Chapters, from where the
  series continues; not for a guest) and **Mark as Read** (the chapter on
  deck; the bar moves on to the next chapter from its start, or comes off
  after the last one, `OnDeckRule.next(after:chapters:)`; a spinner shows while the server answers, and the Undo notice puts the read mark and the bar back). An Ask Siri item, if
  one shows, comes from iOS itself: the app adds no Siri items to its menus.
- A sideways swipe puts it away (VoiceOver: the "Remove from On Deck" action):
  it keeps moving off the way it was swiped and fades out as it goes, never
  sliding back to its place (John, 2026-12-09). Reduce Motion: it goes at once.
- Finishing the last chapter takes it off. Opening another series replaces it.
- Continue Reading on Home stays as it was: On Deck is the one book you just
  closed, Continue Reading is the list of everything started.
- Apple TV: not for now (John, 2026-12-05). Its readers don't record entries.

## Opening from and closing into the bar (`OnDeckZoom`)

Like Music's mini player and its full player (John, 2026-12-13 and
2026-12-14, with recordings of Music as the reference). The motion is
Apple's own zoom transition (iOS 18): the bar is the zoom's source
(`matchedTransitionSource`, clipped to its capsule; each iPhone tab's bar
has its own id, the iPad bar `onDeck.pad`), and the reader's full-screen
cover zooms out of it (`navigationTransition(.zoom)`). Dismissing that
cover zooms it back into the bar, however the reader closes. Apple
publishes no code for Music's own player; this is the public transition
that moves the same way.

What the system doesn't do, the app does:

- **The first frame shows the reader**, not an empty loading screen: the
  cover zooms out with the picture of the reader as it was last left
  (`OnDeckZoom.keepPicture`, in memory, the series on deck only, and only
  while the window is the same size), or else the series cover in the
  middle of the reader's page color. It fades off once the reader shows its
  page (`readerShowedPage`, from the image readers, the book reader and the
  link's error page), at most 4 s after opening.
- **Swipe to close** (down, or right in the vertical reader) is the
  reader's own (`ReaderCloseDrag`): it moves the whole reader with the
  finger. The zoom's own swipe and pinch to dismiss are off
  (`interactiveDismissDisabled`), so they never take the page's swipes,
  pinches or scrolling. A swipe that closes into On Deck skips the slide off
  the screen: the reader springs back to full size while the zoom shrinks
  it into the bar (`ReaderCloseDrag.zoomsOnClose`).
- **Reduce Motion:** no zoom; the reader opens and closes with the system's
  usual presentation.
- A series that asks for the PIN opens as before (the PIN screen isn't the
  reader).
- A reader opened elsewhere (Home, a series page) opens and closes as
  before; the bar then comes up from the bottom.
- A close that doesn't leave the series On Deck (end of the last chapter,
  On Deck off) has no bar to zoom into: the system's own dismissal plays.

## Where it sits

- **iPhone** (and iPad in Split View, which has the system tab bar): as wide
  as the tab bar and centered on it, `OnDeckMetrics.phoneGapAboveTabBar` over
  it. The tab bar is measured (`TabBarProbe`): in landscape its safe area
  starts higher than its top, and a fixed inset left the bar 40 pt up and
  wider than the tab bar.
  It floats over the tab's pages, and while it shows every page leaves
  room at its end for it (`ipadTabMenuClearance`, set to the bar's height
  above the safe area plus `phoneAir`, applied by each page's margin rule
  inside its NavigationStack), so the last row scrolls clear of it, as in
  Apple Music (John, 2026-12-13). A safe-area inset on the tab didn't reach
  Forms, Lists or pushed pages. Its place follows the tab bar only once
  the tab bar settles for a layout (window and text size): following the
  tab bar's bounce on every tab tap made it shake (John, 2026-12-13).
  The settled frame isn't re-read while the layout stays the same, so a tab
  bar that minimizes on scroll (none does today) would need a new trigger.
- **iPad** (floating menu, `IPadTabMenu`): always the left of the bottom row
  (John, 2026-12-05), on the menu's line and as tall as it, from the leading
  edge (`IPadTabMenuMetrics.edge`). Its width is the room up to the menu's
  measured frame (`BottomChrome.menuFrame`) less `groupGap`, at most
  `padMaximumWidth`; on iPad mini upright that is about 272 pt and the text
  truncates. Never above or over the menu, so tabs need no extra room.
- Hidden while the keyboard is up, like the tab bar.
- **Legible over any page:** both lines are primary text (grey is faint on
  glass). On iOS 26 or later the page's end room is an empty safe-area bar
  (`BottomClearance`) with the soft scroll edge, so what scrolls under the
  bar (and the iPad menu) is softened as under the tab bar; in landscape
  poster titles had shown through the glass beside the bar's text
  (2026-12-13).

## Where it says you are (`OnDeckLabel`)

| The chapter | Shows |
|---|---|
| Has a chapter number | "Chapter 12" ("Vol. 3 · Ch. 12" when the title names a volume) |
| A volume without a chapter number | "Volume 3" |
| The only chapter (one-shot, PDF, single book) | "Page 42 of 180"; an EPUB shows its section title, else "42% read" |
| Anything else | its own title ("Special") |

## Rules it follows

- **Content levels:** a Hidden series never shows; a Blurred one shows with
  its cover blurred (`AppModel.onDeckCoverIsBlurred`), and opening it asks for
  the PIN as its page does. A server that is gone or turned off for the
  profile hides it.
- **Profiles and guests:** one entry per profile, kept on this device
  (`OnDeckStore`, UserDefaults key `mangareader.ondeck.v1`, not in `AppState`,
  not synced). A guest's entry lives in memory and goes when the session ends.
- **Setting:** Customize Home > On Deck > Show On Deck, per profile, on unless
  turned off; turning it off also puts the current entry away.
- **Light/Dark:** system glass and label colors only.
- **Radius:** the bar is a capsule; the cover keeps its own small radius and
  sits `coverMargin` (14 pt) from the top, the bottom and the curved end:
  a round end and a square cover need real clearance (John, 2026-12-07). Both
  bars are 64 pt tall, so the cover is 36 pt.

## Read Aloud (EPUB)

The bar has a slot for a Read Aloud player: `ReadAloudSlot.shared.player`
(`ReadAloudPlaying`). None is set in the app today, so EPUBs on deck show no
controls. With a player set, EPUBs on deck get back / play or pause / forward; play starts reading from where the reader stopped, also when nothing
was playing. Back re-reads the sentence; pressed again within 2 s of that
press (`ReadAloudBackRule.window`) it goes to the sentence before and reads on,
like a music player's Back. The window counts only from a press, never from a
sentence starting on its own (John, 2026-12-06). Forward reads the
next sentence. A bar narrower than 340 pt (iPad mini upright) shows play
alone, so the title stays readable. `-demoReadAloud` installs a stand-in for tests and screenshots.

## Test hooks

- `-demoOnDeck` puts Demo Kavita's series 1, chapter 3 On Deck; `-demoOnDeck epub`
  marks it an EPUB. UI tests start with nothing On Deck (in-memory store).
- `-slowOnDeckZoom`: from the first tap on the bar, the window's animations
  run ten times slower and the zoom in and out starts a second and a half
  after the tap (a UI test's tap waits for animations to end), for
  screenshots of the zoom (`OnDeckZoomUITests`).
- MangaCore `OnDeckTests`, iOS `OnDeckUITests` and `OnDeckZoomUITests`, TESTING_GUIDE IOS-67 and IOS-72.
