#!/usr/bin/env python3
"""The app's feature list: one source of truth, checked in CI.

Sources (edit these, never the generated file):
  docs/features/features.csv         one row per feature, platform and status
  docs/features/store-intro.md       hand-written App Store intro paragraph
  docs/features/store-credits.md     closing "Credits" lines of the App Store text (the
                                     wording docs/CREDITS.md says each source asks for)
  docs/features/apps.csv             competing apps (App Store facts, date checked)
  docs/features/compare.csv          comparison matrix: our features vs those apps
  docs/features/recent-listings.csv  newer App Store readers for self-hosted servers
  docs/features/summary.json         findings, gaps and method shown on the page
  docs/features/page-template.html   the comparison page (data injected at build)
  docs/features/kmreader.csv         head-to-head with KMReader, one row per feature (only
                                     what KMReader states; "?" = not stated). Our side is
                                     read from features.csv, so only its own facts live here
  docs/features/kmreader.json        headline, finding, method and sources for that page
  docs/features/kmreader-template.html  the head-to-head page

Generated on main only (never commit them in a PR):
  docs/FEATURES.md                   the Features workflow runs --render after each merge
  docs/KMREADER.md                   and pushes the result to main. Every feature PR used
                                     to rewrite these whole files, so open PRs conflicted
                                     with each other; now PRs edit only the CSVs.

Usage:
  python3 tools/features.py --write          validate the CSVs (what a PR runs; it no longer
                                             writes the generated files)
  python3 tools/features.py --render         regenerate docs/FEATURES.md and docs/KMREADER.md
                                             (main's workflow; locally only to preview, then
                                             git checkout -- docs/FEATURES.md docs/KMREADER.md)
  python3 tools/features.py --check          validate the CSVs and (with FEATURES_DIFF_BASE
                                             set) the PR rules: a PR that changes app code
                                             updates features.csv or says "Features: none"
                                             on its own line in the PR description (PR_BODY),
                                             and no PR changes the generated files
  python3 tools/features.py --html OUT       the comparison page (published artifact)
  python3 tools/features.py --kmreader-html OUT   the KMReader head-to-head page
  python3 tools/features.py --xlsx OUT       spreadsheet (needs openpyxl)
  python3 tools/features.py --csv OUT        one flat CSV (features + matrix)
"""
import csv
import html
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIR = ROOT / "docs" / "features"
FEATURES_MD = ROOT / "docs" / "FEATURES.md"
KMREADER_MD = ROOT / "docs" / "KMREADER.md"
GENERATED = ("docs/FEATURES.md", "docs/KMREADER.md")

FEATURE_COLS = ["id", "category", "feature", "tvos", "iphone", "ipad",
                "status", "refs", "store", "notes"]
PLATFORM_VALUES = {"Y": "Yes", "N": "No", "P": "Partly", "-": "n/a"}
STATUS = {
    "shipped": "Shipped",
    "open-pr": "Open PR",
    "in-progress": "In progress",
    "paid": "Built, off until paid membership",
    "planned": "Planned",
    "not-planned": "Not planned",
}
MATRIX_VALUES = {"Y": "Yes", "N": "No", "P": "Partly", "?": "Not stated",
                 "Pro": "Paid tier", "OPDS": "Via OPDS", "Paid": "Built, off until paid membership"}
# Paths whose change usually means a feature changed.
APP_CODE = re.compile(r"^(App/Sources[^/]*/|Packages/[^/]+/Sources/|TopShelf/)")


def read_csv(name):
    with open(DIR / name, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def load():
    features = read_csv("features.csv")
    apps = read_csv("apps.csv")
    matrix = read_csv("compare.csv")
    recent = read_csv("recent-listings.csv")
    intro = (DIR / "store-intro.md").read_text(encoding="utf-8").strip()
    credits = (DIR / "store-credits.md").read_text(encoding="utf-8").strip()
    return features, apps, matrix, recent, intro + "\n\n" + CREDITS_MARK + "\n\n" + credits


# store-intro.md and store-credits.md travel together as one "intro" string so every
# caller keeps its signature; render_md splits them so the credits close the store copy.
CREDITS_MARK = "<!-- store-credits -->"


def categories(features):
    seen = []
    for f in features:
        if f["category"] not in seen:
            seen.append(f["category"])
    return seen


def platforms_text(f):
    names = [n for n, k in (("Apple TV", "tvos"), ("iPhone", "iphone"), ("iPad", "ipad"))
             if f[k] in ("Y", "P")]
    return ", ".join(names)


# ---------------------------------------------------------------- markdown

def render_md(features, apps, matrix, intro):
    out = []
    w = out.append
    w("# Features")
    w("")
    w("<!-- Generated by tools/features.py from docs/features/*.csv. Do not edit by hand:")
    w("     edit docs/features/features.csv; main regenerates this file after each merge -->")
    w("")
    w("Every feature of the app, per platform, with its status. This is the list")
    w("the App Store description is written from, so every pull request that adds,")
    w("changes or removes a feature updates `docs/features/features.csv` (CI checks")
    w("it; see the end of this page).")
    w("")
    counts = {}
    for f in features:
        counts[f["status"]] = counts.get(f["status"], 0) + 1
    w("| Status | Features |")
    w("| --- | --- |")
    for k, label in STATUS.items():
        if counts.get(k):
            w(f"| {label} | {counts[k]} |")
    w("")
    w("## App Store summary")
    w("")
    w("Draft copy, generated from the rows marked `store` = Y that have shipped.")
    w("")
    intro, _, store_credits = intro.partition(CREDITS_MARK)
    w(intro.strip())
    w("")
    for cat in categories(features):
        rows = [f for f in features if f["category"] == cat and f["store"] == "Y"
                and f["status"] == "shipped"]
        if not rows:
            continue
        w(f"**{cat}**")
        w("")
        for f in rows:
            plats = platforms_text(f)
            suffix = "" if plats == "Apple TV, iPhone, iPad" else f" ({plats})"
            w(f"- {f['feature']}{suffix}")
        w("")
    paid = [f for f in features if f["status"] == "paid" and f["store"] == "Y"]
    if paid:
        w("**Coming when the paid Apple Developer membership is active** (built, switched off)")
        w("")
        for f in paid:
            w(f"- {f['feature']}")
        w("")
    if store_credits.strip():
        w("**Credits**")
        w("")
        w(store_credits.strip())
        w("")
    w("## Every feature")
    w("")
    w("Platforms: Yes, No, Partly, or n/a where the platform has no such thing.")
    w("")
    for cat in categories(features):
        w(f"### {cat}")
        w("")
        w("| Feature | Apple TV | iPhone | iPad | Status | PRs | Notes |")
        w("| --- | --- | --- | --- | --- | --- | --- |")
        for f in features:
            if f["category"] != cat:
                continue
            cells = [f["feature"], PLATFORM_VALUES[f["tvos"]], PLATFORM_VALUES[f["iphone"]],
                     PLATFORM_VALUES[f["ipad"]], STATUS[f["status"]], f["refs"], f["notes"]]
            w("| " + " | ".join(c.replace("|", "/") for c in cells) + " |")
        w("")
    w("## Compared with other readers")
    w("")
    w("`docs/features/compare.csv` compares the app with the readers in")
    w("`docs/features/apps.csv`, from their App Store listings (date checked in")
    w("each row). \"Not stated\" means the listing doesn't say, not that the app")
    w("lacks it. `docs/features/recent-listings.csv` lists newer App Store readers")
    w("for self-hosted servers. The published comparison page is built with")
    w("`python3 tools/features.py --html <file>`; republish it to the same claude.ai")
    w("artifact so the link stays the same.")
    w("")
    page = json.loads((DIR / "summary.json").read_text(encoding="utf-8")).get("page_url")
    if page:
        w(f"Comparison page: {page}")
        w("")
    checked = sorted({a["checked"] for a in apps if a["checked"]})
    if checked:
        w(f"Competitors last checked: {checked[-1]}.")
        w("")
    w("## Keeping this current")
    w("")
    w("1. Add, change or remove the row in `docs/features/features.csv`")
    w("   (`id` stays stable; `status` is one of " + ", ".join(f"`{s}`" for s in STATUS) + ";")
    w("   platforms `Y`, `N`, `P` or `-`; `store` = Y if it belongs in the App Store copy).")
    w("2. If a comparison row covers it, update the `ours` cell in `docs/features/compare.csv`.")
    w("3. Run `python3 tools/features.py --write` to validate. Don't commit `docs/FEATURES.md`:")
    w("   main regenerates it after each merge, so feature PRs no longer conflict over it.")
    w("4. A PR that changes app code and no feature writes `Features: none` on")
    w("   its own line in the description. CI (`tools/features.py --check`) fails")
    w("   otherwise.")
    w("")
    return "\n".join(out)


# ---------------------------------------------------------------- checks

def check(features, apps, matrix, recent):
    errors = []
    for name in ("features.csv", "apps.csv", "compare.csv", "recent-listings.csv"):
        if b"\r" in (DIR / name).read_bytes():
            errors.append(f"{name}: use LF line endings (Python: csv.writer(f, lineterminator='\\n'))")
    ids = set()
    for i, f in enumerate(features, start=2):
        where = f"features.csv line {i}"
        if list(f.keys()) != FEATURE_COLS:
            errors.append(f"{where}: columns must be {FEATURE_COLS}")
            break
        if not re.fullmatch(r"[a-z]+\.[a-z0-9]+", f["id"] or ""):
            errors.append(f"{where}: id '{f['id']}' should look like area.name")
        if f["id"] in ids:
            errors.append(f"{where}: duplicate id {f['id']}")
        ids.add(f["id"])
        for k in ("tvos", "iphone", "ipad"):
            if f[k] not in PLATFORM_VALUES:
                errors.append(f"{where}: {k} must be one of {list(PLATFORM_VALUES)}")
        if f["status"] not in STATUS:
            errors.append(f"{where}: status must be one of {list(STATUS)}")
        if f["store"] not in ("Y", "N"):
            errors.append(f"{where}: store must be Y or N")
        if not f["feature"].strip():
            errors.append(f"{where}: empty feature")
        if f["status"] in ("shipped", "open-pr", "paid") and not f["refs"].strip():
            errors.append(f"{where}: {f['status']} needs a PR number in refs")
        if f["status"] == "shipped" and not any(f[k] in ("Y", "P") for k in ("tvos", "iphone", "ipad")):
            errors.append(f"{where}: shipped but on no platform")
    app_keys = [a["key"] for a in apps]
    if app_keys[:1] != ["ours"]:
        errors.append("apps.csv: the first row must be 'ours'")
    by_id = {f["id"]: f for f in features}
    if matrix:
        cols = list(matrix[0].keys())
        if cols[:4] != ["key", "group", "label", "feature_ids"] or cols[4:] != app_keys:
            errors.append("compare.csv: columns must be key, group, label, feature_ids, then the apps.csv keys in order")
    for i, m in enumerate(matrix, start=2):
        where = f"compare.csv line {i}"
        for k in app_keys:
            if m.get(k) not in MATRIX_VALUES:
                errors.append(f"{where}: {k} = '{m.get(k)}' must be one of {list(MATRIX_VALUES)}")
        refs = m["feature_ids"].split()
        for r in refs:
            if r not in by_id:
                errors.append(f"{where}: feature id {r} is not in features.csv")
        refs = [by_id[r] for r in refs if r in by_id]
        if refs:
            statuses = {r["status"] for r in refs}
            ours = m.get("ours")
            if ours == "Y" and "shipped" not in statuses:
                errors.append(f"{where}: ours = Y but none of {m['feature_ids']} has shipped")
            if ours in ("N", "Paid") and "shipped" in statuses:
                errors.append(f"{where}: ours = {ours} but {m['feature_ids']} has shipped; set Y")
            if ours == "Paid" and "paid" not in statuses:
                errors.append(f"{where}: ours = Paid but none of {m['feature_ids']} is paid")
    for i, r in enumerate(recent, start=2):
        if r.get("apple_tv") not in ("Y", "N", "?"):
            errors.append(f"recent-listings.csv line {i}: apple_tv must be Y, N or ?")
    return errors


# ------------------------------------------------------------ KMReader head-to-head

KM_COLS = ["key", "feature_ids", "area", "feature", "ours", "kmreader", "kmr_tvos",
           "take", "source", "notes"]
KM_VALUES = {"Y": "Yes", "P": "Partly", "N": "No", "?": "Not stated", "-": "n/a"}
KM_TAKE = {"copy": "Copy", "consider": "Consider", "skip": "Skip", "-": ""}
KM_EDGE = {"ours": "We lead", "theirs": "They lead", "even": "Even", "mixed": "Mixed",
           "unknown": "They don't say", "n/a": "n/a"}
KM_OURS = {"Y": "Yes", "P": "Partly", "N": "No", "PR": "Open PR", "WIP": "In progress",
           "Paid": "Built, off until paid", "Planned": "Planned"}
# Rows where both sides have the feature but each is better at part of it.
KM_MIXED = {"book.epub", "book.pdf", "pic.cleanup", "pic.learner"}


def km_ours(f):
    """Our side of a features.csv row, as (value, platforms text)."""
    s = f["status"]
    if s == "shipped":
        v = "Y" if any(f[k] == "Y" for k in ("tvos", "iphone", "ipad")) else "P"
    else:
        v = {"open-pr": "PR", "in-progress": "WIP", "paid": "Paid",
             "planned": "Planned", "not-planned": "N"}[s]
    return v, platforms_text(f)


def km_edge(key, ours, k):
    if k == "-":
        return "n/a"
    have = ours in ("Y", "P")
    if k == "?":
        return "unknown"
    if have:
        if key in KM_MIXED:
            return "mixed"
        return "even" if k == "Y" else "ours"
    # we do not have it (yet)
    if k in ("Y", "P"):
        return "theirs"
    return "ours" if ours in ("PR", "WIP", "Paid") else "even"


def km_table(features, km):
    """Join kmreader.csv with features.csv: one dict per row, ours and edge filled in."""
    by_id = {f["id"]: f for f in features}
    rows = []
    for r in km:
        row = dict(r)
        f = by_id.get(r["feature_ids"]) if r["feature_ids"] else None
        if f:
            row["area"] = f["category"]
            row["feature"] = f["feature"]
            row["ours"], row["ours_platforms"] = km_ours(f)
            row["ours_status"] = f["status"]
        else:
            row["ours_platforms"] = ""
            row["ours_status"] = ""
        row["edge"] = km_edge(r["key"], row["ours"], r["kmreader"])
        rows.append(row)
    return rows


def check_km(features, km):
    errors = []
    if b"\r" in (DIR / "kmreader.csv").read_bytes():
        errors.append("kmreader.csv: use LF line endings")
    seen = set()
    ids = {f["id"] for f in features}
    for i, r in enumerate(km, start=2):
        where = f"kmreader.csv line {i}"
        if list(r.keys()) != KM_COLS:
            errors.append(f"{where}: columns must be {KM_COLS}")
            break
        if r["key"] in seen:
            errors.append(f"{where}: duplicate key {r['key']}")
        seen.add(r["key"])
        if r["feature_ids"]:
            if r["feature_ids"] not in ids:
                errors.append(f"{where}: feature id {r['feature_ids']} is not in features.csv")
            if r["key"] != r["feature_ids"]:
                errors.append(f"{where}: a row for a features.csv id uses that id as its key")
            if r["area"] or r["feature"] or r["ours"]:
                errors.append(f"{where}: area, feature and ours come from features.csv; leave them empty")
        else:
            if not r["key"].startswith("km."):
                errors.append(f"{where}: rows that are not in features.csv use a km. key")
            if not (r["area"] and r["feature"]) or r["ours"] not in ("Y", "P", "N"):
                errors.append(f"{where}: needs area, feature and ours (Y, P or N)")
        for k in ("kmreader", "kmr_tvos"):
            if r[k] not in KM_VALUES:
                errors.append(f"{where}: {k} must be one of {list(KM_VALUES)}")
        if r["take"] not in KM_TAKE:
            errors.append(f"{where}: take must be one of {list(KM_TAKE)}")
        if r["kmreader"] in ("Y", "P") and r["source"] in ("", "-"):
            errors.append(f"{where}: a KMReader yes needs a source (R README, L listing, G user guide)")
    return errors


def render_km_md(features, km, info):
    rows = km_table(features, km)
    n = {e: sum(1 for r in rows if r["edge"] == e) for e in KM_EDGE}
    out = ["# KMReader head to head", "",
           "<!-- Generated by tools/features.py from docs/features/kmreader.csv and features.csv."
           " Do not edit by hand: edit the CSV or kmreader.json, main regenerates this file after each merge -->",
           "", f"Checked {info['checked']} against {info['version']}. " + info["method"], "",
           f"**{info['headline']}**", "", info["finding"], "",
           "| | Rows |", "|---|---|"]
    for e in ("ours", "even", "mixed", "theirs", "unknown"):
        out.append(f"| {KM_EDGE[e]} | {n[e]} |")
    unseen = [f for f in features if f["id"] not in {r["key"] for r in km}]
    if unseen:
        out += ["", f"{len(unseen)} features are not compared yet: "
                + ", ".join(f["id"] for f in unseen) + "."]

    def table(title, edge, extra=None):
        sel = [r for r in rows if r["edge"] == edge and (extra is None or extra(r))]
        if not sel:
            return
        out.extend(["", f"## {title}", "", "| Feature | Ours | KMReader | Take | Notes |", "|---|---|---|---|---|"])
        for r in sel:
            ours = KM_OURS.get(r["ours"], r["ours"]) + (f" ({r['ours_platforms']})" if r["ours_platforms"] and r["ours"] in ("Y", "P") else "")
            k = KM_VALUES[r["kmreader"]] + (" (Apple TV: " + KM_VALUES[r["kmr_tvos"]].lower() + ")" if r["kmr_tvos"] not in ("-",) and r["kmreader"] in ("Y", "P") else "")
            out.append(f"| {r['feature']} | {ours} | {k} | {KM_TAKE[r['take']]} | {r['notes'].replace('|', '/')} |")

    table("Where they lead", "theirs")
    table("Where each is ahead of the other", "mixed")
    table("Where we lead (they state no, or less)", "ours")
    table("Even", "even")
    out += ["", "## Not stated", "",
            "KMReader's listing, README and user guide do not say either way for "
            f"{n['unknown']} rows. They are not counted as \"no\"; see the CSV for the list.", ""]
    return "\n".join(out)


def write_km_html(path, features, km, info):
    template = (DIR / "kmreader-template.html").read_text(encoding="utf-8")
    data = {"rows": km_table(features, km), "info": info, "edge": KM_EDGE, "values": KM_VALUES,
            "take": KM_TAKE, "oursValues": KM_OURS}
    blob = json.dumps(data, ensure_ascii=False).replace("</", "<\\/")
    Path(path).write_text(template.replace("/*__DATA__*/null", blob), encoding="utf-8")


def check_pr(base):
    """A PR that touches app code updates features.csv or says it changes no feature."""
    try:
        names = subprocess.run(["git", "diff", "--name-only", f"{base}...HEAD"], cwd=ROOT,
                               capture_output=True, text=True, check=True).stdout.split()
    except subprocess.CalledProcessError:
        try:
            names = subprocess.run(["git", "diff", "--name-only", base, "HEAD"], cwd=ROOT,
                                   capture_output=True, text=True, check=True).stdout.split()
        except subprocess.CalledProcessError as e:
            # Fail, don't skip: skipping also dropped the rule against
            # committing FEATURES.md/KMREADER.md (audit 2026-12-06).
            return [f"can't diff against {base} ({e.stderr.strip()}), so the PR rules can't be checked.\n"
                    "  The checkout needs the base commit (fetch-depth: 0); re-run once it's there."]
    errors = []
    generated = [n for n in names if n in GENERATED]
    if generated:
        errors.append(
            "This PR changes " + " and ".join(generated) + ", which main regenerates after each\n"
            "  merge (so feature PRs don't conflict over it). Put main's copy back and push:\n"
            "    git fetch origin main && git checkout origin/main -- " + " ".join(generated) + "\n"
            "  Your feature rows live in docs/features/*.csv; those stay in the PR.")
    code = [n for n in names if APP_CODE.match(n)]
    if not code or "docs/features/features.csv" in names:
        return errors
    body = os.environ.get("PR_BODY", "")
    if re.search(r"^\s*Features:\s*none\s*$", body, re.I | re.M):
        return errors
    return errors + [
        "This PR changes app code but not docs/features/features.csv.\n"
        "  If it adds, changes or removes a feature: update the row (see docs/FEATURES.md,\n"
        "  'Keeping this current'); main regenerates docs/FEATURES.md after merge.\n"
        "  If it changes no feature: write 'Features: none' on its own line in the PR description\n"
        "  (then re-run the check). Changed code: " + ", ".join(code[:5]) + (" ..." if len(code) > 5 else "")
    ]


# ---------------------------------------------------------------- exports

def flat_rows(features, apps, matrix):
    keys = [a["key"] for a in apps]
    names = {a["key"]: a["name"] for a in apps}
    head = ["section", "id", "category", "feature", "apple_tv", "iphone", "ipad", "status", "refs",
            "app_store", "notes"]
    rows = [head]
    for f in features:
        rows.append(["feature", f["id"], f["category"], f["feature"], PLATFORM_VALUES[f["tvos"]],
                     PLATFORM_VALUES[f["iphone"]], PLATFORM_VALUES[f["ipad"]], STATUS[f["status"]],
                     f["refs"], f["store"], f["notes"]])
    rows.append([])
    rows.append(["section", "key", "group", "comparison"] + [names[k] for k in keys])
    for m in matrix:
        rows.append(["compare", m["key"], m["group"], m["label"]] +
                    [MATRIX_VALUES[m[k]] for k in keys])
    return rows


def write_xlsx(path, features, apps, matrix, recent):
    from openpyxl import Workbook
    from openpyxl.styles import Alignment, Font, PatternFill
    from openpyxl.utils import get_column_letter

    wb = Workbook()
    bold = Font(bold=True)
    head_fill = PatternFill("solid", fgColor="DDE3EA")
    fills = {"Yes": "D7F0DC", "No": "F6D8D8", "Partly": "FFF1C7", "Paid tier": "E6DDF6",
             "Via OPDS": "FFF1C7", "Built, off until paid membership": "E6DDF6"}

    def sheet(ws, rows, widths):
        for r in rows:
            ws.append(r)
        for c in ws[1]:
            c.font = bold
            c.fill = head_fill
        ws.freeze_panes = "B2"
        ws.auto_filter.ref = ws.dimensions
        for i, wdt in enumerate(widths, start=1):
            ws.column_dimensions[get_column_letter(i)].width = wdt
        for row in ws.iter_rows(min_row=2):
            for c in row:
                c.alignment = Alignment(wrap_text=True, vertical="top")
                if isinstance(c.value, str) and c.value in fills:
                    c.fill = PatternFill("solid", fgColor=fills[c.value])

    ws = wb.active
    ws.title = "Features"
    sheet(ws, [["Category", "Feature", "Apple TV", "iPhone", "iPad", "Status", "PRs", "App Store", "Notes", "ID"]] +
          [[f["category"], f["feature"], PLATFORM_VALUES[f["tvos"]], PLATFORM_VALUES[f["iphone"]],
            PLATFORM_VALUES[f["ipad"]], STATUS[f["status"]], f["refs"], f["store"], f["notes"], f["id"]]
           for f in features], [26, 60, 10, 10, 10, 22, 14, 10, 50, 16])
    keys = [a["key"] for a in apps]
    names = {a["key"]: ("This app" if a["key"] == "ours" else a["name"].split(":")[0].split(" - ")[0]) for a in apps}
    ws = wb.create_sheet("Comparison")
    sheet(ws, [["Group", "Feature"] + [names[k] for k in keys]] +
          [[m["group"], m["label"]] + [MATRIX_VALUES[m[k]] for k in keys] for m in matrix],
          [14, 44] + [13] * len(keys))
    ws = wb.create_sheet("Apps")
    cols = list(apps[0].keys())
    sheet(ws, [cols] + [[a[c] for c in cols] for a in apps], [12, 30, 22, 30, 10, 12, 12, 30, 12, 44, 12, 60])
    ws = wb.create_sheet("Recent listings")
    cols = list(recent[0].keys())
    sheet(ws, [cols] + [[r[c] for c in cols] for r in recent], [34, 26, 12, 12, 10, 8, 34, 30, 9, 44])
    wb.save(path)


def write_html(path, features, apps, matrix, recent, intro):
    template = (DIR / "page-template.html").read_text(encoding="utf-8")
    data = {
        "features": features,
        "apps": apps,
        "matrix": matrix,
        "recent": recent,
        "intro": intro.replace(CREDITS_MARK, "").strip(),
        "status": STATUS,
        "platform": PLATFORM_VALUES,
        "matrixValues": MATRIX_VALUES,
        "summary": json.loads((DIR / "summary.json").read_text(encoding="utf-8")),
    }
    blob = json.dumps(data, ensure_ascii=False).replace("</", "<\\/")
    Path(path).write_text(template.replace("/*__DATA__*/null", blob), encoding="utf-8")


def main(argv):
    features, apps, matrix, recent, intro = load()
    km = read_csv("kmreader.csv")
    km_info = json.loads((DIR / "kmreader.json").read_text(encoding="utf-8"))
    if "--render" in argv:
        for path, text in ((FEATURES_MD, render_md(features, apps, matrix, intro)),
                           (KMREADER_MD, render_km_md(features, km, km_info))):
            path.write_text(text, encoding="utf-8")
            print(f"wrote {path.relative_to(ROOT)}")
    if "--write" in argv and "--check" not in argv:
        errors = check(features, apps, matrix, recent) + check_km(features, km)
        if errors:
            print("features check failed:")
            for e in errors:
                print("  - " + e)
            return 1
        print(f"features: {len(features)} features, CSVs OK. Nothing to commit besides the CSVs:\n"
              "  docs/FEATURES.md and docs/KMREADER.md are regenerated on main after merge.")
    if "--check" in argv:
        errors = check(features, apps, matrix, recent) + check_km(features, km)
        base = os.environ.get("FEATURES_DIFF_BASE")
        if base:
            errors += check_pr(base)
        if errors:
            print("features check failed:")
            for e in errors:
                print("  - " + e)
            return 1
        print(f"features: {len(features)} features, {len(matrix)} comparison rows, OK")
    for flag, fn in (("--kmreader-html", lambda p: write_km_html(p, features, km, km_info)),
                     ("--html", lambda p: write_html(p, features, apps, matrix, recent, intro)),
                     ("--xlsx", lambda p: write_xlsx(p, features, apps, matrix, recent)),
                     ("--csv", lambda p: csv.writer(open(p, "w", newline="", encoding="utf-8"))
                      .writerows(flat_rows(features, apps, matrix)))):
        if flag in argv:
            out = argv[argv.index(flag) + 1]
            fn(out)
            print(f"wrote {out}")
    if not any(a in argv for a in ("--write", "--render", "--check", "--html", "--kmreader-html", "--xlsx", "--csv")):
        print(__doc__)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
