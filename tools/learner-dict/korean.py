"""The Korean Look Up dictionary, from KRDict (한국어기초사전), for reading Korean.

build.py reads KRDict once (parse_krdict) and calls build_korean, which
writes one base file and one meanings file per language:

- learner-ko.sqlite(.gz) + learner-ko.json, schema KO_SCHEMA: every KRDict
  word (lexicalUnit 단어) with its part of speech, level, origin (한자 or
  the loanword's source), pronunciation, and each sense's Korean
  definition and examples; a form table maps the headword and KRDict's own
  conjugated forms (먹어, 들으니) to the entry.
- learner-ko-<code>.sqlite(.gz) + learner-ko-<code>.json, schema
  KO_GLOSS_SCHEMA, one per KRDict language (LANGS): for each entry, its
  senses' equivalents in that language, in sense order.

Everything is a download: none of it is built into the app. The files keep
KRDict's licence, CC BY-SA 2.0 KR.
"""
import json
import os
import sqlite3

# Must equal KoreanDictionarySchema.version and KoreanGlossSchema.version in
# MangaCore. Bump them together when the tables or JSON rows change shape.
KO_SCHEMA = "ko1"
KO_GLOSS_SCHEMA = "kg1"
BASE_STEM = "learner-ko"
# KRDict's equivalent languages, by the codes build.py's KRDICT_LANGS gives them.
LANGS = ("eng", "jpn", "zho", "fre", "spa", "rus", "mon", "vie", "tha", "ind", "ara")
# Examples kept per sense: the card shows one or two.
MAX_EXAMPLES = 2
LICENCE = ("CC BY-SA 2.0 KR. 한국어기초사전 (Basic Korean Dictionary) © National Institute of "
           "Korean Language (https://krdict.korean.go.kr).")

BASE_CREATE = """
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE entry(id INTEGER PRIMARY KEY, json TEXT NOT NULL);
CREATE TABLE form(text TEXT NOT NULL, entry INTEGER NOT NULL, PRIMARY KEY(text, entry)) WITHOUT ROWID;
"""
GLOSS_CREATE = """
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE gloss(entry INTEGER PRIMARY KEY, json TEXT NOT NULL);
"""


def pack_stem(lang):
    return "%s-%s" % (BASE_STEM, lang)


def dumps(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def lemmas(text):
    """"eat; have" → ["eat", "have"]; a value wholly in brackets is KRDict's
    "no equivalent" note, so none."""
    text = (text or "").strip()
    if not text or (text[0] in "(（" and text[-1] in ")）"):
        return []
    out = []
    for item in text.replace("；", ";").replace("，", ",").replace("、", ",").replace("،", ",").split(";"):
        out.extend(part.strip() for part in item.split(",") if part.strip())
    return out


def entry_row(word):
    """The base file's JSON for one word; empty values are left out."""
    row = {"w": word["word"]}
    if word["homonym"]:
        row["h"] = word["homonym"]
    if word["pos"]:
        row["p"] = word["pos"]
    if word["level"] is not None:
        row["l"] = word["level"]
    if word["origin"]:
        row["o"] = word["origin"]
    if word["pronunciation"]:
        row["r"] = word["pronunciation"]
    senses = []
    for sense in word["senses"]:
        item = {"d": sense["d"]}
        if sense["x"]:
            item["x"] = sense["x"][:MAX_EXAMPLES]
        senses.append(item)
    row["s"] = senses
    return row


def lookup_forms(word):
    """The texts that find a word: its headword (an affix also without its
    hyphen, -었- as 었) and KRDict's conjugated examples."""
    texts = [word["word"]]
    bare = word["word"].strip("-")
    if bare and bare != word["word"]:
        texts.append(bare)
    texts.extend(word["forms"])
    seen, out = set(), []
    for text in texts:
        if text and text not in seen:
            seen.add(text)
            out.append(text)
    return out


def write(database, create, meta, rows, form_rows=()):
    if os.path.exists(database):
        os.remove(database)
    db = sqlite3.connect(database)
    db.executescript("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF;" + create)
    db.executemany("INSERT INTO %s VALUES (?,?)" % ("entry" if "entry(" in create else "gloss"), rows)
    if form_rows:
        db.executemany("INSERT OR IGNORE INTO form VALUES (?,?)", form_rows)
    db.executemany("INSERT INTO meta VALUES (?,?)", meta.items())
    db.commit()
    db.execute("VACUUM")
    db.close()


def write_manifest(out, stem, manifest):
    with open(os.path.join(out, stem + ".json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")


def build_korean(out, version, words, min_entries, compress):
    """Writes the base file and every language's file. Under min_entries
    words, nothing is written: last month's files stay published."""
    if len(words) < min_entries:
        print("::warning::only %d KRDict words (expected at least %d); Korean dictionary not built this run"
              % (len(words), min_entries))
        return []
    manifests = []
    rows, form_rows = [], []
    for word in words:
        rows.append((word["id"], dumps(entry_row(word))))
        form_rows.extend((text, word["id"]) for text in lookup_forms(word))
    database = os.path.join(out, BASE_STEM + ".sqlite")
    write(database, BASE_CREATE, {"schema": KO_SCHEMA, "built": version, "entries": str(len(rows)),
                                  "source": "krdict", "licence": LICENCE}, rows, form_rows)
    manifest = compress(database, version, KO_SCHEMA, len(rows))
    write_manifest(out, BASE_STEM, manifest)
    manifests.append(manifest)
    print("built Korean dictionary: %d words, %d forms, %.1f MB (%.1f MB gzip)" % (
        len(rows), len(form_rows), manifest["bytes"] / 1e6, manifest["compressedBytes"] / 1e6))
    for lang in LANGS:
        rows = []
        for word in words:
            senses, any_text = [], False
            for sense in word["senses"]:
                lemma, definition = sense["eq"].get(lang, ("", ""))
                item = {}
                glosses = lemmas(lemma)
                if glosses:
                    item["g"] = glosses
                if definition:
                    item["d"] = definition
                any_text = any_text or bool(item)
                senses.append(item or None)
            if any_text:
                rows.append((word["id"], dumps(senses)))
        stem = pack_stem(lang)
        if len(rows) < min_entries // 2:
            print("::warning::only %d Korean words have %s meanings; that file is not built this run" % (len(rows), lang))
            continue
        database = os.path.join(out, stem + ".sqlite")
        write(database, GLOSS_CREATE, {"schema": KO_GLOSS_SCHEMA, "lang": lang, "built": version,
                                       "entries": str(len(rows)), "source": "krdict", "licence": LICENCE}, rows)
        manifest = compress(database, version, KO_GLOSS_SCHEMA, len(rows))
        write_manifest(out, stem, manifest)
        manifests.append(manifest)
        print("built Korean → %s meanings: %d words, %.1f MB (%.1f MB gzip)" % (
            lang, len(rows), manifest["bytes"] / 1e6, manifest["compressedBytes"] / 1e6))
    return manifests
