# Annotations

Hand-drawn notes over the pages of a book: Apple Pencil ink on iPad, kept
as overlays ("layers") that can be shown and hidden. This page is the
design and the rules for code that touches it. The research behind it (how
other apps handle layers, Pencil input and EPUB) is in the project's
"Annotation overlays: research and design" document.

Status: the model and storage are in `MangaCore/Annotations` and tested.
Ink in the iPhone/iPad page reader, the layers page, the Apple Pencil
Draws setting, Share Page with ink, Export Annotated Pages (PDF) and the
pencil mark in the Pages strip are in (see Reader, Layers page and Share
and export below).

## Scope

| | |
| --- | --- |
| Formats | Image books in the page reader and the vertical (webtoon) reader: CBZ and other archives, PDF (servers hand PDF pages over as images), picture-only EPUB |
| Not yet | EPUB and text books, highlights and typed notes |
| iPad | Apple Pencil draws (always, or only while annotating: Apple Pencil Draws); fingers keep every reader gesture |
| iPhone | Shows overlays; a finger draws only while Annotate is on |
| Apple TV | No annotations, nothing shown |

## Page units

Ink is saved in **page units**: the whole, uncropped page is 1000 units
wide (`PageInk.unitsWide`) and as tall as its shape needs. Nothing about
the screen is saved. `InkPlacement` turns the frame the reader gives a page
into the scale and offset of that page's ink canvas:

| Reader state | Ink |
| --- | --- |
| Zoom, pan, Fit modes, device size, rotation | Same units, another scale. Line widths scale with the page |
| Two pages side by side | One canvas per page, clipped at the gutter. A stroke can't cross pages |
| Crop Borders | Units count from the uncropped page, so the crop never moves ink; ink in a trimmed margin is clipped while cropped |
| Split wide page | One canvas for the page; each half shows its half |
| Picture controls | Ink is drawn above the filters and keeps its colors |

## Layers

`AnnotationBook` is the index of one book (a chapter or volume:
`AnnotationBookKey`, server + series + chapter id) for one profile.

- At most `AnnotationBook.layerLimit` (3) layers. Each has a name
  (`AnnotationLayer.nameLimit`, 32 characters), its own visibility, and one
  of them is the active layer new ink goes to.
- `showsAnnotations` hides every layer without changing the layers' own
  switches.
- `layerForDrawing()` makes "Layer 1" on the first stroke and shows a
  hidden active layer first: nobody draws ink they can't see.
- Deleting a layer deletes its ink and can't be undone; the UI asks first.
- The page count is remembered when annotating starts.
  `pagesMayHaveShifted` tells the reader when the server now serves a
  different count, so it can say so instead of showing ink on a wrong page.
- Each page entry has a `kind`. Only `ink` exists. Highlights and notes
  tied to recognized text (the Japanese learner features) get their own
  kinds later and use the same page units for their regions.

## Storage

Files, not `AppState`: ink is too big for the one saved-state blob.

    Application Support/Annotations/<profile>/<book>/book.json
    Application Support/Annotations/<profile>/<book>/<layer>/<page>.ink

`book.json` is an `AnnotationBook`. Each `.ink` file is PencilKit's own
drawing data (`PKDrawing.dataRepresentation()`) in page units; MangaCore
never looks inside it. Writes are atomic. `AnnotationStoring` is the
interface, `FileAnnotationStore` the real one, `AnnotationSession` what the
reader holds for the open book.

Rules:

1. **On the device only.** Annotations are never sent to a manga server
   and no outside service sees them.
2. **Per profile.** One profile never sees another's annotations.
   Deleting a profile calls `removeProfile`, removing a server
   `removeServer` (every profile's ink in its books).
3. **Guest session:** use a `MemoryAnnotationStore` made for the session.
   A guest sees none of the owner's annotations and nothing a guest draws
   is written, synced or exported (docs: guest rules in `GuestSession`).
4. **Saved data rules apply** (docs/UPGRADE_SAFETY.md): tolerant decoding,
   fixture `annotation-book-v1.json`.

## iCloud (dormant)

`AnnotationSync` maps annotations to sync records in the scheme of
docs/ICLOUD.md:

- `annotationBook/<profile>/<book>`: the layer list, newest change wins.
- `annotationInk/<profile>/<book>/<layer>/<page>`: one page's ink on one
  layer. Devices that write on different pages never conflict; on the same
  page the newest ink wins. A nil payload clears the page.

Nothing calls it yet. Annotations aren't in `AppState`, so they aren't a
`SyncMapper.Domain`; when annotation sync is switched on, the sync engine
and the JSON backup take these records beside the mapper's. Ink over
`AnnotationSync.largestInk` (700 kB) is left out until it can travel as a
CloudKit asset (records are limited to 1 MB).

## Reader (iPhone and iPad)

`ReaderAnnotations` (App/Sources-iOS) owns the open chapter's
`AnnotationSession`, Apple's tool picker and the ink waiting to be
saved. `ReaderView` opens it once a chapter loads in the page or vertical
reader (never in the tutorial or the book reader) and saves on page turns,
chapter changes, closing and backgrounding, and a second after the last
stroke.

- `SpreadInkOverlay` puts one `PKCanvasView` per page and visible layer
  over the spread, sized to the part of the page on screen and zoomed
  (`zoomScale` = page units to points at the reader's zoom) so ink is
  sharp at any zoom. Drawings stay in page units; nothing is converted.
- The current spread's overlay sits above the double-tap zones, so the
  Pencil reaches the page everywhere. Its `hitTest` takes only touches
  that draw: a Pencil on iPad, a finger on iPhone while Annotate is on
  (and on iPad with `-annotationFingerDraws`, for UI tests). Every other
  touch passes through to the reader.
- Touches the canvases take are watched without being taken
  (`InkTouchWatcher`); the tap zones, swipe, double-tap and long press
  ignore them (`inkTouchIsRecent`).
- While a finger draws, or a Pencil is on the page, the reader's own
  swipe, pinch, tap zones and long press are switched off
  (`blocksReaderGestures`, a `GestureMask`): on iOS 18 those ancestor
  SwiftUI gestures otherwise win the touch and cancel the stroke.
- A spread sliding in during a swipe shows its ink, display only.
- Ink sits above the picture controls, so filters never recolor it,
  except Night (Invert): the ink inverts with the page so it keeps its
  contrast with the artwork (John, 2026-12-07). Saved ink and exports stay
  as drawn.
- The first tool is a red pen (John, 2026-12-07); after that the picker
  remembers the person's choice.
- The lasso menu is Apple's, including Insert Space (John, 2026-12-07).
- The top bar's Annotate button turns Annotate on and keeps the bar up.
  While a paged chapter loads it holds its place, dimmed, so the bar's
  buttons don't shift when the ink opens (John, 2026-12-06). Options waits
  at the bottom, where the page bar puts it, so the top bar is the same
  before and after the pages arrive.
  While Annotate is off, a Pencil double-tap or squeeze turns it on; while
  on, the tool picker answers them as Settings > Apple Pencil says.
- The tools are Apple's own `PKToolPicker` (`AnnotationToolPicker`), as in
  Markup (John, 2026-12-05: "Apple already provides all the annotation
  tools"; this replaced the app's own palette from PR #249). It brings the
  pens, highlighter, pixel and object erasers, lasso, ruler, widths,
  opacity and colors, and remembers them (`stateAutosaveName`, a separate
  name under `-uiTesting`). The system places it: docked at the bottom on
  iPhone, floating and snapping to the edges on iPad. It shows when
  Annotate turns on or the page being drawn on changes, and is never shown
  again after the person hides it. `colorUserInterfaceStyle` is light so
  colors match the light-drawn ink.
- Widths follow the page, as in Photos' Markup (checked on iOS 27.2,
  2026-12-05: a line drawn zoomed in is as thick on the image as one drawn
  at fit). Each canvas's zoom is locked to the page's scale, so PencilKit
  keeps widths in page terms by itself; nothing is scaled.
- Undo taps and other gestures: only the canvases' drawing waits for the
  two- and three-finger taps to fail (no dot from a tap); the taps wait for
  the window pinch to fail, so two moving fingers zoom; buttons and the
  reader's taps never wait.
- While annotating the top bar's bookmark makes room for Undo, Redo and
  Layers (`AnnotationBarButtons`), beside the options button (John,
  2026-12-05). Layers opens the quick layer panel (`AnnotationLayersPanel`):
  the layers top first, each with an eye to hide or show it and a tap on
  the name to draw on it (the active one checked; picking one closes the
  panel), then the manga page itself as a row with its own eye (hidden for
  tracing, back on the next page, `hidesPage`), then Add Layer (up to 3)
  and "Layers…", which opens the options on the layers page
  (`layersPageRequested`).
- Zoom moves page and ink together, never the ink alone (John,
  2026-12-05). Each canvas's own zoom is locked to the page's scale and its
  pinch is off. Two fingers pinch and pan the page with the reader's pinch
  (PR #220, `PinchRecognizer` on the window) while one finger draws; the
  first finger's line is cancelled when the pinch begins
  (`ReaderAnnotations.cancelStroke()`). A Pencil stroke never starts a
  pinch.
- One canvas per page and layer, whether or not it takes strokes: the
  active layer keeps its canvas when Annotate or the reader options turn
  input on or off, so its ink never blinks while a new canvas draws it.
  The overlay places its canvases again when it is first laid out (a
  reopened chapter's first update comes before layout), and it rides the
  swipe-down-to-close with its page (John, 2026-12-05).
- The ink overlay is always drawn in the light appearance: in the dark
  reader PencilKit otherwise shows black ink as white and white as black
  (John, 2026-12-05). Exports already render light.
- The input canvas is first responder while annotating, so the picker
  shows and Undo/Redo and ⌘Z reach its strokes.
- Undo gestures while annotating (`InkUndoGestures`, on the window): a
  two-finger tap is Undo and a three-finger tap Redo, through the same
  history as the top bar's buttons (`ReaderAnnotations.undo()` /
  `redo()`). The canvases' drawing waits for them to fail, so the tap never
  draws a dot; they wait for the window pinch, so moving fingers zoom
  (see above). Clear This Page registers its own
  step on that history, so it can be undone while annotating.
- The gesture demo (`AnnotationGestureDemo`, steps in MangaCore
  `AnnotationDemo`): the first time a profile turns Annotate on, one step
  per input animated over a drawn sample page, with the reader tutorial's
  caption card; swipe sideways between steps (page dots under the card),
  swipe down to close, Got It on the last step (John, 2026-12-05: no Skip
  or Next); Reduce Motion holds the pictures
  still. Shown again from the options' "Show Annotation Gestures", the
  layers page and Settings > Annotation Gestures (the remote's controls
  help page is Apple TV only). UI tests skip it unless `-annotationDemo`.
- Opening the options while annotating scrolls straight to the
  Annotations group.
- Removing a profile removes its ink folder; removing a server removes the
  ink in its books, on every profile (docs/SERVERS.md, "Removing a server").
- A hidden active layer (or every layer, with Show Annotations off) gets a
  blank input canvas, so its ink stays off the page. A stroke there shows
  the layer again and keeps the ink it had on that page under the new
  strokes (`ReaderAnnotations.inkChanged`).
- `reader.annotations.status` (UI tests only) reads "layers 1, active
  Layer 1, inked pages 1, annotating on, visible 1, shown on, ink on
  screen 1, pencil on": `visible` counts the layers drawn now, `ink on
  screen` the canvases that show strokes (reported by the overlay after
  each update), `pencil` whether the Pencil draws now.

## Vertical reader

`WebtoonInk` (App/Sources-iOS/WebtoonInk.swift) lays the same overlay
(`InkOverlayView`, `InkOverlayCoordinator`) over the strip, in screen
space: the strip (`WebtoonStripController.inkPages`) reports each page
of the open chapter near the screen at its drawn size, zoom included,
and refreshes the overlay as the strip scrolls, zooms or lays out. So
ink is saved in the same page units as in the page reader (a chapter
inked in one mode shows its ink in the other), stays sharp when the
strip is pinched in, and sits outside the strip's view, where only
Night (Invert) touches it.

- Ink shows on the pages of the chapter the reader is on. The strip
  joins chapters; when the reading position moves into the next one,
  its annotations open (the last chapter's ink saves first) and the
  previous chapter's pages show no ink until the reader is back on it.
- While annotating, one finger on a page of that chapter draws and the
  strip doesn't scroll; two fingers pinch, zoom and move the strip (a
  stroke the first finger began is dropped). Outside those pages (chapter
  breaks, another chapter) a finger scrolls as usual.
- While annotating the strip holds still, as the page reader does
  (`ReaderSession.pageTurnsLocked`): auto-scroll stops at once and can't
  start, and keys (Space, arrows, page turners), tap zones and a game
  controller's stick don't scroll it. On the Mac the keys, menus and page
  arrows still turn in both readers (`isHeld`). Clear This Page clears the page at
  the reading position.

## Layers page and options (iPhone and iPad)

The reader options of the page and vertical readers have an **Annotations**
group between the reading rows and Picture. Never in the book reader, the
tutorial or on Apple TV (it shows only while
`ReaderAnnotations.session` is open).

| Row | What it does |
| --- | --- |
| Show Annotations | `AnnotationBook.showsAnnotations`: off hides every layer, the layers' own switches stay |
| Layers | Opens the layers page; the value is the active layer, or None before the first stroke |
| Apple Pencil Draws (iPad) | `ReaderSettings.pencilDraws`: Always (default, John 2026-11-29) or While Annotating |

The options are a `NavigationStack` whose first page has no bar, so the
Layers row can push `ReaderLayersPage` inside the popover or sheet.

`ReaderLayersPage` lists the top layer first (later layers draw on top).
Each row has an eye (show or hide) and a checkmark on the active layer; a
tap on the name makes it active. Swipe a row, or touch and hold it, to
Rename or Delete. Rename pushes `ReaderLayerNamePage`: the name applies as
it is typed, stops at `AnnotationLayer.nameLimit` (`TextLimit.layerName`,
with the app's counter) and an empty name keeps the old one. Add Layer is
off at `layerLimit` (footer "Up to 3 layers."). Clear This Page (Clear
These Pages on a two-page spread) erases the active layer on the spread on
screen. Delete and Clear ask first and say they can't be undone.

Every change goes through `ReaderAnnotations` (`addLayer`, `renameLayer`,
`setLayer(_:visible:)`, `setActiveLayer`, `deleteLayer`,
`clearActiveLayer(pages:)`, `setShowsAnnotations`): each writes waiting ink
first, then changes the session and bumps `revision` so the overlays
reload. Guests work on their memory store as before.

**Apple Pencil Draws** is a reader setting, so it is saved per series from
the options, has its default in Default Reader Settings > All Readers > Annotations
(iPad only) and syncs with the other reader settings; iPhones and Apple
TVs keep the value without using it. `ReaderAnnotations.pencilDraws` is
`isPad && (setting == .always || isAnnotating)`. With While Annotating the
Pencil turns pages and taps like a finger until Annotate is on; a Pencil
double-tap or squeeze still turns Annotate on.

Needs a real iPad: Pencil pressure and tilt, palm rejection, double-tap
and squeeze. The simulator and UI tests draw with a finger.

## Corner show/hide and hiding the page (iPhone and iPad)

- **Corner button** (`ReaderAnnotationsToggle`, John 2026-12-02): when a
  page on screen has ink on any layer (shown or hidden) and nothing else is
  up (bars, options, Pages panel, tool picker), a small see-through round
  button sits in the bottom trailing corner: "pencil.tip.crop.circle"
  while ink shows, "pencil.slash" while hidden. A tap flips Show
  Annotations for the book. A 36 pt dark glass circle in a 44 pt target,
  its edges on the bars' side margin. Never while annotating (the tools
  are up then) or while the page is hidden.
- **Page row** (John, 2026-12-02, for tracing): the layers page lists
  "Page" under the bottom layer with the same eye. Off, plain white paper
  covers each page's frame (same zoom, pan, crop and split as the ink), so
  only the ink shows; white because ink is mostly dark. Trace a scene onto
  a layer, hide the page, then take a screenshot (nothing else is on screen
  with the bars down) or use Share Page, which then shares the ink on white
  at the page's size as "<series> – <chapter> p3 tracing.png"
  (`AnnotationExport.tracingFileName`). Never saved or synced
  (`ReaderAnnotations.hidesPage`): it comes back at the next page or
  spread, a chapter change, closing and backgrounding.
- The probe adds "page hidden" / "page shown".

## Share and export (iPhone and iPad)

Both draw through `AnnotatedPageRenderer` (App/Sources-iOS), so a shared
page and an exported page look the same: the loaded picture, then each
shown layer's PencilKit drawing (`AnnotationBook.visibleInkLayers(page:)`,
bottom layer first), rendered from its page-unit canvas
(`PageInk.canvas(for:)`) at `PageInk.scale(forImageWidth:)` so it covers
the whole page. Ink is drawn in the light appearance, so black ink stays
black whatever the device's setting. Waiting ink is saved first
(`ReaderAnnotations.visibleDrawings(page:)`).

| Where | What |
| --- | --- |
| Share Page (options header) | The current page with its shown layers when Show Annotations is on and a shown layer has ink there; otherwise the plain page as before. In a two-page spread, the current page only |
| Export Annotated Pages (layers page, between Add Layer and Clear This Page) | A PDF with one page per book page that has ink on a shown layer (`AnnotationBook.pagesWithVisibleInk`), in book order, each page loaded through `PageImages` at 2048 pt and drawn with its shown layers. Named by `AnnotationExport.fileName`: "<series> – <chapter> annotations.pdf". Each PDF page has the picture's shape with its long side 842 pt (`AnnotationExport.pdfPageSize`), the picture at full resolution inside. The footer shows "Loading page 2 of 5…" while it works and says why when the button is off (no shown ink) or a page didn't load. Shared through the system share sheet (`ActivitySheet`); only the newest export is kept, in the temporary folder |
| Pages strip | A pencil in the top leading corner of each thumbnail with ink on a shown layer, the bookmark mark's size and inset in the opposite corner, accessibility value "Annotated". It follows saved and waiting ink and layer changes (`ReaderAnnotations.pagesWithVisibleInk`) |

Annotations never leave the device on their own: sharing and export only
happen when someone picks a destination in the share sheet.

## EPUB and text books

Not built. Free ink has no stable place once text reflows, so the plan is
text-anchored highlights and notes (section, character range, and the
quoted words so an anchor survives a re-converted file), with handwriting
kept inside a note card attached to the anchor. Picture-only EPUBs open in
the image reader and get ink like CBZ.
