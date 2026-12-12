# Release groups

Series fetched from MangaDex (through Suwayomi) often have chapters from
several scanlation teams, and the same chapter number from more than one.
The app names each chapter's team and lets a series follow one team.

## Where the team comes from

| Source | Field | Notes |
| --- | --- | --- |
| Suwayomi | chapter `scanlator` | MangaDex writes "Uploaded by <user>" when no team is credited. The server's value stays current; a downloaded CBZ's ComicInfo keeps what MangaDex said at download time, so prefer the server. |
| Kavita | chapter `translators` (ComicInfo `Translator`), else `teams` | Mihon and Suwayomi CBZs put the team in `<Translator>`. Not yet checked against a live Kavita server. |
| Komga | book author with role `translator` | Same ComicInfo field. |
| Folder / NAS | file name `<team>_<chapter name>` | Suwayomi and Mihon download naming; only for files right in the series folder whose rest starts like a chapter name (`Vol.`, `Ch.`, `Chapter`, `Episode`). |

`Chapter.group` holds the team, `Chapter.chapterNumber` the server's own
chapter number (two teams' releases of a chapter share it).

## What people see

- **Chapter rows** name their team last, after the date and the page count
  ("Jan 26, 2023 · 17 pages · Kizen Manga", `Chapter.detailLine`), on every
  platform, so a long team name is what gets cut and the date never is
  (John, 2026-12-08). Only when the series has two or more team labels.
- **Release menu**: only on a series with two or more real teams ("Uploaded
  by" one-offs don't count), at the trailing end of the Chapters header
  (iPhone, iPad and Apple TV; in Apple TV's button row it squeezed "Start
  Reading").
  Choices: All Releases (every chapter, duplicates included) or one team,
  each with its chapter count, most chapters first. Below them, Fill Gaps
  from Other Releases (per series, with Reset back to the default).
- **Picked team**: the list, the read count, Continue and the reader all use
  that team's chapters. With Fill Gaps on (the default), each chapter number
  the team never released is read from another team (the one with the most
  chapters in the series, then the earliest in reading order); chapters with
  no number from other teams fill in too. With Fill Gaps off, only the
  team's own chapters.
- **Heads-up**: while a team is picked, the end-of-chapter card (paged) and
  the chapter divider (vertical strip) say "Next chapter is from <team>"
  when the next chapter is another team's, and again when reading comes
  back to the picked team. Reading carries on; nothing stops.
- A bookmark in a chapter outside the picked release opens the reader on
  the whole list, so it never ends there.

## Settings

Saved per profile in `ProfileData.releases` (`ReleasePreferences`): the
picked team per series (missing: All Releases), Fill Gaps' default (on) and
per-series overrides. Settings > Customize Home > Series Pages has the Fill
Gaps default and Reset Series Releases. There is no default team, because
team names belong to one series. Not synced to iCloud yet
(`SyncCoverageTests.profileSyncGaps`).
