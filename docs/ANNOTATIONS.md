# Annotations

Hand-drawn notes over the pages of a book: Apple Pencil ink on iPad, kept
as overlays ("layers") that can be shown and hidden. This page is the
design and the rules for code that touches it. The research behind it (how
other apps handle layers, Pencil input and EPUB) is in the project's
"Annotation overlays: research and design" document.

Status: the model and storage are in `MangaCore/Annotations` and tested.
Ink in the iPhone/iPad page reader is in (see Reader below). The layers
page, the Apple Pencil Draws setting and export follow in later pull
requests.

## Scope

| | |
| --- | --- |
| Formats | Image books in the page reader: CBZ and other archives, PDF (servers hand PDF pages over as images), picture-only EPUB |
| Not yet | Vertical (webtoon) reader, EPUB and text books, highlights and typed notes |
| iPad | Apple Pencil draws; fingers keep every reader gesture |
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
   Deleting a profile calls `removeProfile`.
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
`AnnotationSession`, the shared `PKToolPicker` and the ink waiting to be
saved. `ReaderView` opens it once a chapter loads in the page reader
(never in the tutorial or the vertical reader) and saves on page turns,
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
- Ink sits above the picture controls, so filters never recolor it.
- The top bar's Annotate button shows the tool palette and keeps the bar
  up; the page bar steps aside for the palette. While Annotate is off,
  a Pencil double-tap or squeeze turns it on; while on, the palette
  handles them (switching tools).
- Removing a profile removes its ink folder.
- `reader.annotations.status` (UI tests only) reads "layers 1, active
  Layer 1, inked pages 1, annotating on".

Needs a real iPad: Pencil pressure and tilt, palm rejection, double-tap
and squeeze. The simulator and UI tests draw with a finger.

## EPUB and text books

Not built. Free ink has no stable place once text reflows, so the plan is
text-anchored highlights and notes (section, character range, and the
quoted words so an anchor survives a re-converted file), with handwriting
kept inside a note card attached to the anchor. Picture-only EPUBs open in
the image reader and get ink like CBZ.
