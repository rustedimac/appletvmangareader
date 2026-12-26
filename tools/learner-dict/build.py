#!/usr/bin/env python3
"""Builds the Look Up dictionary (docs/LOOKUP.md).

Input: jmdict-simplified JSON (JMdict English and KANJIDIC2), Kanjium pitch
accents and the JLPT word lists. Output: one SQLite file in the schema that
MangaCore's LookupDictionary reads, its gzip, a manifest and a NOTICE.

  build.py --jmdict jmdict-eng.json --kanjidic kanjidic2-all.json \
           --pitch accents.txt --jlpt jlpt-dir --out out-dir [--version 20261129] \
           [--jmdict-all jmdict-all.json --gloss-langs ger,fre,...]

With --jmdict-all, each language in --gloss-langs also gets a small
meanings file of its own (learner-gloss-<code>.sqlite.gz and its manifest
learner-gloss-<code>.json): optional downloads in the app.

With --kanjivg (default: kanjivg.xml next to --jmdict, when it is there),
KanjiVG's stroke order becomes learner-strokes.sqlite.gz and its manifest
learner-strokes.json: the drawings on the kanji page, downloaded the first
time one opens. That file is KanjiVG's licence, CC BY-SA 3.0.

With --krdict (the Basic Korean Dictionary's JSON download, the zip or one
of its files), Korean meanings for Japanese words become
learner-gloss-kor.sqlite.gz and its manifest, in the same schema as the
JMdict languages: KRDict lists the Japanese equivalents (with readings) of
each Korean word, so read the other way round each JMdict entry gets the
Korean words that translate it, with KRDict's Korean explanation. That file
is KRDict's licence, CC BY-SA 2.0 KR.

With --zhwikt (Kaikki.org's JSONL of Chinese Wiktionary's Japanese entries,
one file or a folder of them), Chinese meanings for Japanese words become
learner-gloss-zho.sqlite.gz and its manifest (chinese.py). That file is
Wiktionary's licence, CC BY-SA 4.0.

The database is a derived work of the sources and is licensed CC BY-SA 4.0
(NOTICE.md next to this script). Only the Python standard library is used.
"""
import argparse
import datetime
import gzip
import hashlib
import html
import json
import os
import re
import shutil
import sqlite3
import sys
import zipfile

import chinese  # Chinese meanings from Chinese Wiktionary (chinese.py, next to this script)
import korean  # the Korean dictionary (korean.py, next to this script)

# Must equal LookupDictionarySchema.version in MangaCore. Bump both when the
# tables or the JSON rows change shape.
SCHEMA = "1"
# Must equal LookupGlossSchema.version in MangaCore.
GLOSS_SCHEMA = "g1"
GLOSS_CREATE = """
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE gloss(entry INTEGER PRIMARY KEY, json TEXT NOT NULL);
"""
# KANJIDIC2's kanji meaning languages besides English (kanjidic2-all); the
# app shows them on the kanji rows and page when they're the target language.
KANJI_LANGS = ("fr", "es", "pt")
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
        meanings, on, kun, other = [], [], [], {}
        for group in (character.get("readingMeaning") or {}).get("groups") or []:
            for reading in group.get("readings") or []:
                if reading.get("type") == "ja_on":
                    on.append(reading["value"])
                elif reading.get("type") == "ja_kun":
                    kun.append(reading["value"])
            for m in group.get("meanings") or []:
                lang = m.get("lang", "en")
                if lang == "en":
                    meanings.append(m["value"])
                elif lang in KANJI_LANGS:
                    other.setdefault(lang, []).append(m["value"])
        info = {"literal": character["literal"], "meanings": meanings, "on": on, "kun": kun}
        if other:
            info["m"] = other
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


# KRDict (한국어기초사전, National Institute of Korean Language): its JSON
# download is LMF, where "feat" and most lists are a single object when they
# hold one item.
KRDICT_LICENCE = ("CC BY-SA 2.0 KR. 한국어기초사전 (Basic Korean Dictionary) © National Institute of "
                  "Korean Language (https://krdict.korean.go.kr), matched to JMdict entries.")
KRDICT_LEVELS = {"초급": 0, "중급": 1, "고급": 2}
KRDICT_NONE = ("(", "（")
# A Japanese word keeps at most this many Korean words.
KRDICT_MAX_SENSES = 6


def as_list(value):
    if value is None:
        return []
    return value if isinstance(value, list) else [value]


def feats(node):
    """An LMF node's "feat" as {att: val}; the first value wins. A node that
    is a list (KRDict gives some words two Lemma objects) reads them in order."""
    out = {}
    for one in as_list(node):
        if not isinstance(one, dict):
            continue
        for item in as_list(one.get("feat")):
            if isinstance(item, dict) and "att" in item and item["att"] not in out:
                out[item["att"]] = html.unescape(str(item.get("val", ""))).strip()
    return out


def nodes(value):
    """The dict items of a value that is one LMF object or a list of them."""
    return [item for item in as_list(value) if isinstance(item, dict)]


def krdict_entries(path):
    """Every LexicalEntry of the download: the zip, a folder of its JSON files, or one JSON file."""
    def from_text(text):
        root = json.loads(text)
        return [entry for lexicon in nodes(root["LexicalResource"]["Lexicon"])
                for entry in nodes(lexicon.get("LexicalEntry"))]
    if os.path.isdir(path):
        for name in sorted(os.listdir(path)):
            if name.endswith(".json"):
                with open(os.path.join(path, name), encoding="utf-8") as f:
                    yield from from_text(f.read())
    elif zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as archive:
            for name in sorted(archive.namelist(), key=lambda n: [int(x) if x.isdigit() else x for x in re.split(r"(\d+)", n)]):
                if name.endswith(".json"):
                    yield from from_text(archive.read(name).decode("utf-8"))
    else:
        with open(path, encoding="utf-8") as f:
            yield from from_text(f.read())


# KRDict's equivalent languages (as it names them) → the codes its packs use.
KRDICT_LANGS = {
    "영어": "eng", "일본어": "jpn", "중국어": "zho", "프랑스어": "fre", "스페인어": "spa", "러시아어": "rus",
    "몽골어": "mon", "베트남어": "vie", "타이어": "tha", "인도네시아어": "ind", "아랍어": "ara",
}
# Languages JMdict has no meanings in that Japanese words get through
# KRDict: the Korean word's own equivalent in that language ("via Korean").
PIVOT_LANGS = ("vie", "tha", "ind", "mon", "ara")
KRDICT_PIVOT_LICENCE = ("CC BY-SA 2.0 KR. 한국어기초사전 (Basic Korean Dictionary) © National Institute of "
                        "Korean Language (https://krdict.korean.go.kr): the equivalents of the Korean word "
                        "matched to each JMdict entry (via Korean).")


KRDICT_TAG_RE = re.compile(r"<[^<>]{0,20}>")


def krdict_text(value):
    """KRDict text without its stray markup: "&apos;" → "'", "<BR/>" → " "."""
    return " ".join(html.unescape(KRDICT_TAG_RE.sub(" ", value or "")).split())


def parse_krdict(path):
    """KRDict's words (lexicalUnit 단어) as plain dicts: id, word, homonym,
    part of speech, level, origin, pronunciation, forms, and senses with
    their definition, examples and {language code: (lemma, definition)}."""
    out = []
    for raw in krdict_entries(path):
        info = feats(raw)
        word = feats(raw.get("Lemma")).get("writtenForm", "")
        if not word or info.get("lexicalUnit") not in (None, "", "단어"):
            continue
        pronunciation, forms = "", []
        for item in nodes(raw.get("WordForm")):
            form = feats(item)
            if form.get("type") == "발음" and not pronunciation:
                pronunciation = form.get("pronunciation", "")
            elif form.get("type") == "활용" and form.get("writtenForm"):
                forms.append(form["writtenForm"])
        senses = []
        for sense in nodes(raw.get("Sense")):
            equivalents = {}
            for equivalent in nodes(sense.get("Equivalent")):
                item = feats(equivalent)
                code = KRDICT_LANGS.get(item.get("language", ""))
                if code and code not in equivalents:
                    equivalents[code] = (krdict_text(item.get("lemma")), krdict_text(item.get("definition")))
            examples = []
            for example in nodes(sense.get("SenseExample")):
                item = feats(example)
                if item.get("type") in ("구", "문장") and item.get("example"):
                    examples.append(krdict_text(item["example"]))
            senses.append({"d": krdict_text(feats(sense).get("definition")), "x": examples, "eq": equivalents})
        try:
            homonym = int(info.get("homonym_number") or 0)
        except ValueError:
            homonym = 0
        key = str(raw.get("val", ""))
        out.append({
            "id": int(key) if key.isdigit() else len(out) + 1,
            "word": word, "homonym": homonym, "pos": info.get("partOfSpeech", ""),
            "level": KRDICT_LEVELS.get(info.get("vocabularyLevel", "")), "origin": info.get("origin", ""),
            "pronunciation": pronunciation, "forms": forms, "senses": senses,
        })
    return out


JA_ITEM_RE = re.compile(r"^(?P<kana>[^【】]*?)\s*(?:【(?P<kanji>[^】]*)】)?$")


def japanese_equivalents(text):
    """"たべる【食べる】。くう【食う・喰う】" → [(["たべる"], ["食べる"]), (["くう"], ["食う", "喰う"])].
    "(対訳語無し)" (no equivalent) gives nothing."""
    out = []
    if not text or text.startswith(KRDICT_NONE):
        return out
    for item in re.split(r"[。;；]", text):
        item = item.strip()
        match = JA_ITEM_RE.match(item) if item else None
        if not match:
            continue
        readings = [r.strip() for r in match.group("kana").split("・") if r.strip()]
        kanji = [k.strip() for k in (match.group("kanji") or "").split("・") if k.strip()]
        if readings or kanji:
            out.append((readings, kanji))
    return out


class JMdictForms:
    """Which JMdict entries a written form or reading belongs to."""

    def __init__(self, path):
        with open(path, encoding="utf-8") as f:
            words = json.load(f)["words"]
        self.kanji, self.kana, self.suru = {}, {}, set()
        for word in words:
            entry = int(word["id"])
            for k in word.get("kanji") or []:
                self.kanji.setdefault(k["text"], set()).add(entry)
            for k in word.get("kana") or []:
                self.kana.setdefault(k["text"], set()).add(entry)
            if any(p.startswith("vs") for s in word.get("sense") or [] for p in s.get("partOfSpeech") or []):
                self.suru.add(entry)

    def match(self, readings, kanji):
        """The entries a KRDict equivalent names. With kanji, an entry needs one
        of them, and one of the readings when it has any. When no entry has
        both, or there is only kana, the match must name one entry, else it is
        left out rather than guessed."""
        if kanji:
            found = set().union(*(self.kanji.get(k, set()) for k in kanji))
            if readings:
                by_reading = set().union(*(self.kana.get(r, set()) for r in readings))
                both = found & by_reading
                return both if both else (found if len(found) == 1 else set())
            return found
        found = set().union(*(self.kana.get(r, set()) for r in readings)) if readings else set()
        return found if len(found) == 1 else set()

    def entries(self, readings, kanji):
        found = self.match(readings, kanji)
        if found:
            return found
        # "ふくようする【服用する】": the する verb is the noun's entry (vs).
        if all(r.endswith("する") for r in readings) and all(k.endswith("する") for k in kanji):
            stems = self.match([r[:-2] for r in readings if len(r) > 2], [k[:-2] for k in kanji if len(k) > 2])
            return {e for e in stems if e in self.suru}
        # "しずかだ【静かだ】": な-adjectives are listed with だ.
        if all(r.endswith("だ") for r in readings) and all(k.endswith("だ") for k in kanji):
            return self.match([r[:-1] for r in readings if len(r) > 1], [k[:-1] for k in kanji if len(k) > 1])
        return set()


def krdict_matches(args, words):
    """JMdict entry → [(level, order, word index, sense index)]: each KRDict
    sense whose Japanese equivalent names that entry, easiest level first."""
    forms = JMdictForms(args.jmdict)
    found = {}
    order = 0
    for index, word in enumerate(words):
        level = 3 if word["level"] is None else word["level"]
        for sense_index, sense in enumerate(word["senses"]):
            lemma = sense["eq"].get("jpn", ("", ""))[0]
            for readings, kanji in japanese_equivalents(lemma):
                for entry in forms.entries(readings, kanji):
                    order += 1
                    found.setdefault(entry, []).append((level, order, index, sense_index))
    return found


def build_krdict(args, version, words, matches):
    """Korean meanings for JMdict entries, from KRDict's Japanese equivalents."""
    headwords = len(words)
    found = {entry: [(level, order, words[w]["word"], words[w]["senses"][s]["d"]) for level, order, w, s in rows]
             for entry, rows in matches.items()}
    name = "learner-gloss-kor.sqlite"
    database = os.path.join(args.out, name)
    if os.path.exists(database):
        os.remove(database)
    db = sqlite3.connect(database)
    db.executescript("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF;" + GLOSS_CREATE)
    for entry, rows in found.items():
        # One sense per Korean word, easiest level first; its explanations
        # (one per KRDict sense that named this entry) go under it.
        senses, by_word = [], {}
        for _, _, word, definition in sorted(rows):
            if word not in by_word:
                if len(senses) == KRDICT_MAX_SENSES:
                    continue
                by_word[word] = {"p": [], "g": [word]}
                senses.append(by_word[word])
            notes = by_word[word].setdefault("e", [])
            if definition and definition not in notes:
                notes.append(definition)
        for item in senses:
            if not item.get("e"):
                item.pop("e", None)
        db.execute("INSERT INTO gloss VALUES (?,?)", (entry, dumps(senses)))
    count = len(found)
    db.executemany("INSERT INTO meta VALUES (?,?)", {
        "schema": GLOSS_SCHEMA, "lang": "kor", "built": version, "entries": str(count),
        "source": "krdict", "licence": KRDICT_LICENCE,
    }.items())
    db.commit()
    db.execute("VACUUM")
    db.close()
    if count < args.min_krdict_entries:
        # A KRDict format change must not stop the Japanese build: skip Korean
        # this run, like a failed download, and keep last month's file.
        os.remove(database)
        print("::warning::only %d JMdict entries got Korean meanings from %d KRDict words (expected at least %d); "
              "Korean meanings not built this run" % (count, headwords, args.min_krdict_entries))
        return None
    manifest = compress(database, version, GLOSS_SCHEMA, count)
    with open(os.path.join(args.out, "learner-gloss-kor.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print("built kor meanings from KRDict: %d entries from %d Korean words, %.1f MB (%.1f MB gzip)" % (
        count, headwords, manifest["bytes"] / 1e6, manifest["compressedBytes"] / 1e6))
    return manifest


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


def build_pivot(args, version, words, matches):
    """Meanings in languages JMdict lacks, through Korean: for each KRDict
    sense matched to a JMdict entry, that sense's own equivalent in the
    language. Each sense keeps the Korean word ("v") so the card can say so."""
    manifests = []
    for lang in PIVOT_LANGS:
        name = "learner-gloss-%s.sqlite" % lang
        database = os.path.join(args.out, name)
        if os.path.exists(database):
            os.remove(database)
        db = sqlite3.connect(database)
        db.executescript("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF;" + GLOSS_CREATE)
        count = 0
        for entry, rows in matches.items():
            senses, seen = [], set()
            for _, _, w, s in sorted(rows):
                lemma, definition = words[w]["senses"][s]["eq"].get(lang, ("", ""))
                glosses = [g for g in korean.lemmas(lemma) if g not in seen]
                if not glosses:
                    continue
                seen.update(glosses)
                item = {"p": [], "g": glosses, "v": words[w]["word"]}
                if definition:
                    item["e"] = [definition]
                senses.append(item)
                if len(senses) == KRDICT_MAX_SENSES:
                    break
            if senses:
                db.execute("INSERT INTO gloss VALUES (?,?)", (entry, dumps(senses)))
                count += 1
        db.executemany("INSERT INTO meta VALUES (?,?)", {
            "schema": GLOSS_SCHEMA, "lang": lang, "built": version, "entries": str(count),
            "source": "krdict", "via": "kor", "licence": KRDICT_PIVOT_LICENCE,
        }.items())
        db.commit()
        db.execute("VACUUM")
        db.close()
        if count < args.min_krdict_entries:
            os.remove(database)
            print("::warning::only %d JMdict entries got %s meanings via Korean (expected at least %d); "
                  "not built this run" % (count, lang, args.min_krdict_entries))
            continue
        manifest = compress(database, version, GLOSS_SCHEMA, count)
        with open(os.path.join(args.out, "learner-gloss-%s.json" % lang), "w", encoding="utf-8") as f:
            json.dump(manifest, f, indent=2)
            f.write("\n")
        print("built %s meanings via Korean: %d entries, %.1f MB (%.1f MB gzip)" % (
            lang, count, manifest["bytes"] / 1e6, manifest["compressedBytes"] / 1e6))
        manifests.append(manifest)
    return manifests


def remove_outputs(out, stems):
    """Deletes a step's half-written files, so nothing partial is published."""
    for stem in stems:
        for suffix in (".sqlite", ".sqlite.gz", ".json"):
            path = os.path.join(out, stem + suffix)
            if os.path.exists(path):
                os.remove(path)


def build_krdict_files(args, version):
    """Everything from KRDict: Korean meanings for Japanese words, the
    via-Korean languages and the Korean dictionary. KRDict is read once; a
    surprise in it, or in one step, skips that step's files, never the
    Japanese build."""
    try:
        words = parse_krdict(args.krdict)
        matches = krdict_matches(args, words)
    except Exception as error:
        print("::warning::KRDict could not be read (%s); Korean files not built this run" % error)
        return
    steps = (
        (["learner-gloss-kor"], lambda: build_krdict(args, version, words, matches)),
        (["learner-gloss-%s" % lang for lang in PIVOT_LANGS], lambda: build_pivot(args, version, words, matches)),
        ([korean.BASE_STEM] + [korean.pack_stem(lang) for lang in korean.LANGS],
         lambda: korean.build_korean(args.out, version, words, args.min_korean_entries, compress)),
    )
    for stems, step in steps:
        try:
            step()
        except Exception as error:
            remove_outputs(args.out, stems)
            print("::warning::%s not built this run (%s)" % (stems[0], error))


def build_chinese_file(args, version):
    """Chinese meanings (chinese.py); a surprise in the source skips them, never the Japanese build."""
    try:
        chinese.build_chinese(args.zhwikt, JMdictForms(args.jmdict), args.out, version, args.min_zhwikt_entries,
                              compress, dumps, GLOSS_SCHEMA, GLOSS_CREATE)
    except Exception as error:
        remove_outputs(args.out, [chinese.STEM])
        print("::warning::%s not built this run (%s)" % (chinese.STEM, error))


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
    if args.krdict:
        build_krdict_files(args, version)
    if args.zhwikt:
        build_chinese_file(args, version)
    if args.kanjivg is None:
        nearby = os.path.join(os.path.dirname(os.path.abspath(args.jmdict)), "kanjivg.xml")
        args.kanjivg = nearby if os.path.exists(nearby) else ""
    if args.kanjivg:
        build_strokes(args, version)
    return manifest


def self_test():
    """Checks how KRDict equivalents find JMdict entries, on testdata/jmdict-eng.json."""
    forms = JMdictForms(os.path.join(os.path.dirname(os.path.abspath(__file__)), "testdata", "jmdict-eng.json"))
    cases = [
        (["ねこ"], ["猫"], {1467640}),          # kanji and reading pick one of the two 猫 entries
        (["びょう"], ["猫"], set()),            # no 猫 entry reads びょう: two entries, so none
        (["あした"], ["明日"], {1584660}),
        (["みょうにち"], ["明後日"], set()),     # unknown kanji
        ([], ["猫"], {1467640, 2698030}),     # kanji alone keeps every entry with it
        (["ねこ"], [], {1467640}),             # kana alone naming one entry
        (["たべる"], ["食べる"], {1358280}),
    ]
    failed = 0
    for readings, kanji, expected in cases:
        got = forms.match(readings, kanji)
        if got != expected:
            failed += 1
            print("FAIL match(%r, %r) = %r, expected %r" % (readings, kanji, sorted(got), sorted(expected)))
    # KRDict shapes: a feat or node that is one object or a list, two Lemma objects.
    shapes = [
        (feats({"feat": {"att": "writtenForm", "val": "먹다"}}), {"writtenForm": "먹다"}),
        (feats([{"feat": [{"att": "writtenForm", "val": "가"}]}, {"feat": {"att": "writtenForm", "val": "나"}}]),
         {"writtenForm": "가"}),
        (feats(None), {}),
        (nodes([{"a": 1}, "x", None]), [{"a": 1}]),
        (nodes({"a": 1}), [{"a": 1}]),
    ]
    for got, expected in shapes:
        if got != expected:
            failed += 1
            print("FAIL shape: %r, expected %r" % (got, expected))
    chinese_cases, chinese_failed = chinese.self_test(forms)
    failed += chinese_failed
    total = len(cases) + len(shapes) + chinese_cases
    print("build.py self-test: %d of %d cases passed" % (total - failed, total))
    return 1 if failed else 0


def main():
    if sys.argv[1:] == ["--self-test"]:
        sys.exit(self_test())
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--jmdict", required=True, help="jmdict-eng-*.json from jmdict-simplified")
    parser.add_argument("--kanjidic", help="kanjidic2-all-*.json (or -en-) from jmdict-simplified; -all adds French, Spanish and Portuguese kanji meanings")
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
    parser.add_argument("--krdict", help="KRDict's JSON download (the zip, a folder of its .json files, or one file), for Korean meanings")
    parser.add_argument("--min-krdict-entries", type=int, default=0, help="skip a Korean-meanings or via-Korean file with fewer JMdict entries")
    parser.add_argument("--min-korean-entries", type=int, default=0, help="skip the Korean dictionary with fewer Korean words")
    parser.add_argument("--zhwikt", help="Kaikki.org's JSONL of Chinese Wiktionary's Japanese entries (a file, or a folder of .jsonl files), for Chinese meanings")
    parser.add_argument("--min-zhwikt-entries", type=int, default=0, help="skip the Chinese-meanings file with fewer JMdict entries")
    build(parser.parse_args())


if __name__ == "__main__":
    main()
