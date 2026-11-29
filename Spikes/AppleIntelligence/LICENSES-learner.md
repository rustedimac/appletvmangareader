# Licence check for learner-mode data

Checked 2026-11-29 by reading each project's own licence file or licence page (copies of the fetched files are in `samples/dict/licences/`). I am not a lawyer; this is a reading of the published terms, not legal advice. "Public repo + App Store" below means: can the data be shipped inside, or downloaded by, a public open-source app that is also sold or given away on the App Store.

## Used in the prototype

| Data | Where from | Licence (as stated by the source) | Public repo + App Store? | What it requires |
|---|---|---|---|---|
| **JMdict** (words) | jmdict-simplified 3.6.2+20261123 (`jmdict-eng`, `jmdict-eng-common`) | EDRDG licence = **CC BY-SA 4.0**. jmdict-simplified says its derived JSON files are under the same licence | **Yes** | Attribution to the Electronic Dictionary Research and Development Group, naming JMdict and linking to the EDRDG licence page, in the app (About screen) and in the repo. Share-alike applies to the **data**: a converted database (our SQLite file) must stay CC BY-SA 4.0 and be offered under it. The EDRDG page spells out the app case: "For smartphone and tablet apps, acknowledgement must be made, e.g. on a separate screen accessed from a menu, such as one labelled \"About\", \"Sources\"", with links to the documentation and licence files. Read the whole page before shipping |
| **JMnedict** (names) | same release (`jmnedict-all`) | EDRDG licence, CC BY-SA 4.0 | **Yes** | Same as JMdict |
| **KANJIDIC2** (kanji) | same release (`kanjidic2-en`) | **CC BY-SA 4.0** (EDRDG) | **Yes** | Same attribution. Note: some fields inside KANJIDIC (e.g. SKIP codes, certain dictionary index numbers) have their own extra conditions; the prototype uses only meanings, on/kun readings, grade, stroke count, frequency, old JLPT level |
| **Kanjium pitch accents** (`accents.txt`) | github.com/mvf/kanjium | README: "Everything in this package is licensed under the Creative Commons Attribution-ShareAlike 4.0 International license"; `LICENSE.txt` is the CC BY-SA 4.0 text | **Yes** | The README asks for this attribution on the About page and the store description: "The pitch accent notation, verb particle data, phonetics, homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE were provided by Uros O. through his free database." Share-alike on the data. Open question: the README does not say where the accent numbers were originally compiled from; treat as CC BY-SA on the author's word |
| **JLPT word levels** | stephenmk/yomitan-jlpt-vocab `original_data/n1..n5.csv` (8,279 words keyed by JMdict id) | Repo `LICENSE.txt`: **CC BY-SA 4.0**. README: data from Jonathan Waller's JLPT Resources (tanos.co.uk) "under the terms of the Creative Commons BY license" | **Yes** | Credit Jonathan Waller (tanos.co.uk) and stephenmk. Tell users the levels are unofficial (no official JLPT lists exist since 2010) |

Share-alike scope: CC BY-SA binds the dictionary data and anything derived from it (the SQLite file, exported word lists). It does not turn the app's source code into CC BY-SA; the code can keep its own licence as long as the data is kept as a separate, clearly licensed file. The simplest clean arrangement is to keep the database out of the app binary's licence story: ship or download it as its own file with its own LICENCE text.

## Checked, not used

| Data | Licence found | Verdict |
|---|---|---|
| **KanjiVG** (stroke order SVG) | `COPYING` is **CC BY-SA 3.0** (Ulrich Apel) | **Usable** with attribution and share-alike on the SVG data. About 30 MB of SVG for all kanji; not downloaded |
| **Jitendex** (jitendex.org) | Data: **CC BY-SA 4.0** (© Stephen Kraus); includes JMdict, Tatoeba sentences (CC BY 2.0 FR), JmdictFurigana (CC BY-SA). Its build code is separate (do not copy) | **Data usable** as a ready-made Yomitan-format dictionary a user could import; attribution for all the bundled sources. We do not need it if we build from JMdict ourselves |
| **Sudachi** (analyser) + **SudachiDict** | Both **Apache-2.0**; SudachiDict includes part of UniDic (BSD-3-Clause notice by The UniDic Consortium) and NEologd | **Usable**. But Sudachi is Java (there is a Rust port); dictionary is 70–200 MB. Not built here |
| **MeCab** | Triple licence: **GPL / LGPL / BSD** (choose BSD) | **Usable** under BSD |
| **IPADIC** (MeCab dictionary) | NAIST licence: "Use, reproduction, and distribution of this software is permitted" with the notice kept | **Usable** with the copyright notice included |
| **UniDic** | **GPL v2.0 / LGPL v2.1 / New BSD** (choose BSD) | **Usable** under BSD; large (hundreds of MB for the full version) |
| **BCCWJ frequency list** (NINJAL) | Page says: "free for use for research or educational purposes" | **Not cleared** for shipping in an app. Would need permission from NINJAL |
| **JPDB frequency lists** | The community repo (MarvNC/jpdb-freq-list) has **no licence**; jpdb.io's terms forbid automated access/scraping | **Do not use** |
| **Wadoku pitch data** | Wadoku has its own data licence page ("Wadoku.de-Daten Lizenz"); I could not extract the text automatically | **Not cleared**. Read the licence by hand before any use; Kanjium already covers pitch |
| **Tatoeba example sentences** | **CC BY 2.0 FR** (some CC0); many ja–en pairs come from the public-domain Tanaka Corpus | **Usable** with attribution (per-sentence author attribution is expected by CC BY). Quality of the Tanaka sentences is uneven |
| **MaruReader, Yomitan, mokuro, Jitendex build scripts** | GPL / AGPL code | Read for behaviour only; **no code copied**. The deinflection rules in `Deinflect.swift` were written from grammar tables for this spike |

## Attribution text the app would need (draft)

> This app uses the JMdict, JMnedict and KANJIDIC2 dictionary files. These files are the property of the Electronic Dictionary Research and Development Group, and are used in conformance with the Group's licence (CC BY-SA 4.0), https://www.edrdg.org/edrdg/licence.html.
> The pitch accent notation, verb particle data, phonetics, homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE were provided by Uros O. through his free database (Kanjium, CC BY-SA 4.0).
> JLPT levels are unofficial, from Jonathan Waller's JLPT Resources (tanos.co.uk, CC BY), as prepared by stephenmk (CC BY-SA 4.0).
> The dictionary database file is distributed under CC BY-SA 4.0.
