# Remote and controller button map

The same map is in the app under **Settings > Remote and Controller**, built
from `ReaderControls` in MangaCore, so change both together.

The scheme John chose is in docs/READER_CONTROLS.md section 10. One input
does one thing: **holding Play/Pause (half a second) opens the reader
options in every reader**, deliberately not one easy press away. A
Play/Pause press plays: auto-scroll in the vertical reader, a page-turn timer
in the page reader. A light tap on the touch surface (not a click) shows the
page number, with a "Hold for options" hint in the corner. It stays up while
you turn pages (click or swipe, zoomed or not) until the next tap or Menu.
Menu (Back) closes one thing at a time before it closes the reader. The first
few times each reader mode opens, a hint at the top of the screen says this,
and the same list is at the bottom of the reader options under **Controls**
(on iPhone and iPad a group that shows only while a game controller or
keyboard is connected, with only the connected one's list).

**Tutorial.** The first time a reader opens, the app offers a short
controls tutorial on a bundled sample comic (Pepper&Carrot episode 1, CC BY
4.0, see docs/TUTORIAL_SAMPLE.md). Each step names one input with a caption
and moves on when it's done; Menu leaves it. Replay it from Settings >
Remote and Controller > Learn the Controls. Steps: `ReaderTutorial.steps(for:)`.

Speeds (auto-scroll and the page timer) are named steps, never numbers:
Very Slow, Slow (the default), Medium, Fast, Very Fast.

## Page reader

| Siri Remote | Does |
| --- | --- |
| Hold Play/Pause | Reader options |
| Play/Pause | Turn pages on a timer (start or stop) |
| Tap the touch surface | Show the page number and reading info; they stay up through page turns and zoom until the next tap (or Menu) |
| Swipe or click left / right | Turn the page (follows the reading direction); pans first when zoomed |
| Left / right on a split wide page | Slides the whole page across to its other half on a quick spring (not with Reduce Motion); the next press turns the page |
| Left / right on a 4-koma page | The next / previous two panels, then the next or previous page. Up and down pan, as on any zoomed page |
| Hold left / right | Flip through pages: after half a second about 3 pages a second, then 5, then 10. The page number shows while flipping. Stops on the chapter's first or last page. On a 4-koma page, steps pair by pair |
| Click up | Bookmark the page, or remove the bookmark (pans up first when zoomed). The notice reads "Bookmarked page 3 · Press Up again to remove". A swipe never bookmarks |
| Click down | Page thumbnails (pans down first when zoomed). A swipe never opens them |
| Click down / up, zoomed with Half Page | Next / previous half page, in reading order. Down on the last half turns the page and opens the next one on its first half; Up on the first half goes back to the previous page's last half |
| Swipe while zoomed (or Fit Width / Fit Height) | The view moves the way your finger goes (swipe right to see more of the right side); it stops at the page's own edges, never showing the black bars beside it. With Natural Scrolling on, the page follows your finger instead |
| Hold Select | Zoom in, as soon as the hold time (0.5 s) passes, while still held. Letting go keeps the zoom |
| Click | Zoom out, right away (retries a page that didn't load) |
| Click after jumping pages | Go back to the page you were on, while "Click to go back to page 12" shows |
| Menu (Back) | Close the options or thumbnails, hide the page number, zoom out, stop the timer, then close the reader |

## Vertical (webtoon) reader

| Siri Remote | Does |
| --- | --- |
| Hold Play/Pause | Reader options (stops auto-scroll) |
| Play/Pause | Start or stop auto-scroll |
| Tap the touch surface | Show the page number and reading info; they stay up while you scroll until the next tap (or Menu) |
| Swipe up / down | Scroll, with momentum. The strip trails the finger closely and evenly; the little roll of a finger lifting off is ignored, and only a real flick coasts. While auto-scrolling: faster / slower. |
| Click up / down | Scroll a step; clicks in a row add up without the strip changing speed abruptly; hold to keep scrolling, and letting go eases to a stop. While auto-scrolling: faster / slower, for this reading only (the options save a speed). |
| Click left / right | Previous / next page |
| Click | Retry a page that didn't load |
| Click after jumping pages | Go back to the page you were on, while "Click to go back to page 12" shows |
| Menu (Back) | Close the options, hide the page number, stop auto-scroll, then close the reader |

The reader options set the speed for auto-scroll (vertical) and the page
timer (page reader). There is no Start button there: Play/Pause in the reader
starts and stops both (the ▶ button in the chrome on iPhone and iPad).

**Flipping fast.** In the page reader, keep left or right held (a click held
on the edge of the touch surface, the ring of the click pad, or a controller's
d-pad). The first press turns one page as usual; after half a second pages
flip on their own, about 3 a second for the first few, then 5, then 10, until
you let go. The page number shows while they flip and for a moment after.
Flipping stops on the first or last page of the chapter: the chapter card and
the next chapter need a press of their own. It doesn't run while the page is
zoomed or has more to pan to (there, the arrows pan). A swipe never flips.
**Going back after a jump.** Opening a page 3 or more pages away with the
page thumbnails (or the page slider or Pages strip on iPhone and iPad) remembers
the page you were reading. On Apple TV "Click to go back to page 12" shows
above the page number for 8 seconds, and again whenever a tap shows the page
number; a click while it shows goes back. In the thumbnails that page is
marked "Before". On iPhone and iPad a small ↩ button with the page number sits
above the page bar while the controls are up. Going back swaps the two pages,
so the same press returns to where you looked. Looking further ahead keeps the
first page, the one you were reading. Reading on for 5 pages, or opening
another chapter, forgets it.

**Keep Zoom.** On by default (reader options, under Click to Zoom; default
in Default Reader Settings). A zoomed page stays zoomed when the page turns:
the next page opens at the same zoom, at the corner reading starts from (top
right for manga, top left for left to right), and turning back opens the page
before at its end. Menu or a click still zooms out. Switched off, a page turn
zooms back out. Apple TV only for now: on iPhone and iPad a zoomed page
doesn't turn.

**Natural Scrolling.** Off by default (reader options, under Keep Zoom;
default in Default Reader Settings). Off, a swipe on a zoomed page (or one
bigger than the screen with Fit Width or Fit Height) moves the view the way
your finger goes, like moving focus: swipe right to see more of the right
side, swipe down to read further down. On, the page follows your finger, like
dragging a photo on a phone. Apple TV only: on iPhone and iPad your finger is
on the page, so it always follows the finger.

**Half Page zoom.** The last choice of Click to Zoom (after 1.5×, 2× and 3×;
also in Default Reader Settings, and per series like every reader option).
Holding Select zooms to the first half of the page instead of a fixed
magnification: each page shows as its top half, then its bottom half, as big
as fits the screen. The two halves overlap by an eighth of the page around the
middle, so the last lines of the top half show again at the top of the bottom
half. Click down for the next half and up for the one before.
A two-page spread is four steps (right to left: top right, bottom right, top
left, bottom left; left to right: the mirror); a single page is two (top,
bottom); a wide scanned spread shown as one page reads as two columns. Down on
the last half turns the page and opens the next one on its first half, still
zoomed, so reading on needs only Down; Up on the first half goes back to the
previous page's last half. Up and Down presses don't bookmark or open the
thumbnails while zoomed this way (zoom out first). Left and right, swipes and
Natural Scrolling work as on any zoomed page; after a swipe, Down carries on
from the half nearest the middle of the screen. With Keep Zoom, a left or
right page turn opens on the first half (or, reading back, the last). The
zoom badge shows a small map of the spread's halves with the current one
filled, and "2 of 4". Apple TV only; iPhone and iPad keep 1.5×, 2× and 3×.
Demo flag `-readerHalfPage 1`.

**Direction arrow.** When a book opens, a see-through arrow shows in the
middle of the screen for about a second and a half, pointing the way the book
reads: left for right to left (manga), right for left to right, down for
vertical scroll. It fades on its own; any press, swipe, tap or controller
button takes it away at once and still does its usual job. Turn it off with
Direction Arrow in Default Reader Settings, or for one series in the reader
options (Reset to Default goes back to the default).

**Time left.** Next to the page number the reader says how long the rest of
the chapter takes at your own pace: "12 / 40 · 6 min left" (on iPhone and
iPad, after the chapter name in the top bar). It times each page until you
turn it forward and uses the middle value of your last 30 pages in that
series, so one long pause or a few quick flips don't move it. Pages flipped in
under a second, pages left open for more than three minutes and time with the
options open don't count. It shows after five timed pages in a series; before
that it borrows your pace from other series read the same way (paged or
vertical). The pace is kept per profile on the device only: it is not synced,
never sent to a server, and nothing is kept from a guest. On Apple TV the same
tap shows the time of day in the bottom left corner.

**Page thumbnails.** Left and right move one page, up and down 10 pages.
Holding up or down keeps jumping 10 pages, faster after 3 seconds. Holding
left or right moves page by page, and after 3 seconds skips 10 pages at a
time. Letting go stops at once. A move left always plays the same short tick
and a move right a slightly higher one.

**Page timer ring.** While the page timer runs, the "Page timer · Slow" badge
at the bottom has a small ring that fills clockwise and closes as the page
turns. It shows no numbers. Any page turn (the timer's or yours) starts a full
interval. Zooming in pauses the timer and hides the badge; zooming out resumes
from where it was. Opening the options stops the timer, and it stops at the
end of the chapter. With Reduce Motion the ring moves in small steps. On Apple
TV the screen saver stays away while the timer or auto-scroll runs.

**Page timer border.** In the last 5 seconds before the page timer turns the
page, a border around the screen fades in from clear to 90% opacity, so you
can tell the turn is coming out of the corner of your eye. Pick its colour (or
Off) with Timer Border under Page Timer in the options' Page Display group, or
in Default Reader Settings; a series can keep its own colour. Play/Pause stops
the timer and the border goes with it; it also hides while zoomed in and while
the options are open. With Reduce Motion it steps every half second.

## Book reader (EPUB and text)

| Siri Remote | Does |
| --- | --- |
| Hold Play/Pause | Reader options |
| Play/Pause | Read Aloud from the page in view, and pause it (also the options' first row) |
| Swipe or click left / right | Turn the page. While Read Aloud reads: the sentence again (twice: the one before), or on to the next |
| Click up | Bookmark the page, or remove its bookmark; a notice says "Bookmarked · Press Up again to remove". A swipe or a controller's d-pad never bookmarks |
| Click down | Contents, with the chapter you're in focused: Up / Down to the chapter before or after, click to open it. A swipe never opens it |
| Click Select (page with text) | Mark the page's first sentence for a highlight. Left / right: the sentence before or after. Down: take in the next sentence too; Up: let the last one go. Select: highlight it in the colour used last and open its panel (colours, Add a Note, Remove Highlight); words already in a highlight open that one's panel. Menu: drop the mark or close the panel |
| Hold Select (page with a picture) | Zoom the page's first picture: fitted to the screen (a small one at its own size). Click: 1.5x, 2x, back. Left / right: the page's other pictures. Swipe: pan when it's bigger than the screen. Menu: back to the book |
| During Word by Word (the options' second row) | Select or Play/Pause: play and pause. Left / right: back a sentence, or on to the next. Click up / down: faster, slower. Menu: back to the page of the last word shown |
| Menu (Back) | Close Word by Word, the zoomed picture, a highlight's panel or mark, or the options, then close the book |

On a game controller L1 / R1 go to the previous / next chapter of the
book (its Contents entries) and Y bookmarks the page. The options'
Bookmarks tab lists the series' book bookmarks with their first words. On iPhone and iPad the bottom bar is the
image readers' bar with Chapters in place of Pages, plus Images: Chapters
slides up the Contents list with Previous and Next Chapter, Images the
book's pictures (tap one to open its page). The slider moves through the
whole book. Esc closes an open panel first, then the options, then the
book.

**Pictures** (iPhone and iPad). Text never zooms. A pinch on a picture
lifts it out of the page and it follows the fingers; let go near its own
size and it goes back, let go bigger and it stays full screen. Holding a
finger on a picture, or a double tap on it (where Double Tap to Zoom
listens: by default not where a tap turns the page), opens it full screen too. In
full screen: pinch, pan, double tap to zoom in or back; a tap, a swipe
down or Esc puts it back in the page (BOOKS-AND-PDF.md, "Picture zoom").

**Slide for Brightness** (iPhone and iPad, off by default). With it on in the
book's options (the page reader's setting: per series, default in Default
Reader Settings), sliding up or down on the left or right quarter of the page
sets the screen's brightness, with the level pill, as in the page reader; it
never turns the page or closes the book. In the middle half a swipe down still
closes, and sideways swipes, taps, a hold on text and pictures work as before.

**VoiceOver** (iPhone and iPad). Swipe through the page's paragraphs,
headings, links and pictures; the rotor's Headings, Links and Images
jump between them. A three-finger swipe turns the page and says where you
are; Read All turns the pages itself. A double tap on text shows or hides
the bars. The two-finger double tap starts or pauses Read Aloud
(BOOKS-AND-PDF.md, "VoiceOver").

**VoiceOver in the manga readers.** The reader says its page after a turn
("Page 3 of 20"). On iPhone and iPad a three-finger swipe turns the page (up
and down in the vertical reader, by a scroll step), and Next Page and
Previous Page are in the page's actions, also for Switch Control and Voice
Control. On Apple TV the remote turns it as usual
(`ReaderPageAccessibility.swift`). In every reader the two-finger Z closes
the reader, or what is open over the page, and notices are spoken.

**PDFs with chapters.** When a PDF has an outline (its own chapter list),
the reader options' Chapters tab lists them first ("In This Book"), and on
iPhone and iPad the Pages panel shows the chapter you're in (tap it for
that list) with Previous and
Next Chapter. L1 / R1 on a controller move between the PDF's chapters, and
past the first or last one open the previous or next book.

## Game controller (Xbox, PlayStation, MFi, 8BitDo)

The d-pad only navigates, like the remote's arrows; other actions have their
own buttons. Nothing needs L2 / R2, so small controllers work fully. The map
is the same on Apple TV, iPhone and iPad; on iPhone and iPad it is also in
the reader options under **Controls** (at the bottom) while a controller is
connected, as the keys below are while a keyboard or page turner is.

| Button | Does |
| --- | --- |
| ☰ Menu / Options / Start | Reader options (open and close) |
| D-pad | Navigate: turn pages (page reader, left / right; hold to flip fast) or scroll (vertical reader, up / down) |
| A | Same as a click: hold to zoom in (page reader), press again to zoom out; retries a page that didn't load |
| B | Same as Menu (Back): close what's open, zoom out, stop playing, then close the reader |
| Y | Bookmark the page |
| X | Auto-scroll, or the page timer |
| L1 / R1 (LB / RB) | Previous / next chapter: where it was left if it's half-read |
| View / Share / Select | Show the page number (on iPhone and iPad: show or hide the bars, which carry it) |
| Either stick | Scroll smoothly (vertical reader) |

Mapping code: `GamepadMapping` and `GamepadStick` in
`Packages/MangaCore/Sources/MangaCore/Reader/ReaderInput.swift`.

## Keyboards and page turners (iPhone and iPad)

Bluetooth page turners and foot pedals pair as a keyboard (Settings >
Bluetooth) and send ordinary keys; which ones depends on the pedal's mode
switch (arrows, Page Up / Page Down, Space or Enter). Every mode works, and
so does any external keyboard. Nothing needs to be turned on in the app.

**Left / Right** are sides of the screen, like the tap zones and the Siri
Remote, so in a right-to-left book Left goes forward. **Down, Page Down,
Space and Enter always go forward and Up, Page Up, Shift-Space and
Shift-Enter always go back**, whatever the reading direction: a pedal's
"next" stays "next" in manga. The vertical reader is never mirrored.

Page reader and book reader (books read left to right):

| Key | Does |
| --- | --- |
| ← / → | Turn the page on that side (follows the reading direction) |
| ↓, Page Down, Space, Enter | Next page |
| ↑, Page Up, Shift-Space, Shift-Enter | Previous page |
| Hold a key | Keep turning (five pages a second). It stops at the chapter's end card; press again to open the next chapter |
| Esc | One layer at a time, like Menu on Apple TV: Look Up, the options or Pages, the zoom, the page timer, then the reader |

Vertical (webtoon) reader:

| Key | Does |
| --- | --- |
| ↓, Page Down, Space, Enter | Scroll down a step (the Scroll Step setting). While auto-scrolling: faster |
| ↑, Page Up, Shift-Space, Shift-Enter | Scroll up a step. While auto-scrolling: slower |
| ← / → | Previous / next page |
| Hold a key | Keep scrolling |
| Esc | One layer at a time: Look Up, the options, auto-scroll, then the reader |

A key turn leaves the controls as they are, as a tap turn does. With the reader options
open only Esc does anything, so the keys never turn pages behind them. Keys
held with Command, Control or Option are left to the system.

**Game controllers on iPhone and iPad.** The buttons do what they do on
Apple TV (table above). The d-pad is the arrow keys, so it follows the rules
here (up and down also turn pages in the page reader), and B is Esc. A is
the remote's click: held for half a second it zooms the page in, while still
held; a press zooms back out, or retries a page that didn't load. In the
book reader A does nothing on iPhone and iPad (on Apple TV a click there marks
a sentence for a highlight, which touch does by holding on the text); the
d-pad turns its pages.

**Clickers that tap or swipe.** Ring and "scroll" remotes that pair as a
pointer and tap or swipe the screen work through the tap zones and swipes.

**Not supported, on purpose:**

- *Volume buttons* (camera-shutter clickers). iOS gives apps no key event
  for them. Apps that turn pages with them watch the system volume change,
  keep an audio session active and hide the volume display with an off-screen
  system volume view, then put the volume back. That fights music playing
  while you read, can't be checked in the Simulator, and App Review has
  rejected apps for changing what the volume buttons do. Clickers with a
  mode switch can be set to arrows or Page Up / Page Down instead.
- *Media keys* (next / previous track). iOS only sends them to the app that
  is playing audio, so catching them would take the controls away from your
  music.

Mapping code: `ReaderKeyMapping` and `GamepadKeys` in
`Packages/MangaCore/Sources/MangaCore/Reader/ReaderKeys.swift`; the catcher
is `App/Sources-iOS/ReaderKeyboard.swift`. Apple TV is unchanged: its remote
and controllers go through the focus engine as before; A's hold is timed in
`GameControllerHub` on iPhone and iPad.

## Pages and slide-up sheets (iPhone and iPad)

**Pages** (the ▦ button on the page bar) slides a panel up above the bar with
one row of page thumbnails, centered on the page you're on (outlined,
"· Now"). It runs in reading order: in right-to-left manga page 1 is on the
right and you swipe the strip to the right to go forward, as you turn pages.
When the chapter has bookmarked pages, a **Bookmarked (n)** chip in the
header shows only those (tap again for all). To bookmark a page, use the
bookmark button in the top bar.

| Touch | Does |
| --- | --- |
| Swipe the strip | Scroll through the chapter's pages |
| Tap a thumbnail | Open that page (and close Pages) |
| Tap Pages again, drag the panel down, or tap anywhere outside it | Close Pages |

**The bars stay as they are when pages turn.** A tap on the middle (a Menu
zone) shows or hides the top and bottom bars. Turning pages, by a tap on a
side, a swipe, a key or a page turner, never hides them or brings them back,
so once they're up they stay up until you tap the middle again (John,
2026-11-30). The same rule is meant for Apple TV's page number.

**Swipe to turn** (page reader). The page follows the finger as soon as it
moves (about a millimetre, the same start the swipe down to close has), with
the next page's picture right against the current one's, with no gap at any
speed, even when the pages are narrower than the screen (John, 2026-12-06:
seamless, like the vertical reader), as long as the art runs to both facing
edges. Where either facing edge is a blank white or black margin (deeper than
1.5% of the page), the pages keep the space beside them and slide a screen
apart (John, 2026-12-13). Halves of a split wide page always join, and a tap, key or the page timer
from one half to the other slides the picture across the same way, so the
whole spread passes by (John, 2026-12-21; not with Reduce Motion). Both halves
are always drawn, so in a side margin the other half shows beside this one. A
slow drag between the halves pans the whole page with the finger and stays
where it's let go; the half nearer the middle counts as the one on screen, and
the next tap, key or swipe finishes the move (Next slides on to the second
half, Previous back to the first). A flick between the halves goes on to the
other one. Zoomed in on a half, a drag pans the zoom as on any page. Let go past a fifth of the width, or flick, and the
next page slides in, carrying the flick's speed; flick back and it returns. A
touch stops a page that's still sliding right where it is: the next swipe
starts at once, so pages turn as fast as you can swipe, like Photos (John,
2026-12-05). Rules: MangaCore `PageSwipe`; the recognizer and the slide:
`App/Sources-iOS/PageSwipeRecognizer.swift`.

**Swipe down to close** (page, PDF and book readers). A swipe straight down in the
middle half of the page pulls the whole reader down with the finger, bars
and all, as one card with the screen's own rounded corners, over the screen it
was opened from (John, 2026-12-21). Let go far enough down (or quickly) and the
card carries on at the finger's speed into the On Deck bar, or off the screen
when the series doesn't stay On Deck; otherwise it springs back
(`ReaderCloseDrag`; docs/ON_DECK.md, "Opening from and closing into the bar").
It only counts when the swipe leans clearly vertical (a slanted swipe
turns the page), never while the page is zoomed in or bigger than the screen
(on the left and right quarters an up-or-down slide sets the screen
brightness instead, when Slide for Brightness is on; John, 2026-12-01)
(there a drag pans), and not while Look Up is open. In the vertical reader, where a swipe
down scrolls, **swipe right** to close instead: the card goes sideways with the
finger and closes if you let go far enough (a third of the
screen) or quickly. A swipe that leans vertical scrolls as before. A tap while
the strip coasts after a swipe stops it where it is, like any iOS list,
and does nothing else (John, 2026-12-05).

**Pinch to zoom** (page reader, vertical reader and the cover popup), like the Photos
viewer (John, 2026-12-02): two fingers zoom into the spot between them,
not the middle of the screen, from fit up to 4x, and moving both fingers
pans at the same time. Zooming back out stays anchored on the fingers too.
Past 4x, below fit or past the page's edges the page stretches a little
with a rubber band, and when you let go it springs back: to 4x around
your fingers, to fit if you let go just past it (under 1.25x), and inside
the page's edges. A pinch stops any swipe it interrupts, so it never turns
the page or closes the reader; a finger left down afterwards pans on from
where it is without a jump. A double tap still zooms in and out around the
middle (Double Tap to Zoom). In the vertical reader the zoomed strip
still scrolls up and down with one finger (and coasts), a sideways drag
pans across the column instead of closing the reader, and a new window
size (rotation) goes back to fit. MangaCore `PinchZoom` has the rules.
Pinching works while Annotate is on too: one finger draws, two fingers
zoom and pan the page and its ink together (a stroke the second finger
interrupts is dropped). A Pencil on the page never starts a pinch.

**Holds.** A hold acts as soon as the finger has been still for
`ReaderTouch.holdDuration` (0.4 s), with a light tap of haptic feedback,
while the finger is still down. The only hold on a page is Look Up's, on
Japanese text (below); a hold anywhere else does nothing
(John, 2026-12-02: no hold to bookmark; bookmark with the top bar's
button). **Share Page** is the share button at the top
right of the reader options; for a PDF it opens a menu with Share Page and
Share Book… (the whole PDF, docs/BOOKS-AND-PDF.md). Lifting the finger afterwards does nothing
more: it doesn't turn the page or show the bars. Long-press menus
elsewhere (posters, chapters, bookmarks) are the system's context menus,
which work the same way.

**Notices** ("Bookmarked") show at the top,
below the top bar while the bars are up and below the status bar while
they're hidden, never under either.

**Reader options** (the sliders button at the right end of the page bar; in the top bar in the book reader and while annotating) open beside the page,
so changes show as you make them: on an upright iPhone a half-height sheet
whose rows scroll inside it (only its grabber raises it to full height), on a sideways iPhone and on
iPad a popover beside the options button. The **Tap Zones** row opens its
own page inside the options (on an upright iPhone the sheet rises to full
height for it and on iPad the popover grows; Back puts the height back), with a diagram that redraws as the layout or
Invert changes; the new zones show over the whole page for a moment once the
options close. The zones also show
the first time a book opens after each launch of the app (John, 2026-12-04); a tap anywhere puts them away at once and does
nothing else (or they go by themselves after a couple of seconds).

**Every slide-up sheet closes with a tap outside it**: Pages, the reader
options on iPhone, Filter & Display in a library, and the share sheet. That
includes a tap on the page or the grid behind the sheet, and that tap only
closes the sheet: it never also turns the page, shows or hides the reader's
bars, or opens a series. Dragging the grabber down still works too. On iPad
the reader options are a popover, which a tap outside closes the same way.

## Mac: trackpad, mouse and menu bar

Everything in "Keyboards and page turners" works on the Mac too, and:

| Input | Page and book readers | Vertical reader |
| --- | --- | --- |
| Click | Nothing in a window; in full screen it keeps the bars up, or lets them go. With Click to Turn Manga Pages on (Settings > Reader, off at first) manga pages have their click zones | Same |
| Drag over text | Books: picks it, from letter to letter; a double-click picks the word, a third click the paragraph; Escape or a click clears. PDFs: word by word, with its menu beside it | – |
| Two-finger swipe left or right | The page follows the fingers and turns, like a one-finger swipe on iPad | – |
| Two-finger scroll up or down | One page a scroll, down is forward; pans a page bigger than the window | Scrolls, and coasts |
| Mouse wheel | One page a notch | Scrolls, no coasting |
| Pinch, double-click | Zoom (pages) | Zoom |
| Right-click | On picked text: Look Up, Highlight, Copy, Read Aloud from Here. Else Bookmark, Share Page, Look Up, zoom or Read in One Word and Read Aloud from Here, Share Book, Options, Close Window | Same, without zoom |

| Keys | Do |
| --- | --- |
| Home, End | The chapter's first, last page; a book's |
| ⌘] ⌘[ | Next, previous chapter: where it was left if it's half-read |
| ⌥⌘G | Go to Page: of the chapter, or of the printed book in books that have its numbers |
| ⌥⌘P | Open or close Contents: pages, chapters or a book's images, bookmarks |
| ⌥⌘B | Bookmarks in Contents |
| ⌘+ ⌘- ⌘0 | Zoom in, out, fit; in a book, bigger or smaller text |
| ⇧⌘P | Start or stop the page timer or auto-scroll |
| ⌥⌘R | Read Aloud or pause, in books and PDFs |
| ⌥⌘I | Open or close Options |
| ⌘D | Bookmark this page |
| ⇧⌘A | Annotate, or stop; Esc stops too. The arrows and Space turn the page meanwhile |
| ⌃⌘H | Highlight the picked text |
| ⌘C | Copy the picked text |
| ⌃⌘D | Look Up at the pointer |
| ⌥⌘L | Add the word Look Up shows, or the Japanese one picked in a book, to the Word List |
| ⌥⌘1 to ⌥⌘6, ⌥⌘T, ⌃⌘F | Reading spaces, Keep on Top, full screen ([MAC.md](MAC.md)) |
| ⌘F | Find in the book or PDF; the search field in the main window |
| ⌘G, ⇧⌘G | The next or previous place found in a book; the word is marked until a click |

| Keys, main window | Do |
| --- | --- |
| ⌘1, ⌘2 to ⌘8 | Home, then the sidebar's Collection rows from Updates to Stats; on the one that's open, its first page as it was left (a click on its row too) |
| ⌘← or ⌘[ | Back a page (⌘[ is Previous Chapter in a reading window) |
| ⌘R | Refresh a library, Favorites or Updates |
| File > Open Recent, Continue Reading | The ten last read, and the last one, where they were left; the Dock menu has the first five |
| ⌘N | New List, with the selected covers; its name is typed in the sidebar (File > New Smart List… asks for a name, then opens its rules) |
| Return, in the sidebar | Rename the list; a double-click does too |
| Delete, in a list | Take the selected covers out of it, with Undo |
| Delete, on a table | History, Bookmarks and Word List: remove the selected rows, with one Undo. Downloads: cancel what waits; the finished ones it asks about |
| Arrows, ⇧ with an arrow | Move the selection by cover and by row, extend it; they work as soon as a page opens |
| Return | Read the selected series, or the chapter selected beside the covers |
| Return or Escape, while the app asks before removing something | Cancel; no other key does anything until it's answered |
| Space, ⌘Y | Quick Look at the selected cover (File > Quick Look); the same keys or Esc close it, the arrows go on to the next cover |
| ⌘A, Esc | Select all the line under the covers counts (loads the rest first; Esc or Stop ends that), none |
| ⌥⌘← ⌥⌘→ | A library, Favorites or a list as covers, as a table (kept for each on this Mac) |
| ⌘+ ⌘- | Bigger or smaller covers, one column at a time |
| Letters | Go to the next title that starts with them, in covers and tables; those typed within a second are one word |
| ⌘I | Show or hide the details beside the covers; without room for them, the series page |
| ⌘Z | Undo the last change, named in the Edit menu, until something newer touches it; typed text and ink first. ⇧⌘Z makes it again, where that asks no server |
| ⌘L, ⇧⌘U, ⇧⌘D | The selected covers, or a series page: Favorite, Mark as Read or Unread, Download Next 5 Unread of each (more than 25 chapters ask first) |
| ⌘, ⌃⌘S | Settings; the sidebar |
| ↑ ↓ in the search field | Go through the suggestions; Return opens the one they're on |
| ⌘F in Settings | The search field; Return opens the first setting found |
| ↑ ↓ in Settings | The part before or after |
| Help, with ⌥ held | Diagnostics… in place of Keyboard Shortcuts |

**The Mac's reading window.** Contents and Options stand beside the page and stay
open while you read; a click on the page doesn't close them. Escape closes the one
opened last. Drag a panel's edge for another width, double-click it for the usual
one. In a window without room for one it opens from its button.

**Covers on the Mac.** A click selects one, ⌘-click adds or removes one, ⇧-click
takes the run from the last clicked one, and a box dragged from empty space
selects what it touches. A double-click reads. A right-click on a cover beside
the selection selects it first; on a selected one the menu acts on all of them.
The chapters beside the covers work the same way. On a series' page a click opens
a chapter, so there ⌘-click and ⇧-click start picking several; Esc ends it. A typed number goes to that
chapter, there, on the series page and in a reading window's Contents > Chapters. There is no Select mode, and
a click doesn't open the series page: the details beside the covers and every
series menu have **Go to Series**. In History and Downloads a double-click reads
too. An author is a link to their series; a right-click also searches the web. A right-click beside the covers, in
the empty part of the sidebar or on a heading of Home has what that page, list or
row offers. In a reading window the series' name leads to its page.

**The Mac's filter.** A library's Filter button is a menu. What is on stands under
the title; a click on its cross turns it off.

**The Mac's sidebar.** A click on a server opens its libraries as rows and shows
the one open last; only the arrow closes them. Covers can be dragged onto
Favorites, a list (not a smart one), the Lists header (a new list with them) and
Downloads (their unread chapters). A drop has one Undo, except on Downloads;
it leaves what was there before.

Two-finger swipes turning pages has a switch, Settings > Reader > Two-Finger
Swipe Turns Pages.

## Closing and going back (every screen)

One set of rules, the same on every screen (John, 2026-11-30: "every
screen, a consistent close gesture"). The shared pieces are
`App/Sources-iOS/CloseGestures.swift` (`swipeDownToClose`,
`closesOnEscape`, `modalCloseButton`), `SlideUpSheet.swift` (sheets and
panels) and, on Apple TV, `onRemoteExit` / `ReaderSession.back()`.

| What it is | iPhone and iPad | Mac (and a keyboard on iPad) | Apple TV |
| --- | --- | --- | --- |
| A pushed page (series, a server's library, collections, search results, Settings pages, server editor, PIN gates) | Back button, or swipe from the left edge (iOS 26: from anywhere on the page). The app never hides the system back button, so the swipe always works, except while picking items with Select: then the back button hides, so a sideways slide picks items instead of going back, and Done ends the selection (docs/IOS.md, "Selecting several") | Back button | Menu goes back one page; in the tab bar with a page pushed it goes back a page too; at a tab's top Menu moves to the tab bar; from Library, Collection, Search or Settings there it goes to Home, and only Menu on Home leaves the app (below). On Home, Library (the server list and a server's page), Collection, series pages and Search results (also author, tag and genre results), Menu on a scrolled-down page first scrolls it to the top and puts focus on the top left item; the next Menu does the above (`backScrollsToTop()`, Apple TV's stand-in for tapping the status bar) |
| A slide-up sheet (Filter & Display, reader options on iPhone, Pages, Look Up on iPhone) | Drag down by the grabber, or tap anywhere outside it; that tap does nothing else | Escape | Menu (Sort & View drawer, reader options, thumbnails) |
| A popover (reader options on iPad and sideways iPhone, the full title) | Tap outside | Escape, click outside | – |
| Collection's Downloads sheet | Drag down | Escape | – |
| The enlarged cover | Tap outside the cover, or swipe the cover down (it follows the finger, the page behind brightens) | Escape, click outside | Menu or Select |
| Look Up panel (side or bottom on iPad) | Its ✕, or tap the page anywhere that isn't a bubble | Escape (before the reader's own Escape) | – |
| A reading window on the Mac | The window's close button; no ✕, and swipes don't close it | Escape (what's open over the page first, as below), or ⌘W | – |
| The Mac's Settings window | – | Escape on its first page (a page opened from it goes back with its back button), or ⌘W | – |
| Menus, context menus, alerts, confirmation dialogs | Tap outside, or Cancel (the system's) | Escape | Menu |
| Page reader | Close (✕) in the top bar, also while the chapter opens; swipe straight down | Escape (closes the options or Pages, the zoom and the page timer first) | Menu, one layer at a time: options or thumbnails, page number, zoom, timer, then the reader |
| Vertical reader | Close (✕); swipe right (down scrolls) | Escape (closes the options and auto-scroll first) | Menu: options, page number, auto-scroll, then the reader |
| Book reader (EPUB, text) | Close (✕), also while the book opens and when it can't; swipe straight down | Escape | Menu: the drawer, then the book |
| On Deck's Go to Series page (it zooms out of the bar) | ✕, or swipe down (the system's zoom: it shrinks back into the bar) | ✕, Escape | – |
| A Top Shelf / `atoreader://` link's series page, PIN screen, loading or error screen | ✕ at the top leading corner | ✕, Escape | Menu |
| Settings choice panel | – (system pop-up menu) | – | Menu |

**Apple TV: Menu leaves the app only from Home** (John, 2026-12-09: "the
only way to back out of the app should be when the cursor is on Home").
With focus in the tab bar and a page pushed in the open tab (a series page, a
Settings page; Home too), Menu goes back to the page before, focus staying on
the tab (John, 2026-12-22). At the top of Library, Collection, Search or Settings,
Menu in the tab bar selects Home and puts focus on it; the next Menu leaves
the app. A Menu
press with nothing focused (and no sheet, alert or cover up) also goes to
Home in the tab bar instead of leaving. Before the tabs show, Menu does
nothing on "Who's reading?" at launch and on the welcome page (only shown
with no source connected), since there's nothing behind them; opened from
Settings or Home's avatar, "Who's reading?" still closes on Menu. Inside a
tab Menu works as in the table above. The Home Screen button on the remote always leaves. One gate
does this for the whole app, `ExitOnlyFromHome` on the main tab view, so no
screen needs its own fix; `ExitOnlyFromHomeUITests` checks it. New screens
keep it for free: never let a Menu press that would leave the app through
from anywhere but Home.

**Why these** (compared with the apps people already know). Photos, Books
and Music close a full-screen picture, book or player with a swipe down, so
the page and book readers and the enlarged cover do too; it's also the
easiest move for a thumb on a big phone, where the top-left ✕ is the hardest
place to reach. In a vertical (webtoon) reader down scrolls, so the close
swipe there is to the right, the same direction as the system's swipe back.
Every pushed page keeps the system's edge swipe back, as in Settings, Mail
and Books' library: Paperback and Panels do the same, and Mihon on Android
leans on the system Back gesture. Sheets follow Apple's own: drag down, tap
outside on the dimmed page (Filter & Display works like Suwayomi's web UI and
Kavita, where a click outside or Escape closes a dialog). A full-screen page
with no way to swipe it away gets a visible ✕ where iOS puts Cancel, as the
Netflix and TV app players do, so it's never a dead end. On the Mac and with
a keyboard, Escape closes whatever is on top, one thing at a time, like
Menu on the Siri Remote, which steps out of one layer per press in every
tvOS app and never skips straight out of the reader. Reading gestures win
where they overlap: a swipe down only closes when it leans clearly
vertical, never while zoomed or panning, and never in the vertical reader.

## Annotating (iPhone and iPad)

While Annotate is on in the page reader (docs/ANNOTATIONS.md):

Nothing turns the page while Annotate is on: not a tap zone, a swipe, a
key, a page turner or a game controller, and the page-turn timer stops
(`ReaderSession.pageTurnsLocked`). A page picked in Pages still opens.

| Input | Action |
| --- | --- |
| Two-finger tap | Undo (never draws a dot, turns the page or zooms) |
| Three-finger tap | Redo |
| Top bar Undo / Redo, Cmd-Z / Shift-Cmd-Z | Undo / Redo |
| Top bar Layers | Pick the layer new ink goes to, add a layer, hide or show each layer and the page itself; "Layers…" opens the layers page |
| Apple's tool picker | Pens, highlighter, erasers, lasso, ruler, width, opacity and color (the system places it) |
| Two-finger pinch or drag | Zoom and pan the page with its ink (one finger draws) |
| Pencil double-tap or squeeze (iPad) | What Settings > Apple Pencil says |

With the bars down and ink on the page (Annotate off), a small round
button in the bottom trailing corner hides or shows the annotations. The
first Annotate shows these as a demo; "Show Annotation Gestures" in the
reader options (and Settings) shows it again.

## Japanese Look Up (iPhone and iPad)

Look Up is always there, with nothing to turn on and no marks on the page
(John, 2026-12-01): hold a finger on Japanese text, and only the text under
it is read (2026-12-02). **Hold Text to Look Up**, the last row of the
reader options (and in Settings > Default Reader Settings > All Readers > Japanese Look
Up), is on by default; off, nothing of Look Up runs: no page is read and a
hold does nothing (John, 2026-11-30 / 2026-12-02).

| Touch | Does |
| --- | --- |
| Tap anywhere, text included | What the tap zones say: turn the page or show the bars. A tap never looks anything up |
| Hold Japanese text (0.5 s, Settings > Japanese Look Up > Hold Time) | The text under your finger is read, the bubble fills in once its text is read, then the Look Up panel opens on it at the word under your finger (page and vertical reader, zoomed or not) |
| Hold the page off text | Nothing (and the release doesn't turn the page) |
| Hold Japanese text, then drag without lifting | Once the bubble starts filling in, moving the finger opens Look Up at once and carries the selection from the held word to the character under the finger: the card shows that whole run when the dictionary has it (ご機嫌 + 様 = ご機嫌様), else the word under the finger. The page doesn't turn, scroll or close meanwhile. A move before the bubble fills in is a normal swipe |
| Hold another bubble, or tap a word chip in the panel | Shows that word's card |
| Tap the page while the panel is open | Closes the panel (and nothing else: no page turn) |
| Drag the sheet down, or tap the panel's X | Closes the panel |

Not on Apple TV. How it works: [LOOKUP.md](LOOKUP.md).

## Play on posters and chapters (Apple TV)

Outside the reader, Play/Pause does what Select does on anything that opens
a chapter, and on a poster it skips the series page (John, 2026-12-09:
"the consistency is the key").

| Focused on | Play/Pause |
| --- | --- |
| A poster or series row (Home shelves, Library grids and lists, Favorites, your Lists, See All, tag, author and search results, Search suggestions and recents, Collection history and stats) | Opens the reader at the chapter the series page's Continue would, or the first chapter of a new series. Menu closes it back to the same screen, not the series page |
| A chapter row, Continue / Start Reading, a Continue Reading card, a bookmark, a reading list entry | Opens that chapter, the same as Select |

A Blurred and Locked series asks for the PIN first. The pieces are in
`App/Sources/Series/PlayToRead.swift`: `playOpensReader(_:)` on a poster,
`onPlayButton(perform:)` on a chapter control, and `playSeriesHost()` at
the root, which shows the reader over whatever screen is open.

## Chapter list (series page)

| Siri Remote | Does |
| --- | --- |
| Click a chapter, or Play/Pause on it | Read it |
| Move right to **…**, then click | Mark as Read, Mark as Unread, Mark Previous as Read |
| Hold Select on a chapter | The same items |
| **More** (top of the page) | Mark Series as Read / Unread |
| Up / Down | One chapter, over a volume's heading too |
| Hold Down (or Up) | Moves faster the longer you hold, each row with a click. After about 30 chapters it stops for a second and shows "Up or down: 10 chapters" |
| Up / Down while that shows | Jump 10 chapters at a time. Rest the remote for 5 seconds after the list stops moving and it goes back to one row |
| Up / Down in the header | One row at a time, from any tag or button: title, authors, server, tags (the first one), description, Continue (More from the Chapters line). Down from the tab bar is Continue |
| Menu (Back) | Scrolls the page all the way up, the tab bar with it, and puts focus on Continue; on Continue, back a page |

## Settings with choices (everywhere)

A setting that shows a value and a chevron (Mode, Page Layout, Poster Size
and so on, in the reader options, the book options and every settings page)
opens its choices on a panel that slides in from the right. The rows behind
it stay where they are.

| Siri Remote | Does |
| --- | --- |
| Click the setting | Open its choices (focus starts on the current one, with a checkmark) |
| Up / Down | Move between the choices |
| Click a choice | Use it and close the panel; focus goes back to the same setting |
| Menu (Back) | Close the panel without changing anything (in the reader, a second Menu closes the options) |

In the reader options' Picture group (Preset, Color, Page Tone, Scan
Clean-Up, Noise Reduction, Sharpen, Upscaling) the highlighted choice
shows on the page straight away, without being kept: Up and Down compare
them, a click keeps the highlighted one, and Menu puts back the value the
list opened with (`ReaderSession.shownPicture`). On iPhone and iPad, Hold
to Compare in the same group shows the page without picture changes while
it's held (a hold on the page itself is Look Up's).

## Button PIN entry

Only when the parental PIN was set as **Remote Buttons**
(docs/PIN_AND_AGE_GATING.md, "Button PIN"). The screen shows dots only.

| Remote | Does |
| --- | --- |
| Up, Down, Left, Right, center click | One press of the PIN |
| Play/Pause | Start over |
| Menu / Back | Leave |
| Swipes, taps | Nothing |

## Series long-press menu (every screen)

Every place a series can be held (Home rows and Continue Reading cards,
Library grid and list, Collection, Search, See All, History, the On Deck
bar) shows the same menu, built once in `App/Sources/Series/SeriesMenu.swift`
(John, 2026-12-20). In order:

1. The whole title and lines, with Copy (iPhone and iPad).
2. Select, where the page can select.
3. The place's own items: Remove from Continue Reading, Remove from Pick Up
   Again (that Home row only), Open Series, Go to Series, Remove from History, Mark Chapter as Read (On Deck).
4. Favorite, Add to List (and Move, Remove from List on a list's page).
5. Mark New Chapters as Read (only on a favorite with new chapters,
   docs/COLLECTION.md), Mark Series as Read, Mark Series as Unread (Undo, see
   below).
6. Download (iPhone and iPad, not for a guest): Next 5 Unread, Next 10
   Unread, Unread Chapters, All Chapters (greyed while offline), then Delete
   Downloads, greyed until the series has downloaded chapters; it asks first.

The series page's "…" menu keeps the same order for what it shares (Add to
List, Mark Series as Read, Mark Series as Unread); Favorite and Download have
their own buttons there. On iPhone and iPad it also has Words from This
Series when the series has saved words (docs/WORD_LIST.md). Rate (one to
five stars or No Rating; "Rated 4 Stars" once picked) and Hide Activity
(docs/COLLECTION.md) are only in this menu, above Tracking, which Hide
Activity takes away. Chapter menus never offer whole-series marks.
`tools/check_series_menu.py` (CI) fails when a series menu is built anywhere
else. Menu copy items say "Copy Text" (or "Copy Word"), never plain "Copy":
on iOS 27 a plain Copy makes iOS add an Ask Siri item to the menu.

## Undo and confirmations (every screen)

The Mac shows no notice and has no time limit: Edit > Undo ([MAC.md](MAC.md), "Undo").

A feature you didn't ask for should never act on you (audit 2026-12-04).
One rule for actions that change or remove saved things:

| The action | iPhone and iPad | Apple TV |
| --- | --- | --- |
| Can be put back exactly: Mark Series as Read / Unread (series page and every series long-press menu), Mark New Chapters as Read and Updates' Mark All as Read, Mark Previous as Read and a chapter's Mark as Read / Unread on the series page, Reset to Defaults (Default Reader Settings, Library Defaults) | Happens at once; a notice with **Undo** shows at the bottom, above the tab bar or the iPad menu, for about 6 seconds. A swipe down puts it away; it never blocks a tap elsewhere (`UndoCenter`, `UndoBar`) | Asks first, with Cancel |
| Takes one thing out of a list: Remove from Continue Reading, Remove from Pick Up Again, Remove from History, removing a favorite (the heart or a menu), Remove from List, Remove Bookmark (its note goes with it), Remove on a Word List word, a highlight's Remove (book and PDF highlight card) | Happens at once, with the same **Undo** notice (`AppModel.offerUndo`); Undo puts it back exactly, in its old place | Remove from History asks first, with Cancel (John 2026-12-13); the rest happen at once (Remove from Continue Reading is undone by reading the series again) |
| Set as Default in the reader options | Happens at once; "Now the default for every series" with Undo shows in place of the buttons. Set as Default and Reset to Default are greyed while the series already uses the default | Asks first, with Cancel |
| A full swipe right on a chapter row (series page) | Marks it read (Mark as Read), or unread on a read chapter, with the app's own swipe (`rowSwipe`, a short swipe shows the button), and Undo like the menu items; nothing stays open, nothing downloads | No swipe; the row's menu has the items |
| A full swipe left on a series in a library's List layout | Favorites it, or unfavorites it (with Undo), with the same `rowSwipe`; the row then shows a small heart. Not in Collection, where a swipe turns the page | No swipe; the row's menu has Favorite |
| Swiping the On Deck bar away (iPhone and iPad) | Happens at once, with no Undo notice (John 2026-12-14: it only clears a shortcut; reading the series again brings it back) | No On Deck bar |
| Can't be put back: Remove Server, Remove Free Library, Clear History & Stats, Remove Books, Delete Book (a Books chapter's hold menu), Delete (n) downloads, Delete All Downloads, Delete Downloads on the series page or in a series long-press menu, Delete Download on one chapter (Stop Download, on one that isn't finished, doesn't ask), Delete Profile, Delete the Look Up dictionary, Sign Out of a tracker or Google Drive, Delete Preset (Picture Presets), Delete on All Devices (Cloud Sync and Backup, when sync stopped because many items are missing) | Asks first: an alert that names what is lost, with Cancel (`confirmDestructive`) | The system dialog, with Cancel |

Undo of a read-state change restores this device's read marks and resume
page exactly; on a server the profile syncs to, each changed chapter gets
its earlier read mark back, and a half-read chapter its page. Downloads that Remove After Reading already
deleted, and tracker updates, are not put back.
Undo shows only to the person who made the change: picking another profile
puts it away, or keeps it from showing.

## Simulator

In the tvOS Simulator, Return is a click and the arrow keys are the remote's
arrows. A long press is holding Return (or holding the click on the
Simulator's on-screen remote). Some simulator viewers can't hold a key, which
is why every long-press action also has a button.
