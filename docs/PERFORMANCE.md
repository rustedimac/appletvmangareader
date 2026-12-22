# Scrolling performance

The vertical (webtoon) reader should scroll at the screen's full refresh
rate: 120 Hz on ProMotion iPhones and iPads, 60 Hz elsewhere (and on Apple
TV). This page says what keeps it there and how to measure it.

## How the strip moves

The strip is a `UIScrollView` with the system's own scrolling turned off
(`WebtoonStripController`). Our pan recognizer moves it with the finger, and
`WebtoonScrollDriver`'s `CADisplayLink` runs every other motion: the coast
after a swipe, remote and tap-zone steps, holds, auto-scroll and the game
controller stick. That means the system doesn't raise the frame rate for
us the way it does for an ordinary scroll view, so:

- **`CADisableMinimumFrameDurationOnPhone`** is set in the iOS Info.plist
  (`project.yml`). Without it an iPhone caps custom display links at 60 Hz,
  and the strip's coast after a swipe ran at half the rate of every other
  app's scrolling. iPad doesn't need the key.
- The driver's display link asks for the screen's maximum rate
  (`preferredFrameRateRange`, minimum 80 on a 120 Hz screen).
- While a finger drags the strip the display link keeps running
  (`beginInteraction` / `endInteraction`), so the screen stays at 120 Hz
  during the drag too, not only after letting go.

**One target, smooth speed.** Clicks, holds and (on Apple TV) touch-surface
drags all move one target, and the strip follows it with `SmoothFollower`
(MangaCore; a critically damped spring), so its speed never jumps from one
frame to the next: a click mid-glide adds to the target, a click turning
into a hold carries on from the click's step, and letting go of a hold
eases to a stop (`stopTarget`). On Apple TV the remote's touch samples
arrive unevenly against the frames, so the strip trails the finger by about
0.05 s instead of jumping to each sample, and the last 0.07 s before
lift-off are a dead zone (`TouchRelease`): the finger's roll as it lifts is
dropped and only a real flick coasts. The meter's `jumps=` counts frames
whose movement differs sharply from the frame before.

## Keep the main thread free while scrolling

At 120 Hz a frame is 8.3 ms. `scrollViewDidScroll` runs every frame, so:

- `updateVisible` does its full pass (placing page views, starting loads,
  size prefetches) only when the set of nearby items or the layout changed
  (`VisibleKey`). Other frames only update the reading position.
- The strip's UI-test diagnostics (`accessibilityValue`) are computed when
  read, not built as a string on every offset change.
- Pages are decoded off the main thread **into 32-bit BGRA, premultiplied,
  sRGB** (`WebtoonImageLoader.decode`). Grayscale scans (most manga), CMYK,
  16-bit PNGs and wide-gamut images are otherwise converted by Core
  Animation on the main thread the first time the page is drawn: a hitch
  each time a new page scrolls in.

- **A page change doesn't save while the strip moves.** Saving the reading
  position changes the app's saved state (`AppModel.state`), and every
  screen that reads it updates on the main thread, the ones behind the
  reader (Home, the library, posters) included: one late frame at every
  page boundary. While the scroll driver runs (`ReaderSession.stripIsMoving`,
  set from `WebtoonScrollDriver.onStart`/`onIdle`), a page change moves
  only the page number and times the page for stats
  (`AppModel.notePageShown`); the position is written when the strip
  rests, and a due save waits for that (at most 20 s, for auto-scroll).
- **The reader view doesn't read the page on screen in its own body.**
  The bookmark ribbon, the ink toggle and the watchers for the spread and
  the profile's state are views of their own (`ReaderChangeWatcher`), so a
  page change redraws them, not the whole reader.

When adding anything to the reader: no work proportional to the number of
pages per frame, no SwiftUI state that changes every frame, no image work
on the main thread, and no change to `AppModel.state` while the strip
moves.

## Screens behind the reader, posters and the backdrop

Home, the library and the series page stay alive behind the reader (a
full-screen cover), and every poster reads `AppModel.state`. So:

- **The page reader's page turns save quietly.** `AppModel.update(quietly:)`
  saves and tells iCloud sync and the Top Shelf as usual, but views reading
  `state` don't redraw until the reader closes (`showQuietChanges`) or
  something else changes. Finishing a chapter isn't quiet. Use it only where
  nothing on screen shows the change.
- **What every poster asks is worked out once per state** (`StateLookups`:
  each server's content filter and its key, the favorites). Add to it
  rather than scanning `state` from a poster.
- **One chapter count redraws one poster** (`SeriesCountStore.Entry`).
- **A Home reload that brings the same rows redraws nothing.** Home reloads
  each time its tab opens and every 90 s. `AppModel.home` and `contentGates`
  tell the views only when what they show changed (`HomeSnapshot.looksSame`).
- **No live `.blur` on anything that moves.** It is redone on every frame.
  The series page's backdrop blurs its cover once into a picture, and stops
  drifting while the reader covers it.
- **Never read `focus` in a body; use `FocusReader`.** On Apple TV a
  `focus.wrappedValue` read while drawing (an `.onChange(of: focus)` too)
  redraws the view that owns the `@FocusState` at every press, even when a
  small child view reads the binding. `FocusReader(focus) { … }` reads it
  outside of drawing, so only its own content updates. Reading or setting
  `focus` in an action is fine. `FocusReader` is a moment late, so what must
  happen before a held button's next repeat (`GridFocusFollower`) hears it
  from the focused poster itself.
- **System font sizes are looked up once** (`AppFont.tvSystem`), not each
  time a text redraws.
- **No `.shadow` on a whole panel.** With rows moving inside, it is worked
  out again on every frame; draw the edge as a gradient
  (`ChoicePanelSurface`).
- **No pass over all chapters per chapter row**
  (`SeriesDetail.chapterIDsUpToFirstUnread`).

`PageTurnSpeedUITests.testTurnsOverTheApp` (tvOS) turns pages with the real
app behind the reader and prints a `TURN-FRAMES` line.

## Measuring

**On a device:** Settings > Diagnostics > Frame Rate Meter (not in App
Store installs; Xcode, device-script and TestFlight builds have it). The vertical
reader then shows, at the top, the refresh rate it actually ran at, frames
per second while moving, the *hitch time ratio* (milliseconds of late
frames per second of motion) and dropped frames, counted since the reader
opened. Under 5 ms/s is smooth (white), 5 to 10 noticeable (yellow), over 10
choppy (red). A ProMotion device should read 120 Hz.

**In CI:** `WebtoonSmoothnessUITests` flings the demo strip with the meter
on (`-frameMeter 1`) and prints a `FRAME METER:` line in the iOS job log.
The CI simulator is a slow shared machine at 60 Hz, so its numbers compare
runs with each other, not with a device. The math is in MangaCore
(`FrameStats`, tested by `FrameStatsTests`).

The meter also counts the frames right after each page change apart
(`pages=`, `pagehitches=`, `pageworstms=` in the report): the bump at a
page boundary shows there even when the overall ratio looks fine.
`WebtoonSmoothnessUITests.testPageChangesOverTheAppStaySmooth` opens the
vertical reader from Home in the real app (demo servers, a heavy reader's
saved state) and prints a `FRAME METER (app):` line.

The meter counts the scroll driver's display-link callbacks. A late
callback means the main thread was busy; a render-server hitch (GPU) isn't
seen, so check Instruments' Animation Hitches template if the meter reads
smooth but scrolling doesn't look it.

## Results

| Run | Where | Refresh | fps | Hitch time | Dropped |
| --- | --- | --- | --- | --- | --- |
| Before (PR #170, first commit) | CI iPhone simulator | see PR | | | |
| After (PR #170) | CI iPhone simulator | see PR | | | |
