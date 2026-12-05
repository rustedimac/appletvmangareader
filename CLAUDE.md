# Notes for Claude workers

Start with the project tracker sheet's **Handoff & Continuity** tab, and update
your own rows on merge or decision (rules: `docs/TRACKER_RULES.md` in
`rustedimac/project-tracker`). Ship through PRs, never push to `main`. App PRs
edit `docs/features/features.csv` (then `python3 tools/features.py --write`, which
only validates) or say `Features: none`. Never commit `docs/FEATURES.md` or
`docs/KMREADER.md`: main regenerates them after each merge. Mac simulator jobs go through the queue in `docs/CI.md`.
A switch or picker shows or hides rows only below itself, never above it, so
the page never jumps (`docs/DESIGN_GUIDE.md`, "Switches add rows below
themselves"; `tools/check_switch_rows.py` and `SettingsSwitchStabilityUITests`
check it).

## Credits

Anything a PR adds that comes from someone else (code, data, a dictionary,
fonts, icons, images, sample books, an API) gets a row in `docs/CREDITS.md`
in the same PR: its licence, what it asks, and where the credit appears (the
Acknowledgements screen, Dictionary Sources, Free Library credits, the App
Store text). Never add GPL, AGPL or LGPL code, or anything whose licence isn't
clear. John, 2026-12-05: credit everything that needs crediting.

## Haiku subagents for mechanical work

Use cheap Haiku subagents (Agent tool, `model: "haiku"`) for every mechanical
job. Keep design, UI judgment, debugging and review on the main model.

**Give to Haiku:**
- Searching and reading code, logs or docs ("where is X set", "list every caller of Y").
- Renames and pattern-following edits across files.
- Boilerplate or pattern-following tests that copy an existing test.
- CI-run and log summaries (which jobs failed, the first error of each).
- Tracker sheet row updates and Change Log lines (follow `docs/TRACKER_RULES.md` exactly).
- Docs and CSV checks: `python3 tools/features.py --write`, `tools/check_*.py` runs.

**Keep on the main model:** choosing an approach, UI layout and look,
anything needing a screenshot judgment, debugging a failure whose cause is
unknown, code review, and anything John has to decide.

**Brief a Haiku job like this:**
1. The exact files or paths (no "find the relevant code").
2. The pattern to copy: an existing file, function or row to imitate.
3. What "done" is and what to return: a diff, a list of `file:line`, a
   short summary, or the rows written. Ask for evidence, not conclusions.
4. The stop rule, word for word: *"If you hit a design decision, a priority
   call, an ambiguity, or something that doesn't match the pattern, stop and
   report it. Don't guess."*

**Before shipping Haiku output:** spot-check it. Read the diff (or a sample
of a large one), re-run the relevant check or test, and for sheet writes read
back the rows around the write. Anything Haiku reported as unclear is decided
by the main model, not sent back to Haiku to guess.
