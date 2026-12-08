# Dictionary fixture for the Look Up tests

`fixture.json` holds about 590 entries taken from the files below, enough for
the unit tests and UI tests. It is not the dictionary the app uses (that one
is built by `tools/learner-dict` and downloaded, see `docs/LOOKUP.md`).

This fixture is a derived work and is licensed **CC BY-SA 4.0**
(https://creativecommons.org/licenses/by-sa/4.0/), not under the licence of
the app's source code.

- **JMdict** and **KANJIDIC2**: these files are the property of the Electronic
  Dictionary Research and Development Group, and are used in conformance with
  the Group's licence (CC BY-SA 4.0), https://www.edrdg.org/edrdg/licence.html.
  Taken from jmdict-simplified 3.6.2 (JMdict dated 2026-11-23); entries added
  later come from the app's own dictionary build of the same files (JMdict
  dated 2026-11-30).
- **Pitch accents**: the pitch accent notation, verb particle data, phonetics,
  homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE
  were provided by Uros O. through his free database (Kanjium, CC BY-SA 4.0).
- **JLPT levels**: unofficial, from Jonathan Waller's JLPT Resources
  (tanos.co.uk, CC BY), as prepared by stephenmk (yomitan-jlpt-vocab,
  CC BY-SA 4.0).

`strokes.json` is a made-up drawing for the UI tests' stroke order, not
KanjiVG's data: ten straight strokes roughly where 猫's parts sit.
