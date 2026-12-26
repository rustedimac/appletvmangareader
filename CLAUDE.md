# Notes for Claude workers

Start with the project tracker sheet's **Handoff & Continuity** tab, and update
your own rows on merge or decision (rules: `docs/TRACKER_RULES.md` in
`rustedimac/project-tracker`). Ship through PRs, never push to `main`. Mac
simulator jobs go through the queue in `docs/CI.md`; its "For threads: working
with CI" rules say what to do with a red or waiting run.
On the Mac, `git push` runs a ponytail review first (`docs/CI.md`, "Ponytail
review on every push"): give it a 600000 ms timeout, and run
`tools/install-ponytail-hook.sh` after a new clone.
A switch or picker shows or hides rows only below itself, never above it, so
the page never jumps (`docs/DESIGN_GUIDE.md`, "Switches add rows below
themselves"; `tools/check_switch_rows.py` and `SettingsSwitchStabilityUITests`
check it).

## What goes where (all threads, John 2026-12-06)

Four homes. Before you write a file, ask the questions in order and use the
first "yes":

1. **Does the app fetch it at run time?** (sign-in page, dictionary
   releases, Free Library catalogue, pages the app links to) → the source
   stays here, and the public repo `rustedimac/ato-reader-downloads` hosts
   it (it syncs from here hourly; the dictionary builds there).
2. **Is it about selling, promoting or comparing the app?** (website,
   App Store text, the feature list that feeds it, screenshots, competitor
   apps, pricing) → private repo `rustedimac/ato-reader-marketing`.
3. **Would someone need it to build, run, test or change the code, as the
   code is today?** (source, tests, fixtures, scripts, CI, how-it-works and
   how-to-build docs, design guide, testing guide, audits that code or
   checks cite, `docs/CREDITS.md`) → this repo (public).
4. **Everything else** (plans, ideas, research, decisions and their
   reasons, wish lists, paid-tier ideas, reviews of other apps, sample
   catalogues with licence notes, John's picks, anything naming commercial
   titles or private details) → project files (`/mnt/project-files/plan/`,
   `research/`, `design/`, `samples/`), never a repo.

Checks for this repo, since it is public:
- Describe what the code does now, not what it will do. "Planned",
  "later", "phase 2", roadmaps and open decision lists go to project files.
- Name no competitor apps as comparisons (servers the app talks to, such
  as Kavita, Komga, Suwayomi, are fine), no commercial manga titles or
  covers, no non-commercial or unclear-licence samples, no keys or LAN
  addresses beyond the documented test hosts.
- A doc may be split: the public part (e.g. `docs/TEST_SAMPLES.md`, which
  lists the fixtures and their licences) here, the rest (the full sample
  catalogue, promo picks) in project files.
- When unsure, put it in project files and ask John; moving it into the
  repo later is easy, getting it out of public history is not.

`.gitignore` blocks `plan/`, `research/`, `website/`, `docs/private/`,
`docs/features/` and the old generated docs.

## Docs

One topic, one page, and one long page beats several short ones that
disagree (John 2026-12-21). `docs/README.md` lists every page with its
purpose: add a section to the page that covers your topic; a new page gets a
row there in the same PR. When a rule is reversed, change its one page and
add the old wording to `STALE` in `tools/check_docs.py`.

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
- Docs checks: `tools/check_*.py` runs.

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
