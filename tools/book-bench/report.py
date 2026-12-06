#!/usr/bin/env python3
"""Turns the benchmark's result files into Markdown tables.

    python3 tools/book-bench/report.py <results folder> [--json]

The folder holds one sub-folder per device (`run.sh sim ... <label>`), each
with `<engine>-<round>.json` files and, for WebKit, the web content
process's peak size in `webkit-<round>.webcontent-kb`. A number in the
table is the median of the rounds. `--self-test` checks the arithmetic.
"""
import glob
import json
import os
import statistics
import sys

ENGINES = ["native", "textkit2", "webkit"]
TITLES = {"native": "Today's drawn page", "textkit2": "Real text (TextKit 2)", "webkit": "WebKit"}


def median(values):
    values = [v for v in values if v is not None]
    return statistics.median(values) if values else None


def pick(book, path):
    value = book
    for key in path:
        if not isinstance(value, dict) or value.get(key) is None:
            return None
        value = value[key]
    return value


METRICS = [
    ("Open the book (ms)", ("first", "total")),
    ("Open a long chapter (ms)", ("largest", "total")),
    ("Page turn, typical (ms)", ("turn", "median")),
    ("Page turn, slowest 5% (ms)", ("turn", "p95")),
    ("Text size change (ms)", ("relayout",)),
    ("App memory added (MB)", None),
]


def load(folder):
    """{device: {engine: {"reports": [...], "web_mb": median or None}}}"""
    devices = {}
    for device in sorted(os.listdir(folder)):
        path = os.path.join(folder, device)
        if not os.path.isdir(path):
            continue
        engines = {}
        for engine in ENGINES:
            reports = []
            for name in sorted(glob.glob(os.path.join(path, f"{engine}-*.json"))):
                with open(name) as handle:
                    reports.append(json.load(handle))
            if not reports:
                continue
            web = []
            for name in glob.glob(os.path.join(path, f"{engine}-*.webcontent-kb")):
                with open(name) as handle:
                    text = handle.read().strip()
                if text.isdigit() and int(text) > 0:
                    web.append(int(text) / 1024)
            engines[engine] = {"reports": reports, "web_mb": median(web)}
        if engines:
            devices[device] = engines
    return devices


def summarize(engines):
    """{book: {metric title: {engine: value}}}, plus pages and sizes."""
    books = {}
    for engine, data in engines.items():
        for report in data["reports"]:
            for book in report["books"]:
                entry = books.setdefault(book["name"], {"metrics": {}, "info": {}, "errors": {}})
                if book.get("error"):
                    entry["errors"][engine] = book["error"]
                for title, path in METRICS:
                    if path is None:
                        value = book["memoryPeakMB"] - book["memoryBeforeMB"]
                    else:
                        value = pick(book, path)
                    entry["metrics"].setdefault(title, {}).setdefault(engine, []).append(value)
                pages = pick(book, ("largest", "pages"))
                if pages is not None:
                    entry["info"].setdefault("pages", {})[engine] = pages
                size = pick(book, ("largest", "bytes"))
                if size:
                    entry["info"]["bytes"] = size
    for entry in books.values():
        for title, by_engine in entry["metrics"].items():
            entry["metrics"][title] = {engine: median(values) for engine, values in by_engine.items()}
    return books


def fmt(value):
    if value is None:
        return "n/a"
    return f"{value:.0f}" if value >= 10 else f"{value:.1f}"


def render(devices):
    out = []
    for device, engines in devices.items():
        first = next(iter(engines.values()))["reports"][0]
        where = "simulator" if first.get("simulator") else "device"
        out.append(f"## {device}: {first['device']}, {first['system']}, {first['screen']} "
                   f"({where}, {first['configuration']}, {first.get('commit') or 'no commit stamp'})")
        out.append("")
        present = [e for e in ENGINES if e in engines]
        for name, entry in summarize(engines).items():
            size = entry["info"].get("bytes")
            pages = entry["info"].get("pages", {})
            detail = f"long chapter {size // 1024} KB" if size else ""
            if pages:
                detail += ", pages: " + ", ".join(f"{TITLES[e]} {pages[e]}" for e in present if e in pages)
            out.append(f"### {name}" + (f" ({detail})" if detail else ""))
            out.append("")
            out.append("| | " + " | ".join(TITLES[e] for e in present) + " |")
            out.append("|---|" + "---:|" * len(present))
            for title, _ in METRICS:
                values = entry["metrics"].get(title, {})
                out.append(f"| {title} | " + " | ".join(fmt(values.get(e)) for e in present) + " |")
            for engine, error in entry["errors"].items():
                out.append("")
                out.append(f"{TITLES[engine]} failed: {error}")
            out.append("")
        web = engines.get("webkit", {}).get("web_mb")
        if web:
            out.append(f"WebKit's page runs in a separate web content process that isn't in "
                       f"\"App memory added\": it peaked at about {web:.0f} MB.")
            out.append("")
    return "\n".join(out)


def self_test():
    assert median([3, 1, 2]) == 2 and median([None]) is None
    book = {"name": "b", "memoryBeforeMB": 10, "memoryPeakMB": 14.5, "first": {"total": 20.0},
            "largest": {"total": 120.0, "pages": 30, "bytes": 204800}, "turn": {"median": 17.0, "p95": 33.0},
            "relayout": 60.0}
    report = {"device": "iPhone", "system": "iOS 27.2", "screen": "402x874 @3x", "simulator": True,
              "configuration": "Release", "commit": "abc1234", "books": [book]}
    slow = json.loads(json.dumps(report))
    slow["books"][0]["first"]["total"] = 40.0
    devices = {"iphone": {"native": {"reports": [report, slow, report], "web_mb": None}}}
    summary = summarize(devices["iphone"])
    assert summary["b"]["metrics"]["Open the book (ms)"]["native"] == 20.0
    assert summary["b"]["metrics"]["App memory added (MB)"]["native"] == 4.5
    text = render(devices)
    assert "| Open a long chapter (ms) | 120 |" in text and "long chapter 200 KB" in text, text
    print("report.py self-test passed")


def main():
    if "--self-test" in sys.argv:
        return self_test()
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        sys.exit(__doc__)
    devices = load(args[0])
    if "--json" in sys.argv:
        print(json.dumps({d: summarize(e) for d, e in devices.items()}, indent=2))
    else:
        print(render(devices))


if __name__ == "__main__":
    main()
