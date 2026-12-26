#!/usr/bin/env python3
"""Builds the Look Up dictionary (docs/LOOKUP.md).

Input: jmdict-simplified JSON (JMdict English and KANJIDIC2), Kanjium pitch
accents and the JLPT word lists. Output: one SQLite file in the schema that
MangaCore's LookupDictionary reads, its gzip, a manifest and a NOTICE.

  build.py --jmdict jmdict-eng.json --kanjidic kanjidic2-en.json \
           --pitch accents.txt --jlpt jlpt-dir --out out-dir [--version 20261129] \
           [--jmdict-all jmdict-all.json --gloss-langs ger,fre,...]

With --jmdict-all, each language in --gloss-langs also gets a small
meanings file of its own (learner-gloss-<code>.sqlite.gz and its manifest
learner-gloss-<code>.json): optional downloads in the app.

With --kanjivg (default: kanjivg.xml next to --jmdict, when it is there),
KanjiVG's stroke order becomes learner-strokes.sqlite.gz and its manifest
learner-strokes.json: the drawings on the kanji page, downloaded the first
time one opens. That file is KanjiVG's licence, CC BY-SA 3.0.

The database is a derived work of the sources and is licensed CC BY-SA 4.0
(NOTICE.md next to this script). Only the Python standard library is used.
"""
import argparse
import datetime
import gzip
import hashlib
import json
import os
import re
import shutil
import sqlite3
import sys

# Must equal LookupDictionarySchema.version in MangaCore. Bump both when the
# tables or the JSON rows change shape.
SCHEMA = "1"
# Must equal LookupGlossSchema.version in MangaCore.
GLOSS_SCHEMA = "g1"
GLOSS_CREATE = """
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE gloss(entry INTEGER PRIMARY KEY, json TEXT NOT NULL);
"""
# JMdict's meaning languages other than English.
GLOSS_LANGS = ("dut", "fre", "ger", "hun", "rus", "slv", "spa", "swe")

CREATE = """
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE entry(id INTEGER PRIMARY KEY, common INTEGER NOT NULL, json TEXT NOT NULL);
CREATE TABLE form(text TEXT NOT NULL, entry INTEGER NOT NULL, kana INTEGER NOT NULL,
                  common INTEGER NOT NULL, tags TEXT NOT NULL,
                  PRIMARY KEY(text, entry, kana)) WITHOUT ROWID;
CREATE TABLE kanji(literal TEXT PRIMARY KEY, json TEXT NOT NULL) WITHOUT ROWID;
CREATE TABLE pitch(text TEXT NOT NULL, reading TEXT NOT NULL, accents TEXT NOT NULL,
                   PRIMARY KEY(text, reading)) WITHOUT ROWID;
CREATE TABLE jlpt(entry INTEGER PRIMARY KEY, level INTEGER NOT NULL);
"""

# Must equal LookupStrokeSchema.version in MangaCore.
STROKE_SCHEMA = "k1"
STROKE_CREATE = """
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE stroke(literal TEXT PRIMARY KEY, json TEXT NOT NULL) WITHOUT ROWID;
"""
STROKE_FILE_NAME = "learner-strokes.sqlite"
STROKE_MANIFEST_NAME = "learner-strokes.json"

FILE_NAME = "learner-dict.sqlite"
MANIFEST_NAME = "learner-dict.json"


def dumps(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def form(raw, kana):
    """One written form or reading, in the short keys LookupForm decodes."""
    out = {"t": raw["text"], "c": bool(raw.get("common"))}
    if raw.get("tags"):
        out["g"] = raw["tags"]
    applies = raw.get("appliesToKanji") or []
    if kana and applies and applies != ["*"]:
        out["a"] = applies
    return out


def sense(raw):
    out = {"p": raw.get("partOfSpeech") or [], "g": [g["text"] for g in raw.get("gloss") or []]}
    for key, source in (("m", "misc"), ("f", "field"), ("i", "info")):
        if raw.get(source):
            out[key] = raw[source]
    return out


def add_jmdict(db, path):
    with open(path, encoding="utf-8") as f:
        root = json.load(f)
    entries = forms = 0
    for word in root["words"]:
        entry_id = int(word["id"])
        kanji = [form(k, False) for k in word.get("kanji") or []]
        kana = [form(k, True) for k in word.get("kana") or []]
        senses = [sense(s) for s in word.get("sense") or []]
        if not senses or not (kanji or kana):
            continue
        common = any(x["c"] for x in kanji + kana)
        db.execute("INSERT INTO entry VALUES (?,?,?)",
                   (entry_id, int(common), dumps({"id": entry_id, "k": kanji, "r": kana, "s": senses})))
        for is_kana, items in ((0, kanji), (1, kana)):
            for item in items:
                db.execute("INSERT OR IGNORE INTO form VALUES (?,?,?,?,?)",
                           (item["t"], entry_id, is_kana, int(item["c"]), " ".join(item.get("g", []))))
                forms += 1
        entries += 1
    version = "%s dictDate %s" % (root.get("version", ""), root.get("dictDate", ""))
    return entries, forms, version


def add_kanjidic(db, path):
    with open(path, encoding="utf-8") as f:
        root = json.load(f)
    count = 0
    for character in root["characters"]:
        misc = character.get("misc") or {}
        meanings, on, kun = [], [], []
        for group in (character.get("readingMeaning") or {}).get("groups") or []:
            for reading in group.get("readings") or []:
                if reading.get("type") == "ja_on":
                    on.append(reading["value"])
                elif reading.get("type") == "ja_kun":
                    kun.append(reading["value"])
            meanings += [m["value"] for m in group.get("meanings") or [] if m.get("lang") == "en"]
        info = {"literal": character["literal"], "meanings": meanings, "on": on, "kun": kun}
        if misc.get("grade") is not None:
            info["grade"] = misc["grade"]
        if misc.get("strokeCounts"):
            info["strokes"] = misc["strokeCounts"][0]
        db.execute("INSERT OR IGNORE INTO kanji VALUES (?,?)", (info["literal"], dumps(info)))
        count += 1
    return count


def add_pitch(db, path):
    """Kanjium accents.txt: word, reading, downstep positions ("(名)2,(副)0" keeps only the numbers)."""
    count = 0
    with open(path, encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 3:
                continue
            numbers = []
            for piece in parts[2].split(","):
                digits = "".join(ch for ch in piece if ch.isdigit())
                if digits:
                    numbers.append(digits)
            if not numbers:
                continue
            reading = parts[1] or parts[0]
            db.execute("INSERT OR IGNORE INTO pitch VALUES (?,?,?)", (parts[0], reading, ",".join(numbers)))
            count += 1
    return count


def add_jlpt(db, directory):
    """n1.csv … n5.csv keyed by JMdict id. Easiest first: a word on two lists keeps the easier level."""
    count = 0
    for level in (5, 4, 3, 2, 1):
        path = os.path.join(directory, "n%d.csv" % level)
        if not os.path.exists(path):
            continue
        with open(path, encoding="utf-8") as f:
            next(f, None)
            for line in f:
                first = line.split(",", 1)[0].strip()
                if first.isdigit():
                    db.execute("INSERT OR IGNORE INTO jlpt VALUES (?,?)", (int(first), level))
                    count += 1
    return count


def gloss_senses(word, lang):
    """The entry's senses in one language, in the short keys LookupSense decodes.

    JMdict gives non-English meanings senses of their own, usually without
    parts of speech. A sense without them borrows the English senses' when
    those all agree; otherwise it has none (the app shows no label).
    """
    senses = word.get("sense") or []
    english_pos = [tuple(s.get("partOfSpeech") or []) for s in senses
                   if any(g.get("lang", "eng") == "eng" for g in s.get("gloss") or [])]
    shared_pos = list(english_pos[0]) if english_pos and all(p == english_pos[0] for p in english_pos) else []
    out = []
    for raw in senses:
        glosses = [g["text"] for g in raw.get("gloss") or [] if g.get("lang", "eng") == lang]
        if not glosses:
            continue
        item = {"p": raw.get("partOfSpeech") or shared_pos, "g": glosses}
        for key, source in (("m", "misc"), ("f", "field")):
            if raw.get(source):
                item[key] = raw[source]
        out.append(item)
    return out


def build_glosses(args, version):
    """One meanings file per language from jmdict-all (all languages in one JSON)."""
    with open(args.jmdict_all, encoding="utf-8") as f:
        words = json.load(f)["words"]
    manifests = []
    for lang in [code.strip() for code in args.gloss_langs.split(",") if code.strip()]:
        name = "learner-gloss-%s.sqlite" % lang
        database = os.path.join(args.out, name)
        if os.path.exists(database):
            os.remove(database)
        db = sqlite3.connect(database)
        db.executescript("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF;" + GLOSS_CREATE)
        count = 0
        for word in words:
            senses = gloss_senses(word, lang)
            if senses:
                db.execute("INSERT OR REPLACE INTO gloss VALUES (?,?)", (int(word["id"]), dumps(senses)))
                count += 1
        db.executemany("INSERT INTO meta VALUES (?,?)", {
            "schema": GLOSS_SCHEMA, "lang": lang, "built": version, "entries": str(count),
            "licence": "CC BY-SA 4.0. JMdict © Electronic Dictionary Research and Development Group "
                       "(https://www.edrdg.org/edrdg/licence.html).",
        }.items())
        db.commit()
        db.execute("VACUUM")
        db.close()
        if count < max(1, args.min_gloss_entries):
            print("skipped %s: only %d entries" % (lang, count))
            os.remove(database)
            continue
        manifest = compress(database, version, GLOSS_SCHEMA, count)
        with open(os.path.join(args.out, "learner-gloss-%s.json" % lang), "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)
            f.write("\n")
        print("built %s meanings: %d entries, %.1f MB (%.1f MB gzip)" % (
            lang, count, manifest["bytes"] / 1e6, manifest["compressedBytes"] / 1e6))
        manifests.append(manifest)
    return manifests


KANJI_RE = re.compile(r'<kanji\s+id="kvg:kanji_([0-9a-f]+)"\s*>(.*?)</kanji>', re.S)
PATH_RE = re.compile(r"<path\b[^>]*>")
STROKE_ID_RE = re.compile(r'\bid="kvg:[0-9a-f]+-s(\d+)"')
D_RE = re.compile(r'\bd="([^"]+)"')


def kanjivg_strokes(path):
    """(character, [path data in writing order]) for each character of KanjiVG's
    combined kanjivg-*.xml. Variant drawings (ids with a suffix such as
    "-Kaisho") are left out: their pattern doesn't match."""
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf-8") as f:
        text = f.read()
    for match in KANJI_RE.finditer(text):
        strokes = []
        for tag in PATH_RE.findall(match.group(2)):
            number, data = STROKE_ID_RE.search(tag), D_RE.search(tag)
            if number and data:
                strokes.append((int(number.group(1)), " ".join(data.group(1).split())))
        if strokes:
            strokes.sort(key=lambda item: item[0])
            yield chr(int(match.group(1), 16)), [data for _, data in strokes]


def build_strokes(args, version):
    """KanjiVG's stroke order as its own file (learner-strokes.sqlite.gz)."""
    database = os.path.join(args.out, STROKE_FILE_NAME)
    if os.path.exists(database):
        os.remove(database)
    db = sqlite3.connect(database)
    db.executescript("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF;" + STROKE_CREATE)
    count = 0
    for literal, strokes in kanjivg_strokes(args.kanjivg):
        db.execute("INSERT OR REPLACE INTO stroke VALUES (?,?)", (literal, dumps(strokes)))
        count += 1
    db.executemany("INSERT INTO meta VALUES (?,?)", {
        "schema": STROKE_SCHEMA, "built": version, "entries": str(count),
        "licence": "CC BY-SA 3.0. KanjiVG © Ulrich Apel (https://kanjivg.tagaini.net).",
    }.items())
    db.commit()
    db.execute("VACUUM")
    db.close()
    if count < args.min_stroke_entries:
        sys.exit("error: only %d KanjiVG characters (expected at least %d); not publishing" % (count, args.min_stroke_entries))
    manifest = compress(database, version, STROKE_SCHEMA, count)
    with open(os.path.join(args.out, STROKE_MANIFEST_NAME), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print("built stroke order: %d characters, %.1f MB (%.1f MB gzip)" % (
        count, manifest["bytes"] / 1e6, manifest["compressedBytes"] / 1e6))
    return manifest


def compress(database, version, schema, entries):
    """Gzips a database next to itself and returns its manifest."""
    compressed = database + ".gz"
    # No file name and no time in the header: the same input gives the same bytes.
    with open(database, "rb") as source, open(compressed, "wb") as raw:
        with gzip.GzipFile(filename="", mode="wb", fileobj=raw, compresslevel=9, mtime=0) as target:
            shutil.copyfileobj(source, target, 1 << 20)
    return {
        "schema": schema,
        "version": version,
        "file": os.path.basename(compressed),
        "compressedBytes": os.path.getsize(compressed),
        "bytes": os.path.getsize(database),
        "sha256": sha256(database),
        "entries": entries,
    }


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def build(args):
    os.makedirs(args.out, exist_ok=True)
    database = os.path.join(args.out, FILE_NAME)
    if os.path.exists(database):
        os.remove(database)
    version = args.version or datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d")

    db = sqlite3.connect(database)
    db.executescript("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF; PRAGMA page_size = 4096;" + CREATE)
    entries, forms, jmdict_version = add_jmdict(db, args.jmdict)
    kanji = add_kanjidic(db, args.kanjidic) if args.kanjidic else 0
    pitch = add_pitch(db, args.pitch) if args.pitch else 0
    jlpt = add_jlpt(db, args.jlpt) if args.jlpt else 0
    meta = {
        "schema": SCHEMA,
        "built": version,
        "entries": str(entries),
        "jmdict.version": jmdict_version,
        "licence": "CC BY-SA 4.0. JMdict and KANJIDIC2 © Electronic Dictionary Research and Development Group "
                   "(https://www.edrdg.org/edrdg/licence.html); pitch accents from Kanjium by Uros O.; "
                   "JLPT levels from Jonathan Waller's JLPT Resources via stephenmk/yomitan-jlpt-vocab (unofficial).",
    }
    db.executemany("INSERT INTO meta VALUES (?,?)", meta.items())
    db.commit()
    db.execute("VACUUM")
    db.close()

    manifest = compress(database, version, SCHEMA, entries)
    with open(os.path.join(args.out, MANIFEST_NAME), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    notice = os.path.join(os.path.dirname(os.path.abspath(__file__)), "NOTICE.md")
    shutil.copyfile(notice, os.path.join(args.out, "NOTICE.md"))
    print("built %s: %d entries, %d forms, %d kanji, %d pitch rows, %d JLPT rows, %.1f MB (%.1f MB gzip)" % (
        version, entries, forms, kanji, pitch, jlpt, manifest["bytes"] / 1e6, manifest["compressedBytes"] / 1e6))
    if entries < args.min_entries:
        sys.exit("error: only %d entries (expected at least %d); not publishing" % (entries, args.min_entries))
    if args.jmdict_all:
        build_glosses(args, version)
    if args.kanjivg is None:
        nearby = os.path.join(os.path.dirname(os.path.abspath(args.jmdict)), "kanjivg.xml")
        args.kanjivg = nearby if os.path.exists(nearby) else ""
    if args.kanjivg:
        build_strokes(args, version)
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--jmdict", required=True, help="jmdict-eng-*.json from jmdict-simplified")
    parser.add_argument("--kanjidic", help="kanjidic2-en-*.json from jmdict-simplified")
    parser.add_argument("--pitch", help="Kanjium accents.txt")
    parser.add_argument("--jlpt", help="folder with n1.csv … n5.csv (yomitan-jlpt-vocab original_data)")
    parser.add_argument("--out", required=True, help="output folder")
    parser.add_argument("--version", help="YYYYMMDD (default: today, UTC)")
    parser.add_argument("--min-entries", type=int, default=0, help="fail below this many entries (the workflow uses 150000)")
    parser.add_argument("--jmdict-all", help="jmdict-all-*.json from jmdict-simplified (every language), for --gloss-langs")
    parser.add_argument("--gloss-langs", default=",".join(GLOSS_LANGS), help="JMdict codes to build meanings files for")
    parser.add_argument("--min-gloss-entries", type=int, default=0, help="leave out a language with fewer entries")
    parser.add_argument("--kanjivg", help="KanjiVG's combined kanjivg-*.xml (or .xml.gz); default: kanjivg.xml next to --jmdict, if any")
    parser.add_argument("--min-stroke-entries", type=int, default=0, help="fail below this many KanjiVG characters")
    build(parser.parse_args())


if __name__ == "__main__":
    main()
