#!/usr/bin/env python3
"""Writes learner-index.json: every Look Up pack in a folder of manifests
(name, languages, licence, credit line, and the pack's own signed manifest
with its size), so the app reads one file instead of one manifest per pack
(docs/LOOKUP.md, "One index of every pack").

The publish workflow runs it on the manifests of learner-dict-latest with the
new build's over them: a month without KRDict keeps the published Korean files,
and they stay in the index.

    python3 index.py <folder with learner-*.json>
"""
import glob
import json
import os
import re
import sys

# Must equal LookupPackIndex.version in MangaCore.
INDEX_SCHEMA = "i1"
INDEX_NAME = "learner-index.json"

JMDICT = ("CC BY-SA 4.0", "JMdict © Electronic Dictionary Research and Development Group")
KRDICT = ("CC BY-SA 2.0 KR", "한국어기초사전 (Basic Korean Dictionary) © National Institute of Korean Language")
WIKTIONARY = ("CC BY-SA 4.0", "Chinese Wiktionary (維基詞典) contributors, extracted by Kaikki.org (wiktextract)")
# File code: (language code the app uses, English name).
LANGS = {
    "ara": ("ar", "Arabic"), "dut": ("nl", "Dutch"), "eng": ("en", "English"), "fre": ("fr", "French"),
    "ger": ("de", "German"), "hun": ("hu", "Hungarian"), "ind": ("id", "Indonesian"), "jpn": ("ja", "Japanese"),
    "kor": ("ko", "Korean"), "mon": ("mn", "Mongolian"), "rus": ("ru", "Russian"), "slv": ("sl", "Slovenian"),
    "spa": ("es", "Spanish"), "swe": ("sv", "Swedish"), "tha": ("th", "Thai"), "vie": ("vi", "Vietnamese"),
    "zho": ("zh", "Chinese"),
}
# Meanings of Japanese words that come from KRDict, not JMdict.
FROM_KRDICT = {"kor", "vie", "tha", "ind", "mon", "ara"}


def describe(stem):
    """(name, languages, (licence, credit)) of a pack; the first language is the one being read."""
    if stem == "learner-dict":
        return "Japanese dictionary", ["ja", "en"], ("CC BY-SA 4.0", (
            "JMdict and KANJIDIC2 © Electronic Dictionary Research and Development Group; pitch accents from Kanjium "
            "by Uros O.; unofficial JLPT levels from Jonathan Waller's JLPT Resources via stephenmk"))
    if stem == "learner-strokes":
        return "Stroke order", ["ja"], ("CC BY-SA 3.0", "KanjiVG © Ulrich Apel")
    if stem == "learner-ko":
        return "Korean dictionary", ["ko"], KRDICT
    kind, code = re.fullmatch(r"learner-(gloss|ko)-(\w+)", stem).groups()
    language, name = LANGS[code]
    if kind == "ko":
        return "%s meanings of Korean words" % name, ["ko", language], KRDICT
    via = " (via Korean)" if code in FROM_KRDICT - {"kor"} else ""
    credit = KRDICT if code in FROM_KRDICT else WIKTIONARY if code == "zho" else JMDICT
    return "%s meanings%s" % (name, via), ["ja", language], credit


def main(folder):
    packs = []
    for path in sorted(glob.glob(os.path.join(folder, "learner-*.json"))):
        if os.path.basename(path) == INDEX_NAME:
            continue
        # A pack this table doesn't know stops the build: none goes out without its credit.
        name, languages, (licence, credit) = describe(os.path.basename(path)[:-len(".json")])
        with open(path, encoding="utf-8") as f:
            packs.append({"name": name, "languages": languages, "licence": licence, "credit": credit,
                          "manifest": json.load(f)})
    if not packs:
        sys.exit("no manifests in " + folder)
    with open(os.path.join(folder, INDEX_NAME), "w", encoding="utf-8") as f:
        json.dump({"schema": INDEX_SCHEMA, "packs": packs}, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print("indexed %d packs" % len(packs))


if __name__ == "__main__":
    main(sys.argv[1])
