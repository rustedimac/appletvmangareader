#!/usr/bin/env python3
"""Keep the docs from drifting (docs/README.md, "Docs index").

Fails when a docs/*.md page has no row in docs/README.md, when a relative
.md link in the docs, README.md or CLAUDE.md points at a file that isn't
there, or when a doc still uses wording for a rule that was reversed
(STALE below: add a line when a rule changes).
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
INDEX = DOCS / "README.md"

# Old wording -> the rule now. Matched case-insensitively.
STALE = {
    "the next chapter's first page": "a half-read next chapter opens where it was left (ARCHITECTURE.md)",
    "has the small one beside back": "every page of the Mac's main window has the large title (MAC.md \"Pages\")",
    "open series page": "it's Go to Series everywhere (CONTROLS.md)",
    "covers loaded so far": "Select All loads the rest first (MAC.md \"Selecting covers\")",
    "kavita page urls carry the api key": "KavitaClient.authorize adds the key as the request is made (ARCHITECTURE.md)",
    "button shaped like the field it": "the Mac's search field works in place (MAC.md \"Search\")",
    "4 at once": "the Mac queue runs as many as ~/Developer/Agentic/_ci/slots says (3)",
    "a blurred series asks for the pin first": "only Blurred and Locked asks (PIN_AND_AGE_GATING.md)",
    "features check": "the Features check moved to rustedimac/ato-reader-marketing (PR #357)",
    "profile or server here to the backup's": "a restore keeps this device's ids (ICLOUD.md)",
    "features.csv": "the feature list lives in rustedimac/ato-reader-marketing (PR #357)",
    "title z–a": "sort menus list each field once, with one order button (DESIGN_GUIDE \"Sort menus\")",
    "shuffle again takes its place": "Shuffle takes the order button's place, on ato's own sort panel (DESIGN_GUIDE \"Sort menus\")",
    "closes the options so the new zones show": "the Tap Zones row opens its own page in the options (TapZonesPage, 2026-12-21)",
    "the last page of the last chapter": "On Deck follows the finished mark; the vertical reader's end is its last image's bottom (PROGRESS_SYNC.md)",
    "as of the server's last count": "Stats' Up to Date counts finished series (AppState.seriesStates, COLLECTION.md)",
    "a radio mark for one-of choices": "filters are chips (DESIGN_GUIDE \"Filter chips\")",
    "background stays put and fades": "the whole reader follows the finger as one card (ReaderCard, 2026-12-21)",
    "latest wins": "between queued progress and the server the furthest read wins (PROGRESS_SYNC.md)",
    "a goes forward like enter": "a controller's A is the click on iPhone and iPad too, as on Apple TV (CONTROLS.md)",
    "4-koma tag only": "Panel by Panel is Automatic or Off; a tag only skips the first-time pill (TESTING_GUIDE PGR-28)",
    "pushedpageendfade": "pages run under the glass bars with no fade of their own (DESIGN_GUIDE, 2026-12-24)",
    "stats button in collection's bar": "Stats is Collection's last section on iPhone and iPad too (COLLECTION.md)",
    "downloads itself doesn't swipe": "Downloads turns with a swipe; Delete is in its rows' hold menu (COLLECTION.md)",
    "never cover the page": "the reader options' grabber and Tap Zones raise them to full height (CONTROLS.md)",
    "until the queue is empty": "queued progress is retried on a timer only until the server answers (PROGRESS_SYNC.md)",
}
LINK = re.compile(r"\]\(([^)#\s]+\.md)(?:#[^)]*)?\)")


def main() -> int:
    errors = []
    index = INDEX.read_text(encoding="utf-8")
    pages = sorted(DOCS.glob("*.md"))
    for page in pages:
        if page != INDEX and f"]({page.name})" not in index:
            errors.append(f"docs/{page.name} has no row in docs/README.md")

    for path in pages + [ROOT / "README.md", ROOT / "CLAUDE.md"]:
        text = path.read_text(encoding="utf-8")
        rel = path.relative_to(ROOT)
        for lineno, line in enumerate(text.splitlines(), 1):
            for target in LINK.findall(line):
                if "://" not in target and not (path.parent / target).exists():
                    errors.append(f"{rel}:{lineno}: link to missing {target}")
            low = line.lower()
            for old, now in STALE.items():
                if old in low:
                    errors.append(f"{rel}:{lineno}: '{old}' is stale: {now}")

    for e in errors:
        print(e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
