# Manga Reader Look Up dictionary

`learner-dict.sqlite` is the dictionary the Manga Reader app downloads for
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
  whose files carry the same licence. From KANJIDIC2 only meanings, on and
  kun readings, school grade and stroke count are used.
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

## Changes made

Entries are stored as compact JSON rows with an index of written forms and
readings; fields the app doesn't show are left out. No entry text is edited.
