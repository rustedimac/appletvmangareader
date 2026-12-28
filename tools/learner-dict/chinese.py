"""Chinese meanings for Japanese words (docs/LOOKUP.md, "Meanings in other
languages"), from Chinese Wiktionary's Japanese entries as wiktextract
extracts them (Kaikki.org's JSONL files for 日语 and 日語).

Only Wiktionary's own dictionary entries are used: the ones with a part of
speech and senses. Entries wiktextract can't place ("unknown") are left out
whole, and so are redirects, romanizations and kana tables. A meaning that
only points to another word ("X的另一種寫法", "Y的連用形") is left out, and a
pointer before a colon ("日本国 (Nihon-koku)之簡寫：日本") is cut off; a meaning
that still holds kana is a grammar note in Japanese and is left out too.

Each Wiktionary entry is matched to JMdict by its written form and the
reading its ruby gives, the same way KRDict's equivalents are
(build.py JMdictForms): an entry that fits more than one JMdict word, and
none by its reading, is left out rather than guessed. The meanings are
written as Wiktionary has them, simplified and traditional characters
mixed; the app shows them in the reader's script.

Output: learner-gloss-zho.sqlite (the meanings schema) and its manifest.
Licence of that file: CC BY-SA 4.0, like Wiktionary's text.
"""
import glob
import json
import os
import re
import sqlite3

STEM = "learner-gloss-zho"
LANG = "zho"
LICENCE = ("CC BY-SA 4.0. Chinese Wiktionary (維基詞典, https://zh.wiktionary.org) contributors, "
           "extracted by wiktextract (Kaikki.org, https://kaikki.org), matched to JMdict entries.")
# A Japanese word keeps at most this many senses.
MAX_SENSES = 8
# Kinds of entry that are not dictionary meanings.
SKIP_POS = {"unknown", "soft-redirect", "romanization", "syllable", "character", "symbol", "punct",
            "combining_form"}
KANA_RE = re.compile(r"[\u3040-\u30ff]")
KANA_ONLY_RE = re.compile(r"[\u3040-\u30ffー]+")
# Meanings that only point to another word: a spelling, a form, a short form, a synonym.
POINTER_RE = re.compile(
    r"(的|之)(另一種|另一种|另外一種)(寫法|写法|拼寫法|拼写法|拼寫|拼写)|(的|之)(舊字體|旧字体|新字體|新字体)(形式)?"
    r"|(的|之)(罗马字|羅馬字)(转写|轉寫)|(的|之)(縮寫|缩写|簡寫|简写|縮略形式|缩略形式|簡稱|简称|縮約形|缩约形)"
    r"|(的|之)(同義詞|同义词|異體|异体|過時拼寫|过时拼写)|的(轉寫|转写)$"
    # Japanese grammar forms only ("的未然形及連用形"), not meanings that end in 形 (三角形, 地形).
    r"|(的|之)\s*\S{0,6}(未然|連用|连用|終止|终止|連體|连体|連体|假定|仮定|命令|已然|意志|推量|音便|て|た)形")
COLONS = ("：", ":")


def reading(form):
    """食べる with ruby [["食", "た"]] → たべる; None without ruby."""
    ruby = form.get("ruby")
    if not ruby:
        return None
    text, out, at = form.get("form") or "", "", 0
    for base, kana in ruby:
        found = text.find(base, at)
        if found < 0:
            return None
        out += text[at:found] + kana
        at = found + len(base)
    return out + text[at:]


def clean(gloss, pointer=False):
    """The meaning as the card shows it, or None when it isn't one. `pointer`:
    the sense is a form or spelling of another word."""
    gloss = " ".join((gloss or "").split())
    for colon in COLONS:
        head, sep, rest = gloss.partition(colon)
        if sep and rest.strip() and (pointer or KANA_RE.search(head) or POINTER_RE.search(head)):
            gloss = rest.strip()
            break
    else:
        if pointer:
            return None
    if not gloss or KANA_RE.search(gloss) or POINTER_RE.search(gloss):
        return None
    return gloss


def meanings(entry):
    """An entry's meanings, in Wiktionary's order."""
    out = []
    for sense in entry.get("senses") or []:
        tags = sense.get("tags") or []
        if "no-gloss" in tags:
            continue
        pointer = bool(sense.get("form_of") or sense.get("alt_of"))
        glosses = sense.get("glosses") or []
        # A sub-sense lists its parent first: the last gloss is its own.
        text = clean(glosses[-1], pointer) if glosses else None
        if text and text not in out:
            out.append(text)
    return out


def readings(entry):
    found = {reading(form) for form in entry.get("forms") or [] if "canonical" in (form.get("tags") or [])}
    found.discard(None)
    word = entry.get("word") or ""
    if not found and KANA_ONLY_RE.fullmatch(word):
        found.add(word)
    return sorted(found)


def entry_ids(entry, forms):
    """The JMdict entries a Wiktionary entry names. A kanji word without a
    reading counts only when its spelling fits one entry: 辛い alone could be
    からい or つらい."""
    word = entry.get("word") or ""
    if KANA_ONLY_RE.fullmatch(word):
        return forms.match([word], [])
    found = forms.match(readings(entry), [word])
    if not readings(entry) and len(found) > 1:
        return set()
    return found


def source_files(path):
    """The JSONL files: one file, or every .jsonl in a folder."""
    if os.path.isdir(path):
        return sorted(glob.glob(os.path.join(path, "*.jsonl")))
    return [path]


def matches(path, forms):
    """JMdict entry → its Chinese meanings, from every Wiktionary entry that names it."""
    found = {}
    for name in source_files(path):
        with open(name, encoding="utf-8") as f:
            for line in f:
                entry = json.loads(line)
                if entry.get("lang_code") != "ja" or entry.get("pos") in SKIP_POS:
                    continue
                texts = meanings(entry)
                if not texts:
                    continue
                ids = entry_ids(entry, forms)
                for entry_id in ids:
                    have = found.setdefault(entry_id, [])
                    have.extend(t for t in texts if t not in have)
    return found


def build_chinese(path, forms, out, version, min_entries, compress, dumps, schema, create):
    """Writes learner-gloss-zho.sqlite and its manifest; None (and no file)
    when fewer than `min_entries` JMdict entries got a meaning."""
    found = matches(path, forms)
    database = os.path.join(out, STEM + ".sqlite")
    if os.path.exists(database):
        os.remove(database)
    db = sqlite3.connect(database)
    db.executescript("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF;" + create)
    for entry_id, texts in found.items():
        senses = [{"p": [], "g": [text]} for text in texts[:MAX_SENSES]]
        db.execute("INSERT INTO gloss VALUES (?,?)", (entry_id, dumps(senses)))
    count = len(found)
    db.executemany("INSERT INTO meta VALUES (?,?)", {
        "schema": schema, "lang": LANG, "built": version, "entries": str(count),
        "source": "zh.wiktionary", "licence": LICENCE,
    }.items())
    db.commit()
    db.execute("VACUUM")
    db.close()
    if count < min_entries:
        # A format change at Kaikki must not stop the Japanese build: skip
        # Chinese this run and keep last month's file.
        os.remove(database)
        print("::warning::only %d JMdict entries got Chinese meanings (expected at least %d); "
              "Chinese meanings not built this run" % (count, min_entries))
        return None
    manifest = compress(database, version, schema, count)
    with open(os.path.join(out, STEM + ".json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")
    print("built zho meanings from Chinese Wiktionary: %d entries, %.1f MB (%.1f MB gzip)" % (
        count, manifest["bytes"] / 1e6, manifest["compressedBytes"] / 1e6))
    return manifest


def self_test(forms):
    """(cases, failures) for build.py --self-test; `forms`: JMdictForms of
    testdata/jmdict-eng.json, which has two 猫 entries (ねこ and びょう)."""
    cat = {"word": "猫", "forms": [{"form": "猫", "tags": ["canonical"], "ruby": [["猫", "ねこ"]]}]}
    cases = [
        # Without a reading a spelling that fits two entries names neither (辛い: からい or つらい).
        (entry_ids({"word": "猫", "forms": []}, forms), set()),
        (entry_ids(cat, forms), {1467640}),
        (entry_ids({"word": "ねこ", "forms": []}, forms), {1467640}),
        (reading({"form": "食べる", "ruby": [["食", "た"]]}), "たべる"),
        (reading({"form": "猫", "ruby": [["猫", "ねこ"]]}), "ねこ"),
        (reading({"form": "猫"}), None),
        (clean("光頭，禿頭"), "光頭，禿頭"),
        (clean("発音的舊字體形式"), None),
        (clean("かえる (kaeru) 的未然形及連用形 [ichidan]"), None),
        (clean("ばかり (bakari)的另一種寫法"), None),
        (clean("恐れる，怖れる：害怕，恐懼"), "害怕，恐懼"),
        (clean("日本国 (Nihon-koku)之簡寫：日本（東亞的國家和列島）", pointer=True), "日本（東亞的國家和列島）"),
        (clean("大 (dai)的另一種拼寫法", pointer=True), None),
        (clean("祈り"), None),
        (clean("法語姓氏Ravel的轉寫"), None),
        (meanings({"senses": [{"glosses": ["貓"]}, {"glosses": ["貓"]}, {"tags": ["no-gloss"], "glosses": ["x"]},
                              {"glosses": ["動物", "動物發出叫聲"]}]}), ["貓", "動物發出叫聲"]),
        (readings({"word": "いつでも", "forms": []}), ["いつでも"]),
        (clean("三角形"), "三角形"),
        (clean("情形，地形"), "情形，地形"),
        (clean("食べる (taberu) 的連用形"), None),
    ]
    failed = 0
    for got, expected in cases:
        if got != expected:
            failed += 1
            print("FAIL chinese: %r, expected %r" % (got, expected))
    return len(cases), failed
