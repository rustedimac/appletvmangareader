# Sync test files

What two or more devices saved, and what merging it must give. `SyncSharedFilesTests` reads them, and `GoogleDriveSyncTests` runs them through Google Drive files. They hold plain JSON and nothing Swift, so any other reader of these records can run the same cases. If you copy them, change a case here first.

## Files

- `stamps.json`: how a change is dated. `deviceMs` is the device's clock, `serverMs` the sync service's (if it tells), `previousMs` the date of the version being replaced (if any), `stampMs` the result.
- `mark-stamps.json`: how a read or unread mark is dated. The new mark is read. `madeMs` is when the reader made it, by the device's clock (missing if nothing was changed); `deviceMs` and `serverMs` are the clocks when it syncs; `previousMs` is the date of the mark it replaces (an unread one, or a read one with `previousRead`) and `clearedMs` the last clear (if any); `atMs` is the result.
- `place-stamps.json`: how the place is dated when the reader reads on. `madeMs`, `deviceMs` and `clearedMs` as above; `previousMs` is the date of the last synced place; `unreadMs` that of an unread mark the chapter had when the reader opened it; `atMs` is the result.
- Every other `.json` is one case: `files` holds one file per device, `expected` the merged records sorted by key. A case with `error` instead must stop without merging.

Check each case with its files in **every** order. Compare values as JSON, not as text.

## A device's file

`format` is `ato-sync`, `version` is 1. A higher version stops the merge. `device` says who wrote it. Each record has:

| Field | Meaning |
| --- | --- |
| `key` | `<kind>/<id>`, unique |
| `kind` | What it is. Unknown kinds are kept as they are |
| `modifiedAtMs` | When it was changed: whole milliseconds since 1970 |
| `deviceID` | The device that changed it |
| `value` | The value. Unknown fields are kept as they are, also by a device that changes the record |
| `deleted` | `true` instead of a `value` |

Dates **inside** a value (`positionAt`, `at`, `addedAt`) are seconds since 2001-01-01 UTC and may have a fraction.

## Settings that stay on one platform

Reader and Home settings differ between the apps, so they aren't shared between iPhone, iPad and Apple TV on one side and Android on the other: `readerDefaults`, `pdfReaderDefaults` (the default for PDFs), `readerOverride`, `browse` and `bookSettings` (the text settings for books). These records belong to the iPhone, iPad and Apple TV app. Android doesn't use, change, write or delete them, and carries them along untouched like a kind it doesn't know. `browse` also holds what was removed from Continue Reading and each library's sort and filters, so those stay on one side too.

## Rules

1. Take all versions of a record from all files at once. Merging them in pairs can give another result.
2. The newest version wins. On equal times the larger `deviceID` wins. If those are equal too, a value wins over its deletion, then the larger JSON text (see below).
3. A `progress` record is put together from all its versions:
   - the **clear** is the latest of every version's `clearedAt` and every deletion's `modifiedAtMs`. A place whose `positionAt`, and a mark whose `at`, is at or before the clear doesn't count, whichever version it is in and however new that version is. At the exact same millisecond the clear wins;
   - the place (`chapterID`, `page`, `positionAt` and any field not named here): a version with a `chapterID` beats one without, whatever their dates. The whole series marked unread (an empty `chapterID` with `ignoresServerProgress`) is a place too, and counts like one with a `chapterID`. Then the newest `positionAt` wins; on equal times the larger `chapterID`, then the larger `page`, then the one with `ignoresServerProgress`;
   - if the chapter of that place ends up marked unread, with an `at` later than its `positionAt`, its `page` is 0;
   - each chapter's mark from the version with the newest `at`; on equal times, read;
   - `clearedAt` is the clear, if there was one;
   - `modifiedAtMs` and `deviceID` from the winner of rule 2.
   - Marks but no place: `chapterID` is `""`, `page` 0 and `positionAt` the clear. Neither: a deletion dated at the clear, with the `deviceID` of the version the clear came from (on equal times the larger one).
4. Times are compared in whole milliseconds, texts by UTF-16 code unit.

**JSON text** for rule 2: no spaces; keys in order of their UTF-16 code units; numbers as the fewest plain decimal digits that read back as the same 64-bit floating-point number, without an exponent, a trailing `.0` or `-0` (`1`, `0.00001`, `819624766.123`); in strings only `"`, `\` and characters below U+0020 are escaped, as `\"`, `\\`, `\b`, `\f`, `\n`, `\r`, `\t`, or `\u` and four small hex digits.

## Writing

- **`clearedAt`** (optional, in a `progress` value, seconds since 2001 like the other dates in it): when the progress was last deleted. A value that replaces a deletion gets the deletion's time, and every later version of the record keeps it. Files without it still work.
- **A mark's `at` is when the reader made it**, not when the device syncs: a read made offline at 9:00 and synced at 11:00 loses to an unread made elsewhere at 10:00. A time later than the sync counts as the time of the sync. After that, it is moved to one millisecond after the mark it replaces, and after the last clear the device knows, if it isn't later already. A device keeps that time until the upload that carries the mark has succeeded, so a failed sync doesn't change it. A device that doesn't know the time (a mark made before it kept times) uses the last time it changed that series' progress, never the time of the sync. An unread mark on the open chapter with a `page` above 0 is older than the place: without a time of its own it gets the `positionAt`.
- **`positionAt` is when the reader was last at that place.** A mark made by hand doesn't change it, and doesn't count as a place.
- **The open chapter marked unread** gets `page` 0 and keeps its `positionAt`. Opening it again dates the place anew, at least one millisecond after that unread mark: otherwise a clock that is a little behind would send the reader back to page 0.
- **Marks but no place:** `chapterID` is `""`, `page` 0, and `positionAt` the last clear the device knows, or `-63114076800` (1 January of the year 1, UTC, which means never) if there was none. The whole series marked unread is different: its `positionAt` is when that was done. If that is undone and there was no place before, `clearedAt` becomes that time, so the old version no longer counts.
- A mark is new only when the state changes. Finishing a chapter again that is already read doesn't date it anew; reading it again after it was marked unread does.
- A device that adds a place or a mark to a series it knows was cleared (the version it last synced is a deletion or has `clearedAt`) dates it at least one millisecond after the clear, also when its clock is behind or the reading comes from a backup. A device that never synced the clear leaves its dates alone.
- A deletion is dated after everything it deletes: the version's own date, its place, marks and `clearedAt`.
- A device that changes a record keeps the outermost fields of the old value that it doesn't know.

A place inside an EPUB isn't in these files. If a field for it is added later, it has to name both the chapter and the section (`page`) it belongs to, and it counts only when both match the place: a device that doesn't know the field keeps it when the reader has moved on, also to another section of the same chapter.

A change is dated in whole milliseconds, by the service's clock when the device's is more than two minutes off, and always at least one millisecond after the version it replaces. When the clock is off, the time a mark was made moves by the same difference.
