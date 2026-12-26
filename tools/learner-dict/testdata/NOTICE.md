A few entries of JMdict and KANJIDIC2 (© Electronic Dictionary Research and
Development Group, CC BY-SA 4.0, via jmdict-simplified), Kanjium pitch accents
(CC BY-SA 4.0) and the JLPT lists (Jonathan Waller / stephenmk, CC BY-SA 4.0),
in the builder's input formats. Used by `LookupDictionaryBuilderTests` to check
that `build.py` writes what the app reads. CC BY-SA 4.0; see `../NOTICE.md`.

`krdict.json` is twelve entries of 한국어기초사전 (Basic Korean Dictionary),
© National Institute of Korean Language (https://krdict.korean.go.kr),
CC BY-SA 2.0 KR, from its 2026-11-19 JSON download: 고양이, 내일 (two),
먹다 (three), 모으다, 학교, 듣다 (two), 춥다 and -었-, with their
equivalents in all eleven languages, at most three senses and two examples
each, and no pictures, sound or related words. Used to test `build.py --krdict`.

`kanjivg.xml` is not KanjiVG's data: two made-up drawings (一 with one
stroke, 二 with two, listed out of order) and one variant, written in
KanjiVG's combined-file format so the stroke builder can be tested.
