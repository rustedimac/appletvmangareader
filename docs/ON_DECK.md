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

## Opening from and closing into the bar (`OnDeckMorph`)

Like Music's mini player and its full player (John, 2026-12-13, with a
recording of Music as the reference; it replaced a genie close). The reader
is one rounded card, shaped by MangaCore `OnDeckCard` at each `progress`
(0 the bar, 1 the whole reader):

- The card's top moves between the bar's and the screen's; its sides lag
  behind (`sideLag`), so it rises out of the bar before it widens, and
  narrows onto the bar as it lands. Corners go from the bar's capsule to
  the screen's.
- The reader inside keeps its shape: scaled to the card's width and pinned
  to its top, so a short card shows the reader's top.
- The bar fades out between a tenth and half of the way (and back in over
  the same stretch on the way back, so it is whole before the card lands and
  the page behind doesn't show through its text for long). The reader in the card shows only from a quarter of the way
  and fully from just past half (`readerOpacity`): on the way back it is
  gone while the card is still well above the bar's size, so no squeezed
  ghost of the reader's top bar sits over the bar as it lands.
- The motion is a spring (`OnDeckCard.spring`, 0.7 s response, 0.88
  damping: most of the way in about 0.4 s, settled by 1.2 s), stepped once a
  screen frame. A frame counts at most a 30th of a second, so a busy first
  open pauses the card instead of making it jump to its end.

**Opening** (a tap on the bar; a series that asks for the PIN opens as
before): the reader's cover comes up with no slide and a clear background; the reader's loading screen has the page color the reader opens with (its Background, Automatic resolved against the app) from the first
frame (on the system background it read as a white card); its view is drawn as the card (a transform and a
rounded mask on the cover's view, removed at the end), live, growing out of
the bar.

**Closing** into On Deck (Close, swipe down or right, ⌘W, in the image
readers and the book reader): the reader, bars and all, is pictured as it
is on screen and dismissed at once with no slide; the picture is drawn as
the card in a pass-through window over the app and shrinks onto the bar,
which appears in place without its slide up.

- After a swipe to close it starts from where the finger left the reader
  (`ReaderCloseDrag.visualFrame`), with no slide off the screen first
  (`ReaderCloseDrag.morphsOnClose`).
- **Reduce Motion:** nothing moves: the reader opens with the system's
  presentation, and on close the picture fades out while the bar fades in
  (0.25 s).
- A close that doesn't leave it On Deck (end of the last chapter, On Deck
  off, a Hidden series) closes as before. With no bar to aim at, a
  cross-fade.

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
- MangaCore `OnDeckTests` and `OnDeckCardTests`, iOS `OnDeckUITests`, TESTING_GUIDE IOS-67 and IOS-72.
