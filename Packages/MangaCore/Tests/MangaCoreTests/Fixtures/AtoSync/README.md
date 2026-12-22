# Sync test files

What two or more devices saved, and what merging it must give. `SyncSharedFilesTests` reads them, and `GoogleDriveSyncTests` runs them through Google Drive files. They hold plain JSON and nothing Swift, so any other reader of these records can run the same cases. If you copy them, change a case here first.

## Files

- `stamps.json`: how a change is dated. `deviceMs` is the device's clock, `serverMs` the sync service's (if it tells), `previousMs` the date of the version being replaced (if any), `stampMs` the result.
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

## Rules

1. Take all versions of a record from all files at once. Merging them in pairs can give another result.
2. The newest version wins. On equal times the larger `deviceID` wins. If those are equal too, a value wins over its deletion, then the larger JSON text (sorted keys, no spaces, `/` not escaped).
3. A `progress` record is put together from all its versions:
   - the **clear** is the latest of every version's `clearedAt` and every deletion's `modifiedAtMs`. A place whose `positionAt`, and a mark whose `at`, is at or before the clear doesn't count, whichever version it is in and however new that version is. At the exact same millisecond the clear wins;
   - the place (`chapterID`, `page`, `positionAt` and any field not named here) from the version with the newest `positionAt`; on equal times the larger `chapterID`, then the larger `page`, then the one with `ignoresServerProgress`;
   - each chapter's mark from the version with the newest `at`; on equal times, read;
   - `clearedAt` is the clear, if there was one;
   - `modifiedAtMs` and `deviceID` from the winner of rule 2.
   - Marks but no place: `chapterID` is `""`, `page` 0 and `positionAt` the clear. Neither: a deletion dated at the clear, with the `deviceID` of the version the clear came from (on equal times the larger one).
4. Times are compared in whole milliseconds, texts by UTF-16 code unit.

## Writing

- **`clearedAt`** (optional, in a `progress` value, seconds since 2001 like the other dates in it): when the progress was last deleted. A value that replaces a deletion gets the deletion's time, and every later version of the record keeps it. Files without it still work.
- A device that adds a place or a mark to a series it knows was cleared (the version it last synced is a deletion or has `clearedAt`) dates it at least one millisecond after the clear, also when its clock is behind or the reading comes from a backup. A device that never synced the clear leaves its dates alone.
- A deletion is dated after everything it deletes: the version's own date, its place, marks and `clearedAt`.
- A device that changes a record keeps the outermost fields of the old value that it doesn't know.

A change is dated in whole milliseconds, by the service's clock when the device's is more than two minutes off, and always at least one millisecond after the version it replaces.
