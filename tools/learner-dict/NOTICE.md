# ato。Reader Look Up dictionary

`learner-dict.sqlite` is the dictionary the ato。Reader app downloads for
Japanese Look Up. It is built by `tools/learner-dict/build.py` in
https://github.com/rustedimac/appletvmangareader from the sources below and
is a derived work of them.

**Licence of this database: Creative Commons Attribution-ShareAlike 4.0
International (CC BY-SA 4.0), https://creativecommons.org/licenses/by-sa/4.0/.**
You may copy and change it under the same licence, with the credits below.
The app's source code has its own licence; this notice covers the data only.

## Sources and credits

- **JMdict** (words) and **KANJIDIC2** (kanji). These files are the property
  of the Electronic Dictionary Research and Development Group, and are used
  in conformance with the Group's licence (CC BY-SA 4.0).
  https://www.edrdg.org/edrdg/licence.html ·
  https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project ·
  https://www.edrdg.org/wiki/index.php/KANJIDIC_Project
  Taken as JSON from jmdict-simplified (https://github.com/scriptin/jmdict-simplified),
  whose files carry the same licence. From KANJIDIC2 only meanings (English,
  and French, Spanish and Portuguese where it has them), on and kun
  readings, school grade and stroke count are used.
- **Pitch accents**: Kanjium (https://github.com/mvf/kanjium), CC BY-SA 4.0.
  The pitch accent notation, verb particle data, phonetics, homonyms and
  other additions or modifications to EDICT, KANJIDIC or KRADFILE were
  provided by Uros O. through his free database.
- **JLPT levels**: Jonathan Waller's JLPT Resources (https://www.tanos.co.uk/jlpt/,
  CC BY), as prepared by stephenmk in yomitan-jlpt-vocab
  (https://github.com/stephenmk/yomitan-jlpt-vocab, CC BY-SA 4.0). The levels
  are unofficial: no official JLPT word lists have been published since 2010.

## Stroke order (separate file)

`learner-strokes.sqlite` is a separate download with its own licence:
**KanjiVG** (https://kanjivg.tagaini.net), copyright Ulrich Apel, released
under the **Creative Commons Attribution-ShareAlike 3.0** licence
(https://creativecommons.org/licenses/by-sa/3.0/). You may copy and change
that file under the same licence, with this credit. It holds each
character's strokes as SVG path data in writing order, taken unchanged from
KanjiVG's combined file (only whitespace inside the path data is
normalised); KanjiVG's variant drawings and stroke types are left out.

## Korean meanings (separate file)

`learner-gloss-kor.sqlite` is a separate download with its own licence:
**한국어기초사전 (Basic Korean Dictionary)** of the **National Institute of
Korean Language** (https://krdict.korean.go.kr), released under the
**Creative Commons Attribution-ShareAlike 2.0 Korea** licence
(https://creativecommons.org/licenses/by-sa/2.0/kr/). You may copy and change
that file under the same licence, with this credit. KRDict lists the Japanese
equivalents of its Korean words; the file reverses that list: for each JMdict
entry (stored by its JMdict number) whose written form and reading KRDict
names, it holds those Korean words and KRDict's Korean explanations,
unchanged. Equivalents that name no JMdict entry, or a reading alone that
fits more than one, are left out. No pictures, sound or pronunciation files
from KRDict are used.

## Chinese meanings (separate file)

`learner-gloss-zho.sqlite` is a separate download: Chinese meanings from the
Japanese entries of **Chinese Wiktionary** (維基詞典, https://zh.wiktionary.org),
by its contributors, released under the **Creative Commons
Attribution-ShareAlike 4.0** licence
(https://creativecommons.org/licenses/by-sa/4.0/) (Wiktionary's text is also
under the GFDL; this file uses CC BY-SA 4.0). You may copy and change that
file under the same licence, with this credit. The entries were extracted by
wiktextract and published by Kaikki.org (https://kaikki.org). Only entries
with a part of speech and senses are used; meanings that only point to
another word are left out, a pointer before a colon is cut off, and each
entry is matched to a JMdict entry (stored by its JMdict number) by its
written form and reading. The meanings' text is otherwise unchanged, with
simplified and traditional characters as Wiktionary has them.

## Changes made

Entries are stored as compact JSON rows with an index of written forms and
readings; fields the app doesn't show are left out. No entry text is edited.
