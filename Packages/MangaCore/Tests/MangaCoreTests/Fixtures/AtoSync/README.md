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
| `value` | The value. Unknown fields are kept as they are |
| `deleted` | `true` instead of a `value` |

Dates **inside** a value (`positionAt`, `at`, `addedAt`) are seconds since 2001-01-01 UTC and may have a fraction.

## Rules

1. Take all versions of a record from all files at once. Merging them in pairs can give another result.
2. The newest version wins. On equal times the larger `deviceID` wins. If those are equal too, a value wins over its deletion, then the larger JSON text (sorted keys, no spaces, `/` not escaped).
3. A `progress` record whose newest version is a value is put together from every version that ranks above its newest deletion:
   - the place (`chapterID`, `page`, `positionAt` and any other field) from the version with the newest `positionAt`; on equal times the larger `chapterID`, then the larger `page`, then the one with `ignoresServerProgress`;
   - each chapter's mark from the version with the newest `at`; on equal times, read;
   - `modifiedAtMs` and `deviceID` from the winner of rule 2.
4. Times are compared in whole milliseconds, texts by UTF-16 code unit.

A change is dated in whole milliseconds, by the service's clock when the device's is more than two minutes off, and always at least one millisecond after the version it replaces.
