# On Deck (iPhone and iPad)

John, 2026-12-05: "instead of a typical on deck (now reading) section on the
home page, i'd like to take a apple music/spotify approach of reducing the
viewer to the bottom row right above the menu in a widget form."

## What it does

- Closing the reader anywhere but at the end of the last chapter (once it's
  finished, PROGRESS_SYNC.md) leaves the series **On Deck**: a glass capsule
  with the cover, the title, and
  "where you stopped · Author" (the place first, so a narrow bar cuts the
  author, never the chapter; John, 2026-12-13). Nothing else (no progress
  bar, no buttons), except Read Aloud's controls for an EPUB when a Read
  Aloud player is set.
- A tap opens the reader on that chapter at its saved page (through
  `DeepLinkView`, which also asks for the PIN for a Blurred and Locked series).
- Holding it opens the shared series menu (docs/CONTROLS.md, "Series
  long-press menu"; John, 2026-12-20) with two items of its own after the
  title: **Go to Series** (the series page over the tabs with a ✕, as from
  Siri or a link; a Blurred and Locked series asks for the PIN; it zooms out
  of the bar and a swipe down shrinks it back in, John 2026-12-20) and **Mark
  Chapter as Read** (the chapter on deck; the bar moves on to the next
  chapter from its start, or comes off after the last one,
  `OnDeckRule.next(after:chapters:)`; a spinner shows while the server
  answers, and the Undo notice puts the read mark and the bar back; if another
  profile was picked meanwhile, the bar still moves on for who marked it and
  no Undo shows). An Ask Siri item, if one shows, comes from iOS itself: the
  app adds no Siri items to its menus.
- A sideways swipe puts it away (VoiceOver: the "Remove from On Deck" action):
  it keeps moving off the way it was swiped and fades out as it goes, never
  sliding back to its place (John, 2026-12-09). Reduce Motion: it goes at once.
- Finishing the last chapter takes it off. Opening another series replaces it.
- Continue Reading on Home stays as it was: On Deck is the one book you just
  closed, Continue Reading is the list of everything started.
- Apple TV: not for now (John, 2026-12-05). Its readers don't record entries.

## Opening from and closing into the bar (`ReaderCard`)

The whole reader moves as one card between the full screen and the bar (John,
2026-12-21, after recordings of Music's player: "as long as the card looks
natural"). `ReaderCard` lies over the window and shows pictures of the reader,
while the reader itself is hidden and saved, torn down or built out of sight.

- **Corners:** the screen's own (`UIView.effectiveRadius`) from the first
  moment, easing to the bar's as the card gets as small. Never square: a
  screen without round corners of its own gives the card `Radius.group`.
- **Path:** its top, its bottom, its sides and the page in it each have a
  spring. Closing, the top leads at full width, the sides draw in as it
  arrives and the bottom edge, off the screen until then, tucks in last.
  Opening is the way back: the bottom drops first, and the sides reach the
  screen's edges last.
- **The page** shrinks into the bar's cover, dissolving into it on the way;
  opening, the cover grows to where the page will be. Text and the vertical
  strip have no page to shrink, so they dissolve while the cover comes in.
- **The bar's row** (`OnDeckText`) rides the card's top edge. The bar itself is
  hidden while a card is up and takes over where it lands.
- **The card** turns from the reader's picture to frosted glass, and the
  screen behind dims with how much of it the card covers.
- **Smoothness:** the springs are Core Animation's and are sent off before the
  reader is saved and its cover dismissed (or put up), so iOS draws the frames
  by itself whatever the app does meanwhile. Don't draw this frame by frame
  from SwiftUI: a custom `Animatable` ran on the main thread and stood still
  for 0.17 s after a swipe.

**Swipe to close** (down, or right in the vertical reader; `ReaderCloseDrag`):
the card comes along with the finger from where the page is, keeps the finger's
speed when let go (with a slight bounce on the bar), and a swipe that doesn't
close springs back. Close and ⌘W take the
same path without the bounce; Escape on a keyboard during the opening turns
the same card around.

**Opening** from the bar: the card sets off, then the reader's cover comes up
under it with no animation of its own (`OnDeckZoom.open`,
`OpensUnderReaderCard`). The cover gives way to the reader once the card is full
and the reader shows its page (`readerShowedPage`, from the image readers, the
book reader and the link's error page), at most 4 s after opening. A reader
opened elsewhere (Home, a series page, a list, a link) opens with the usual
slide.

- **Where the bar is** comes from the measured tab bar or iPad menu
  (`BottomChrome.deckFrame`), so a series' first close has a place to land
  before its bar is laid out.
- **Reduce Motion:** the reader opens and closes with the system's usual
  presentation; a swipe slides it off the screen.
- A series that asks for the PIN opens with the usual slide (the PIN screen
  isn't the reader).
- A close with no bar to go into (end of the last chapter, On Deck off,
  another cover under the reader) sends the card down off the screen; a swipe
  sends it the way the finger was going.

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
  Removing a server removes the entries for its series.
- **Setting:** Customize Home > On Deck > Show On Deck, per profile, on unless
  turned off; turning it off also puts the current entry away.
- **Light/Dark:** system glass and label colors only.
- **Radius:** the bar is a capsule; the cover keeps its own small radius and
  sits `coverMargin` (14 pt) from the top, the bottom and the curved end:
  a round end and a square cover need real clearance (John, 2026-12-07). Both
  bars are 64 pt tall, so the cover is 36 pt.

## Read Aloud (EPUB)

The bar has a slot for a Read Aloud player: `ReadAloudSlot.shared.player`
(`ReadAloudPlaying`), set at launch to `BookReadAloud` (docs/READ_ALOUD.md).
EPUBs on deck (and a PDF being read or paused) get back / play or pause / forward; play starts reading from where the reader stopped, also when nothing
was playing. Back re-reads the sentence; pressed again within 2 s of that
press (`ReadAloudBackRule.window`) it goes to the sentence before and reads on,
like a music player's Back. The window counts only from a press, never from a
sentence starting on its own (John, 2026-12-06). Forward reads the
next sentence. A bar narrower than 340 pt (iPad mini upright) shows play
alone, so the title stays readable. `-demoReadAloud` installs a stand-in for tests and screenshots.

## Test hooks

- `-demoOnDeck` puts Demo Kavita's series 1, chapter 3 On Deck; `-demoOnDeck epub`
  marks it an EPUB. UI tests start with nothing On Deck (in-memory store).
- `-slowOnDeckZoom`: the card's motion runs ten times slower and starts a
  second and a half after the tap on the bar or the Close (a UI test's tap
  waits for animations to end), for screenshots of the card
  (`OnDeckZoomUITests`).
- MangaCore `OnDeckTests`, iOS `OnDeckUITests` and `OnDeckZoomUITests`, TESTING_GUIDE IOS-67 and IOS-72.
