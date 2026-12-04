# Reader features from the research: what was built and what was not

Written 2026-11-29. John asked for the "Reader features to borrow" research
(13 ideas from other reading apps, plus a short "not recommended" list) to be
turned into features where it made sense, with the choice left to the
implementer, and for a record of why each idea was or was not built. This is
that record.

How the choice was made, per idea:

- **Value**: how often a reader would meet it, on Apple TV and on iPhone/iPad
  separately. Manga and webtoon reading comes first; the text book reader is
  secondary.
- **Effort and risk**: how much code, and whether it touches code other open
  PRs were reworking (the iPhone/iPad touch PRs #115, #118 and #131).
- **Fit with decisions already made**: the button map in docs/CONTROLS.md,
  the rule that every per-series setting has a global default, and earlier
  calls John made on how the reader should behave.

## Summary

| # | Idea | Decision | Where |
|---|------|----------|-------|
| 1 | Return to where you were after a jump | Built, all platforms | #133 |
| 2 | Time left in chapter | Built, all platforms | #132 |
| 3 | Hold to flip fast | Built, Apple TV only | #134 |
| 4 | Four-step panel zoom | Not built | |
| 5 | Zoom stays put across page turns | Built, Apple TV; touch later | #135 |
| 6 | Evening picture schedule | Not built | |
| 7 | Choose what the reading bar shows, with a clock | Clock only, Apple TV | #132 |
| 8 | Reading calendar and report per profile | Not built yet | |
| 9 | Notes on bookmarks | Not built | |
| 10 | Read aloud for text books | Not built | |
| 11 | More type choices in the book reader | Not built | |
| 12 | Search, picture and footnote pop-ups in books | Not built | |
| 13 | Page turn style: Slide or None | Not built, already covered | |

## Built

### 1. Return to where you were after a jump (#133)

Jumping with the page scrubber, a bookmark or the chapter list used to lose
your place. Now the reader remembers the page you jumped from (jumps of three
pages or more) and offers it back: on Apple TV a "Back to page N" pill, taken
with a click; on iPhone and iPad a small button in the reader bar. The page
scrubber marks that page "Before". The offer goes away once you have read
five pages on from the new spot.

Why: it is cheap, it removes a real annoyance (checking an earlier page and
then hunting for where you were), and it needs no setting. The research
showed it as a dot on a slider; we have a thumbnail scrubber instead of a
slider, so it became a pill and a mark on the scrubber.

### 2. Time left in chapter (#132)

The page number now shows the time left beside it ("6 min left"), on every platform,
in the paged and the webtoon reader. The pace is learned per series from how
long you actually stay on pages (the middle value of the last 30 page turns,
ignoring anything under a second or over three minutes, and time with the
options open). It shows nothing until it has seen enough pages to be honest.
Pace is kept per profile on the device.

Why: "can I finish this chapter before bed" is the question the page number
only half answers, and it is the most copied feature among the apps studied.
It also gives us pace data that idea 8 can build on.

### 7. A clock, from "choose what the reading bar shows" (#132)

On Apple TV the clock shows in the corner whenever the page number shows. A
full-screen reader on a TV has no clock, and evening reading is exactly when
you want one.

Not built: the configurable bar itself (pick which of clock, battery, title,
page, percent appear). Our reader shows almost nothing on screen by design
(John asked for the page pill not to be on screen all the time), so there is
no bar to configure, and iPhone and iPad already show the clock in the status
bar when the reader chrome is up.

### 3. Hold to flip fast, Apple TV (#134)

Holding left or right on the remote flips pages, slowly at first and then
faster, with the page number on screen, and stops at the first or last page
of the chapter. Letting go stops on the page shown.

Why: getting 40 pages back with one click per page is slow, and the scrubber
is two steps away. It only acts where left/right would turn the page anyway,
so it does not change what any button means.

Not on iPhone or iPad: dragging the scrubber already does this better on
touch, and a hold on the page is taken by zoom and by the brightness and
options gestures in the open touch PRs.

### 5. Keep Zoom across page turns, Apple TV (#135)

A new reader option with a global default in Default Reader Settings; off
at first, on by default since 2026-11-30 (John asked). When on, a zoomed page stays zoomed at the same level when the page
turns, and the next page opens at its reading start.

Why: when the text is too small on one page it is too small on the next, and
zooming again after every turn is the most repeated action for small-text
manga on a TV.

iPhone and iPad come later: a zoomed page does not turn on touch today
(swipes pan), and #115, #118 and #131 rework exactly that code. Adding it now
would conflict with all three; it is a small follow-up once they are merged.

## Not built

### 4. Four-step panel zoom

The idea: a button steps a zoomed view through the four quarters of a page in
reading order. Not built, for three reasons.

- It conflicts with a rule John set earlier (PR #72): when zoomed, left or
  right at the edge of the page turns the page; it does not drop to the next
  row. Stepping through quarters is the opposite behaviour on the same
  buttons, and there is no free button on the remote to give it its own.
- Fit Width with up/down already reads a page top to bottom in order, which
  covers most of the need.
- Real panel-by-panel reading needs panel detection to be good; fixed
  quarters cut through panels and speech bubbles on most pages.

It could come back as an opt-in setting if John wants it.

### 6. Evening picture schedule

Warmer, dimmer picture after a set hour. Not built: it first needs a decision
on what the evening picture is (which of our picture controls change, by how
much), it would be a second system on top of per-series picture settings, and
both platforms already have their own answer (Night Shift and True Tone on
iPhone and iPad, picture modes on the TV set). Low value for the effort.

### 8. Reading calendar and report per profile

Worth doing, but not now. It needs a design for what is recorded and who can
see it: profiles share one Apple TV, and a reading history that another
family member can open is a privacy question, more so with hidden and blurred
content levels in play. The pace data from #132 is the groundwork. Suggested
as its own piece of work with John's input on the privacy side.

### 9. Notes on bookmarks

Typing on Apple TV is slow enough that notes would rarely be written there,
and bookmarks sync to Kavita and Suwayomi as a page or chapter with no place
for a note, so notes would live only in the app. Low use for a new saved
data type that would also need iCloud sync.

### 10. Read aloud for text books

Only applies to text books, which are a small part of what the app is for.
Speech on tvOS is unproven for long reading (voices, background audio, the
remote's play/pause already means something else in the reader), and iPhone
and iPad have Speak Screen built in.

### 11. More type choices in the book reader

The book reader has font, size and line spacing already. More
choices are polish on a secondary reader; not worth a PR ahead of manga
features.

### 12. Search, picture pop-up and footnote pop-up in books

Book-only and medium-sized: search needs an index and text entry (poor on
TV), footnotes need per-book handling of how each EPUB marks them. Revisit if
text books become a bigger part of how the app is used.

### 13. Page turn style: Slide or None

Already covered. Page turns on Apple TV are instant today (there is no slide
to turn off), and on iPhone and iPad a tap turns the page instantly in #115,
while a swipe follows the finger. A setting would only choose between things
each input already does.

## From the report's "not recommended" list

Agreed with the report, none built:

- **Offline keep / temporary downloads**: John ruled out downloads; the
  three-chapter preload cache (#120) covers flaky Wi-Fi.
- **Volume keys to turn pages**: Apple does not let apps repurpose the volume
  buttons.
- **Comments, X-Ray, store recommendations**: service features with nothing
  behind them on a personal server.

## Follow-ups this leaves

- Keep Zoom on iPhone and iPad, after #115, #118 and #131 merge.
- Reading calendar (idea 8), once the privacy rules are agreed.
- Four-step zoom (idea 4) as an opt-in, only if John asks.
