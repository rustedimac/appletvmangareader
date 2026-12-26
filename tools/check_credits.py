#!/usr/bin/env python3
"""Keeps the in-app Acknowledgements screen in step with docs/CREDITS.md.

docs/CREDITS.md is the one list of everything the app owes credit for. Its
register table has an "On screen" column, and its "Acknowledgements screen"
section holds the words the screen shows, one `### entry` per item. This tool
turns that section into App/Resources/Acknowledgements.json, which
AcknowledgementsView reads, and fails when:

1. a register row says Yes under "On screen" but has no entry, or an entry
   names a row that isn't Yes (or no row at all);
2. an entry misses a required field, has an unknown field, a link that isn't
   https://, a licence file that doesn't exist, or an unknown `opens` or
   `platforms` value;
3. App/Resources/Acknowledgements.json differs from what this file makes.

Run:
  python3 tools/check_credits.py           check (CI runs it on every PR)
  python3 tools/check_credits.py --write   regenerate the JSON, then commit it
  python3 tools/check_credits.py --self-test
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CREDITS = ROOT / "docs" / "CREDITS.md"
OUT = ROOT / "App" / "Resources" / "Acknowledgements.json"

REQUIRED = ("row", "group", "title", "by", "licence", "text")
OPTIONAL = ("link", "licence-file", "opens", "platforms")
OPENS = {"dictionary-sources"}
PLATFORMS = {"ios", "tvos"}
SECTION = "## Acknowledgements screen"


def register_rows(md):
    """(item, on_screen) for each row of the register table."""
    lines = md.splitlines()
    rows, header = [], None
    for line in lines:
        if line.startswith("| Item |"):
            header = [c.strip() for c in line.strip().strip("|").split("|")]
            continue
        if header is None:
            continue
        if not line.startswith("|"):
            if rows:
                break
            continue
        if line.startswith("|---"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split(" | ")]
        if len(cells) != len(header):
            raise SystemExit(f"CREDITS.md register row has {len(cells)} cells, header has "
                             f"{len(header)}: {line[:60]}")
        rows.append((cells[0], cells[header.index("On screen")]))
    if header is None or "On screen" not in header:
        raise SystemExit("CREDITS.md: register table with an 'On screen' column not found")
    return rows


def entries(md):
    """The `### ` entries of the Acknowledgements screen section, in order."""
    if SECTION not in md:
        raise SystemExit(f"CREDITS.md: '{SECTION}' section not found")
    body = md.split(SECTION, 1)[1]
    body = re.split(r"^## ", body, maxsplit=1, flags=re.M)[0]
    found = []
    for block in re.split(r"^### ", body, flags=re.M)[1:]:
        name, _, rest = block.partition("\n")
        fields = {"links": []}
        for line in rest.splitlines():
            m = re.match(r"^- ([a-z-]+): (.+)$", line)
            if not m:
                continue
            key, value = m.group(1), m.group(2).strip()
            if key == "link":
                label, _, url = value.partition(" | ")
                fields["links"].append({"label": label.strip(), "url": url.strip()})
            else:
                fields[key] = value
        found.append((name.strip(), fields))
    return found


def build(md, root=ROOT):
    """Returns (json_object, errors)."""
    errors = []
    rows = register_rows(md)
    yes = [item for item, on in rows if on == "Yes"]
    for item, on in rows:
        if on not in ("Yes", "No", "Later"):
            errors.append(f"register row '{item[:40]}': On screen must be Yes, No or Later, not '{on}'")
    items, matched = [], set()
    for name, f in entries(md):
        where = f"entry '{name}'"
        for key in REQUIRED:
            if not f.get(key):
                errors.append(f"{where}: missing '{key}'")
        for key in f:
            if key not in REQUIRED + OPTIONAL + ("links",):
                errors.append(f"{where}: unknown field '{key}'")
        rowname = f.get("row", "")
        hits = [item for item, _ in rows if rowname and item.startswith(rowname)]
        if len(hits) != 1:
            errors.append(f"{where}: row '{rowname}' matches {len(hits)} register rows (needs 1)")
        elif hits[0] not in yes:
            errors.append(f"{where}: register row '{hits[0][:40]}' is not Yes under On screen")
        else:
            matched.add(hits[0])
        for link in f["links"]:
            if not link["label"] or not link["url"].startswith("https://"):
                errors.append(f"{where}: link needs 'Label | https://…', got '{link['label']} | {link['url']}'")
        licence_text = None
        if f.get("licence-file"):
            path = root / f["licence-file"]
            if not path.is_file():
                errors.append(f"{where}: licence-file {f['licence-file']} not found")
            else:
                licence_text = path.read_text(encoding="utf-8").strip()
        if f.get("opens") and f["opens"] not in OPENS:
            errors.append(f"{where}: opens must be one of {sorted(OPENS)}")
        platforms = [p.strip() for p in f.get("platforms", "ios, tvos").split(",")]
        if not set(platforms) <= PLATFORMS:
            errors.append(f"{where}: platforms must be ios and/or tvos")
        item = {k: f.get(k, "") for k in ("group", "title", "by", "licence", "text")}
        item["id"] = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")
        item["links"] = f["links"]
        item["platforms"] = platforms
        if f.get("opens"):
            item["opens"] = f["opens"]
        if licence_text is not None:
            item["licenceText"] = licence_text
        items.append(item)
    for item in yes:
        if item not in matched:
            errors.append(f"register row '{item[:50]}' is Yes under On screen but has no "
                          f"entry in '{SECTION}'")
    ids = [i["id"] for i in items]
    for dup in {i for i in ids if ids.count(i) > 1}:
        errors.append(f"two entries make the id '{dup}'")
    return {"generatedBy": "tools/check_credits.py from docs/CREDITS.md; do not edit",
            "items": items}, errors


def render(obj):
    return json.dumps(obj, ensure_ascii=False, indent=2) + "\n"


def self_test():
    md_ok = """| Item | Used for | Credit at | On screen | Status |
|---|---|---|---|---|
| Foo lib (Ann) | x | A | Yes | OK |
| Bar | x | — | No | OK |

## Acknowledgements screen

### Foo
- row: Foo lib
- group: Software
- title: Foo
- by: Ann
- licence: MIT
- text: Does foo.
- link: Foo | https://foo.example

## To do
"""
    obj, errs = build(md_ok)
    assert not errs, errs
    assert obj["items"][0]["id"] == "foo" and obj["items"][0]["platforms"] == ["ios", "tvos"]
    _, errs = build(md_ok.replace("| Bar | x | — | No |", "| Bar | x | — | Yes |"))
    assert any("Bar" in e and "no entry" in e for e in errs), errs
    _, errs = build(md_ok.replace("https://foo", "http://foo"))
    assert any("https" in e for e in errs), errs
    _, errs = build(md_ok.replace("- by: Ann\n", ""))
    assert any("missing 'by'" in e for e in errs), errs
    _, errs = build(md_ok.replace("| A | Yes |", "| A | No |"))
    assert any("not Yes" in e for e in errs), errs
    _, errs = build(md_ok.replace("- text: Does foo.", "- text: Does foo.\n- licence-file: nope/COPYING"))
    assert any("not found" in e for e in errs), errs
    print("check_credits self-test: OK")


def main(argv):
    if "--self-test" in argv:
        self_test()
        return 0
    obj, errors = build(CREDITS.read_text(encoding="utf-8"))
    if errors:
        print("credits check failed (docs/CREDITS.md):")
        for e in errors:
            print("  - " + e)
        return 1
    text = render(obj)
    if "--write" in argv:
        OUT.write_text(text, encoding="utf-8")
        print(f"wrote {OUT.relative_to(ROOT)} ({len(obj['items'])} items)")
        return 0
    current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
    if current != text:
        print(f"credits check failed: {OUT.relative_to(ROOT)} is out of date with docs/CREDITS.md.\n"
              "  Run: python3 tools/check_credits.py --write   and commit both files.")
        return 1
    print(f"credits: {len(obj['items'])} Acknowledgements items match docs/CREDITS.md")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
